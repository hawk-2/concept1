extends "res://tests/technique.gd"
## C7: a dash along an underside into its lip whips round it and on up the side.


func check() -> void:
	box(Vector3(0, 12, 0), Vector3(16, 3, 16)) # a deck with its underside at 10.5 and its side at x 8
	var slow := await _round(false)
	var hot := await _round(true)
	expect(slow["ticks"] >= 18 and hot["ticks"] <= 13 and hot["ticks"] > 8, "Round the lip in %.2f s after a dash, %.2f by climbing"
		% [hot["ticks"] * DELTA, slow["ticks"] * DELTA])
	expect(hot["climbed"] > slow["climbed"] - 0.1, "and the climb goes on at full strength: %.1f m in the next tenth of a second (%.1f by climbing)" % [hot["climbed"], slow["climbed"]])
	expect(hot["most"] < 0.55, "No tick moves the body further than %.2f m" % hot["most"])


func _round(dash: bool) -> Dictionary:
	var climber := player.wall_climber
	await place(Vector3(5.0, 3, 0), Player.Rig.CLIMBER, 0)
	var up := keys(Vector2.ZERO, Vector3(0.01, 1, 0))
	up.grab = true
	up.grab_pressed = true
	await step(up)
	await until(keys(Vector2.ZERO, Vector3(0.01, 1, 0)), func() -> bool: return player.mode == Player.Mode.WALL and player.arm_phase == 0)
	if dash:
		await press_space(keys(W, Vector3.RIGHT))
	await until(keys(W, Vector3.RIGHT), func() -> bool: return not climber._swing.is_empty(), 90)
	var most := 0.0
	var ticks := 1
	while not climber._swing.is_empty() and ticks < 60:
		var from := player.global_position
		await step(keys(W, Vector3.RIGHT))
		most = maxf(most, player.global_position.distance_to(from))
		ticks += 1
	var height := player.global_position.y
	await run(keys(W, Vector3.RIGHT), 6)
	return {"ticks": ticks, "most": most, "climbed": player.global_position.y - height}
