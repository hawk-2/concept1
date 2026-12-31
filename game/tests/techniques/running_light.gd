extends "res://tests/technique.gd"
## J5: the emptier the tank, the quicker the machine turns. Its top speed stays.


func check() -> void:
	var last := INF
	for tank: float in [1.0, 0.5, 0.1]:
		await fly(Vector3(0, 60, 0))
		var top := level()
		var ticks := 0
		while player.velocity.z < Tuning.FLIGHT_SPEED * 0.99 and ticks < 60:
			player.jetpack.fuel = tank
			await step(keys(S))
			ticks += 1
		expect(ticks < last and absf(top - Tuning.FLIGHT_SPEED) < 0.01,
			"With %.0f%% of a tank a full reversal takes %.2f s" % [tank * 100.0, ticks * DELTA])
		last = ticks
	await fly(Vector3(0, 60, 0))
	for _i in 60:
		player.jetpack.fuel = 0.1
		await step(keys(W))
	expect(absf(level() - Tuning.FLIGHT_SPEED) < 0.01, "The cruise speed is the same near empty (%.1f m/s)" % level())
