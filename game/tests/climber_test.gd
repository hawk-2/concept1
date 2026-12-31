extends Node3D

const Player = preload("res://player/player.gd")
const PlayerCommand = preload("res://player/player_command.gd")
const Tuning = preload("res://core/tuning.gd")
const DELTA := 1.0 / 60.0
const ARENA_PATH := "res://arena/arena.tscn"

@onready var _player: Player = $Player
@onready var _fixtures: Node3D = $Fixtures

var _blocker: StaticBody3D
var _inside_corner: StaticBody3D
var _failed: int
var _shots: int
var _reloads: int
var _fastest: float # metres per second, over every tick after a catch
var _longest_glide: int
# The sweeps run thousands of cases. Their walls are still and every move is a direct query,
# so their ticks run back to back instead of waiting 1/60 s each.
var _batched: bool
var _arms_most: int
var _shorts: int
var _ticks: int


func _ready() -> void:
	_box("Ground", Vector3(0, -0.5, 0), Vector3(60, 1, 60))
	_box("Low building", Vector3(-4, 1.5, 0), Vector3(8, 3, 8))
	_box("Tall building", Vector3(8, 3, 0), Vector3(8, 6, 8))
	_box("Boundary", Vector3(0, 5, -10), Vector3(20, 10, 1), 2)
	_box("Ceiling test", Vector3(-12, 3, 0), Vector3(4, 0.2, 4))
	_blocker = _box("Blocker", Vector3(2, 1.8, 20), Vector3(0.35, 1.3, 1.4))
	_inside_corner = _box("Inside corner", Vector3(0.7, 1.5, 20), Vector3(1.4, 3, 0.3))
	_player.fire_requested.connect(_count_shot)
	_player.reload_started.connect(_count_reload)

	# -- --only=reach runs the parts with that in their name.
	var only := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.get_slice("=", 1)
	for part: Callable in [_test_grab, _test_climb, _test_corners, _test_view_keys, _test_same_building_target, _test_transfers, _test_reach, _test_reach_limit, _test_air_reach, _test_floor_grapple, _test_ramp, _test_walk_into, _test_no_stalls, _test_weapon_climb, _test_ledge, _test_window_ledge, _test_default_launch, _test_dash_directions, _test_dash_catches, _test_dash_corner_repro, _test_grab_after_miss, _test_dash_corners, _test_grab_and_launch_corners, _test_presses_in_glide, _test_peek_support, _test_diagonal_faces, _test_lips, _test_dash_room, _test_dash_recharge, _test_dash_along_wall, _test_falling_transfer, _test_blocked_corner,
			_test_floor_climb, _test_floor_to_wall, _test_long_reach, _test_long_reach_ends, _test_hold_again, _test_hold_every_state, _test_hold_anywhere, _test_tap, _test_break]:
		if only.is_empty() or only in part.get_method():
			await part.call()
	if only.is_empty():
		# The start of a pull, while leaning round an edge and climbing at once.
		_expect(_fastest <= 31.0 and _longest_glide > 0, "No tick after a catch moves faster than 31 m/s (%.2f m/s, longest glide %d ticks)" % [_fastest, _longest_glide])
	for part: Callable in [_test_undersides, _test_remote, _test_arena]:
		if only.is_empty() or only in part.get_method():
			await part.call()
	print("Climber checks finished with %d failure(s). %d ticks in %.1f s." % [_failed, _ticks, Time.get_ticks_msec() / 1000.0])
	get_tree().quit(0 if _failed == 0 else 1)


func _test_grab() -> void:
	await _place(Vector3(0.8, 0.04, 0), 10)
	var cmd := _look(Vector3(-1, 0.13, -0.1))
	await _step(cmd)
	var aim := _player.get_aim_direction()
	_expect(_player.wall_ctx == "GRAB" and _marker().is_visible_in_tree(), "A reachable wall can be grabbed from the ground")
	cmd.grab_pressed = true
	await _step(cmd)
	_expect(_on_wall(Vector3.RIGHT), "Shift grabs a wall on foot and transmits its normal")
	_expect(aim.is_equal_approx(_player.get_aim_direction()) and absf(_player.head.global_basis.x.y) < 0.001,
		"Attaching preserves the aim direction and upright camera")

	await _place(Vector3(3.1, 3.7, 0), 10)
	var was_falling := _player.mode == Player.Mode.AIR and _player.velocity.y < 0.0
	await _grab(Vector3.RIGHT)
	_expect(was_falling and _on_wall(Vector3.LEFT), "Shift grabs a wall in free fall")

	await _place(Vector3(0, 1, -8.7), 3)
	await _grab(Vector3.FORWARD)
	_expect(_player.mode != Player.Mode.WALL and _player.wall_ctx.is_empty() and not _marker().visible,
		"Layer 2 boundary never becomes a grab target")
	await _place(Vector3(-12, 1, 0))
	await _grab(Vector3.UP + Vector3.FORWARD * 0.01)
	_expect(_player.mode != Player.Mode.WALL and _player.wall_ctx.is_empty(),
		"Horizontal floor and ceiling surfaces never become grab targets")


func _test_climb() -> void:
	await _place(Vector3(3.3, 1, -3.2))
	await _grab(Vector3.RIGHT)
	var start := _player.global_position
	var cmd := _look(Vector3.RIGHT)
	var prior_count := _player.pull_count
	var first_plant := INF
	var ticks := roundi(2.0 * Tuning.CLIMB_PULL_PERIOD / DELTA)
	var holds_gap := _holds_wall()
	cmd.move = Vector2.RIGHT
	for i in range(ticks):
		await _step(cmd)
		holds_gap = holds_gap and _holds_wall()
		if _player.pull_count != prior_count and is_inf(first_plant):
			first_plant = (i + 1) * DELTA
	var climb_speed := _player.global_position.distance_to(start) / (ticks * DELTA)
	# From rest, so the heave is in it; _test_floor_climb measures the full speed.
	_expect(climb_speed > Tuning.CLIMB_SPEED * 0.9 and climb_speed < Tuning.CLIMB_SPEED * 1.02,
		"Average climb speed over the first two pulls is %.2f m/s" % climb_speed)
	_expect(first_plant <= Tuning.CLIMB_PULL_DELAY, "First claw plants within %.0f ms" % (Tuning.CLIMB_PULL_DELAY * 1000))
	_expect(holds_gap, "Holding and climbing maintain the 0.40 m capsule gap")
	start = _player.global_position
	cmd.move = Vector2.LEFT
	await _step(cmd)
	_expect(_player.global_position.z < start.z, "Reversing switches direction on the next tick")
	start = _player.global_position
	cmd.move = Vector2.ZERO
	for _i in range(6):
		await _step(cmd)
	var rest := _player.global_position
	await _step(cmd)
	_expect(_player.global_position == rest and rest.distance_to(start) < 0.7 and _holds_wall(),
		"With the keys released the body runs out %.2f m and rests on the wall" % rest.distance_to(start))

	await _place(Vector3(0.8, 1, 3.45))
	await _grab(Vector3.LEFT)
	cmd = _look(Vector3.LEFT)
	cmd.move = Vector2.LEFT
	for _i in range(30):
		await _step(cmd)
	var lean := _player.global_position
	_expect(_on_wall(Vector3.RIGHT) and lean.z > 4.4 and lean.z < 4.55 and lean.x > 0.3,
		"Holding A at the edge leans past it and stays on the same face")
	var over := PhysicsRayQueryParameters3D.create(_player.get_eye_position(), _player.get_eye_position() + Vector3.LEFT * 8.0, 1)
	_expect(get_world_3d().direct_space_state.intersect_ray(over).is_empty(), "The lean sees past the wall")
	cmd.move = Vector2.ZERO
	for _i in range(10):
		await _step(cmd)
	_expect(_on_wall(Vector3.RIGHT) and _player.global_position.z < 4.0 and is_zero_approx(_player.wall_climber._peek_side),
		"Letting go brings the body back onto the face (%s)" % _player.global_position)
	cmd.move = Vector2.LEFT
	for _i in range(10):
		await _step(cmd)
	cmd.move = Vector2.RIGHT
	for _i in range(5):
		await _step(cmd)
	_expect(_on_wall(Vector3.RIGHT) and _player.global_position.z < 4.0, "D returns from the lean")
	cmd.move = Vector2.LEFT
	for _i in range(10):
		await _step(cmd)
	cmd.move = Vector2.UP
	for _i in range(12):
		await _step(cmd)
	_expect(_on_wall(Vector3.BACK) and _player.global_position.x < -0.3, "W continues from the lean onto the next face")

	await _place(Vector3(0.7, 1, 0))
	await _grab(Vector3.LEFT)
	cmd = _look(Vector3(-0.1, 0, 1))
	cmd.move = Vector2.UP
	for _i in range(6):
		await _step(cmd)
	_expect(_on_wall(Vector3.RIGHT) and _player.global_position.z > 1.0 and absf(_player.global_position.y - 1.0) < 0.15,
		"W moves along the wall when looking along it")
	cmd = _look(Vector3(-0.3, -1, 0))
	cmd.move = Vector2.UP
	var height := _player.global_position.y
	for _i in range(3):
		await _step(cmd)
	_expect(_player.global_position.y < height - 0.4, "W climbs down when looking down")

	_inside_corner.position.z = 3.0
	await _place(Vector3(0.75, 0.9, 2.0), 2)
	cmd = _look(Vector3.LEFT)
	cmd.move = Vector2.LEFT
	await _grab(Vector3.LEFT)
	for _i in range(8):
		await _step(cmd)
	_expect(_on_wall(Vector3.FORWARD),
		"Inside corner turns onto the adjoining wall")
	_inside_corner.position.z = 20.0

	await _place(Vector3(0.7, 1.55, 0))
	await _grab(Vector3.LEFT)
	cmd = _look(Vector3.LEFT)
	cmd.move = Vector2.UP
	for _i in range(28):
		await _step(cmd)
		if _player.mode == Player.Mode.GROUND:
			break
	_expect(_player.mode == Player.Mode.GROUND and absf(_player.global_position.y - 3.0) < 0.05
		and _player.global_position.x < -0.35, "Mantle clears the lip and lands on the roof")

	var low_overhang := _box("Low roof clearance", Vector3(-0.65, 4.25, 0), Vector3(1.25, 0.3, 3))
	await _place(Vector3(0.7, 1.55, 0), 1)
	await _grab(Vector3.LEFT)
	for _i in range(28):
		await _step(cmd)
	_expect(_on_wall(Vector3.RIGHT) and _player.global_position.x > 0.0,
		"Insufficient standing room prevents a mantle")
	low_overhang.queue_free()


func _test_same_building_target() -> void:
	await _place(Vector3(0.8, 1, 3.45))
	await _grab(Vector3.LEFT)
	var cmd := _look(Vector3.LEFT)
	cmd.move = Vector2.LEFT
	for _i in range(12):
		await _step(cmd)
	var start := _player.global_position
	cmd = _look_at(Vector3(-0.8, _player.get_eye_position().y, 4.0))
	# Keys that keep the lean from this view.
	var view := Basis(Vector3.UP, cmd.yaw)
	cmd.move = Vector2(view.x.dot(Vector3.BACK), view.z.dot(Vector3.BACK))
	await _step(cmd)
	start = _player.global_position
	var eye := _player.get_eye_position()
	var ray := PhysicsRayQueryParameters3D.create(eye, eye + _player.get_aim_direction() * 8.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	var building := _fixtures.get_node("Low building") as StaticBody3D
	_expect(hit.get("rid") == building.get_rid() and hit.get("normal") == Vector3.BACK
		and _player.wall_ctx == "LAUNCH" and not _marker().visible,
		"A visible adjoining face of the held building receives no target highlight")
	cmd.grab_pressed = true
	await _step(cmd)
	_expect(_on_wall(Vector3.RIGHT) and _player.global_position.is_equal_approx(start),
		"Shift cannot transfer to another face of the held building")


func _test_transfers() -> void:
	await _place(Vector3(0.7, 1, 0))
	await _grab(Vector3.LEFT)
	var cmd := _look_at(Vector3(4, 3.5, 0))
	cmd.ads = true
	cmd.fire = true
	await _step(cmd)
	var target := _marker().global_position
	_expect(_player.wall_ctx == "TRANSFER" and _marker().visible and absf(target.x - 4.0) < 0.05,
		"Aimed uphill transfer highlights the opposite face across 4 m of street")
	var shots_before := _shots
	var start := _player.global_position
	cmd.fire = false
	cmd.reload_pressed = true
	cmd.jump_pressed = true
	await _step(cmd)
	_expect(_player.mode == Player.Mode.TRANSFER and is_equal_approx(_player.transfer_ready, 1.0)
		and not _marker().visible and _player.get_hud_state()["ads"] and _reloads == 1,
		"Aimed reach starts immediately, spends no charge, and preserves ADS and reload")
	cmd.jump_pressed = false
	cmd.reload_pressed = false
	var reached := false
	var bit := false
	var held := true
	for _i in range(20):
		if _player.arm_phase != Player.ArmPhase.REACH and _player.arm_phase != Player.ArmPhase.BITE:
			break
		reached = reached or _player.arm_phase == Player.ArmPhase.REACH
		bit = bit or _player.arm_phase == Player.ArmPhase.BITE
		held = held and _player.global_position == start and _player.arm_target == target
		await _step(cmd)
	_expect(reached and bit and held, "The locked target stays fixed and the body stays put through reach and bite")
	var closest_gap := INF
	for _i in range(40):
		if _player.mode != Player.Mode.TRANSFER:
			break
		if _player.arm_phase == Player.ArmPhase.SETTLE:
			closest_gap = minf(closest_gap, 4.0 - _player.global_position.x - Tuning.BODY_RADIUS)
		await _step(cmd)
	_expect(closest_gap < 0.395 and closest_gap > 0.35, "The transfer settles a few centimetres toward the wall")
	_expect(_on_wall(Vector3.LEFT) and absf(_player.global_position.y + 0.9 - target.y) < 0.06,
		"Uphill transfer attaches at the highlighted face")
	_expect(shots_before == 1, "Fire remains available while attached")

	# No wait at all: the next transfer is taken on the first tick back on a wall.
	cmd = _look_at(Vector3(0, 1.8, 0))
	await _step(cmd)
	_expect(_player.wall_ctx == "TRANSFER" and _marker().visible, "The next destination is marked at once")
	cmd.jump_pressed = true
	await _step(cmd)
	var again := _player.mode == Player.Mode.TRANSFER and _player.arm_phase == Player.ArmPhase.REACH
	cmd.jump_pressed = false
	await _finish_launch(cmd)
	_expect(again and _on_wall(Vector3.RIGHT), "Two transfers in a row with no wait both succeed")

	await _place(Vector3(3.3, 3.3, 0))
	await _grab(Vector3.RIGHT)
	cmd = _look_at(Vector3(0, 1.65, 0))
	await _step(cmd)
	target = _marker().global_position
	_expect(_player.wall_ctx == "TRANSFER" and _marker().visible and absf(target.x) < 0.05,
		"Aimed downhill transfer highlights the lower face")
	cmd.jump_pressed = true
	await _step(cmd)
	cmd.jump_pressed = false
	for _i in range(3):
		await _step(cmd)
	cmd.fire = true
	await _step(cmd)
	var fired_in_transfer := _player.mode == Player.Mode.TRANSFER and _shots == shots_before + 1
	cmd.fire = false
	await _finish_launch(cmd)
	_expect(_on_wall(Vector3.RIGHT) and absf(_player.global_position.y + 0.9 - target.y) < 0.06,
		"Downhill transfer attaches at the highlighted face")
	_expect(fired_in_transfer, "Fire remains available mid-transfer")

	_blocker.position.z = 0.0
	await _place(Vector3(0.7, 0.95, 0), 2)
	await _grab(Vector3.LEFT)
	cmd = _look_at(Vector3(4, 2.65, 0))
	await _step(cmd)
	_expect(_player.wall_ctx == "LAUNCH" and not _marker().visible, "Blocker across the street clears the destination")
	_blocker.position.z = 20.0


func _test_reach() -> void:
	await _place(Vector3(2, 0.04, 0), 10)
	var cmd := _look_at(Vector3(4, 3.5, 1))
	await _step(cmd)
	_expect(_player.wall_ctx == "GRAB" and _marker().visible and _marker().global_position.distance_to(Vector3(4, 3.5, 1)) < 0.05,
		"The wall under the crosshair can be grabbed out of arm's reach")
	cmd.grab_pressed = true
	await _step(cmd)
	cmd.grab_pressed = false
	await _finish_launch(cmd)
	_expect(_on_wall(Vector3.LEFT) and absf(_player.global_position.z - 1.0) < 0.05, "Shift from the ground flies to the highlighted wall")
	for _i in range(61):
		await _step(cmd)
	cmd = _look_at(Vector3(0, 2, 2))
	cmd.grab_pressed = true
	await _step(cmd)
	cmd.grab_pressed = false
	await _finish_launch(cmd)
	_expect(_on_wall(Vector3.RIGHT) and absf(_player.global_position.z - 2.0) < 0.05, "Shift on a wall grabs another wall")


func _test_reach_limit() -> void:
	var start_wall := _box("Reach start", Vector3(-1, 4, -23), Vector3(2, 8, 5))
	var far_wall := _box("Beyond reach", Vector3(Tuning.TRANSFER_REACH + 1.85, 4, -23), Vector3(2, 8, 5))
	await _place(Vector3(Tuning.WALL_STANDOFF, 3, -23))
	await _grab(Vector3.LEFT)
	var start := _player.global_position
	var cmd := _look(Vector3.RIGHT)
	await _step(cmd)
	var hinted := _marker().visible
	cmd.grab_pressed = true
	await _step(cmd)
	cmd.grab_pressed = false
	var extended := _player.arm_phase == Player.ArmPhase.REACH
	var held := true
	for _i in range(16):
		held = held and _player.global_position == start and _player.mode == Player.Mode.WALL
		await _step(cmd)
	_expect(not hinted and extended and held and _player.arm_phase == Player.ArmPhase.NONE
		and _player.arm_target == Vector3.ZERO, "A wall past the reach is never highlighted or pulled toward, and the claws retract")
	far_wall.position.x -= 0.2
	await _step(cmd)
	_expect(_marker().visible, "The same wall is reachable just inside the reach")
	start_wall.queue_free()
	far_wall.queue_free()


func _test_air_reach() -> void:
	await _place(Vector3(2, 3.2, 0), 2)
	_player.velocity = Vector3(0, -2.0, 1.25)
	var cmd := _look_at(Vector3(4, 4.8, 0))
	cmd.grab_pressed = true
	var start := _player.global_position
	var prior_velocity := _player.velocity
	await _step(cmd)
	cmd.grab_pressed = false
	var coasts := false
	var locked := _player.arm_target
	cmd.yaw += 0.35
	for _i in range(20):
		if _player.arm_phase != Player.ArmPhase.REACH and _player.arm_phase != Player.ArmPhase.BITE:
			break
		var expected := prior_velocity + Vector3.DOWN * Tuning.GRAVITY * DELTA
		coasts = _player.velocity.is_equal_approx(expected) and _player.global_position.is_equal_approx(start + expected * DELTA)
		if not coasts or _player.arm_target != locked:
			coasts = false
			break
		start = _player.global_position
		prior_velocity = _player.velocity
		await _step(cmd)
	_expect(coasts and is_equal_approx(_player.yaw, cmd.yaw), "Air reach and bite preserve ballistic motion and free turning")
	await _finish_launch(cmd)
	_expect(_on_wall(Vector3.LEFT), "Turning during reach keeps the original hold and lands at the wall gap")


func _test_floor_grapple() -> void:
	# From a wall, with each of the two grapple keys.
	for key: String in ["jump", "grab"]:
		await _place(Vector3(0.8, 2.0, 0))
		await _grab(Vector3.LEFT)
		var cmd := _look_at(Vector3(3.0, 0.0, 0.0))
		await _step(cmd)
		_expect(_player.wall_ctx == "TRANSFER" and _marker().visible and absf(_marker().global_position.y) < 0.01,
			"The ground under the crosshair is highlighted from a wall")
		cmd.jump_pressed = key == "jump"
		cmd.grab_pressed = key == "grab"
		await _step(cmd)
		var from_reach := _player.arm_phase == Player.ArmPhase.REACH
		cmd.jump_pressed = false
		cmd.grab_pressed = false
		var phases := {}
		for _i in range(60):
			phases[_player.arm_phase] = true
			if _player.mode == Player.Mode.GROUND:
				break
			await _step(cmd)
		_expect(from_reach and phases.has(Player.ArmPhase.BITE) and phases.has(Player.ArmPhase.PULL)
			and phases.has(Player.ArmPhase.SETTLE), "A floor grapple with %s reaches, bites, pulls and settles" % key)
		_expect(_player.mode == Player.Mode.GROUND and _player.wall_n == Vector3.ZERO and _player.is_on_floor()
			and _player.arm_phase == Player.ArmPhase.NONE and absf(_player.global_position.x - 3.0) < 0.05
			and _player.velocity.is_zero_approx(), "It ends standing on the spot, holding nothing (%s)" % _player.global_position)
		cmd = _look(Vector3.BACK)
		cmd.move = Vector2.UP
		var stood := _player.global_position
		for _i in range(30):
			await _step(cmd)
		_expect(_player.mode == Player.Mode.GROUND and _player.global_position.z > stood.z + 2.0
			and is_equal_approx(_player.transfer_ready, 1.0), "Then walks on foot, the dash charge untouched by the grapple")

	# Across open ground on foot.
	await _place(Vector3(20, 0.04, 20), 10)
	var cmd := _look_at(Vector3(20, 0.0, 14))
	cmd.grab_pressed = true
	await _step(cmd)
	cmd.grab_pressed = false
	for _i in range(60):
		await _step(cmd)
	_expect(_player.mode == Player.Mode.GROUND and absf(_player.global_position.z - 14.0) < 0.05,
		"On foot the grapple pulls along the ground to the spot (%s)" % _player.global_position)

	# Down onto a flat roof, from the air.
	await _place(Vector3(-2, 6.0, 0))
	cmd = _look_at(Vector3(-5, 3.0, 0))
	cmd.grab_pressed = true
	await _step(cmd)
	cmd.grab_pressed = false
	for _i in range(60):
		await _step(cmd)
	_expect(_player.mode == Player.Mode.GROUND and absf(_player.global_position.y - 3.0) < 0.05
		and absf(_player.global_position.x + 5.0) < 0.05, "A flat roof takes the grapple too (%s)" % _player.global_position)

	# Looking at the foot of a wall one stands beside still grabs the wall.
	await _place(Vector3(0.8, 0.04, 0), 10)
	cmd = _look_at(Vector3(0.1, 0.0, 0.0))
	cmd.grab_pressed = true
	await _step(cmd)
	cmd.grab_pressed = false
	await _finish_glide(cmd)
	_expect(_on_wall(Vector3.RIGHT), "On foot beside a wall, looking down, Shift still grabs it")


# A ramp no steeper than 45 degrees is floor: grappled onto and walked, with a low lip at its foot.
func _test_ramp() -> void:
	var ramp := _box("Ramp", Vector3(20, 0.9, -20), Vector3(5.2, 0.17, 4))
	ramp.rotation.z = 0.39
	await _place(Vector3(20, 3.0, -14))
	var cmd := _look_at(Vector3(20.5, 1.2, -20))
	cmd.grab_pressed = true
	await _step(cmd)
	cmd.grab_pressed = false
	for _i in range(60):
		await _step(cmd)
	_expect(_player.mode == Player.Mode.GROUND and _player.global_position.y > 0.8, "The grapple lands on a ramp (%s)" % _player.global_position)
	await _place(Vector3(16.5, 0.04, -20), 5)
	cmd = _look(Vector3.RIGHT)
	cmd.move = Vector2.UP
	for _i in range(20):
		await _step(cmd)
	_expect(_player.global_position.y > 0.6, "Walking goes up a ramp over the lip at its foot (%s)" % _player.global_position)
	cmd = _look(Vector3.LEFT)
	cmd.move = Vector2.UP
	var aloft := 0
	for _i in range(20):
		await _step(cmd)
		aloft += 1 if _player.mode != Player.Mode.GROUND else 0
	_expect(aloft == 0, "Walking down a ramp stays on it (%d ticks in the air)" % aloft)
	ramp.queue_free()


# On foot, walking into a wall takes hold of it without a key; walking past it or into low cover does not.
func _test_walk_into() -> void:
	var cover := _box("Low cover", Vector3(20, 0.6, 12), Vector3(1, 1.2, 4))
	var wall := _box("Walk wall", Vector3(20, 3, -20), Vector3(1, 6, 10))
	for case: Array in [["into a wall", -20.0, Vector3.LEFT, true], ["along a wall", -20.0, Vector3(-0.3, 0, -1), false], ["into low cover", 12.0, Vector3.LEFT, false]]:
		await _place(Vector3(21.6 if case[3] or case[1] > 0.0 else 21.3, 0.04, case[1]), 10)
		var cmd := _look(case[2])
		cmd.move = Vector2.UP
		var held := false
		for _i in range(20):
			await _step(cmd)
			held = held or _player.mode == Player.Mode.WALL
		_expect(held == case[3], "Walking %s: %s (%s)" % [case[0], "holds it" if held else "walks on", _player.global_position])

	# Off the wall and still pushing into it: no hold until the lockout has passed.
	await _place(Vector3(20.5 + Tuning.WALL_STANDOFF, 0.04, -20), 2)
	await _grab(Vector3.LEFT)
	var cmd := _look(Vector3.LEFT)
	cmd.jump_pressed = true
	await _step(cmd)
	cmd.jump_pressed = false
	_player.wall_climber._leave_wall(_player)
	_player.global_position = Vector3(20.5 + Tuning.WALL_STANDOFF, 0.0, -20)
	_player.velocity = Vector3.ZERO
	cmd.move = Vector2.UP
	var ticks := 0
	for _i in range(60):
		await _step(cmd)
		if _player.mode == Player.Mode.WALL:
			break
		ticks += 1
	_expect(ticks >= 18 and ticks < 40, "Letting go is not undone at once (%d ticks)" % ticks)
	cover.queue_free()
	wall.queue_free()


# Held keys keep moving the body: S steps off at the floor, and reaching at nothing does not freeze it.
func _test_no_stalls() -> void:
	await _place(Vector3(Tuning.WALL_STANDOFF, 1.0, 0))
	await _grab(Vector3.LEFT)
	var cmd := _look(Vector3.LEFT)
	cmd.move = Vector2.DOWN
	for _i in range(10): # farther on stands the next building, which it would climb
		await _step(cmd)
	_expect(_player.mode == Player.Mode.GROUND and _player.global_position.x > 1.5, "S at the foot of a wall steps off and walks back (%s)" % _player.global_position)

	for on_wall: bool in [true, false]:
		await _place(Vector3(Tuning.WALL_STANDOFF if on_wall else 20.0, 1.0 if on_wall else 0.04, 0 if on_wall else 20), 2)
		if on_wall:
			await _grab(Vector3.LEFT)
		# Straight up: nothing to take.
		cmd = _look(Vector3(-0.001, 1, 0))
		cmd.move = Vector2.RIGHT if on_wall else Vector2.UP
		cmd.grab_pressed = true
		var still := 0
		var reached := false
		for _i in range(14):
			var before := _player.global_position
			await _step(cmd)
			cmd.grab_pressed = false
			reached = reached or _player.arm_phase != Player.ArmPhase.NONE
			still += 1 if _player.global_position.distance_to(before) < 0.001 else 0
		_expect(reached and still <= 1, "Reaching at nothing %s does not freeze the body (%d ticks still)" % ["on a wall" if on_wall else "on foot", still])


# Climbing speed and pull rhythm follow the held weapon.
func _test_weapon_climb() -> void:
	for held: int in [Tuning.Weapon.RIFLE, Tuning.Weapon.SNIPER, Tuning.Weapon.PISTOL, Tuning.Weapon.KNIFE]:
		var factor: float = Tuning.WEAPONS[held].get("speed", 1.0)
		await _place(Vector3(3.3, 1, -3.2))
		var cmd := _look(Vector3.RIGHT)
		cmd.primary = Tuning.Weapon.SNIPER if held == Tuning.Weapon.SNIPER else Tuning.Weapon.RIFLE
		cmd.weapon = 2 if held == Tuning.Weapon.KNIFE else (1 if held == Tuning.Weapon.PISTOL else 0)
		for _i in range(3):
			await _step(cmd)
		cmd.grab_pressed = true
		await _step(cmd)
		cmd.grab_pressed = false
		await _finish_glide(cmd)
		var start := _player.global_position
		var plants := _player.pull_count
		cmd.move = Vector2.RIGHT
		# Two pulls at the held weapon's rhythm, as near as whole ticks allow.
		var ticks := roundi(2.0 * Tuning.CLIMB_PULL_PERIOD / factor / DELTA)
		for _i in range(ticks):
			await _step(cmd)
		var speed := _player.global_position.distance_to(start) / (ticks * DELTA)
		_expect(_player.weapon == held and speed > Tuning.CLIMB_SPEED * factor * 0.9 and speed < Tuning.CLIMB_SPEED * factor * 1.02
			and _player.pull_count - plants >= 2,
			"Climbing with the %s: %.2f m/s, %d plants" % [Tuning.WEAPONS[held]["name"], speed, _player.pull_count - plants])


func _test_ledge() -> void:
	for keys: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN]:
		await _place(Vector3(-0.8, 3.04, 0), 10)
		var forward := Vector3.RIGHT.rotated(Vector3.UP, Vector2(-keys.y, 0).angle() if is_zero_approx(keys.x) else PI * 0.5)
		var cmd := _look(forward)
		cmd.move = keys
		for _i in range(40):
			await _step(cmd)
		_expect(_on_wall(Vector3.RIGHT) and _player.global_position.y < 2.2 and _player.global_position.y > -0.01,
			"Walking off a ledge with keys %s holds the wall below (%s)" % [keys, _player.global_position])
	await _place(Vector3(-0.8, 3.04, 0), 10)
	var jump := _look(Vector3.RIGHT)
	jump.move = Vector2.UP
	jump.jump_pressed = true
	await _step(jump)
	jump.jump_pressed = false
	for _i in range(15):
		await _step(jump)
	_expect(_player.mode == Player.Mode.AIR and _player.global_position.x > 0.3, "Jumping off a ledge stays free")


func _test_window_ledge() -> void:
	var ledge := _box("Window ledge", Vector3(-20, 1.7, -3), Vector3(0.9, 0.6, 2))
	await _place(Vector3(-18.9, 1.57, -3))
	await _grab(Vector3.LEFT)
	var cmd := _look(Vector3.LEFT)
	for _i in range(12):
		await _step(cmd)
	_expect(_on_wall(Vector3.RIGHT) and absf(_player.global_position.y - 1.57) < 0.01,
		"A grab above a short window ledge holds at the correct gap")
	ledge.queue_free()


func _test_default_launch() -> void:
	await _place(Vector3(0.7, 1, 0))
	await _grab(Vector3.LEFT)
	var cmd := _look(Vector3.FORWARD)
	cmd.move = Vector2.UP
	cmd.jump_pressed = true
	await _step(cmd)
	_expect(_player.mode == Player.Mode.TRANSFER and _player.velocity.is_equal_approx(Vector3.RIGHT * 15.0),
		"Space with W alone keeps the outward 15 m/s launch")
	cmd.jump_pressed = false
	await _finish_launch(cmd)
	_expect(_on_wall(Vector3.LEFT), "Blind takeoff auto-attaches to the first wall behind the player")

	await _place(Vector3(-8.65, 1.8, 0))
	await _grab(Vector3.RIGHT)
	cmd = _look(Vector3.RIGHT)
	var departure_x := _player.global_position.x
	cmd.jump_pressed = true
	await _step(cmd)
	cmd.jump_pressed = false
	cmd.grab_pressed = true
	await _step(cmd)
	_expect(_player.mode == Player.Mode.TRANSFER and _player.global_position.x < departure_x - 0.2,
		"Takeoff cannot instantly reattach to the departure face")
	cmd.grab_pressed = false
	await _finish_launch(cmd)
	await _step(cmd)
	_expect(_player.mode == Player.Mode.AIR and _player.velocity.y < 0.0,
		"Blind takeoff into open space ends in ordinary free fall")

	var sloped := _box("Tilted wall", Vector3(-15.0, 2.0, 8.0), Vector3(0.4, 4, 3))
	sloped.rotation.z = deg_to_rad(10.0)
	await _place(Vector3(-14.15, 1.25, 8.0), 2)
	await _grab(Vector3.LEFT)
	var outward := _player.wall_n
	cmd = _look(Vector3.RIGHT)
	cmd.jump_pressed = true
	await _step(cmd)
	_expect(_player.mode == Player.Mode.TRANSFER and outward.y > 0.1
		and _player.velocity.normalized().dot(outward) > 0.999,
		"Blind takeoff uses the full normal of a tilted wall")


func _test_dash_directions() -> void:
	await _place(Vector3(0.7, 0.04, 0), 10)
	await _grab(Vector3.LEFT)
	var cmd := _look(Vector3.RIGHT)
	await _step(cmd)
	var highlighted := _player.wall_ctx == "TRANSFER" and _marker().visible
	var start := _player.global_position
	cmd.move = Vector2(-1, -1).normalized()
	cmd.jump_pressed = true
	await _step(cmd)
	_expect(highlighted and _player.mode == Player.Mode.TRANSFER and not _marker().visible
		and is_zero_approx(_player.transfer_ready) and _player.global_position.z < start.z - 0.28,
		"Space with A and W dashes left and takes priority over the highlighted transfer")
	_expect(is_equal_approx(_player.velocity.length(), Tuning.WALL_DASH_SPEED) and is_zero_approx(_player.velocity.y)
		and is_zero_approx(_player.velocity.x), "Left dash starts horizontal at 20.25 m/s, along the wall only")
	cmd.jump_pressed = false
	for _i in range(8):
		await _step(cmd)
	_expect(_player.mode == Player.Mode.TRANSFER, "The dash guard prevents an immediate departure-wall catch")

	await _place(Vector3(0.7, 1, 0))
	await _grab(Vector3.LEFT)
	start = _player.global_position
	cmd = _look(Vector3(1, 0.5, 0.4))
	cmd.move = Vector2(1, 1).normalized()
	cmd.jump_pressed = true
	await _step(cmd)
	_expect(_player.mode == Player.Mode.TRANSFER and _player.global_position.z > start.z + 0.28
		and is_zero_approx(_player.velocity.x) and is_zero_approx(_player.velocity.y),
		"Space with D and S dashes right, flattening the inward component and pitch")
	cmd.jump_pressed = false
	cmd.move = Vector2.ZERO
	for _i in range(roundi(Tuning.WALL_DASH_DURATION / DELTA) - 1):
		await _step(cmd)
	_expect(_player.mode == Player.Mode.AIR and is_equal_approx(_player.global_position.y, start.y)
		and _player.global_position.z > start.z + 7.9, "The horizontal dash ends in open air after 0.40 s")
	await _step(cmd)
	var fell := _player.mode == Player.Mode.AIR and _player.velocity.y < 0.0
	for _i in range(40):
		await _step(cmd)
		if _player.mode != Player.Mode.AIR:
			break
	_expect(fell and _player.mode == Player.Mode.GROUND and _player.is_on_floor(),
		"A dash with no reachable wall falls and lands normally")


func _test_dash_catches() -> void:
	var side_wall := _box("Dash side wall", Vector3(2.1, 1.5, 2.4), Vector3(0.4, 3, 1.3))
	await _place(Vector3(0.7, 1, 0))
	await _grab(Vector3.LEFT)
	var cmd := _look(Vector3.RIGHT)
	cmd.move = Vector2.RIGHT
	cmd.jump_pressed = true
	await _step(cmd)
	var started := _player.mode == Player.Mode.TRANSFER
	cmd.jump_pressed = false
	cmd.move = Vector2.ZERO
	await _finish_launch(cmd)
	_expect(started and _on_wall(Vector3.LEFT) and absf(_player.global_position.x - (1.9 - Tuning.WALL_STANDOFF)) < 0.05
		and _player.global_position.z < 3.0, "The dash catches a nearby wall off to the side without Shift")
	side_wall.queue_free()

	var launch_wall := _box("High dash wall", Vector3(-4, 4, 7), Vector3(8, 8, 6))
	var low_wall := _box("Low dash catch", Vector3(1.9, 1.7, 15.6), Vector3(0.4, 3.4, 6.0))
	await _place(Vector3(0.7, 4, 5), 2)
	await _grab(Vector3.LEFT)
	cmd = _look(Vector3.RIGHT)
	cmd.move = Vector2.RIGHT
	cmd.jump_pressed = true
	await _step(cmd)
	cmd.jump_pressed = false
	cmd.move = Vector2.ZERO
	await _finish_launch(cmd)
	var reached_air := _player.mode == Player.Mode.AIR
	for _i in range(40):
		if _player.mode != Player.Mode.AIR:
			break
		await _step(cmd)
	await _finish_glide(cmd)
	_expect(reached_air and _on_wall(Vector3.LEFT) and absf(_player.global_position.x - (1.7 - Tuning.WALL_STANDOFF)) < 0.05,
		"The fall after the dash still catches a nearby wall without Shift")
	launch_wall.queue_free()
	low_wall.queue_free()

	var building := _box("Dash return building", Vector3(-2, 1.5, -17), Vector3(4, 3, 8))
	var return_face := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.4, 3, 8)
	return_face.shape = shape
	return_face.position = Vector3(3.9, 0, -5)
	building.add_child(return_face)
	await _place(Vector3(0.7, 1, -16))
	await _grab(Vector3.LEFT)
	cmd = _look(Vector3.RIGHT)
	cmd.move = Vector2.LEFT
	cmd.jump_pressed = true
	await _step(cmd)
	cmd.jump_pressed = false
	for _i in range(16):
		await _step(cmd)
	var guarded := _player.mode == Player.Mode.TRANSFER
	await _finish_launch(cmd)
	_expect(guarded and _on_wall(Vector3.LEFT) and absf(_player.global_position.x - (1.7 - Tuning.WALL_STANDOFF)) < 0.05,
		"The dash can catch another face on the same collider once the guard expires")
	building.queue_free()


# A real dash off a wall that only clips the corner of the next building.
func _test_dash_corner_repro() -> void:
	var side_wall := _box("Corner repro", Vector3(2.4, 1.5, 3.55), Vector3(2, 3, 2))
	await _place(Vector3(0.7, 1, 0))
	await _grab(Vector3.LEFT)
	var cmd := _look(Vector3.RIGHT)
	cmd.move = Vector2.RIGHT
	cmd.jump_pressed = true
	await _step(cmd)
	cmd.jump_pressed = false
	cmd.move = Vector2.ZERO
	await _finish_launch(cmd)
	var grabbed := _player.mode == Player.Mode.WALL
	for _i in range(20):
		await _step(cmd)
	_expect(grabbed and _player.mode == Player.Mode.WALL and _holds_wall(),
		"A dash clipping a corner holds the face and does not fall (%s)" % _player.global_position)
	side_wall.queue_free()


func _test_grab_after_miss() -> void:
	var wall := _box("Miss launch wall", Vector3(-1, 4, 30), Vector3(2, 8, 4))
	await _place(Vector3(0.7, 4, 30))
	await _grab(Vector3.LEFT)
	var cmd := _look(Vector3.RIGHT)
	cmd.move = Vector2.RIGHT
	cmd.jump_pressed = true
	await _step(cmd)
	cmd.jump_pressed = false
	cmd.move = Vector2.ZERO
	await _finish_launch(cmd)
	var missed := _player.mode == Player.Mode.AIR
	var feet := _player.global_position
	var far_wall := _box("Wall after miss", feet + Vector3(5, 0, 0), Vector3(1, 8, 6))
	await _step(cmd)
	cmd = _look_at(feet + Vector3(4.5, 0.5, 0))
	await _step(cmd)
	var marked := _player.wall_ctx == "GRAB" and _marker().visible
	cmd.grab_pressed = true
	await _step(cmd)
	var launched := _player.mode == Player.Mode.TRANSFER
	cmd.grab_pressed = false
	await _finish_launch(cmd)
	_expect(missed and marked and launched and _on_wall(Vector3.LEFT),
		"Shift works in the air after a missed dash (%s %s %s %s)" % [missed, marked, launched, _player.mode])

	# The dash still recharging does not hold the arms back.
	far_wall.position.z += 100.0
	cmd = _look(Vector3.LEFT)
	cmd.move = Vector2.RIGHT
	cmd.jump_pressed = true
	await _step(cmd)
	cmd.jump_pressed = false
	cmd.move = Vector2.ZERO
	await _finish_launch(cmd)
	var waiting := _player.mode == Player.Mode.AIR
	var recharging := _player.transfer_ready < 1.0
	var reach := _box("Too soon wall", _player.global_position + Vector3(5, 0, 0), Vector3(1, 8, 6))
	await _step(cmd)
	cmd = _look_at(_player.global_position + Vector3(4.5, 0.5, 0))
	cmd.grab_pressed = true
	await _step(cmd)
	_expect(waiting and recharging and _player.mode == Player.Mode.TRANSFER, "An aimed grab works while the dash recharges")
	wall.queue_free()
	far_wall.queue_free()
	reach.queue_free()


# Dashes past every corner of several buildings, from both faces, at many angles and heights.
func _test_dash_corners() -> void:
	var origin := Vector3(100, 0, 100)
	var ground := _box("Sweep ground", origin + Vector3(0, -0.5, 0), Vector3(60, 1, 60))
	var counts := [0, 0, 0, 0] # held, missed, fell, off the face
	var near_missed := 0
	var far_held := 0
	for size: Vector3 in [Vector3(8, 3, 8), Vector3(8, 6, 6), Vector3(6, 12, 9)]:
		var building := _box("Sweep building", origin + Vector3(0, size.y * 0.5, 0), size)
		await _start_batch()
		var levels: Array[float] = [0.02, size.y * 0.5 - 0.9, size.y - 1.2, size.y - 0.4, size.y + 0.1]
		for corner: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
			for on_x: bool in [true, false]:
				var normal := Vector3(corner.x, 0, 0) if on_x else Vector3(0, 0, corner.y)
				var past := Vector3(0, 0, corner.y) if on_x else Vector3(corner.x, 0, 0)
				var edge := origin + Vector3(corner.x * size.x * 0.5, 0, corner.y * size.z * 0.5)
				for degrees: float in [10.0, 25.0, 45.0, 65.0, 85.0]:
					var direction := past * cos(deg_to_rad(degrees)) - normal * sin(deg_to_rad(degrees))
					for offset: float in [-0.4, 0.0, 0.1, 0.25, 0.4, 0.8, 3.0]:
						for level: float in levels:
							var start := edge + normal * Tuning.WALL_STANDOFF + past * offset - direction * 4.0
							start.y = level
							var keys := Vector2.RIGHT if int(offset * 10.0) % 2 == 0 else Vector2.ZERO
							var result := await _sweep_dash(start, direction, keys)
							counts[result] += 1
							if result == 1 and offset <= 0.0 and level < size.y - 1.0:
								near_missed += 1
							if result != 1 and offset >= 3.0 and degrees >= 45.0:
								far_held += 1
		_batched = false
		building.queue_free()
		await get_tree().physics_frame
	ground.queue_free()
	print("Corner dashes: %d held, %d missed, %d grabbed then fell, %d held off the face" % counts)
	_expect(counts[2] == 0, "No corner dash grabs and then falls (%d)" % counts[2])
	_expect(counts[3] == 0, "Every corner dash grab rests on a wall face (%d)" % counts[3])
	_expect(near_missed == 0, "Dashes into the face by the corner all hold (%d missed)" % near_missed)
	_expect(far_held == 0, "Dashes passing wide of the corner stay misses (%d held)" % far_held)


# 0 held a face, 1 missed, 2 grabbed and then fell, 3 holds no face.
func _start_batch() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	_batched = true


func _sweep_dash(start: Vector3, direction: Vector3, keys: Vector2) -> int:
	await _place(start)
	var climber := _player.wall_climber
	_player.wall_n = direction.cross(Vector3.UP).normalized()
	climber._begin_dash(_player, 1.0)
	climber._launch_velocity = direction * Tuning.WALL_DASH_SPEED
	return await _watch_catch(_look(direction), keys)


# Runs until a catch has been held for a while. Same results as _sweep_dash.
func _watch_catch(cmd: PlayerCommand, keys: Vector2) -> int:
	var climber := _player.wall_climber
	var on_wall := 0
	var gliding := 0
	var goal := Vector3.INF
	for _i in range(90):
		var before := _player.global_position
		if on_wall > 0 and climber._glide.is_empty():
			cmd.move = keys
		await _step(cmd)
		cmd.grab_pressed = false
		if on_wall > 0:
			_fastest = maxf(_fastest, before.distance_to(_player.global_position) / DELTA)
		if _player.mode == Player.Mode.WALL:
			on_wall += 1
			if not climber._glide.is_empty():
				gliding += 1
				goal = climber._glide[-1]
				continue
			if goal.is_finite():
				_longest_glide = maxi(_longest_glide, gliding)
				if _player.global_position.distance_to(goal) > 0.01:
					return 3
				goal = Vector3.INF
			# The held key may climb: going over the lip onto the roof is not coming off the face.
			if not climber._mantle_path.is_empty():
				return 0
			if not _holds_wall():
				return 3
			if on_wall > 25:
				return 0
		elif on_wall > 0:
			# A key held down the face goes on out over the floor at its foot.
			if _player.mode == Player.Mode.GROUND and not cmd.move.is_zero_approx():
				return 0
			return 2
		elif _player.mode == Player.Mode.GROUND and _i > 0 and not cmd.grab_pressed:
			break
	return 0 if on_wall > 0 else 1


# Shift grabs and blind launches that reach a building around its corners.
func _test_grab_and_launch_corners() -> void:
	var origin := Vector3(100, 0, 100)
	var ground := _box("Sweep ground", origin + Vector3(0, -0.5, 0), Vector3(60, 1, 60))
	var grabs := [0, 0, 0, 0]
	var launches := [0, 0, 0, 0]
	for size: Vector3 in [Vector3(8, 3, 8), Vector3(8, 6, 6), Vector3(6, 12, 9)]:
		var building := _box("Sweep building", origin + Vector3(0, size.y * 0.5, 0), size)
		await _start_batch()
		for corner: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
			for on_x: bool in [true, false]:
				var normal := Vector3(corner.x, 0, 0) if on_x else Vector3(0, 0, corner.y)
				var past := Vector3(0, 0, corner.y) if on_x else Vector3(corner.x, 0, 0)
				var edge := origin + Vector3(corner.x * size.x * 0.5, 0, corner.y * size.z * 0.5)
				for level: float in [0.02, size.y * 0.5 - 0.9, size.y - 1.2, size.y - 0.4]:
					for offset: float in [-0.3, 0.1, 0.4, 0.8]:
						for out: float in [0.4, 0.8, 1.3]:
							var feet := edge + normal * out + past * offset
							feet.y = level
							await _place(feet)
							var cmd := _look(-normal - past * 0.6)
							cmd.grab_pressed = true
							grabs[await _watch_catch(cmd, Vector2.ZERO)] += 1
					for degrees: float in [25.0, 55.0, 85.0]:
						for offset: float in [0.0, 0.25, 0.5]:
							var direction := past * cos(deg_to_rad(degrees)) - normal * sin(deg_to_rad(degrees))
							var start := edge + normal * Tuning.WALL_STANDOFF + past * offset - direction * 2.5
							start.y = level
							await _place(start)
							_player.wall_n = direction
							_player.wall_climber._begin_launch(_player)
							launches[await _watch_catch(_look(direction), Vector2.ZERO)] += 1
		_batched = false
		building.queue_free()
		await get_tree().physics_frame
	ground.queue_free()
	print("Corner Shift grabs: %d held, %d missed, %d grabbed then fell, %d held off the face" % grabs)
	print("Corner launch catches: %d held, %d missed, %d grabbed then fell, %d held off the face" % launches)
	_expect(grabs[0] > 0 and grabs[2] + grabs[3] == 0, "Every corner Shift grab holds on")
	_expect(launches[0] > 0 and launches[2] + launches[3] == 0, "Every corner launch catch holds on")


# A dash caught past a corner, so the body has a way to glide.
func _catch_and_glide() -> bool:
	await _place(Vector3(0.7, 1, 0))
	await _grab(Vector3.LEFT)
	var cmd := _look(Vector3.RIGHT)
	cmd.move = Vector2.RIGHT
	cmd.jump_pressed = true
	await _step(cmd)
	cmd.jump_pressed = false
	cmd.move = Vector2.ZERO
	for _i in range(40):
		if _player.mode != Player.Mode.TRANSFER:
			break
		await _step(cmd)
	return _player.mode == Player.Mode.WALL and not _player.wall_climber._glide.is_empty()


func _test_presses_in_glide() -> void:
	var side_wall := _box("Corner repro", Vector3(2.4, 1.5, 3.55), Vector3(2, 3, 2))
	var opposite := _box("Glide target", Vector3(2.4, 3, -5), Vector3(4, 6, 2))
	for press: String in ["jump", "dash", "grab"]:
		var gliding := await _catch_and_glide()
		var climber := _player.wall_climber
		climber._recharge = 0.0
		var cmd := _look_at(Vector3(2.4, 2.5, -4)) if press == "grab" else _look(Vector3.BACK)
		cmd.jump_pressed = press != "grab"
		cmd.grab_pressed = press == "grab"
		# Left is the open side here; to the right there is under a metre to travel.
		cmd.move = Vector2.LEFT if press == "dash" else Vector2.ZERO
		await _step(cmd)
		var waited := _player.mode == Player.Mode.WALL
		cmd.jump_pressed = false
		cmd.grab_pressed = false
		cmd.move = Vector2.ZERO
		for _i in range(12):
			if _player.mode != Player.Mode.WALL:
				break
			await _step(cmd)
		var worked := _player.mode == Player.Mode.TRANSFER
		if press == "dash":
			worked = worked and climber._dash_catching
		elif press == "grab":
			worked = worked and climber._destination != null
		else:
			worked = worked and not climber._dash_catching
		_expect(gliding and waited and worked, "A %s pressed during the glide is played after it (%s %s %s)" % [press, gliding, waited, worked])
	side_wall.queue_free()
	opposite.queue_free()


# A wall face is right behind the body's middle or feet. Leaning round an edge, the edge itself is one
# standoff from the middle of the body.
func _holds_wall() -> bool:
	if not is_zero_approx(_player.wall_climber._peek_side):
		return absf(_wall_distance() - Tuning.WALL_STANDOFF) < 0.01
	var normal := _player.wall_n
	var inward := -Vector3(normal.x, 0, normal.z).normalized()
	var across := Vector3.UP.cross(normal).normalized()
	for height: float in [Tuning.STAND_HEIGHT * 0.5, Tuning.BODY_RADIUS]:
		for side: float in [0.0, -Tuning.WALL_PEEK - 0.05, Tuning.WALL_PEEK + 0.05]:
			var from := _player.global_position + Vector3.UP * height + across * side
			var query := PhysicsRayQueryParameters3D.create(from, from + inward * Tuning.WALL_TRACK_REACH, 1)
			var hit := get_world_3d().direct_space_state.intersect_ray(query)
			if not hit.is_empty() and (hit["normal"] as Vector3).dot(normal) > 0.99:
				var gap := (from - (hit["position"] as Vector3)).dot(normal) - Tuning.BODY_RADIUS
				if absf(gap - 0.40) < 0.005:
					return true
	return false


# From the middle of the body to the nearest point of any box fixture, the ground aside.
func _wall_distance() -> float:
	var centre := _player.global_position + Vector3.UP * Tuning.STAND_HEIGHT * 0.5
	var best := INF
	for body: Node in _fixtures.get_children():
		if body.name.contains("round") or body.is_queued_for_deletion():
			continue
		for child: Node in body.get_children():
			var shape := child as CollisionShape3D
			var local := shape.global_transform.affine_inverse() * centre
			var half: Vector3 = (shape.shape as BoxShape3D).size * 0.5
			best = minf(best, local.distance_to(local.clamp(-half, half)))
	return best


# A lean or a turn never strays from the corner, and letting go always ends on a face.
func _test_peek_support() -> void:
	var worst := 0.0
	var stranded := 0
	for held in range(1, 16):
		await _place(Vector3(0.8, 1, 3.45))
		await _grab(Vector3.LEFT)
		var cmd := _look(Vector3(0, 0, -1))
		cmd.move = Vector2.DOWN
		for i in range(held + 20):
			# Lean first, then turn for so many ticks, then let go.
			if i == 12:
				cmd.move = Vector2(-1, 1).normalized()
			if i == 12 + held:
				cmd.move = Vector2.ZERO
			await _step(cmd)
			worst = maxf(worst, _wall_distance())
		var at := _player.global_position
		var on_face := at.z < 4.0 or at.x < 0.0
		if _player.mode != Player.Mode.WALL or not is_zero_approx(_player.wall_climber._peek_side) or not on_face:
			stranded += 1
	_expect(worst <= Tuning.WALL_STANDOFF + 0.01, "Round a corner the body stays one standoff from it (%.3f m)" % worst)
	_expect(stranded == 0, "Letting go at any point of a turn comes back onto a face (%d left in the air)" % stranded)


# Random keys and looks on a building with 45 degree cut corners never lose the wall.
func _test_diagonal_faces() -> void:
	var origin := Vector3(100, 0, 100)
	var bodies: Array[StaticBody3D] = [
		_box("Sweep ground", origin + Vector3(0, -0.5, 0), Vector3(60, 1, 60)),
		_box("Cut long", origin + Vector3(0, 3, 0), Vector3(8, 6, 6)),
		_box("Cut deep", origin + Vector3(0, 3, 0), Vector3(6, 6, 8)),
	]
	var spots: Array[Array] = []
	for quarter in range(4):
		var normal := Vector3(1, 0, 1).normalized().rotated(Vector3.UP, quarter * PI * 0.5)
		var middle := origin + Vector3(3.5, 0, 3.5).rotated(Vector3.UP, quarter * PI * 0.5)
		var cut := _box("Cut %d" % quarter, middle - normal * 0.5 + Vector3.UP * 3.0, Vector3(sqrt(2.0), 6, 1))
		cut.rotation.y = atan2(normal.x, normal.z)
		bodies.append(cut)
		spots.append([middle + normal * Tuning.WALL_STANDOFF + Vector3.UP * 2.0, normal])
	await _start_batch()
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var lost := 0
	var farthest := 0.0
	var first := ""
	for run in range(120):
		var spot: Array = spots[run % 4]
		await _place(spot[0])
		await _grab(-(spot[1] as Vector3))
		var cmd := _look(-(spot[1] as Vector3))
		for i in range(240):
			if i % 12 == 0:
				var facing := -_player.wall_n if not _player.wall_n.is_zero_approx() else Vector3.FORWARD
				cmd = _look(facing)
				cmd.yaw += random.randf_range(-1.7, 1.7)
				cmd.pitch = random.randf_range(-1.2, 1.2)
				cmd.move = Vector2(random.randi_range(-1, 1), random.randi_range(-1, 1)).normalized()
			await _step(cmd)
			if _player.mode == Player.Mode.AIR:
				lost += 1
				if first.is_empty():
					first = "%s keys %s" % [_player.global_position - origin, cmd.move]
				break
			if _player.mode != Player.Mode.WALL:
				break
			if _player.wall_climber._mantle_path.is_empty():
				farthest = maxf(farthest, _wall_distance())
	_batched = false
	_expect(lost == 0, "Climbing cut corners never loses the wall (%d of 120 runs, first %s)" % [lost, first])
	_expect(farthest <= Tuning.WALL_GRAB_REACH, "The wall is always within reach (%.2f m)" % farthest)
	for body in bodies:
		body.queue_free()


# A 6 m block under different roofs: the mantle takes any room there is, else the body stops at the lip.
func _test_lips() -> void:
	var block := _box("Lip block", Vector3(-4, 3, 30), Vector3(8, 6, 8))
	# Each case: label, part on the roof (centre, size), where the climb starts along the face, mantles.
	var cases := [
		["A curb 0.45 m behind the lip", Vector3(-4.45, 6.25, 30), Vector3(8, 0.5, 8), 30.0, true],
		["A box behind the usual landing", Vector3(-1.5, 7, 30), Vector3(1.6, 2, 0.6), 30.0, true],
		["A roof corner", Vector3.ZERO, Vector3.ZERO, 34.0, true],
		["A storey set back 0.3 m", Vector3(-4.3, 7.5, 30), Vector3(8, 3, 8), 30.0, false],
	]
	for case: Array in cases:
		var part: StaticBody3D
		if case[2] != Vector3.ZERO:
			part = _box("Roof part", case[1], case[2])
		await _place(Vector3(Tuning.WALL_STANDOFF, 3.0, case[3]), 0)
		await _grab(Vector3.LEFT)
		var cmd := _look(Vector3.LEFT)
		cmd.move = Vector2.UP
		var lost := false
		for _i in range(60):
			await _step(cmd)
			lost = lost or _player.mode == Player.Mode.AIR
			# W held on after a mantle would walk into what stands on the roof and climb that too.
			if _player.mode == Player.Mode.GROUND:
				cmd.move = Vector2.ZERO
		var at := _player.global_position
		if case[4]:
			_expect(not lost and _player.mode == Player.Mode.GROUND and at.y > 5.9 and at.x < 0.0,
				"%s: mantle succeeds (%s)" % [case[0], at])
		else:
			_expect(not lost and _on_wall(Vector3.RIGHT) and absf(at.y + Tuning.STAND_HEIGHT * 0.5 - 6.0) < 0.05,
				"%s: stops at the lip, holding (%s)" % [case[0], at])
			cmd.move = Vector2.RIGHT
			for _i in range(12):
				await _step(cmd)
			_expect(_on_wall(Vector3.RIGHT) and _player.global_position.z < at.z - 1.0, "%s: moves sideways at the lip" % case[0])
			cmd.move = Vector2(1, -1).normalized()
			for _i in range(40):
				await _step(cmd)
				lost = lost or _player.mode != Player.Mode.WALL
			_expect(not lost, "%s: pushing up past the end of the lip keeps the wall" % case[0])
		if part:
			part.free()

	# Climbing while leaned round a corner at the top.
	await _place(Vector3(Tuning.WALL_STANDOFF, 4.0, 33.6))
	await _grab(Vector3.LEFT)
	var cmd := _look(Vector3(0, 0, -1))
	cmd.move = Vector2.DOWN
	for _i in range(20):
		await _step(cmd)
	var lost := false
	cmd = _look(Vector3(-0.2, 1.0, -0.6))
	cmd.move = Vector2(-0.1, -1).normalized()
	for _i in range(60):
		if _player.mode == Player.Mode.GROUND:
			cmd.move = Vector2.ZERO # it would run off the far side of the roof
		await _step(cmd)
		lost = lost or _player.mode == Player.Mode.AIR
	_expect(not lost, "Climbing up from a lean at the top never drops (%s)" % _player.global_position)
	block.queue_free()


# A side dash runs along the wall: no drift away from it, and it takes the same wall again at the end.
func _test_dash_along_wall() -> void:
	var wall := _box("Long wall", Vector3(-31, 4, -20), Vector3(2, 8, 30))
	for look: Vector3 in [Vector3.LEFT, Vector3(-1, 0, -0.8), Vector3(0.3, 0, -1)]:
		await _place(Vector3(-30.0 + Tuning.WALL_STANDOFF, 3, -16))
		await _grab(Vector3.LEFT)
		var start := _player.global_position
		var cmd := _look(look)
		cmd.move = Vector2.RIGHT
		cmd.jump_pressed = true
		await _step(cmd)
		cmd.jump_pressed = false
		cmd.move = Vector2.ZERO
		var drift := 0.0
		for _i in range(50):
			drift = maxf(drift, absf(_player.global_position.x - start.x))
			await _step(cmd)
		_expect(drift < 0.03 and _on_wall(Vector3.RIGHT) and absf(_player.global_position.z - start.z) > 7.0,
			"A side dash keeps to the wall looking %s (drift %.2f m, %.1f m along, ends on it: %s)" % [look, drift, absf(_player.global_position.z - start.z), _on_wall(Vector3.RIGHT)])
	wall.queue_free()


# A wall made of flush boxes is one wall to a dash, and a dash with no room is refused.
func _test_dash_room() -> void:
	var pieces: Array[StaticBody3D] = []
	for i in range(8):
		pieces.append(_box("Pieces %d" % i, Vector3(-1, 4, -14.0 - i * 1.5), Vector3(2, 8, 1.5)))
	for side: float in [-1.0, 1.0]:
		await _place(Vector3(Tuning.WALL_STANDOFF, 3, -19.0))
		await _grab(Vector3.LEFT)
		var start := _player.global_position
		var cmd := _look(Vector3.LEFT)
		cmd.move = Vector2(side, 0)
		cmd.jump_pressed = true
		await _step(cmd)
		cmd.jump_pressed = false
		cmd.move = Vector2.ZERO
		await _finish_launch(cmd)
		var went := absf(_player.global_position.z - start.z)
		_expect(went >= 1.0, "A dash along a wall of flush boxes goes its way (%s: %.2f m)" % [side, went])

	var post := _box("In the way", Vector3(1, 4, -20.2), Vector3(2, 8, 0.4))
	await _place(Vector3(Tuning.WALL_STANDOFF, 3, -19.0))
	await _grab(Vector3.LEFT)
	var start := _player.global_position
	var cmd := _look(Vector3.LEFT)
	cmd.move = Vector2.RIGHT
	cmd.jump_pressed = true
	await _step(cmd)
	_expect(_on_wall(Vector3.RIGHT) and _player.global_position.distance_to(start) < 0.4, # one tick of climbing
		"A dash into something within a metre is refused and the wall stays held")
	post.queue_free()
	for piece in pieces:
		piece.queue_free()


# One dash, then none until DASH_RECHARGE has passed since it started.
func _test_dash_recharge() -> void:
	var wall := _box("Recharge wall", Vector3(-31, 4, -20), Vector3(2, 8, 30))
	await _place(Vector3(-30.0 + Tuning.WALL_STANDOFF, 3, -10))
	await _grab(Vector3.LEFT)
	var dash := _look(Vector3.LEFT)
	dash.move = Vector2.RIGHT
	dash.jump_pressed = true
	var idle := _look(Vector3.LEFT)
	await _step(dash)
	var ticks := 1
	while _player.mode == Player.Mode.TRANSFER and ticks < 40:
		await _step(idle)
		ticks += 1
	for _i in range(8): # the catch finishes its glide to the grip
		await _step(idle)
		ticks += 1
	await _step(dash)
	ticks += 1
	_expect(_on_wall(Vector3.RIGHT) and _player.transfer_ready > 0.0 and _player.transfer_ready < 1.0,
		"A second dash inside the recharge is refused and the wall stays held")
	while ticks < roundi(Tuning.DASH_RECHARGE * 60.0) - 1:
		await _step(idle)
		ticks += 1
	_expect(_player.transfer_ready < 1.0, "The dash stays uncharged until the recharge ends")
	await _step(idle)
	await _step(idle)
	_expect(is_equal_approx(_player.transfer_ready, 1.0), "The dash recharges after DASH_RECHARGE")
	await _step(dash)
	_expect(_player.mode == Player.Mode.TRANSFER and _player.wall_climber._dash_catching
		and is_zero_approx(_player.transfer_ready), "A dash after the recharge succeeds")
	wall.queue_free()


# The body falls while the arms reach, past a slab that then lies across the straight way to the hold.
func _test_falling_transfer() -> void:
	var wall := _box("Far hold", Vector3(-1, 9, -18), Vector3(2, 18, 6))
	var slab := _box("Slab below", Vector3(4.5, 8.8, -18), Vector3(3, 0.2, 6))
	await _place(Vector3(8, 10, -18))
	_player.velocity = Vector3(0, -15, 0)
	var cmd := _look_at(Vector3(0, 10.9, -18))
	cmd.grab_pressed = true
	await _step(cmd)
	cmd.grab_pressed = false
	var lowest := INF
	for _i in range(90):
		if _player.mode != Player.Mode.TRANSFER:
			break
		lowest = minf(lowest, _player.global_position.y)
		await _step(cmd)
	_expect(lowest < 8.0 and _on_wall(Vector3.RIGHT) and absf(_player.global_position.y - 10.0) < 0.3,
		"A bitten transfer arrives though the body fell below the line (%.1f low, ends %s)" % [lowest, _player.global_position])
	wall.queue_free()
	slab.queue_free()


# Something stands just round a corner: forward still climbs, and letting go comes back to the face.
func _test_blocked_corner() -> void:
	var building := _box("Blocked corner", Vector3(-1, 4, -18), Vector3(2, 8, 4))
	var prop := _box("Round the corner", Vector3(-0.3, 4, -15.2), Vector3(1.4, 8, 0.6))
	await _place(Vector3(Tuning.WALL_STANDOFF, 2, -16.4))
	await _grab(Vector3.LEFT)
	var cmd := _look(Vector3.LEFT)
	cmd.move = Vector2.LEFT
	for _i in range(14):
		await _step(cmd)
	var from := _player.global_position
	cmd.move = Vector2.UP
	for _i in range(20):
		await _step(cmd)
	_expect(_player.mode == Player.Mode.WALL and _player.global_position.y > from.y + 1.0,
		"Forward at a blocked corner climbs (%s to %s)" % [from, _player.global_position])
	cmd.move = Vector2.LEFT
	for _i in range(14):
		await _step(cmd)
	cmd.move = Vector2.ZERO
	for _i in range(20):
		await _step(cmd)
	_expect(_on_wall(Vector3.RIGHT) and is_zero_approx(_player.wall_climber._peek_side),
		"Letting go there comes back onto the face (%s)" % _player.global_position)
	building.queue_free()
	prop.queue_free()


var _step_most: float # the longest move of one tick since it was last cleared
var _normal_changes: int


# Holds the keys for some ticks, noting the longest move and every change of surface.
func _hold(cmd: PlayerCommand, ticks: int) -> void:
	_step_most = 0.0
	_normal_changes = 0
	for _i in range(ticks):
		var before := _player.global_position
		var normal := _player.wall_n
		await _step(cmd)
		_step_most = maxf(_step_most, _player.global_position.distance_to(before))
		_normal_changes += int(_player.wall_n.distance_to(normal) > 0.5)


# A held key: forward, back, left or right with a view along "look".
func _keys(look: Vector3, move: Vector2) -> PlayerCommand:
	var cmd := _look(look)
	cmd.move = move
	return cmd


func _rest(look: Vector3) -> void:
	await _hold(_look(look), 2)


func _aim_grab(feet: Vector3, point: Vector3) -> void:
	await _place(feet, 3)
	var cmd := _look(point - _player.get_eye_position())
	cmd.grab_pressed = true
	await _step(cmd)
	cmd.grab_pressed = false
	for _i in range(60):
		await _step(cmd)


func _hanging() -> bool:
	return _player.mode == Player.Mode.WALL and _player.wall_n.y < -0.99


# The fastest tick of a pull, and a little.
const PULL_STEP := Tuning.CLIMB_SPEED * Tuning.CLIMB_PULL_PEAK * 1.18 * DELTA + 0.01


func _test_undersides() -> void:
	_batched = false # falls go through move_and_slide, which takes the engine's tick length
	# A deck 1.2 m thick, 5 m clear under it, with a wall meeting it from below at x = -25.
	_box("Deck", Vector3(-22, 5.6, 18), Vector3(8, 1.2, 8))
	_box("Deck pier", Vector3(-25.5, 2.5, 18), Vector3(1, 5, 8))
	_box("Far deck", Vector3(-10, 5.6, 18), Vector3(4, 1.2, 8))
	_box("Low deck", Vector3(-22, 2.6, -18), Vector3(4, 1.2, 4))
	_box("Strip", Vector3(-12, 5.0, -18), Vector3(0.3, 1.2, 4))
	var slope := _box("Slope", Vector3(-2, 6.0, -24), Vector3(4, 1.0, 4))
	slope.rotation.z = 0.25
	await get_tree().physics_frame
	var hang := 5.0 - 0.4 - Tuning.STAND_HEIGHT

	# On by transfer from the floor.
	await _place(Vector3(-22, 0.04, 18), 3)
	var cmd := _look(Vector3(0.2, 3.35, 0.0))
	cmd.grab_pressed = true
	await _step(cmd)
	cmd.grab_pressed = false
	var on_surface := true
	for _i in range(60):
		await _step(cmd)
		if _player.arm_phase != Player.ArmPhase.NONE:
			on_surface = on_surface and absf(_player.arm_target.y - 5.0) < 0.05
	_expect(_hanging() and absf(_player.global_position.y - hang) < 0.01 and on_surface,
		"A transfer aimed at an underside hangs one gap below it, claws on the surface (feet %.2f)" % _player.global_position.y)

	# Four ways, by the view.
	for look: Vector3 in [Vector3.FORWARD, Vector3(0, 0.8, 0.6)]:
		var ahead := Vector3(look.x, 0, look.z).normalized()
		var right := ahead.cross(Vector3.UP)
		for way: Array in [[Vector2.UP, ahead], [Vector2.DOWN, -ahead], [Vector2.LEFT, -right], [Vector2.RIGHT, right]]:
			await _rest(look)
			var from := _player.global_position
			var pulls := _player.pull_count
			await _hold(_keys(look, way[0]), 7)
			var moved := _player.global_position - from
			_expect(_hanging() and moved.length() > 1.0 and moved.normalized().dot(way[1]) > 0.99
				and absf(moved.y) < 0.01 and _player.pull_count > pulls and _step_most < PULL_STEP,
				"Hanging, keys %s move %s by pulls" % [way[0], (way[1] as Vector3).snapped(Vector3.ONE * 0.1)])
			await _hold(_keys(look, -(way[0] as Vector2)), 7)

	# Underside to the pier: holding W carries on down it.
	await _aim_grab(Vector3(-22, 0.04, 18), Vector3(-22, 5, 18))
	var west := _keys(Vector3.LEFT, Vector2.UP)
	await _hold(west, 20)
	_expect(_on_wall(Vector3.RIGHT) and _normal_changes == 1 and _step_most < PULL_STEP
		and _player.global_position.y < hang - 0.5,
		"Under to pier: W goes into it and on down, no jump (%.2f m in a tick)" % _step_most)
	# The keys pressed anew mean what they mean on a wall: W climbs, into the underside and out along it.
	await _rest(Vector3.LEFT)
	var at := _player.global_position
	await _hold(west, 25)
	_expect(_hanging() and _normal_changes == 1 and _step_most < PULL_STEP and _player.global_position.x > at.x + 0.5
		and absf(_player.global_position.y - hang) < 0.01,
		"Pier to under: the climb carries on out along the deck, no jump (%.2f m in a tick)" % _step_most)

	# Hovering at the corner: tapping never swaps the surface more than the keys ask.
	await _aim_grab(Vector3(-22, 0.04, 18), Vector3(-23.6, 5, 18))
	await _hold(west, 14)
	var swaps := 0
	for i in range(12):
		await _rest(Vector3.LEFT)
		swaps += _normal_changes
		await _hold(_keys(Vector3.LEFT, Vector2.LEFT if i % 2 == 0 else Vector2.RIGHT), 6)
		swaps += _normal_changes
	_expect(swaps == 0, "Sideways along the corner holds the surface it is on (%d swaps)" % swaps)
	await _hold(_keys(Vector3(-1, 0, -1), Vector2(1, -1).normalized()), 40)
	_expect(_normal_changes <= 1, "A held diagonal in the corner never flips back and forth")

	# Out from under, round the lip and up over it.
	await _aim_grab(Vector3(-20, 0.04, 18), Vector3(-19.5, 5, 18))
	var east := _keys(Vector3.RIGHT, Vector2.UP)
	var view := Vector2(_player.yaw, _player.pitch)
	_step_most = 0.0
	var most := 0.0
	var round_ticks := 0
	var swung := false
	var mantled := false
	for _i in range(120):
		var before := _player.global_position
		await _step(east)
		if view.distance_to(Vector2(_player.yaw, _player.pitch)) < 10.0:
			view = Vector2(_player.yaw, _player.pitch)
		most = maxf(most, _player.global_position.distance_to(before))
		round_ticks += int(not _player.wall_climber._swing.is_empty())
		swung = swung or _on_wall(Vector3.RIGHT)
		mantled = mantled or (_player.mode == Player.Mode.GROUND and absf(_player.global_position.y - 6.2) < 0.1)
		if mantled:
			break
	_expect(swung and mantled and most < PULL_STEP, "Under to side face to the top by holding W (%.2f m in a tick)" % most)
	_expect(round_ticks > 15 and round_ticks < 26 and is_equal_approx(_player.yaw, east.yaw) and is_equal_approx(_player.pitch, east.pitch),
		"The swing round the lip takes %d ticks and leaves the view alone" % round_ticks)

	# Down the side face, under the lip and inward.
	await _aim_grab(Vector3(-15, 0.04, 18), Vector3(-18, 5.6, 18))
	_expect(_on_wall(Vector3.RIGHT), "A transfer takes the deck's side face")
	var down := _keys(Vector3.LEFT, Vector2.DOWN)
	await _hold(down, 40)
	_expect(_hanging() and _normal_changes == 1 and _step_most < PULL_STEP and _player.global_position.x < -19.0,
		"Side face to under: S goes round the lip and on inward (x %.2f, %.2f m in a tick)" % [_player.global_position.x, _step_most])

	# Space drops straight down once the body has come to rest. Sooner, it is thrown on.
	await _rest(Vector3.LEFT)
	await _hold(_look(Vector3.LEFT), 10)
	at = _player.global_position
	cmd = _look(Vector3.LEFT)
	cmd.jump_pressed = true
	await _step(cmd)
	cmd.jump_pressed = false
	var dropped := _player.mode == Player.Mode.AIR
	await _hold(cmd, 12)
	_expect(dropped and _player.mode != Player.Mode.WALL and _player.global_position.y < at.y - 0.5
		and Vector2(_player.global_position.x - at.x, _player.global_position.z - at.z).length() < 0.01,
		"Space drops straight down from an underside")

	await _test_under_dash()

	# Transfers from an underside: to another underside, to a wall and to the floor.
	for target: Array in [[Vector3(-11, 5, 18), "another underside"], [Vector3(-25, 2.5, 18), "a wall"], [Vector3(-19, 0, 18), "the floor"]]:
		await _aim_grab(Vector3(-20, 0.04, 18), Vector3(-19.5, 5, 18))
		cmd = _look(target[0] - _player.get_eye_position())
		for _i in range(60):
			await _step(cmd)
		cmd.grab_pressed = true
		await _step(cmd)
		cmd.grab_pressed = false
		for _i in range(70):
			await _step(cmd)
		var there: bool = _hanging() and _player.global_position.x > -13.0 if target[1] == "another underside" \
			else (_on_wall(Vector3.RIGHT) and _player.global_position.x < -23.0 if target[1] == "a wall" \
			else _player.mode == Player.Mode.GROUND)
		_expect(there, "A transfer from an underside reaches %s" % target[1])

	# Refusals: too low, too narrow, sloped.
	for refused: Array in [[Vector3(-22, 0.04, -18), Vector3(-22, 2, -18), "with under 2.2 m clear"],
			[Vector3(-12, 0.04, -18), Vector3(-12, 4.4, -18), "narrower than the claws"],
			[Vector3(-2, 0.04, -24), Vector3(-2, 5.49, -24), "on a sloped ceiling"]]:
		await _aim_grab(refused[0], refused[1])
		_expect(_player.mode == Player.Mode.GROUND and _player.wall_n == Vector3.ZERO, "No hanging %s" % refused[2])
	await _aim_grab(Vector3(-22, 0.04, -15), Vector3(-22, 2.6, -16))
	await _hold(_keys(Vector3.FORWARD, Vector2.DOWN), 40)
	_expect(not _hanging(), "A deck too low to hang from is not swung under")


func _under_dash(look: Vector3, move: Vector2, ticks: int = 26) -> void:
	var cmd := _keys(look, move)
	cmd.jump_pressed = true
	await _step(cmd)
	cmd.jump_pressed = false
	await _hold(cmd, ticks)


func _test_under_dash() -> void:
	# Each way by the view, in the open middle of the far deck and then the near one.
	for way: Array in [[Vector3.BACK, Vector2.UP, Vector3.BACK], [Vector3.LEFT, Vector2.LEFT, Vector3.BACK],
			[Vector3.BACK, Vector2.DOWN, Vector3.FORWARD]]:
		await _aim_grab(Vector3(-20, 0.04, 18), Vector3(-20, 5, 18))
		var from := _player.global_position
		var cmd := _keys(way[0], way[1])
		cmd.jump_pressed = true
		await _step(cmd)
		cmd.jump_pressed = false
		var level := true
		var fast := 0.0
		for _i in range(9):
			var before := _player.global_position
			await _step(cmd)
			fast = maxf(fast, _player.global_position.distance_to(before))
			level = level and absf(_player.global_position.y - from.y) < 0.01
		var moved := _player.global_position - from
		_expect(level and moved.normalized().dot(way[2]) > 0.99 and absf(fast - Tuning.WALL_DASH_SPEED * DELTA) < 0.01,
			"A dash under a deck goes the held way %s along it (%.2f m)" % [(way[2] as Vector3), moved.length()])

	# It ends hanging when there is deck enough.
	_box("Long deck", Vector3(8, 9.6, 22), Vector3(14, 1.2, 4))
	await get_tree().physics_frame
	await _aim_grab(Vector3(3, 0.04, 22), Vector3(3, 9, 22))
	var start := _player.global_position
	await _under_dash(Vector3.RIGHT, Vector2.UP, 24)
	var length := _player.global_position.x - start.x
	_expect(_hanging() and length > 7.5 and length < 9.5, "A dash re-grabs the underside at its end (%.2f m)" % length)
	await _hold(_keys(Vector3.RIGHT, Vector2.ZERO), 8) # settled on the deck, still recharging
	var soon := _keys(Vector3.RIGHT, Vector2.DOWN)
	soon.jump_pressed = true
	await _step(soon)
	_expect(_hanging() and _player.transfer_ready > 0.0 and _player.transfer_ready < 1.0, "An underside dash inside the recharge is refused and the deck stays held")

	# Into the pier, and out past the lip.
	await _aim_grab(Vector3(-22, 0.04, 18), Vector3(-22, 5, 18))
	await _under_dash(Vector3.LEFT, Vector2.UP, 14)
	_expect(_on_wall(Vector3.RIGHT), "A dash into a wall takes the wall")
	await _aim_grab(Vector3(-20, 0.04, 18), Vector3(-20, 5, 18))
	await _under_dash(Vector3.RIGHT, Vector2.UP, 19) # the hot corner is round it in 0.2 s
	_expect(_on_wall(Vector3.RIGHT) and _player.global_position.x > -18.0, "A dash off the lip swings onto the deck's side")
	await _aim_grab(Vector3(9, 0.04, 22), Vector3(9, 9, 22))
	_box("Thin deck", Vector3(-22, 9.1, -26), Vector3(4, 0.2, 4))
	await get_tree().physics_frame
	await _aim_grab(Vector3(-22, 3.5, -26), Vector3(-22, 9, -26))
	await _under_dash(Vector3.RIGHT, Vector2.UP)
	_expect(_player.mode == Player.Mode.AIR or _player.mode == Player.Mode.GROUND,
		"A dash off an edge with no side to take falls")


func _test_remote() -> void:
	var scene := preload("res://player/player.tscn")
	var puppet: Player = scene.instantiate()
	puppet.is_local = false
	add_child(puppet)
	var position_on_wall := Vector3(Tuning.WALL_STANDOFF, 1.0, 0.0)
	puppet.respawn(Transform3D(Basis.IDENTITY, position_on_wall), Player.Rig.CLIMBER)
	var state := {
		"pos": position_on_wall, "vel": Vector3.UP, "yaw": 0.0, "pitch": 0.0,
		"mode": Player.Mode.WALL, "flags": 0, "wall_n": Vector3.RIGHT,
	}
	puppet.apply_net_state(state)
	_expect(puppet._wall_cue.is_visible_in_tree() and absf(puppet._body.rotation.x) > 0.1
		and puppet.get_aim_direction().is_equal_approx(Vector3.FORWARD),
		"Remote climber shows contact and a separate wall posture")
	state["wall_n"] = Vector3.DOWN
	puppet.apply_net_state(state)
	_expect(puppet.wall_n == Vector3.DOWN and puppet.get_net_state()["wall_n"] == Vector3.DOWN
		and puppet._wall_cue.visible and absf(puppet._body.rotation.x) < 0.001,
		"A downward surface normal survives the net state and hangs upright")
	var server: Node = load("res://server/duel_server.gd").new()
	_expect(server._valid_state({"pos": position_on_wall, "vel": Vector3.ZERO, "wall_n": Vector3.DOWN,
		"yaw": 0.0, "pitch": 0.0, "mode": Player.Mode.WALL, "flags": 0}), "The server accepts a downward normal")
	server.free()
	state["wall_n"] = Vector3.RIGHT
	puppet.apply_net_state(state)
	state["mode"] = Player.Mode.TRANSFER
	state["wall_n"] = Vector3.ZERO
	puppet.apply_net_state(state)
	_expect(not puppet._wall_cue.is_visible_in_tree(), "Remote launch clears the wall-contact cue")
	_player.arm_phase = Player.ArmPhase.BITE
	_player.arm_target = Vector3(4, 3.5, 1)
	_player.pull_count = 4095
	var armed := _player.get_net_state()
	puppet.apply_net_state(armed)
	_expect(puppet.arm_phase == _player.arm_phase and puppet.pull_count == _player.pull_count
		and puppet.arm_target == _player.arm_target and armed["arm"] == 4095 * 8 + Player.ArmPhase.BITE,
		"Arm phase, pull count and target survive a net state round trip")
	puppet.queue_free()


func _test_arena() -> void:
	if not ResourceLoader.exists(ARENA_PATH):
		print("SKIP Arena scene is unavailable")
		return
	_fixtures.queue_free()
	await get_tree().process_frame
	var scene := load(ARENA_PATH) as PackedScene
	var arena := scene.instantiate() as Node3D
	add_child(arena)
	await get_tree().physics_frame
	_player.respawn(Transform3D(Basis.IDENTITY, Vector3(-3.5, 6, -40)), Player.Rig.CLIMBER)
	var cmd := _look(Vector3.FORWARD)
	for _i in range(5):
		await _step(cmd)
	cmd.move = Vector2.LEFT
	for _i in range(70):
		await _step(cmd)
	cmd.move = Vector2.ZERO
	await _step(cmd)
	_expect(_on_wall(Vector3.LEFT) and _player.global_position.x < -6.5, "Arena slot 1 walks off its roof onto the building wall")
	cmd = _look(Vector3.LEFT)
	await _step(cmd)
	var marked := _player.wall_ctx == "TRANSFER" and _marker().visible
	cmd.jump_pressed = true
	await _step(cmd)
	cmd.jump_pressed = false
	await _finish_launch(cmd)
	_expect(marked and _on_wall(Vector3.RIGHT) and absf(_player.global_position.x - (-13.5 + Tuning.WALL_STANDOFF)) < 0.01,
		"Arena slot 1 climber highlights and crosses the west street")


func _count_shot(_origin: Vector3, _direction: Vector3) -> void:
	_shots += 1


func _count_reload() -> void:
	_reloads += 1


func _marker() -> Node3D:
	return _player.wall_climber.get_node("WallTarget")


func _on_wall(normal: Vector3) -> bool:
	return _player.mode == Player.Mode.WALL and _player.wall_n.dot(normal) > 0.99 and _holds_wall()


func _grab(direction: Vector3) -> void:
	var cmd := _look(direction)
	cmd.grab_pressed = true
	await _step(cmd)
	cmd.grab_pressed = false
	await _finish_glide(cmd)


func _finish_glide(cmd: PlayerCommand) -> void:
	for _i in range(20):
		if _player.wall_climber._glide.is_empty():
			break
		await _step(cmd)


func _place(feet: Vector3, settle_ticks: int = 0) -> void:
	if not _batched:
		await get_tree().physics_frame
	_player.respawn(Transform3D(Basis.IDENTITY, feet), Player.Rig.CLIMBER)
	for _i in range(settle_ticks):
		await _step(_look(Vector3.FORWARD))


func _finish_launch(cmd: PlayerCommand) -> void:
	for _i in range(40):
		if _player.mode != Player.Mode.TRANSFER:
			break
		await _step(cmd)
	await _finish_glide(cmd)


func _look_at(point: Vector3) -> PlayerCommand:
	return _look(point - _player.get_eye_position())


# Leans past the +Z end of a wall that faces +X, then holds other keys. The next face looks toward +Z.
func _corner(look: Vector3, lean_keys: Vector2, turn_keys: Vector2, ticks: int = 14) -> void:
	await _place(Vector3(0.8, 1, 3.45))
	await _grab(Vector3.LEFT)
	var cmd := _look(look)
	cmd.move = lean_keys
	for _i in range(20):
		await _step(cmd)
	_expect(_on_wall(Vector3.RIGHT) and _player.global_position.z > 4.4, "Leaning with %s looking %s" % [lean_keys, look])
	cmd.move = turn_keys
	for _i in range(ticks):
		await _step(cmd)


# Wall keys follow the view. The wall held here faces +X.
func _test_view_keys() -> void:
	var w := Vector2.UP
	var d := Vector2.RIGHT
	await _view(Vector3.LEFT)
	_expect(_wall_dir(w).is_equal_approx(Vector3.UP) and _wall_dir(d).is_equal_approx(Vector3.FORWARD),
		"Looking at the wall: W climbs, D goes right")
	await _view(Vector3.BACK)
	_expect(_wall_dir(w).is_equal_approx(Vector3.BACK) and _wall_dir(d).is_equal_approx(Vector3.UP)
		and _wall_dir(Vector2.LEFT).is_equal_approx(Vector3.DOWN), "Wall on the right: W goes ahead, D up, A down")
	await _view(Vector3.FORWARD)
	_expect(_wall_dir(w).is_equal_approx(Vector3.FORWARD) and _wall_dir(Vector2.LEFT).is_equal_approx(Vector3.UP)
		and _wall_dir(d).is_equal_approx(Vector3.DOWN), "Wall on the left: W goes ahead, A up, D down")
	await _view(Vector3.RIGHT)
	_expect(_wall_dir(w).is_equal_approx(Vector3.UP) and _wall_dir(d).is_equal_approx(Vector3.BACK),
		"Back to the wall: W climbs, D goes to the viewer's right")

	# Turn all the way round, a degree at a time.
	var worst := 0.0
	for pitch: float in [-80.0, -20.0, 0.0, 40.0]:
		for keys: Vector2 in [w, d]:
			var last := Vector3.ZERO
			for degrees in range(362):
				_player.yaw = deg_to_rad(degrees)
				_player.pitch = deg_to_rad(pitch)
				_player._apply_look()
				var now := _wall_dir(keys)
				if degrees > 0:
					worst = maxf(worst, rad_to_deg(last.angle_to(now)))
				last = now
	_expect(worst < 8.0, "Turning never flips a wall key (%.1f degrees per degree at most)" % worst)

	await _view(Vector3.LEFT)
	var heights: Array[float] = []
	for pitch: float in [-45.0, -70.0, -45.0, -20.0]:
		_player.pitch = deg_to_rad(pitch)
		_player._apply_look()
		heights.append(_wall_dir(w).y)
	_expect(heights[0] > 0.9 and heights[1] < -0.9 and heights[2] < -0.9 and heights[3] > 0.9,
		"Looking steeply down climbs down, and the choice holds in between %s" % [heights])

	await _view(Vector3.BACK)
	var start := _player.global_position
	var cmd := _look(Vector3.BACK)
	cmd.move = d
	for _i in range(6):
		await _step(cmd)
	_expect(_player.global_position.y > start.y + 0.5 and absf(_player.global_position.z - start.z) < 0.01,
		"Looking along the wall, the key on its side moves the body straight up")


func _view(direction: Vector3) -> void:
	await _place(Vector3(0.8, 0.5, 0))
	await _grab(Vector3.LEFT)
	await _step(_look(direction))


func _wall_dir(keys: Vector2) -> Vector3:
	return _player.wall_climber._wall_motion(_player, keys, _player.wall_n, Vector3.UP)


func _test_corners() -> void:
	var along := Vector3(0, 0, 1)
	await _corner(-along, Vector2.DOWN, Vector2.LEFT)
	_expect(_on_wall(Vector3.BACK) and _player.global_position.x < -0.3, "S to the edge, then A goes around the corner")
	await _corner(-along, Vector2.DOWN, Vector2(-1, 1).normalized())
	_expect(_on_wall(Vector3.BACK) and _player.global_position.x < -0.3 and absf(_player.global_position.y - 1.0) < 0.1,
		"S held together with A goes around without climbing down")
	await _corner(along, Vector2.UP, Vector2.RIGHT)
	_expect(_on_wall(Vector3.BACK) and _player.global_position.x < -0.3, "W to the edge, then D goes around the corner")
	await _corner(Vector3.RIGHT, Vector2.RIGHT, Vector2.DOWN)
	_expect(_on_wall(Vector3.BACK) and _player.global_position.x < -0.3, "Facing away from the wall, S backs around the corner")
	await _corner(-along, Vector2.DOWN, Vector2.RIGHT, 5)
	_expect(_on_wall(Vector3.RIGHT) and _player.global_position.z < 4.0, "Keys that point away from the corner give up the lean")
	await _corner(-along, Vector2.DOWN, Vector2.UP)
	_expect(_on_wall(Vector3.RIGHT) and _player.global_position.z < 4.0, "W returns from a lean made with S")

	# One held diagonal carries on around the corner in a single motion. A climbs too, so start near the edge.
	await _place(Vector3(0.8, 0.5, 3.6))
	await _grab(Vector3.LEFT)
	var cmd := _look(-along)
	cmd.move = Vector2(-1, 1).normalized()
	for _i in range(40):
		await _step(cmd)
	_expect(_on_wall(Vector3.BACK) and _player.global_position.x < -1.0, "Holding S and A flows around the corner")
	cmd.move = Vector2.ZERO
	await _step(cmd)
	var height := _player.global_position.y
	cmd.move = Vector2.DOWN
	for _i in range(3):
		await _step(cmd)
	_expect(_player.global_position.y < height - 0.4, "S climbs down again once it is pressed anew")


func _look(direction: Vector3) -> PlayerCommand:
	var cmd := PlayerCommand.new()
	var look := Basis.looking_at(direction.normalized()).get_euler()
	cmd.yaw = look.y
	cmd.pitch = look.x
	return cmd


func _step(cmd: PlayerCommand) -> void:
	if not _batched:
		await get_tree().physics_frame
	_ticks += 1
	_player.step(cmd, DELTA)


func _box(label: String, center: Vector3, size: Vector3, layer: int = 1) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = label
	body.position = center
	body.collision_layer = layer
	body.collision_mask = 0
	var box := BoxShape3D.new()
	box.size = size
	var collider := CollisionShape3D.new()
	collider.shape = box
	body.add_child(collider)
	_fixtures.add_child(body)
	return body


func _expect(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failed += 1
		print("FAIL ", label)


# ---------------- the fast floor

# Level metres a second over this many ticks with the keys held.
func _pace(cmd: PlayerCommand, ticks: int) -> float:
	var from := _player.global_position
	for _i in range(ticks):
		await _step(cmd)
	var gone := _player.global_position - from
	return Vector2(gone.x, gone.z).length() / (ticks * DELTA)


func _test_floor_climb() -> void:
	var pulls := roundi(4.0 * Tuning.CLIMB_PULL_PERIOD / DELTA)
	await _place(Vector3(20, 0.04, 20), 10)
	var cmd := _keys(Vector3.LEFT, Vector2.UP)
	await _pace(cmd, 12) # up to speed
	var plants := _player.pull_count
	var pace := await _pace(cmd, pulls)
	_expect(absf(pace - 14.0625) < 0.8 and _player.mode == Player.Mode.GROUND and _player.wall_climber.floor_climbing
		and _player.pull_count - plants >= 4, "Open ground is crossed at climbing speed, in pulls (%.2f m/s)" % pace)
	cmd.fire = true
	var before := _shots
	await _step(cmd)
	_expect(_shots == before + 1, "The weapon fires during the floor climb")
	cmd.fire = false
	await _pace(cmd, 4) # let go in the strong part of a pull; at its end there is little to run out with
	cmd = _look(Vector3.LEFT)
	var at := _player.global_position
	await _step(cmd)
	var drops: Array[float] = []
	var speed := INF
	for _i in range(8):
		var before_stop := _player.global_position
		await _step(cmd)
		drops.append(speed - before_stop.distance_to(_player.global_position) / DELTA)
		speed = before_stop.distance_to(_player.global_position) / DELTA
	var stop := _player.global_position.distance_to(at)
	_expect(stop > 0.15 and stop < 0.7 and is_zero_approx(speed) and drops.min() > -0.01,
		"With the keys let go it runs out within 0.7 m (%.2f m)" % stop)
	# From rest the first tick is no jump to full speed, and a tenth of a second later the pull is whole.
	await _place(Vector3(20, 0.04, 20), 10)
	at = _player.global_position
	await _step(_keys(Vector3.LEFT, Vector2.UP))
	speed = _player.global_position.distance_to(at) / DELTA
	_expect(speed > 8.0 and speed < Tuning.CLIMB_SPEED, "It starts with a heave (%.1f m/s on the first tick)" % speed)

	await _place(Vector3(-7, 3.04, -3), 10)
	await _pace(_keys(Vector3(1, 0, 1), Vector2.UP), 6)
	pace = await _pace(_keys(Vector3(1, 0, 1), Vector2.UP), pulls / 4)
	_expect(absf(pace - 14.0625) < 1.2 and absf(_player.global_position.y - 3.0) < 0.05, "A roof is crossed just as fast (%.2f m/s)" % pace)

	await _place(Vector3(20, 0.04, 20), 10)
	cmd = _keys(Vector3.LEFT, Vector2.UP)
	cmd.crouch = true
	await _step(cmd)
	pace = await _pace(cmd, 30)
	_expect(absf(pace - 4.219) < 0.1, "Crouched it creeps at 4.22 m/s (%.2f)" % pace)

	# A jump keeps the climbing speed and still comes down.
	await _place(Vector3(24, 0.04, 20), 10)
	cmd = _keys(Vector3.LEFT, Vector2.UP)
	cmd.jump_pressed = true
	await _step(cmd)
	cmd.jump_pressed = false
	var up := _player.mode == Player.Mode.AIR and _player.velocity.y > 5.0
	pace = await _pace(cmd, 15)
	for _i in range(30):
		await _step(cmd)
	_expect(up and pace > 11.0 and _player.mode == Player.Mode.GROUND, "A jump off the floor carries the speed (%.2f m/s)" % pace)

	# Ground nothing can hold on to is only walked on.
	var smooth := _box("Smooth floor", Vector3(-25, 0.05, 25), Vector3(8, 0.1, 8), 2)
	await _place(Vector3(-22, 0.14, 25), 10)
	pace = await _pace(_keys(Vector3.LEFT, Vector2.UP), 40)
	_expect(absf(pace - 7.734) < 0.1, "A floor the claws cannot hold is walked at 7.73 m/s (%.2f)" % pace)
	smooth.free()

	# Down a steep ramp at full speed without leaving it.
	var ramp := _box("Long ramp", Vector3(20, 2.0, -20), Vector3(14, 0.4, 4))
	ramp.rotation.z = 0.6
	await _place(Vector3(24, 5.6, -20), 25)
	cmd = _keys(Vector3.LEFT, Vector2.UP)
	var aloft := 0
	var high := _player.global_position.y
	for _i in range(30):
		await _step(cmd)
		aloft += int(_player.mode != Player.Mode.GROUND)
	_expect(aloft == 0 and _player.global_position.y < high - 2.0, "Running down a 34 degree ramp stays on it (%d ticks aloft)" % aloft)
	ramp.free()


func _test_floor_to_wall() -> void:
	# From open ground into a wall and up it, whichever key points there.
	for case: Array in [[Vector3.RIGHT, Vector2.UP], [Vector3.LEFT, Vector2.DOWN], [Vector3.BACK, Vector2.LEFT],
			[Vector3(1, 0, 0.6), Vector2.UP]]:
		await _place(Vector3(1.0, 0.04, 0), 10)
		var cmd := _keys(case[0], case[1])
		var slowest := INF
		var held := false
		for _i in range(24):
			var at := _player.global_position
			await _step(cmd)
			slowest = minf(slowest, _player.global_position.distance_to(at) / DELTA)
			held = held or _player.mode == Player.Mode.WALL
		_expect(held and _player.global_position.y > 1.2 and slowest > 2.5,
			"Floor to wall looking %s with %s goes straight up (%.1f m high, never under %.1f m/s)" % [case[0], case[1],
				_player.global_position.y, slowest])

	# Off the foot of a wall out over the floor with the same key held.
	for look: Vector3 in [Vector3.LEFT, Vector3(-0.2, -1, 0)]:
		await _place(Vector3(Tuning.WALL_STANDOFF, 1.0, 0))
		await _grab(Vector3.LEFT)
		var cmd := _keys(look, Vector2.DOWN if look.y == 0.0 else Vector2.UP)
		var out := false
		for _i in range(30):
			await _step(cmd)
			out = out or (_player.mode == Player.Mode.GROUND and _player.global_position.x > 2.0)
		_expect(out,
			"Climbing down leads on out over the floor (%s)" % _player.global_position)

	# Roof, over the lip, onto the wall below, at speed.
	await _place(Vector3(-5, 3.04, 0), 10)
	var cmd := _keys(Vector3.RIGHT, Vector2.UP)
	for _i in range(45):
		await _step(cmd)
	_expect(_on_wall(Vector3.RIGHT) and _player.global_position.y < 2.2, "At full speed a roof edge goes over the lip onto the wall (%s)" % _player.global_position)


# ---------------- the long reach

const LONG_AT := Vector3(-28, 0, -40) # its own street, 30 m long
var _street: Array[StaticBody3D] = []


func _open_street() -> void:
	_street = [_box("Long floor", LONG_AT + Vector3(20, -0.5, 0), Vector3(60, 1, 12)),
		_box("Long wall", LONG_AT + Vector3(31, 6, 0), Vector3(2, 12, 12))]


func _close_street() -> void:
	for body in _street:
		body.free()
	_street.clear()


# Holds the grab key, as a hand does, until the condition or the limit. Returns the ticks it took.
func _hold_grab(cmd: PlayerCommand, limit: int, until: Callable) -> int:
	cmd.grab_pressed = not cmd.grab # a key already down is only kept down
	cmd.grab = true
	for i in range(limit):
		await _step(cmd)
		cmd.grab_pressed = false
		if until.call():
			return i + 1
	return limit


func _claw() -> StringName:
	var climber := _player.wall_climber
	return climber.claw_phase(0) if climber.claw_out(0) else climber.claw_phase(1)


func _is_claw(phase: StringName) -> Callable:
	return func() -> bool: return _claw() == phase


func _release(cmd: PlayerCommand, ticks: int) -> void:
	cmd.grab = false
	cmd.grab_pressed = false
	for _i in range(ticks):
		await _step(cmd)


func _test_long_reach() -> void:
	_open_street()
	var climber := _player.wall_climber
	await _place(LONG_AT + Vector3(0, 0.04, 0), 10)
	var cmd := _look(Vector3(30, 4, 0))
	# A tap finds nothing at 30 m and only shakes the arms, as before.
	cmd.grab = true
	cmd.grab_pressed = true
	for _i in range(5):
		await _step(cmd)
		cmd.grab_pressed = false
	var quiet := _claw() == &"idle"
	cmd.grab = false
	await _step(cmd)
	_expect(quiet and _player.arm_phase == Player.ArmPhase.REACH and not climber.is_long_reach(),
		"A short press stays the normal reach")
	await _release(cmd, 30)
	_expect(_player.mode == Player.Mode.GROUND and is_equal_approx(climber.long_ready(), 1.0), "It neither pulls nor costs the long reach")

	var fired := await _hold_grab(cmd, 30, _is_claw(&"flying"))
	_expect(fired == 8 and climber.is_long_reach(), "Holding the key fires the long claw after 0.13 s (%d ticks)" % fired)
	var side := 0 if climber.claw_out(0) else 1
	_expect(not climber.claw_out(1 - side) and _player.claw_phase(1 - side) == &"idle", "One claw flies, the other stays home")
	var from := climber.claw_tip(side)
	await _step(cmd)
	var speed := climber.claw_tip(side).distance_to(from) / DELTA
	_expect(absf(speed - 60.0) < 1.0 and _player.mode == Player.Mode.GROUND, "The claw flies at 60 m/s and the body stays (%.1f)" % speed)
	var flight := await _hold_grab(cmd, 60, _is_claw(&"latched"))
	_expect(flight < 32 and absf(climber.claw_tip(side).x - (LONG_AT.x + 30)) < 0.01, "It latches on the wall 30 m away (%d ticks)" % flight)
	await _hold_grab(cmd, 10, _is_claw(&"reeling"))
	for _i in range(20):
		await _step(cmd)
	_expect(absf(_player.velocity.length() - 24.0) < 0.5 and _player.mode == Player.Mode.TRANSFER, "The reel pulls at 24 m/s (%.1f)" % _player.velocity.length())
	await _hold_grab(cmd, 90, func() -> bool: return _player.mode != Player.Mode.TRANSFER)
	for _i in range(12):
		await _step(cmd)
	_expect(_on_wall(Vector3.LEFT) and _claw() == &"idle", "It ends holding the wall (%s)" % _player.global_position)

	# No cooldown: the next hold works at once, with the other claw.
	await _release(cmd, 1)
	cmd = _look(Vector3(-30, 3, 0.01))
	var next := await _hold_grab(cmd, 30, func() -> bool: return climber.is_long_reach())
	_expect(next == 8 and climber.claw_out(1 - side), "The next long reach waits for nothing and uses the other claw (%d ticks)" % next)

	# Onto floors and roofs as well.
	await _place(LONG_AT + Vector3(0, 6, 0))
	cmd = _look_at(LONG_AT + Vector3(20, 0, 0))
	await _hold_grab(cmd, 150, func() -> bool: return climber.long_landings > 1)
	await _release(cmd, 3)
	_expect(_player.mode == Player.Mode.GROUND and _player.global_position.x > LONG_AT.x + 14.0, "The long claw takes the floor (%s)" % _player.global_position)
	_close_street()


# One tick, noting every arm that is out. A short reach shows as an arm phase, or as a claw that is not long.
func _watched(cmd: PlayerCommand) -> void:
	await _step(cmd)
	var climber := _player.wall_climber
	_arms_most = maxi(_arms_most, int(climber.claw_out(0)) + int(climber.claw_out(1)))
	_shorts += int(_player.arm_phase != Player.ArmPhase.NONE or _claw() != &"idle" and not climber.is_long_reach())


# Presses the key and keeps it down until the long claw has pulled the body home. False if it never does.
func _hold_home(cmd: PlayerCommand, limit: int) -> bool:
	var landings := _player.wall_climber.long_landings
	cmd.grab = true
	cmd.grab_pressed = true
	for _i in range(limit):
		await _watched(cmd)
		cmd.grab_pressed = false
		if _player.wall_climber.long_landings > landings:
			return true
	return false


# The owner's bug: arrived by the long claw, the next hold must be a long reach again, near or far.
func _test_hold_again() -> void:
	_open_street()
	_street.append(_box("Long west wall", LONG_AT + Vector3(-2, 6, 0), Vector3(2, 12, 12)))
	await _place(LONG_AT + Vector3(10, 0.04, 0), 10)
	_arms_most = 0
	_shorts = 0
	var home := 0
	var sides := {}
	# Rests of a tick, half a second and one and a half, at targets both within the normal reach and far off.
	for round_index in range(10):
		var near := round_index % 2 == 1
		var to := Vector3(LONG_AT.x + 30.0 if round_index % 4 < 2 else LONG_AT.x - 1.0, 4.0, LONG_AT.z)
		if near:
			to = _player.global_position + Vector3(-7.0 * signf(_player.global_position.x - LONG_AT.x - 15.0), 0, 0)
			to.y = 0.0
		var cmd := _look_at(to)
		cmd.grab = round_index > 0 # the key is still down from the last one
		for _i in range(4):
			await _watched(cmd)
		cmd.grab = false
		for _i in range([1, 30, 90][round_index % 3]):
			await _watched(cmd)
		if await _hold_home(_look_at(to), 120):
			home += 1
		sides[_player.wall_climber._claw_next] = true
	_expect(home == 10, "Hold, arrive, hold: ten long reaches in a row (%d)" % home)
	_expect(_shorts == 0, "None of those holds makes a short reach (%d ticks of one)" % _shorts)
	_expect(_arms_most == 1 and sides.size() == 2, "One arm at a time, in turns (%d at once)" % _arms_most)
	# Still held after landing, nothing goes off by itself.
	var cmd := _look_at(LONG_AT + Vector3(0, 0, 0))
	cmd.grab = true
	for _i in range(120):
		await _watched(cmd)
	_expect(_claw() == &"idle" and _shorts == 0, "A key still down from the last reach starts nothing")
	_close_street()


# From every kind of hold, at something the normal reach could take.
# The key goes down in the middle of everything the climber does: the long claw is out within a quarter second.
func _test_hold_every_state() -> void:
	_open_street()
	_street.append(_box("Long deck", LONG_AT + Vector3(5, 6, 0), Vector3(8, 1, 8)))
	_street.append(_box("Long block", LONG_AT + Vector3(18, 1.5, 0), Vector3(3, 3, 3)))
	var climber := _player.wall_climber
	var wall := LONG_AT + Vector3(29.2, 5, 0)
	var block := LONG_AT + Vector3(15.7, 0.5, 0)
	var out := Vector3(-1, 0.3, 0.1)
	var states := {
		"the ground": func() -> bool:
			await _place(LONG_AT + Vector3(12, 0.04, 0), 10)
			return _player.mode == Player.Mode.GROUND,
		"a floor being climbed": func() -> bool:
			await _place(LONG_AT + Vector3(0, 0.04, 3), 10)
			await _steps(_keys(Vector3.RIGHT, Vector2.UP), 10)
			return climber.floor_climbing and _player.velocity.length() > 5.0,
		"a wall": func() -> bool:
			await _place(wall)
			await _grab(Vector3.RIGHT)
			return _player.mode == Player.Mode.WALL,
		"an underside": func() -> bool:
			await _place(LONG_AT + Vector3(5, 0.04, 0), 5)
			await _grab(Vector3(0.01, 1, 0))
			await _steps(_look(out), 60)
			return _hanging(),
		"the air": func() -> bool:
			await _place(LONG_AT + Vector3(12, 9, 0), 10)
			return _player.mode == Player.Mode.AIR,
		"a landing from a long reach": func() -> bool:
			await _place(LONG_AT + Vector3(20, 0.04, 0), 10)
			var home := await _hold_home(_look(Vector3(9, 4, 0)), 120)
			await _release(_look(out), 1)
			return home and _player.mode == Player.Mode.WALL,
		"a miss come home": func() -> bool:
			await _place(LONG_AT + Vector3(12, 0.04, 0), 10)
			var up := _look(Vector3(0.01, 1, 0))
			await _hold_grab(up, 120, _is_claw(&"retracting"))
			await _hold_grab(up, 120, _is_claw(&"idle"))
			await _release(_look(out), 1)
			return _claw() == &"idle",
		"a mantle": func() -> bool:
			await _place(block)
			await _grab(Vector3.RIGHT)
			for _i in range(60):
				await _step(_keys(Vector3.RIGHT, Vector2.UP))
				if not climber._mantle_path.is_empty():
					return true
			return false,
		"a corner": func() -> bool:
			await _place(block)
			await _grab(Vector3.RIGHT)
			for _i in range(60):
				await _step(_keys(Vector3.RIGHT, Vector2.LEFT))
				if climber._rounding_corner or not is_zero_approx(climber._peek_side):
					return true
			return false,
		"a dash": func() -> bool:
			await _place(wall)
			await _grab(Vector3.RIGHT)
			var cmd := _keys(Vector3.RIGHT, Vector2.LEFT)
			cmd.jump_pressed = true
			await _step(cmd)
			return _player.mode == Player.Mode.TRANSFER,
		"a jump off a wall": func() -> bool:
			await _place(wall)
			await _grab(Vector3.RIGHT)
			var cmd := _look(Vector3.RIGHT)
			cmd.jump_pressed = true
			await _step(cmd)
			return _player.mode == Player.Mode.TRANSFER,
		"a dash along an underside": func() -> bool:
			await _place(LONG_AT + Vector3(3, 0.04, 0), 5)
			await _grab(Vector3(0.01, 1, 0))
			await _steps(_look(Vector3.RIGHT), 60)
			var cmd := _keys(Vector3.RIGHT, Vector2.UP)
			cmd.jump_pressed = true
			await _step(cmd)
			return _player.mode == Player.Mode.TRANSFER,
		"a tap at nothing": func() -> bool:
			await _place(LONG_AT + Vector3(12, 0.04, 0), 10)
			var cmd := _look(Vector3(0.01, 1, 0))
			cmd.grab_pressed = true
			await _step(cmd)
			return _claw() == &"flying",
	}
	for state: String in states:
		var ready: bool = await states[state].call()
		var taken := await _hold_grab(_look(out), 90, func() -> bool: return _claw() == &"flying" and climber.is_long_reach())
		_expect(ready and taken * DELTA <= 0.25, "Held from %s the long claw flies within 0.25 s (%.2f s%s)"
			% [state, taken * DELTA, "" if ready else ", never got there"])
	# A press the game never saw, made in a menu or before a respawn, counts from when it is seen.
	await _place(LONG_AT + Vector3(12, 0.04, 0), 10)
	var cmd := _look(out)
	cmd.grab = true
	await _steps(cmd, 10)
	_expect(climber.is_long_reach(), "A key already down when the game takes over fires as well")
	_close_street()


func _steps(cmd: PlayerCommand, ticks: int) -> void:
	for _i in range(ticks):
		await _step(cmd)


func _test_hold_anywhere() -> void:
	_open_street()
	var wall := LONG_AT.x + 30.0
	_box("Long deck low", LONG_AT + Vector3(20, 6.5, 0), Vector3(8, 1, 8)).add_to_group("hold_deck")
	await get_tree().physics_frame
	for from: String in ["the ground", "a run", "a wall", "under a deck", "the air", "a dash"]:
		var at := LONG_AT + Vector3(23, 0.04, 0)
		var target := Vector3(wall, 3.0, LONG_AT.z)
		match from:
			"a wall":
				at = Vector3(wall - Tuning.WALL_STANDOFF, 3.0, LONG_AT.z)
				target = LONG_AT + Vector3(24, 0, 0)
			"under a deck":
				at = LONG_AT + Vector3(20, 0.04, 0)
			"the air":
				at = LONG_AT + Vector3(24, 6, 0)
			"a dash":
				at = Vector3(wall - Tuning.WALL_STANDOFF, 3.0, LONG_AT.z + 5.0)
				target = LONG_AT + Vector3(24, 0, 5)
		await _place(at, 0 if from in ["the air", "a wall", "a dash"] else 5)
		if from in ["a wall", "a dash"]:
			await _grab(Vector3.RIGHT)
		elif from == "under a deck":
			await _aim_grab(at, LONG_AT + Vector3(20, 6, 0))
		var ready := true
		match from:
			"a wall": ready = _player.mode == Player.Mode.WALL
			"under a deck": ready = _hanging()
		if from == "a dash":
			var dash := _keys(Vector3.RIGHT, Vector2.LEFT)
			dash.jump_pressed = true
			await _step(dash)
			ready = _player.mode == Player.Mode.TRANSFER
		_arms_most = 0
		_shorts = 0
		var cmd := _look(target - _player.get_eye_position())
		if from == "a run":
			cmd.move = Vector2.UP
		var home := await _hold_home(cmd, 120)
		_expect(ready and home and _shorts == 0 and _arms_most == 1,
			"From %s a hold is one long arm (home %s, %d short ticks, %d arms)" % [from, home, _shorts, _arms_most])
	for deck in get_tree().get_nodes_in_group("hold_deck"):
		deck.free()
	_close_street()


func _test_tap() -> void:
	_open_street()
	var climber := _player.wall_climber
	var held := ceili(Tuning.LONG_REACH_HOLD / DELTA) - 1
	for ticks: int in [1, held]:
		# At a wall 7 m off: nothing until the key is up, then one arm there and the pull.
		await _place(LONG_AT + Vector3(23, 0.04, 0), 10)
		_arms_most = 0
		_shorts = 0
		var cmd := _look(Vector3(7, 1.5, 0))
		cmd.grab = true
		cmd.grab_pressed = true
		for _i in range(ticks):
			await _watched(cmd)
			cmd.grab_pressed = false
		var early := _shorts + _arms_most
		cmd.grab = false
		await _watched(cmd)
		var out := _claw() == &"flying" and not climber.is_long_reach()
		for _i in range(60):
			await _watched(cmd)
		_expect(early == 0 and out and _arms_most == 1 and _on_wall(Vector3.LEFT),
			"A tap of %d ticks sends one arm when the key comes up (%d arms)" % [ticks, _arms_most])
	# At nothing in reach: one arm to the normal length and home, with no long reach spent.
	await _place(LONG_AT + Vector3(0, 0.04, 0), 10)
	_arms_most = 0
	var cmd := _look(Vector3(30, 4, 0))
	cmd.grab_pressed = true
	await _watched(cmd)
	cmd.grab_pressed = false
	var side := 0 if climber.claw_out(0) else 1
	var farthest := 0.0
	for _i in range(30):
		farthest = maxf(farthest, climber.claw_tip(side).distance_to(_player.get_eye_position()))
		await _watched(cmd)
	_expect(_arms_most == 1 and absf(farthest - Tuning.TRANSFER_REACH) < 1.5 and _claw() == &"idle"
		and is_equal_approx(climber.long_ready(), 1.0), "An empty tap goes out the normal length with one arm (%.1f m)" % farthest)
	# Taps take turns as well.
	cmd.grab_pressed = true
	await _watched(cmd)
	_expect(climber.claw_out(1 - side) and not climber.claw_out(side), "The next tap uses the other arm")
	_close_street()


func _test_long_reach_ends() -> void:
	_open_street()
	var climber := _player.wall_climber
	# Nothing within 35 m: out to the full range and home again.
	await _place(LONG_AT + Vector3(0, 0.04, 0), 10)
	var cmd := _look(Vector3(0.01, 1, 0))
	await _hold_grab(cmd, 30, _is_claw(&"flying"))
	var side := 0 if climber.claw_out(0) else 1
	var farthest := 0.0
	for _i in range(80):
		await _step(cmd)
		farthest = maxf(farthest, climber.claw_tip(side).distance_to(_player.global_position + Vector3.UP * 1.35))
		if _claw() == &"idle":
			break
	_expect(absf(farthest - 35.0) < 0.5 and _claw() == &"idle" and _player.mode == Player.Mode.GROUND,
		"A miss goes out 35 m and comes home (%.1f m)" % farthest)
	_expect(is_equal_approx(climber.long_ready(), 1.0), "A miss costs nothing")
	await _step(cmd)
	_expect(_claw() == &"flying", "Still held, the key sends it out again at once")

	# Once it has bitten, only a new tap ends the pull.
	for what: String in ["letting the key go", "a jump", "keys, a crouch and a look away", "a second long press"]:
		await _place(LONG_AT + Vector3(0, 0.04, 0), 10)
		cmd = _look(Vector3(30, 5, 0))
		await _hold_grab(cmd, 90, _is_claw(&"latched"))
		await _release(cmd, 1)
		var landings := climber.long_landings
		var slowest := INF
		var last := 0.0
		for i in range(110):
			match what:
				"a jump":
					cmd.jump_pressed = i % 10 == 3
				"keys, a crouch and a look away":
					cmd = _keys(Vector3(-1, 0.5, 1), Vector2(1, -1)) # S at the bite braces, see loaded_winch.gd
					cmd.crouch = i % 20 < 10
				"a second long press":
					cmd.grab = i >= 10 and i < 40
					cmd.grab_pressed = i == 10
			await _step(cmd)
			if climber.long_landings > landings:
				break
			if i > 20 and _claw() == &"reeling":
				slowest = minf(slowest, _player.velocity.length() if _player.global_position.x < LONG_AT.x + 27.0 else INF)
			last = _player.velocity.length()
		await _steps(_look(Vector3.RIGHT), 15)
		_expect(_on_wall(Vector3.LEFT) and slowest > 23.0, "The pull goes on to the wall through %s (%.1f m/s at the least)" % [what, slowest])
		_expect(last < 8.0, "And it eases into the clamp (%.1f m/s on the last tick)" % last)
	for early: bool in [true, false]:
		await _place(LONG_AT + Vector3(0, 0.04, 0), 10)
		cmd = _look(Vector3(30, 5, 0))
		await _hold_grab(cmd, 90, _is_claw(&"latched"))
		await _release(cmd, 1 if early else 25)
		var fast := _player.velocity
		cmd.grab = true
		cmd.grab_pressed = true
		await _step(cmd)
		cmd.grab_pressed = false
		var during := _player.mode
		await _release(cmd, 1)
		var kept := _player.velocity
		var gone := _claw()
		await _release(cmd, 12)
		if early:
			_expect(gone == &"retracting" and _player.global_position.x < LONG_AT.x + 8.0, "A tap as it bites calls it off")
		else:
			_expect(during == Player.Mode.TRANSFER and kept.length() > fast.length() * 0.9 and _player.velocity.x > 15.0 and gone == &"retracting",
				"A tap in the pull lets go and keeps the speed (%.1f, then %.1f m/s)" % [kept.length(), _player.velocity.x])

	# Something in the way: round it if there is a way, else onto it.
	var beam := _box("Beam", LONG_AT + Vector3(15, 3.4, 0), Vector3(1, 1, 12))
	await _place(LONG_AT + Vector3(0, 0.04, 0), 10)
	cmd = _look_at(LONG_AT + Vector3(30, 9.0, 0)) # the claw flies over it, the body does not
	beam.position = LONG_AT + Vector3(15, 4.2, 0)
	await _hold_grab(cmd, 30, _is_claw(&"latched"))
	var bitten := climber.claw_tip(0 if climber.claw_out(0) else 1)
	await _hold_grab(cmd, 90, _is_claw(&"reeling"))
	beam.position = LONG_AT + Vector3(16, 5.0, 0)
	await _release(cmd, 150)
	_expect(_on_wall(Vector3.LEFT), "A beam across the way is gone round (bit %s, ended %s)" % [bitten, _player.global_position])
	beam.free()
	await _place(LONG_AT + Vector3(0, 0.04, 0), 10)
	await _hold_grab(cmd, 90, _is_claw(&"reeling"))
	var shut := _box("Shut", LONG_AT + Vector3(20, 10, 0), Vector3(1, 20, 24))
	await _release(cmd, 150)
	_expect(_on_wall(Vector3.LEFT) and _player.global_position.x < LONG_AT.x + 20.0, "A wall that shuts the way is taken instead (%s)" % _player.global_position)
	shut.collision_layer = 2
	await _place(LONG_AT + Vector3(0, 0.04, 0), 10)
	shut.position.y = -30.0
	await _hold_grab(cmd, 90, _is_claw(&"reeling"))
	shut.position.y = 10.0
	await _release(cmd, 150)
	_expect(_player.mode == Player.Mode.GROUND and _claw() == &"idle" and _player.global_position.x < LONG_AT.x + 20.0,
		"One that cannot be held drops the body cleanly (%s)" % _player.global_position)
	shut.free()

	# Faces the claw could bite but the body could not hold.
	for sort: String in ["steep slab", "sloped ceiling", "thin post"]:
		var post := sort == "thin post"
		var odd := _box(sort, LONG_AT + Vector3(15, 4, 0), Vector3(0.3, 12, 0.3) if post else Vector3(1, 8, 12))
		odd.rotation.z = 0.0 if post else deg_to_rad(-40.0 if sort == "steep slab" else 40.0)
		await _place(LONG_AT + Vector3(0, 0.04, 0), 10)
		cmd = _look_at(LONG_AT + Vector3(15, 4, 0))
		await _hold_grab(cmd, 60, _is_claw(&"retracting"))
		_expect(_claw() == &"retracting" and _player.mode == Player.Mode.GROUND and climber.claw_tip(climber._claw_next).x > LONG_AT.x + 13.0,
			"A %s throws the claw back" % sort)
		odd.free()

	# A surface nothing can hold.
	var slick := _box("Slick", LONG_AT + Vector3(15, 4, 0), Vector3(1, 8, 12), 2)
	await _place(LONG_AT + Vector3(0, 0.04, 0), 10)
	cmd = _look(Vector3(30, 4, 0))
	await _hold_grab(cmd, 60, _is_claw(&"retracting"))
	_expect(_claw() == &"retracting" and _player.mode == Player.Mode.GROUND, "It does not latch on what cannot be climbed")
	slick.free()
	_close_street()


func _test_break() -> void:
	_open_street()
	var climber := _player.wall_climber
	await _place(LONG_AT + Vector3(0, 0.04, 0), 10)
	var cmd := _look(Vector3(30, 5, 0))
	await _hold_grab(cmd, 90, _is_claw(&"reeling"))
	for _i in range(25):
		await _step(cmd)
	Net.claw_hit.emit(1 - _player.color_slot(), _player.color_slot(), 100, 100, true, Vector3.ZERO)
	Net.claw_hit.emit(_player.color_slot(), 1 - _player.color_slot(), 13, 91, false, Vector3.ZERO)
	_expect(_claw() == &"reeling", "Damage short of a break, or to another, changes nothing")
	Net.claw_hit.emit(_player.color_slot(), 1 - _player.color_slot(), 13, 104, true, Vector3.ZERO)
	_expect(_claw() == &"broken" and _player.mode == Player.Mode.AIR and _player.velocity.length() <= 8.01,
		"A break drops the climber with a third of its speed (%.1f m/s)" % _player.velocity.length())
	await _release(cmd, 40)
	_expect(_claw() == &"idle", "The broken claw comes home")
	var locked := await _hold_grab(cmd, 30, func() -> bool: return _claw() != &"idle")
	await _release(cmd, 1)
	cmd.grab_pressed = true
	await _step(cmd)
	_expect(locked == 30 and _claw() == &"idle" and _player.arm_phase == Player.ArmPhase.NONE, "No reach of either kind for 1.5 s")
	await _release(cmd, 30)
	cmd.grab_pressed = true
	await _step(cmd)
	_expect(_player.arm_phase == Player.ArmPhase.REACH, "Then the claws reach again")
	_close_street()

	# A short transfer throws one claw, and breaks the same way.
	await _place(Vector3(0.7, 1, 0))
	await _grab(Vector3.LEFT)
	cmd = _look_at(Vector3(4, 3.5, 0))
	cmd.grab_pressed = true
	await _step(cmd)
	cmd.grab_pressed = false
	var one := climber.claw_out(0) != climber.claw_out(1) and _claw() == &"flying"
	while _player.arm_phase != Player.ArmPhase.PULL:
		await _step(cmd)
	await _step(cmd)
	_expect(one and _claw() == &"reeling" and climber.claw_tip(0 if climber.claw_out(0) else 1).distance_to(Vector3(4, 3.5, 0)) < 0.05,
		"One claw is out during a normal transfer")
	climber.break_reach(_player)
	await _step(cmd)
	_expect(_player.mode == Player.Mode.AIR and _player.arm_phase == Player.ArmPhase.NONE and _claw() == &"broken",
		"A normal transfer breaks too")

	# The other player's copy.
	var puppet: Player = preload("res://player/player.tscn").instantiate()
	puppet.is_local = false
	add_child(puppet)
	puppet.respawn(Transform3D(Basis.IDENTITY, Vector3(0, 30, 0)), Player.Rig.CLIMBER)
	var state := _player.get_net_state()
	state["claw"] = 3 | 2 << 3 | 1 << 5 | 7 << 6
	state["claw_at"] = Vector3(5, 30, 0)
	state["pos"] = Vector3(0, 30, 0)
	puppet.apply_net_state(state)
	for _i in range(40):
		await get_tree().physics_frame
	_expect(puppet.claw_out(1) and not puppet.claw_out(0) and puppet.claw_phase(1) == &"reeling"
		and puppet.claw_tip(1).distance_to(Vector3(5, 30, 0)) < 0.05 and puppet.wall_climber.is_long_reach(),
		"The remote copy shows which claw is out, where, and in what phase")
	state.erase("claw")
	puppet.apply_net_state(state)
	_expect(not puppet.claw_out(1) and puppet.claw_phase(1) == &"idle", "And that it is home again")
	puppet.queue_free()
