extends "res://tests/technique.gd"
## J2: a fast landing skids, and Space during the skid hops on at the speed of that moment.


func check() -> void:
	# Stopping by itself: no keys.
	await _touch(keys())
	var from := player.global_position
	var skidding: bool = player.jetpack.skidding
	await run(keys(), 60)
	var far := flat(player.global_position - from).length()
	expect(skidding and level() == 0.0 and far > 1.5 and far < 3.0, "Landing on the engine with no keys skids %.2f m and stops" % far)

	# How long the hop waits, and what it gives.
	var slowest := 0.0
	for wait: int in [0, 9, 18]:
		await _touch(keys(W))
		var landing := level()
		await run(keys(W), wait)
		var before := level()
		await press_space(keys(W))
		expect(player.velocity.y > 6.0 and level() > before - 0.5 and level() <= landing,
			"Space %.2f s into the skid hops on at %.1f m/s (landed at %.1f)" % [wait * DELTA, level(), landing])
		slowest = level()
	expect(slowest > Tuning.GROUND_SPEED + 0.5, "The last of those is still faster than walking")
	await _touch(keys(W))
	await run(keys(W), 40)
	expect(is_equal_approx(level(), Tuning.GROUND_SPEED), "Keys held, no hop: the skid ends in a walk")

	# Pressed a little too soon, it still hops.
	await _above_floor()
	var space := keys(W)
	space.descend = true
	var low := func() -> bool: return player.global_position.y < 1.0
	await until(space, low)
	await press_space(keys(W))
	var hopped := await until(keys(W), func() -> bool: return player.velocity.y > 6.0, 12)
	expect(hopped >= 0 and level() > 9.0, "Space %.2f s before the touch hops at %.1f m/s" % [hopped * DELTA, level()])

	# A chain of hops only loses speed, and fills the tank on the move.
	await _touch(keys(W))
	player.jetpack.fuel = 0.2
	var entry := level()
	var most := 0.0
	for _i in 3:
		await run(keys(W), 8)
		await press_space(keys(W))
		await until(keys(W), func() -> bool: return player.mode == Player.Mode.GROUND)
		most = maxf(most, level())
	expect(most <= entry and player.jetpack.fuel > 0.8, "Three hops: never over the entry's %.1f m/s (%.1f), tank from 0.20 to %.2f"
		% [entry, most, player.jetpack.fuel])


func _above_floor() -> void:
	await fly(Vector3(0, 4, 100))


## Ends on the first tick on the floor, at cruise and going down on the engine.
func _touch(cmd: PlayerCommand) -> void:
	await _above_floor()
	var down := keys(W)
	down.descend = true
	await until(down, func() -> bool: return player.mode == Player.Mode.GROUND)
	await step(cmd)
