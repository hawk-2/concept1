extends "res://tests/technique.gd"
## C5: Space while the arms haul the body over a roof edge throws it on over the roof.


func check() -> void:
	box(Vector3(0, 3, -30), Vector3(20, 6, 20)) # a roof at height 6, its face at z -20
	var haul := await _climb(-1)
	expect(haul["haul"] * DELTA >= 0.12, "The haul over the lip leaves %.2f s for the press" % (haul["haul"] * DELTA))
	var worst := INF
	var good := 0
	for tick in haul["haul"]:
		var run_ := await _climb(tick)
		good += int(run_["vaulted"])
		worst = minf(worst, run_["ahead"])
	expect(good == haul["haul"] and worst > 3.0, "Space on every one of its %d ticks vaults on, %.1f m over the roof at the least" % [haul["haul"], worst])


## Climbs the face and presses Space this many ticks into the haul, never with -1.
func _climb(press: int) -> Dictionary:
	await place(Vector3(0, 0.04, -18), Player.Rig.CLIMBER)
	var climber := player.wall_climber
	var vaulted := [false]
	var note := func() -> void: vaulted[0] = true
	climber.vaulted.connect(note)
	await until(keys(W), func() -> bool: return not climber._mantle_path.is_empty(), 200)
	var haul := 0
	while player.mode == Player.Mode.WALL and haul < 60:
		if haul == press:
			await press_space(keys(W))
		else:
			await step(keys(W))
		haul += 1
	await until(keys(W), func() -> bool: return player.mode == Player.Mode.GROUND, 90)
	climber.vaulted.disconnect(note)
	return {"haul": haul, "vaulted": vaulted[0] and player.global_position.y > 5.9, "ahead": -20.0 - player.global_position.z}
