extends "res://tests/technique.gd"
## Mass keeps its speed: no exit from a wall, a deck or an engine stops the body dead.


func check() -> void:
	box(Vector3(0, 10, 20), Vector3(60, 20, 2)) # face at z 19, a street in front of it
	box(Vector3(100, 9, 0), Vector3(16, 1, 16)) # a deck, clear 8.5 m under it
	await _wall_jump()
	await _dash()
	await _deck()
	await _engine()


func _on_wall() -> void:
	await place(Vector3(0, 8, 18.1), Player.Rig.CLIMBER, 0)
	var cmd := keys(Vector2.ZERO, Vector3.BACK)
	cmd.grab_pressed = true
	cmd.grab = true
	await step(cmd)
	await until(keys(Vector2.ZERO, Vector3.BACK), func() -> bool: return player.mode == Player.Mode.WALL and player.arm_phase == 0)
	await run(keys(Vector2.ZERO, Vector3.BACK), 20)


func _wall_jump() -> void:
	for move: Vector2 in [Vector2.ZERO, W]:
		await _on_wall()
		var held := player.mode == Player.Mode.WALL
		var from := player.global_position
		await press_space(keys(move, Vector3.FORWARD))
		await until(keys(move), func() -> bool: return player.mode == Player.Mode.AIR)
		await step(keys(move))
		var speed := level()
		var stay := Vector2.ZERO if move == Vector2.ZERO else W
		await until(keys(stay), func() -> bool: return player.mode == Player.Mode.GROUND)
		var far := flat(player.global_position - from).length()
		expect(held and speed > 14.5 and speed <= Tuning.THROW_SPEED and far > 9.0,
			"A wall jump keeps %.1f m/s with %s and lands %.1f m out" % [speed, "W" if move == W else "no keys", far])


func _dash() -> void:
	await _on_wall()
	player.global_position.x = 27.0
	await run(keys(Vector2.ZERO, Vector3.BACK), 2)
	await press_space(keys(D, Vector3.FORWARD))
	var dashed := level()
	await until(keys(D), func() -> bool: return player.mode == Player.Mode.AIR, 60)
	await step(keys(D))
	expect(dashed > 20.0 and level() > 16.0 and level() <= Tuning.THROW_SPEED,
		"A dash off the end of a wall keeps %.1f of %.1f m/s" % [level(), dashed])
	var before := level()
	await run(keys(A), 6)
	expect(before - level() > 2.0 and player.velocity.x > 0.0,
		"Keys against it brake at %.0f m/s a second, never at once" % ((before - level()) / (6 * DELTA)))


func _deck() -> void:
	for after: int in [0, 4, 30]:
		await place(Vector3(100, 0.04, 0), Player.Rig.CLIMBER)
		var up := keys(Vector2.ZERO, Vector3(0.01, 1, 0))
		up.grab = true
		up.grab_pressed = true
		await step(up)
		await until(keys(Vector2.ZERO, Vector3(0.01, 1, 0)), func() -> bool: return player.mode == Player.Mode.WALL and player.arm_phase == 0)
		await run(keys(W, Vector3.RIGHT), 16)
		await run(keys(Vector2.ZERO, Vector3.RIGHT), after)
		await press_space(keys(Vector2.ZERO, Vector3.RIGHT))
		await step(keys())
		if after == 30:
			expect(player.mode == Player.Mode.AIR and level() < 0.01, "Space under a deck at rest drops straight down")
		else:
			expect(player.mode == Player.Mode.AIR and level() > 13.5,
				"Space %d ticks after the keys were let go under a deck throws at %.1f m/s" % [after, level()])


func _engine() -> void:
	await place(Vector3(0, 0.02, 0), Player.Rig.JETPACK, 5)
	await run(keys(W), 20)
	await press_space(keys(W))
	await run(keys(), 5)
	expect(level() > 6.0, "The jetpack's own jump no longer stops dead when the keys are let go (%.1f m/s)" % level())
	await fly(Vector3(0, 12, 0))
	player.jetpack.fuel = 0.0
	await run(keys(W), 2)
	expect(not player.jetpack.flying and level() > 10.5, "A dry tank leaves the body its speed (%.1f m/s)" % level())
