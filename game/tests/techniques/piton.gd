extends "res://tests/technique.gd"
## J7: the heavy stab into a wall in flight pins the jetpack there for a moment to refuel.

const FACE_Z := -30.0


func check() -> void:
	box(Vector3(0, 20, FACE_Z - 1.0), Vector3(40, 40, 2))
	# How far out the press may come, flying at the wall with the knife out.
	var far := 0
	for tenth in range(10, 80, 5):
		if await _stab(tenth * 0.1):
			far += 1
	expect(far >= 6, "At full speed the press lands the blade from %d of 14 distances half a metre apart: a window of %.2f s"
		% [far, far * 0.5 / 12.98])

	expect(await _stab(4.0), "Right click 4 m out pins the machine, engine off")
	var at := player.global_position
	player.jetpack.fuel = 0.2
	await run(_knife(Vector2.ZERO), 50)
	expect(player.global_position.is_equal_approx(at) and player.jetpack.fuel > 0.5,
		"It hangs still while the tank fills from 0.20 to %.2f" % player.jetpack.fuel)
	await run(_knife(Vector2.ZERO), 25)
	expect(not player.jetpack.pinned and player.velocity.y < 0.0, "After a second the blade slips")

	await _stab(4.0)
	await run(_knife(Vector2.ZERO), 20)
	await press_space(_knife(D))
	var kick := player.velocity
	expect(kick.x > 10.0 and kick.z > 2.0 and kick.y > 4.0, "Space with D kicks off to the right, clear of the wall (%.1f, %.1f, %.1f)" % [kick.x, kick.y, kick.z])
	await _press_stab()
	await run(_knife(W), 30)
	expect(not player.jetpack.pinned, "No second pin straight after the first")

	await _stab(4.0)
	var down := _knife(Vector2.ZERO)
	down.descend = true
	await run(down, 2)
	expect(not player.jetpack.pinned, "Shift lets go")
	await _stab(4.0)
	var rifle := keys()
	rifle.weapon = 0
	await run(rifle, 2)
	expect(not player.jetpack.pinned, "Drawing a gun lets go")

	# On foot it is only a stab.
	await place(Vector3(0, 0.02, FACE_Z + 1.5), Player.Rig.JETPACK)
	await run(_knife(Vector2.ZERO), 40)
	await _press_stab()
	await run(_knife(Vector2.ZERO), 25)
	expect(not player.jetpack.pinned, "On foot the stab holds nothing")


func _knife(move: Vector2) -> PlayerCommand:
	var cmd := keys(move)
	cmd.weapon = 2
	return cmd


func _press_stab() -> void:
	var cmd := _knife(W)
	cmd.ads = true
	await step(cmd)


## Flies at the wall with the knife and presses this far (body to face) in front of it.
func _stab(out: float) -> bool:
	await fly(Vector3(0, 20, 0))
	await run(_knife(W), 60)
	player.global_position = Vector3(0, 20, FACE_Z + out)
	player.velocity = Vector3.FORWARD * 12.98
	await _press_stab()
	await run(_knife(W), 19)
	return player.jetpack.pinned
