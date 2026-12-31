extends "res://tests/technique.gd"
## C3: S held as the claw bites winds the winch, letting go of S sends the body off faster.

const FAR := Vector3(0, 6, -28) # on the wall ahead


func check() -> void:
	box(Vector3(0, 10, -29), Vector3(20, 20, 2))
	var plain := await _reel(0)
	expect(absf(plain["most"] - Tuning.LONG_REEL_SPEED) < 0.1, "Without S the reel pulls at %.1f m/s, %.2f s from bite to hold" % [plain["most"], plain["time"]])
	var last: float = plain["most"]
	for ticks: int in [12, 24, 36]:
		var run_ := await _reel(ticks)
		expect(run_["most"] > last + 1.0 and run_["still"] < 0.01,
			"Braced %.1f s it stands still, then pulls at up to %.1f m/s, %.2f s from S to hold" % [ticks * DELTA, run_["most"], run_["time"]])
		last = run_["most"]
	expect(last > 30.0 and last <= Tuning.WINCH_SPEED, "A full load reaches %.1f m/s" % last)
	var slipped := await _reel(300)
	expect(absf(slipped["braced"] * DELTA - Tuning.WINCH_SLIP) < 0.04, "Held on, the winch slips by itself after %.2f s" % (slipped["braced"] * DELTA))

	# Let go with a tap of Shift.
	await _latch()
	await run(keys(S, _aim), 40)
	await run(keys(Vector2.ZERO, _aim), 12)
	var tap := keys(Vector2.ZERO, _aim)
	tap.grab = true
	tap.grab_pressed = true
	await step(tap)
	await run(keys(), 3)
	expect(player.mode == Player.Mode.AIR and level() > 24.0 and level() <= Tuning.WINCH_THROW,
		"Tapped off in the pull it flies on at %.1f m/s" % level())

	# Broken while it winds.
	await _latch()
	await run(keys(S, _aim), 20)
	player.wall_climber.break_reach(player)
	await run(keys(S, _aim), 3)
	expect(player.wall_climber.claw_phase(0) == &"broken" or player.wall_climber.claw_phase(1) == &"broken",
		"A claw shot off while the winch winds ends it")
	expect(player.wall_climber.winch_load() == 0.0 and player.mode == Player.Mode.GROUND, "  and the body is only on its feet again")

	# In the air there is nothing to brace against.
	await place(Vector3(0, 16, 0), Player.Rig.CLIMBER, 0)
	_aim = FAR - (player.global_position + Vector3.UP * 1.6)
	var cmd := keys(S, _aim)
	cmd.grab = true
	await until(cmd, func() -> bool: return player.wall_climber._claw_phase == 2, 90)
	await run(keys(S, _aim), 6)
	expect(player.wall_climber.winch_load() == 0.0 and player.mode == Player.Mode.TRANSFER, "Falling, S does not brace: the reel goes at once")


var _aim: Vector3


func _latch() -> void:
	await place(Vector3(0, 0.04, 2), Player.Rig.CLIMBER, 5)
	_aim = FAR - player.get_eye_position()
	var cmd := keys(Vector2.ZERO, _aim)
	cmd.grab = true
	cmd.grab_pressed = true
	await step(cmd)
	cmd.grab_pressed = false
	await until(cmd, func() -> bool: return player.wall_climber._claw_phase == 2, 90)


func _reel(braced: int) -> Dictionary:
	await _latch()
	var from := player.global_position
	var held := 0
	while held < braced and player.wall_climber._claw_phase == 2:
		await step(keys(S, _aim))
		held += 1
	var still := player.global_position.distance_to(from) if held == braced else 0.0
	var most := 0.0
	var ticks := 0
	while player.mode != Player.Mode.WALL and ticks < 200:
		await step(keys(Vector2.ZERO, _aim))
		most = maxf(most, player.velocity.length())
		ticks += 1
	return {"most": most, "time": (held + ticks) * DELTA, "still": still, "braced": held}
