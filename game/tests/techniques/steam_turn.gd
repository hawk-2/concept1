extends "res://tests/technique.gd"
## J4: holding a new direction through the turn brake gives a kick. Letting go of the keys vents it.


func check() -> void:
	for way: Array in [[S, Vector3.BACK, "back"], [D, Vector3.RIGHT, "to the side"]]:
		await fly(Vector3(0, 40, 0))
		var cmd := keys(way[0])
		var brake := 0
		var ticks := 0
		var most := 0.0
		var kicked := 0
		var at_cruise := -1
		while ticks < 60:
			await step(cmd)
			ticks += 1
			brake += int(player.jetpack.braking)
			kicked += int(player.jetpack.boosting)
			most = maxf(most, level())
			if at_cruise < 0 and player.velocity.dot(way[1]) >= Tuning.FLIGHT_SPEED * 0.99:
				at_cruise = ticks
		expect(absi(brake - 18) <= 1, "Turning %s brakes for %.2f s, as before" % [way[2], brake * DELTA])
		expect(at_cruise * DELTA > 0.44 and at_cruise * DELTA < 0.51 and most > 14.5 and most <= 16.7,
			"  is at cruise after %.2f s and kicks on to %.1f m/s" % [at_cruise * DELTA, most])
		expect(kicked >= 25 and not player.jetpack.boosting, "  flames for %.2f s" % (kicked * DELTA))

	# The way out may still change while it brakes.
	await fly(Vector3(0, 40, 0))
	await run(keys(S), 9)
	await run(keys(A), 24)
	expect(player.velocity.x < -13.0, "S, then A within the brake: the kick goes left (%.1f m/s)" % -player.velocity.x)

	# Vented.
	await fly(Vector3(0, 40, 0))
	await run(keys(S), 9)
	await run(keys(), 9)
	var fastest := 0.0
	for _i in 40:
		await step(keys(S))
		fastest = maxf(fastest, level())
	expect(fastest <= Tuning.FLIGHT_SPEED + 0.01, "Letting go of the keys on the way vents the kick (%.1f m/s)" % fastest)

	# Turning back and forth all the time covers no ground faster than flying straight.
	await fly(Vector3(0, 40, 0))
	var path := 0.0
	for i in 240:
		var from := player.global_position
		await step(keys(S if i / 30 % 2 == 0 else W))
		path += flat(player.global_position - from).length()
	expect(path / 4.0 < Tuning.FLIGHT_SPEED, "Turning twice a second averages %.1f m/s" % (path / 4.0))
