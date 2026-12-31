extends Node3D
## Logs the drawn camera pose for every rendered frame while it flies, climbs and turns,
## and says how far that is from uniform motion. Run with --fixed-fps 240 or 60, or
## with `-- --uneven` and no fixed rate. `-- --log` also prints every frame.

const PLAYER := preload("res://player/player.tscn")
const Player = preload("res://player/player.gd")
const PlayerCommand = preload("res://player/player_command.gd")
const Tuning = preload("res://core/tuning.gd")
const TURN := 90.0 # degrees per second, the hand on the mouse

var _player: Player
var _puppet: Player
var _phase := ""
var _tick := 0
var _samples: Array = [] # [delta, position, yaw]
var _remote: Array = []
var _beside: Array[float] = []
var _uneven := false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_priority = 100 # after the player has posed the camera
	Engine.physics_jitter_fix = 0.0 # as the match does
	_uneven = "--uneven" in OS.get_cmdline_user_args()
	_rng.seed = 7
	Settings.camera_motion = 0.0 # bob and shake are meant to move
	_box(Vector3(0, -0.5, 0), Vector3(400, 1, 400))
	_box(Vector3(48, 40, 100), Vector3(8, 80, 40))
	_player = PLAYER.instantiate() as Player
	add_child(_player)
	_player.set("look_without_capture", true)
	_puppet = PLAYER.instantiate() as Player
	_puppet.is_local = false
	add_child(_puppet)
	_run.call_deferred()


func _run() -> void:
	await _segment("strafe", Vector3(0, 30, 0), Player.Rig.JETPACK, 30, 100)
	await _segment("climb", Vector3(43.3, 1, 100), Player.Rig.CLIMBER, 30, 90)
	get_tree().quit()


func _segment(phase: String, at: Vector3, rig: int, warm: int, ticks: int) -> void:
	await get_tree().physics_frame
	var facing := Basis.looking_at(Vector3.RIGHT) if phase == "climb" else Basis.IDENTITY
	_player.respawn(Transform3D(facing, at), rig)
	_puppet.respawn(Transform3D(Basis.IDENTITY, Vector3(-20, 20, -10)), Player.Rig.JETPACK)
	_phase = phase
	_tick = 0
	while _tick < warm:
		await get_tree().process_frame
	_samples.clear()
	_remote.clear()
	while _tick < ticks:
		await get_tree().process_frame
	_phase = ""
	_report(phase + " camera", _samples, true)
	_report(phase + " remote", _remote, false)
	if phase == "strafe":
		var side := 0.0
		for value: float in _beside:
			side = maxf(side, value)
		print("  shot beside the last drawn crosshair: typical %.1f cm, worst %.1f cm (25 m or any range)" % [
			_beside.reduce(func(sum: float, v: float) -> float: return sum + v, 0.0) / _beside.size() * 100.0, side * 100.0])
	if phase == "climb":
		print("  climb ended on the wall: ", _player.mode == Player.Mode.WALL)


func _physics_process(delta: float) -> void:
	if _phase.is_empty():
		return
	_tick += 1
	var motion: Vector2 = _player._mouse_motion
	var cmd: PlayerCommand = _player.sample_command()
	if not "look_without_capture" in _player:
		var sens: float = Settings.look_scale(false)
		cmd.yaw -= motion.x * sens
	if _phase == "strafe":
		# It flies high and long: lift the ceiling and keep the tank full.
		_player.flight_ceiling = 1000.0
		_player.jetpack.fuel = 1.0
		if _tick <= 8:
			cmd.jump = _tick == 1 or _tick == 8
			cmd.jump_pressed = cmd.jump
		else:
			cmd.move = Vector2.RIGHT
	else:
		# Grab, hold a moment, then climb.
		cmd.grab_pressed = _tick == 4
		if _tick > 16:
			cmd.move = Vector2(0, -1)
	var seen := _player.camera.global_position
	var feet := _player.global_position
	_player.step(cmd, delta)
	if _phase == "strafe" and _tick > 30:
		var from: Vector3 = (feet + _player.head.position if _player.has_method("get_shot_origin")
			else _player.camera.global_position)
		_beside.append((from - seen).slide(_player.get_aim_direction()).length())
	_puppet.apply_net_state({"pos": Vector3(-20 + _tick * Tuning.FLIGHT_SPEED / 60.0, 20, -10), "vel": Vector3.RIGHT * Tuning.FLIGHT_SPEED,
		"yaw": 0.0, "pitch": 0.0, "mode": Player.Mode.FLY, "flags": 0, "wall_n": Vector3.ZERO})


func _process(delta: float) -> void:
	if _uneven:
		OS.delay_usec(_rng.randi_range(1000, 22000))
	if _phase.is_empty():
		return
	var pose := _player.camera.global_transform
	var yaw := pose.basis.get_euler().y
	_samples.append([delta, pose.origin, yaw])
	_remote.append([delta, _puppet._body.global_position, 0.0])
	if "--log" in OS.get_cmdline_user_args():
		print("%s %.5f pos %.4f %.4f %.4f yaw %.4f" % [_phase, delta, pose.origin.x, pose.origin.y,
			pose.origin.z, rad_to_deg(yaw)])
	# The mouse moves the same distance per second; this arrives before the next frame.
	if _phase == "strafe":
		_player._mouse_motion.x += deg_to_rad(TURN) * delta / Settings.look_scale(false)


# Deviation of each frame's movement from uniform motion over its own frame time.
func _report(label: String, samples: Array, turning: bool) -> void:
	var time := 0.0
	var length := 0.0
	var turn := 0.0
	for i in range(1, samples.size()):
		time += samples[i][0]
		length += (samples[i][1] as Vector3).distance_to(samples[i - 1][1])
		turn += angle_difference(samples[i - 1][2], samples[i][2])
	var speed := length / time
	var rate := turn / time
	var worst := 0.0
	var total := 0.0
	var worst_turn := 0.0
	var total_turn := 0.0
	for i in range(1, samples.size()):
		var off := absf((samples[i][1] as Vector3).distance_to(samples[i - 1][1]) - speed * samples[i][0]) * 100.0
		var off_turn := rad_to_deg(absf(angle_difference(samples[i - 1][2], samples[i][2]) - rate * samples[i - 1][0]))
		worst = maxf(worst, off)
		total += off
		worst_turn = maxf(worst_turn, off_turn)
		total_turn += off_turn
	var count := samples.size() - 1
	var line := "%-14s %3d frames, %5.2f m/s: step off uniform typical %5.2f cm, worst %5.2f cm" % [
		label, count, speed, total / count, worst]
	if turning and label.begins_with("strafe"):
		line += "; turn typical %.3f deg, worst %.3f deg" % [total_turn / count, worst_turn]
	print(line)


func _box(at: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = at
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	add_child(body)
