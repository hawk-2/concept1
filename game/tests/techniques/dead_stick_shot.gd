extends "res://tests/technique.gd"
## J6: with the engine off, each shot pushes the machine away from the aim. Never a second engine.


func check() -> void:
	# Coasting forward, a sniper shot over the shoulder: aim back, shoot, gain.
	await _coast(Tuning.Weapon.SNIPER)
	var before := player.velocity.z
	await _shoot(Vector3.BACK, Tuning.Weapon.SNIPER, W)
	expect(player.velocity.z < before - 5.5 and level() <= Tuning.THROW_SPEED,
		"A sniper shot behind takes the coast from %.1f to %.1f m/s" % [-before, level()])

	# Under power, and on the floor, it does nothing.
	await fly(Vector3(0, 40, 0))
	before = player.velocity.z
	await _shoot(Vector3.BACK, Tuning.Weapon.SNIPER, W, false)
	expect(absf(player.velocity.z - before) < 1.5, "A running engine holds its course")
	await place(Vector3(0, 0.02, 0), Player.Rig.JETPACK, 10)
	await _shoot(Vector3.BACK, Tuning.Weapon.RIFLE, Vector2.ZERO)
	expect(level() == 0.0, "Feet on the floor hold too")

	# The rifle held straight down only softens the fall.
	await _coast(Tuning.Weapon.RIFLE)
	var highest := -INF
	var from := player.global_position.y
	for _i in 60:
		var cmd := keys(Vector2.ZERO, Vector3(0.001, -1, 0))
		cmd.fire = true
		await step(cmd)
		highest = maxf(highest, player.velocity.y)
	expect(highest <= Tuning.SHOT_PUSH_RISE and from - player.global_position.y > 10.0,
		"A second of rifle fire straight down still falls %.1f m" % (from - player.global_position.y))

	# Level fire to the side bends the line, up to the limit.
	await _coast(Tuning.Weapon.RIFLE)
	for _i in 60:
		var cmd := keys(Vector2.ZERO, Vector3.LEFT)
		cmd.fire = true
		await step(cmd)
	expect(player.velocity.x > 1.0 and level() <= Tuning.THROW_SPEED, "Ten rounds to the left drift it %.1f m/s to the right" % player.velocity.x)


func _coast(primary: int) -> void:
	await get_tree().physics_frame
	player.respawn(Transform3D(Basis.IDENTITY, Vector3(0, 60, 0)), Player.Rig.JETPACK, primary)
	player.velocity = Vector3.FORWARD * 9.0
	var cmd := keys(W)
	cmd.primary = primary
	await run(cmd, 5)


func _shoot(way: Vector3, primary: int, move: Vector2, one := true) -> void:
	var cmd := keys(-move, way)
	cmd.primary = primary
	cmd.fire = true
	if player.weapon != primary:
		player.carbine.reset(primary)
	await step(cmd)
	cmd.fire = false
	if one:
		await step(cmd)
