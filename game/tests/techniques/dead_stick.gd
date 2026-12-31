extends "res://tests/technique.gd"
## J1: Shift twice cuts the engine, the body flies on, and Space lights it again without a stop.


func check() -> void:
	await fly(Vector3(0, 12, 0))
	var cmd := keys(W)
	await cut(cmd, 16) # an easy 0.27 s between the presses
	expect(not player.jetpack.flying, "Two presses of Shift 0.27 s apart cut the engine")
	await step(cmd)
	var first := level()
	var from := player.global_position
	await run(cmd, 59)
	expect(first > 10.7 and level() > 5.5 and level() < 7.0,
		"Cut at cruise: %.1f m/s on the next tick, %.1f after 1 s" % [first, level()])
	var landed := await until(keys(W), func() -> bool: return player.mode == Player.Mode.GROUND)
	expect(landed >= 0, "The coast from 12 m covers %.1f m" % flat(player.global_position - from).length())

	await fly(Vector3(0, 40, 0), D)
	await cut(keys(D))
	await run(keys(), 30)
	var coasting := level()
	await press_space(keys(D))
	await run(keys(D), 6)
	expect(coasting > 9.0 and player.jetpack.flying and level() > coasting,
		"With the keys let go it coasts at %.1f m/s after half a second, and lights again at speed" % coasting)

	# Faster than cruise, the relit engine does not haul the mass back.
	await fly(Vector3(0, 40, 0))
	await cut(keys(W))
	player.throw(Vector3.FORWARD * 16.0)
	await run(keys(W), 2)
	await press_space(keys(W))
	await run(keys(W), 18)
	expect(level() > 12.5 and level() < 14.5, "Relit at 16 m/s it still flies %.1f after 0.3 s" % level())

	# Rising at the cut, it lobs itself up a little more.
	await fly(Vector3(0, 40, 0))
	var up := keys(W)
	up.ascend = true
	await run(up, 30)
	player._begin_tick()
	player.jetpack._cut(player)
	var height := player.global_position.y
	var top := height
	for _i in 30:
		await step(keys(W))
		top = maxf(top, player.global_position.y)
	expect(top - height > 0.25 and top - height < 0.45, "A cut in the climb still rises %.2f m" % (top - height))
