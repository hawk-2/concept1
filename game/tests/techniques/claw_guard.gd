extends "res://tests/technique.gd"
## C6: an arm that stops a shot shows it and rings, and the damage still counts towards breaking the reach.
## That the claw takes the hit and not the body is the server's: see _claws in net_test.gd.


class Ears:
	extends Node
	var rang := 0

	func knife_hit(_at: Vector3, armour: bool) -> void:
		rang += int(armour)

	func fire_local(_weapon := 0) -> void:
		pass


class Eyes:
	extends Node3D
	var sparks := 0

	func melee_impact(_at: Vector3, _normal: Vector3) -> void:
		sparks += 1


func check() -> void:
	var eyes := Eyes.new()
	var ears := Ears.new()
	add_child(eyes)
	add_child(ears)
	await place(Vector3(0, 0.04, 0), Player.Rig.CLIMBER)
	player.carbine.effects = eyes
	player.carbine.audio = ears
	var guard := player._claw_guard
	await until(keys(), func() -> bool: return guard.rings.count == 0, 60)
	var told := []
	player.claw_guarded.connect(func(at: Vector3, mine: bool, amount: int, total: int, broken: bool) -> void:
		told.append([at, mine, amount, total, broken]))
	var at := Vector3(0, 1.6, -8)
	var me := player.color_slot()
	Net.claw_hit.emit(me, 1 - me, 13, 26, false, at)
	expect(guard.rings.count == 1 and eyes.sparks == 1 and ears.rang == 1 and told == [[at, true, 13, 26, false]],
		"A shot on the own arm: sparks, a ring, a clang and the signal with the count")
	var ring := guard.rings.slots[0]
	expect(ring.origin == at and absf(ring.axis.dot(Vector3.FORWARD)) > 0.99, "The ring lies across the arm")
	var small := ring.pose.basis.x.length()
	guard._process(0.1)
	expect(ring.pose.basis.x.length() > small * 1.5 and ring.pose.basis.x.length() < guard.WIDTH, "It runs outward")
	Net.claw_hit.emit(1 - me, me, 13, 104, true, at)
	expect(told.size() == 2 and not told[1][1] and told[1][4] and guard.rings.count == 2, "The shooter sees and hears the same on the other's arm")
	for _i in 20:
		guard.strike(at, Vector3.UP, false)
	expect(guard.rings.count == guard.COUNT, "Never more than %d rings" % guard.COUNT)
	guard._process(1.0)
	expect(guard.rings.count == 0 and not guard.is_processing(), "Then they sleep")
	player.carbine.effects = null
	player.carbine.audio = null
