extends "res://tests/technique.gd"
## C4: S pressed in the pull locks the drum and the body swings on the cable. Letting go of S pulls again.


func check() -> void:
	box(Vector3(0, 20, -30), Vector3(20, 2, 8)) # a deck overhead, its underside at 19
	var climber := player.wall_climber
	var caught := []
	climber.cable_caught.connect(func(speed: float) -> void: caught.append(speed))

	await _pull()
	await run(keys(Vector2.ZERO, _aim), 30)
	var at := climber._claw_point
	var length: float = (player.global_position + Vector3.UP * 0.9).distance_to(at)
	var fastest := 0.0
	var farthest := 0.0
	var past := false
	for _i in 70:
		await step(keys(S, _aim))
		if climber._claw_phase != 3:
			break
		fastest = maxf(fastest, player.velocity.length())
		farthest = maxf(farthest, (player.global_position + Vector3.UP * 0.9).distance_to(at))
		past = past or player.global_position.z < at.z - 1.0
	expect(farthest <= length + 0.02 and fastest <= Tuning.SWING_SPEED and past,
		"S in the pull swings through under the claw, never past the cable's %.1f m (%.1f), at up to %.1f m/s" % [length, farthest, fastest])
	expect(caught.size() == 1, "The cable catches once (%s m/s)" % [caught])

	# Let go of S: it is hauled in and holds.
	await _pull()
	await run(keys(Vector2.ZERO, _aim), 12)
	await run(keys(S, _aim), 15)
	var landed := await until(keys(Vector2.ZERO, _aim), func() -> bool: return player.mode == Player.Mode.WALL, 200)
	expect(landed >= 0 and player.wall_n.y < -0.9, "Letting go of S pulls the body the rest of the way under the deck")

	# Tap Shift in the swing: thrown on.
	await _pull()
	await run(keys(Vector2.ZERO, _aim), 12)
	await run(keys(S, _aim), 25)
	var tap := keys(Vector2.ZERO, _aim)
	tap.grab = true
	tap.grab_pressed = true
	await step(tap)
	await run(keys(), 2)
	expect(player.mode == Player.Mode.AIR and level() > 10.0, "A tap of Shift in the swing throws it on at %.1f m/s" % level())

	# S held on from a loaded winch does not swing: it takes a fresh press.
	await _pull(S)
	await until(keys(S, _aim), func() -> bool: return climber._claw_phase == 3, 100)
	await run(keys(S, _aim), 5)
	expect(climber._claw_phase == 3 and not climber._drum_locked, "S still down from the winch does not lock the drum")

	# A level pull has nothing to swing from.
	box(Vector3(0, 5, 31), Vector3(20, 10, 2))
	await place(Vector3(0, 0.04, 0), Player.Rig.CLIMBER, 5)
	_aim = Vector3(0, 2.5, 30) - player.get_eye_position()
	await _fire()
	await run(keys(Vector2.ZERO, _aim), 10)
	await run(keys(S, _aim), 5)
	expect(climber._claw_phase == 3 and not climber._drum_locked, "Pulled level, S does nothing")


var _aim: Vector3


func _pull(move := Vector2.ZERO) -> void:
	await place(Vector3(0, 0.04, -8), Player.Rig.CLIMBER, 5)
	_aim = Vector3(0, 19, -28) - player.get_eye_position()
	await _fire()
	await run(keys(move, _aim), 1)


func _fire() -> void:
	var cmd := keys(Vector2.ZERO, _aim)
	cmd.grab = true
	cmd.grab_pressed = true
	await step(cmd)
	cmd.grab_pressed = false
	await until(cmd, func() -> bool: return player.wall_climber._claw_phase == 2, 90)
