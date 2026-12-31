extends Node

const Main := preload("res://main.tscn")
const Player := preload("res://player/player.gd")
const Match := preload("res://game/match_scene.gd")
const Visor := preload("res://ui/visor/visor_hud.gd")

const SIZE := Vector2i(1920, 1080)
const WALL := Vector3(8.0, 6.32, 12.0)
## The ruin route starts here, not at the spawn.
const START := Vector3(0.0, 6.05, 12.0)
const DURATION := 8.0

var _match: Match
var _player: Player
var _rig := 0
var _aim := WALL
var _ads := false
var _approaching := false
var _witnessing := false
var _driving := false
var _phase := 0.0
var _distance := 0.0
var _last_position := Vector3.ZERO
var _shots := 0
var _grip := false
var _reload := false
var _reload_mismatch := false
var _failed := false
var _shot_dir := ProjectSettings.globalize_path("res://../../shots").simplify_path()


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Practice benchmark requires a display.")
		get_tree().quit(1)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--bench-rig="):
			_rig = int(arg.trim_prefix("--bench-rig="))
	process_physics_priority = -10
	get_window().mode = Window.MODE_WINDOWED
	DisplayServer.window_set_size(SIZE)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	OS.low_processor_usage_mode = false
	get_window().title = "Practice Match Benchmark"
	get_window().grab_focus()
	Settings.map = "ruin"
	var main := Main.instantiate()
	add_child(main)
	main._practice()
	var deadline := Time.get_ticks_msec() + 10000
	var requested := false
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		_match = main._match
		if _match == null or not is_instance_valid(_match._local) or not _match._local.input_enabled:
			continue
		_player = _match._local
		if _player.rig == _rig:
			break
		if not requested:
			Net.request_rig(_rig)
			requested = true
	if not is_instance_valid(_player) or _player.rig != _rig:
		push_error("Practice player or requested rig did not become ready.")
		_finish(true)
		return
	# The server takes the new place after refusing it for half a second.
	_player.global_position = START
	_player.yaw = 0.0
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	var viewport_size := get_viewport().get_texture().get_image().get_size()
	_check(viewport_size == SIZE and DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_DISABLED,
		"Rendered viewport %s, vsync off" % viewport_size)
	var visor := _match._hud as Visor
	if visor == null:
		push_error("Visor missing in Practice.")
		_finish(true)
		return
	_check(_match._arena.has_node("RuinLook")
		and (_match._wind.get_parent() as CanvasLayer).layer < visor.layer
		and (_match._pause.get_parent() as CanvasLayer).layer > visor.layer, "Ruin and CanvasLayer order")
	_player.fire_requested.connect(_count_shot)

	_approaching = true
	await get_tree().create_timer(0.42).timeout
	_approaching = false
	Input.action_release(&"move_forward")
	await get_tree().create_timer(0.18).timeout
	_witnessing = true
	Input.action_press(&"fire")
	var trigger_deadline := Time.get_ticks_msec() + 1000
	while _shots == 0 and Time.get_ticks_msec() < trigger_deadline:
		await get_tree().physics_frame
	await RenderingServer.frame_post_draw
	if _rig == Player.Rig.JETPACK:
		_capture("next_check_flash.png")
	await get_tree().create_timer(0.29).timeout
	Input.action_release(&"fire")
	_witnessing = false
	_aim = WALL
	await get_tree().create_timer(0.48).timeout
	_check(_match._effects._holes.count > 0, "Practice rifle placed bullet holes")
	if _rig == Player.Rig.CLIMBER:
		_check(visor._grip, "Practice visor shows the available grip")
		_capture("next_check_grip_holes.png")
	else:
		_aim = _match._target.global_position + Vector3.UP * 1.31
		_ads = true
		await get_tree().create_timer(0.35).timeout
		_capture("next_check_sight.png")
		_aim = WALL
		_ads = false

	await _benchmark()
	_finish(_failed)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_player) or not _player.input_enabled:
		return
	_hold(&"ads", _ads)
	var goal := _player.get_eye_position().direction_to(_aim)
	var desired_yaw := atan2(-goal.x, -goal.z)
	var desired_pitch := asin(clampf(goal.y, -1.0, 1.0))
	var sensitivity := Settings.look_scale(_ads)
	var motion := InputEventMouseMotion.new()
	motion.screen_relative = Vector2(wrapf(_player.yaw - desired_yaw, -PI, PI),
		_player.pitch - desired_pitch) / sensitivity
	_player._unhandled_input(motion)
	if _approaching:
		_hold(&"move_forward", _player.position.x < 2.75)
	if _driving:
		_phase += delta
		var target_z := 12.0 + sin(_phase * 4.7) * 1.75
		var error := target_z - _player.position.z
		_hold(&"move_left", error < -0.07)
		_hold(&"move_right", error > 0.07)
		_hold(&"jump", _rig == Player.Rig.JETPACK and fmod(_phase, 1.8) < 0.55)
		_distance += _last_position.distance_to(_player.position)
		_last_position = _player.position
		var visor := _match._hud as Visor
		_grip = _grip or visor._grip
		if visor._reloading and _player.carbine.is_reloading():
			_reload = true
			_reload_mismatch = _reload_mismatch or absf(visor._reload_fraction - _player.carbine.reload_progress()) > 0.06


func _benchmark() -> void:
	if _rig == Player.Rig.JETPACK:
		for _pulse in range(2):
			Input.action_press(&"jump")
			await get_tree().create_timer(0.052).timeout
			Input.action_release(&"jump")
			await get_tree().create_timer(0.064).timeout
		_check(_player.jetpack.flying, "Jetpack took flight")
	_last_position = _player.position
	var initial_shots := _shots
	_driving = true
	Input.action_press(&"fire")
	var times: Array[float] = []
	await RenderingServer.frame_post_draw
	var first := Time.get_ticks_usec()
	var last := first
	while last - first < int(DURATION * 1000000.0):
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
	_driving = false
	times.sort()
	_check(_shots - initial_shots > 20 and _distance > 10.0, "Practice moved %.1f m and fired %d live shots" %
		[_distance, _shots - initial_shots])
	_check(_reload and not _reload_mismatch, "Visor followed the real carbine reload")
	if _rig == Player.Rig.CLIMBER:
		_check(_grip, "Climber grip cue appeared during the route")
	var halfway := times.size() * 0.5
	var median := (times[ceili(halfway) - 1] + times[floori(halfway)]) * 0.5
	var p95 := times[ceili(times.size() * 0.95) - 1]
	print("Practice %s | 1920x1080 | %s | %d frames | median %.2f ms | p95 %.2f ms" %
		["jetpack" if _rig == Player.Rig.JETPACK else "climber",
			RenderingServer.get_video_adapter_name(), times.size(), median, p95])
	_check(p95 < 16.7, "95th percentile under 16.7 ms")


func _hold(action: StringName, pressed: bool) -> void:
	if pressed and not Input.is_action_pressed(action):
		Input.action_press(action)
	elif not pressed and Input.is_action_pressed(action):
		Input.action_release(action)


func _count_shot(_origin: Vector3, _direction: Vector3) -> void:
	_shots += 1
	if _witnessing:
		_aim = WALL + Vector3(0.0, ((_shots % 3) - 1) * 0.18, ((_shots * 2 % 5) - 2) * 0.18)


func _capture(name: String) -> void:
	var path := _shot_dir.path_join(name)
	_check(get_viewport().get_texture().get_image().save_png(path) == OK, "Saved %s" % path)


func _check(result: bool, label: String) -> void:
	print("%s %s" % ["PASS" if result else "FAIL", label])
	_failed = _failed or not result


func _finish(failure: bool) -> void:
	for action: StringName in [&"fire", &"ads", &"jump", &"move_forward", &"move_left", &"move_right"]:
		Input.action_release(action)
	Net.leave()
	get_tree().quit(1 if failure else 0)
