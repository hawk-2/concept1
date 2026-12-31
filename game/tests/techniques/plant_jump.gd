extends "res://tests/technique.gd"
## C2: a jump just after a claw bites leaves faster. Any other moment costs nothing.


func check() -> void:
	var plain := 0
	var fast := 0
	var other := 0
	var late := 0.0 # the latest fast jump, in seconds after the plant
	var climber := player.wall_climber
	for wait in range(20, 33):
		await place(Vector3(0, 0.04, 50), Player.Rig.CLIMBER)
		await run(keys(W), wait)
		var age: float = climber._plant_age + DELTA
		await press_space(keys(W))
		if absf(level() - Tuning.PLANT_JUMP_SPEED) < 0.01:
			fast += 1
			late = maxf(late, age)
		elif absf(level() - Tuning.CLIMB_SPEED) < 0.01:
			plain += 1
		else:
			other += 1
	expect(other == 0 and plain >= 4 and fast * DELTA >= 0.12,
		"Of 13 moments in a pull %d jump at 16.9 m/s (a window of %.2f s, to %.3f s after the bite), %d at 14.1"
			% [fast, fast * DELTA, late, plain])

	# From a standstill the arms are not pulling yet.
	await place(Vector3(0, 0.04, 50), Player.Rig.CLIMBER, 20)
	await step(keys(W))
	await press_space(keys(W))
	expect(absf(level() - Tuning.CLIMB_SPEED) < 0.01, "A jump from a standing start is the ordinary one")

	# Perfect chains are a little faster than running, no more.
	await place(Vector3(0, 0.04, 150), Player.Rig.CLIMBER)
	await run(keys(W), 30)
	var from := player.global_position
	var ticks := 0
	var jumps := 0
	while jumps < 6 or player.mode != Player.Mode.GROUND:
		var cmd := keys(W)
		cmd.jump_pressed = player.mode == Player.Mode.GROUND and climber._full_pull and climber._plant_age < 0.1 and climber._heave >= 1.0
		jumps += int(cmd.jump_pressed)
		await step(cmd)
		ticks += 1
	var average := flat(player.global_position - from).length() / (ticks * DELTA)
	expect(average > Tuning.CLIMB_SPEED and average < Tuning.CLIMB_SPEED * 1.1,
		"Six timed jumps in a row average %.2f m/s against %.2f running" % [average, Tuning.CLIMB_SPEED])

	var knife := keys(W)
	knife.weapon = 2
	await place(Vector3(0, 0.04, 50), Player.Rig.CLIMBER)
	await run(knife, 60)
	await until(knife, func() -> bool: return climber._plant_age == 0.0)
	await press_space(knife)
	expect(absf(level() - Tuning.PLANT_JUMP_LIMIT) < 0.01, "With the knife out it stops at %.1f m/s" % level())
