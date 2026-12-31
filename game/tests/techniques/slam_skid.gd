extends "res://tests/technique.gd"
## J3: Shift held at the touch turns part of the fall into a skid the way the keys point.


func check() -> void:
	var last := 0.0
	for height: float in [2.0, 5.0, 10.0, 14.0]:
		var soft := await _land(height, false, W)
		var slam := await _land(height, true, W)
		expect(slam > soft and slam >= last - 0.2 and slam <= Tuning.SLAM_SPEED,
			"From %.0f m: %.1f m/s at the touch, %.1f with Shift held" % [height, soft, slam])
		last = slam
	expect(last > 16.0, "A high fall lands close to the limit of %.0f m/s" % Tuning.SLAM_SPEED)
	expect(await _land(10.0, true, Vector2.ZERO) <= await _land(10.0, false, Vector2.ZERO) + 0.01, "With no direction held it is an ordinary landing")

	# Fall, slam, hop, light the engine: all with one key per finger.
	await _land(10.0, true, W)
	await run(keys(W), 6)
	var hop := keys(W)
	hop.jump = true
	hop.ascend = true
	hop.jump_pressed = true
	await step(hop)
	hop.jump_pressed = false
	var off := level()
	await run(hop, 30)
	expect(off > 13.0 and player.jetpack.flying and level() > Tuning.FLIGHT_SPEED,
		"Space 0.1 s later hops at %.1f m/s; kept down, it lights the engine at %.1f" % [off, level()])

	# Coming down on the engine with Shift is a small one, so it is found by itself.
	await fly(Vector3(0, 6, 100))
	var down := keys(W)
	down.descend = true
	await until(down, func() -> bool: return player.mode == Player.Mode.GROUND)
	expect(level() > 11.5 and level() < 13.5, "A dive on the engine with W and Shift touches at %.1f m/s" % level())


## The level speed right after the touch.
func _land(height: float, slam: bool, move: Vector2) -> float:
	await fly(Vector3(0, height, 100))
	await cut(keys(move), 13, slam)
	player.global_position.y = height
	player.velocity.y = 0.0
	var cmd := keys(move)
	cmd.descend = slam
	await until(cmd, func() -> bool: return player.mode == Player.Mode.GROUND)
	return level()
