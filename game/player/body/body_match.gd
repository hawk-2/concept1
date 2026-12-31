extends Node
## A practice match with a real opponent put in it: saves ../shots/b_match.png and prints what a body costs.
## Run windowed: res://player/body/body_match.tscn. Closes itself.

const Main := preload("res://main.tscn")
const BLOCK := 40

var _player: CharacterBody3D
var _foe: CharacterBody3D
var _state := {"vel": Vector3.ZERO, "yaw": 0.0, "pitch": 0.0, "mode": 2, "flags": 0, "wall_n": Vector3.ZERO}
var _at: Vector3
var _sway := 0.0
var _clock := 0.0
var _aim_off := Vector3.ZERO


func _ready() -> void:
	process_physics_priority = -10
	get_window().mode = Window.MODE_WINDOWED
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	get_tree().create_timer(80.0).timeout.connect(get_tree().quit.bind(1))
	var main := Main.instantiate()
	add_child(main)
	main._practice()
	while main._match == null or not is_instance_valid(main._match._local) or not main._match._local.input_enabled:
		await get_tree().process_frame
	_player = main._match._local
	_player.look_without_capture = true
	await get_tree().create_timer(1.0).timeout
	for kind in 2:
		await _measure(main, kind)
	get_tree().quit()


func _spawn(main: Node, kind: int, at: Vector3) -> void:
	_foe = (load("res://player/player.tscn") as PackedScene).instantiate()
	_foe.is_local = false
	_foe.rig = kind
	_at = at
	_foe.position = at
	main._match.add_child(_foe)


func _measure(main: Node, kind: int) -> void:
	# Behind the player first: the frame that shows it must not stall.
	_state["mode"] = 2 if kind == 0 else 0
	_state["flags"] = 0
	_state["vel"] = Vector3.ZERO
	_sway = 0.0
	var eye: Vector3 = _player.global_position
	_spawn(main, kind, eye + Vector3(0.0, 0.0, 12.0))
	_aim_off = Vector3(0.0, 0.0, -24.0)
	await get_tree().create_timer(0.7).timeout
	var calm := await _times(60)
	_state["flags"] = 4 if kind == 0 else 0
	_at = eye + Vector3(0.0, 0.3 if kind == 0 else 0.0, -3.4)
	_aim_off = Vector3.ZERO
	var first := await _times(30)
	# The same jump into view again, now that everything has been drawn: what the jump itself costs.
	_at += Vector3(0.0, 0.0, 15.4)
	_aim_off = Vector3(0.0, 0.0, -24.0)
	await get_tree().create_timer(0.5).timeout
	_at -= Vector3(0.0, 0.0, 15.4)
	_aim_off = Vector3.ZERO
	var again := await _times(30)
	print("%s first seen: worst frame %.1f ms, seen again %.1f ms, before %.1f ms (median %.1f)" % [["heavy", "climber"][kind], first[-1], again[-1], calm[-1], calm[30]])
	var draws := [0, 0]
	var on := PackedFloat64Array()
	var off := PackedFloat64Array()
	await get_tree().create_timer(0.4).timeout
	for block in 24:
		var shown := block % 2 == 0
		for mesh: MeshInstance3D in _foe.figure.meshes():
			mesh.layers = 1 if shown else 0
		await _times(4)
		draws[int(shown)] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		(on if shown else off).append((await _times(BLOCK))[BLOCK / 2])
	on.sort()
	off.sort()
	print("%s drawn: %.2f ms with, %.2f ms without, costs %.2f ms; draw calls with shadows %d" % [["heavy", "climber"][kind],
		on[6], off[6], on[6] - off[6], draws[1] - draws[0]])
	var spent := 0
	for _i in 200:
		var start := Time.get_ticks_usec()
		_foe._draw_figure(1.0 / 240.0)
		spent += Time.get_ticks_usec() - start
	print("%s script: %.0f us for one frame" % [["heavy", "climber"][kind], spent / 200.0])
	for mesh: MeshInstance3D in _foe.figure.meshes():
		mesh.layers = 1
	if kind == 0:
		_at = eye + Vector3(0.6, 0.5, -5.0)
		_sway = 1.0
		_clock = 0.0
		Input.action_press(&"fire")
		await get_tree().create_timer(0.9).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../../shots/b_match.png"))
		Input.action_release(&"fire")
	_foe.queue_free()
	_foe = null
	await get_tree().create_timer(0.3).timeout


func _times(count: int) -> PackedFloat64Array:
	var list := PackedFloat64Array()
	var last := Time.get_ticks_usec()
	for _i in count:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		list.append((now - last) / 1000.0)
		last = now
	list.sort()
	return list


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_player) or not is_instance_valid(_foe):
		return
	_clock += delta
	_state["pos"] = _at + Vector3(sin(_clock * 2.6) * 1.8, sin(_clock * 1.7) * 0.4, 0.0) * _sway
	if _sway > 0.0:
		_state["vel"] = Vector3(cos(_clock * 2.6), 0.15, 0.0) * 14.0
	_state["yaw"] = PI
	_foe.apply_net_state(_state)
	var goal: Vector3 = _player.get_eye_position().direction_to(_foe.global_position + Vector3.UP * 1.1 + _aim_off)
	_player.yaw = atan2(-goal.x, -goal.z)
	_player.pitch = asin(goal.y)
