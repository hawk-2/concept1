extends "res://tests/technique.gd"
## J8: Space held late in a fall. The stopping distances are pinned here, so tuning cannot shift them unseen.


func check() -> void:
	for fall: Array in [[2.0, 2.3], [5.0, 4.3], [10.0, 7.6]]:
		var burn := await _burn(fall[0], Vector2.ZERO)
		expect(absf(burn["distance"] - fall[1]) < 0.4,
			"After a %.0f m fall (%.1f m/s) Space stops it in %.1f m for %.2f of a tank" % [fall[0], burn["speed"], burn["distance"], burn["fuel"]])
	var turned := await _burn(5.0, D)
	var plain := await _burn(1.0, D)
	expect(turned["fastest"] > plain["fastest"] + 2.0, "With D held a late burn kicks out to %.1f m/s; after a short fall %.1f"
		% [turned["fastest"], plain["fastest"]])


func _burn(fall: float, move: Vector2) -> Dictionary:
	await fly(Vector3(0, 80, 0), move)
	player.jetpack._cut(player)
	player.velocity.y = 0.0
	var top := player.global_position.y
	await until(keys(move), func() -> bool: return player.global_position.y <= top - fall)
	var speed := -player.velocity.y
	var from := player.global_position.y
	player.jetpack.fuel = 1.0
	var cmd := keys(move)
	cmd.jump = true
	cmd.ascend = true
	await until(cmd, func() -> bool: return player.velocity.y >= 0.0)
	var distance := from - player.global_position.y
	var used := 1.0 - player.jetpack.fuel
	var fastest := 0.0
	for _i in 25:
		await step(cmd)
		fastest = maxf(fastest, level())
	return {"speed": speed, "distance": distance, "fuel": used, "fastest": fastest}
