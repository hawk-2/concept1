extends Node3D

const Scene := preload("res://ui/visor/visor_hud.tscn")
const Visor := preload("res://ui/visor/visor_hud.gd")
const SURFACE := """
shader_type spatial;
uniform vec4 tint : source_color;
varying vec3 world;
void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
float hash(vec3 p) {
	return fract(sin(dot(p, vec3(45.71, 83.19, 123.48))) * 43758.5);
}
float grain(vec3 p) {
	vec3 b = floor(p);
	vec3 f = fract(p);
	f = f*f*(3.0-2.0*f);
	return mix(mix(mix(hash(b), hash(b+vec3(1,0,0)), f.x),
		mix(hash(b+vec3(0,1,0)), hash(b+vec3(1,1,0)), f.x), f.y),
		mix(mix(hash(b+vec3(0,0,1)), hash(b+vec3(1,0,1)), f.x),
		mix(hash(b+vec3(0,1,1)), hash(b+vec3(1,1,1)), f.x), f.y), f.z);
}
void fragment() {
	float scuff = grain(world * vec3(6.0, 0.8, 5.0));
	float fines = mix(grain(world * 95.0), 0.5, smoothstep(0.25, 1.0, length(fwidth(world * 95.0))));
	float tone = 0.78 + 0.27 * grain(world * 2.1) + scuff * 0.16 + fines * 0.20;
	ALBEDO = tint.rgb * tone;
	ROUGHNESS = 0.88;
}
"""

var _hud: Visor
var _environment: Environment
var _key: DirectionalLight3D
var _camera: Camera3D
var _shader := Shader.new()
var _materials: Dictionary = {}
var _failed := false
var _size := Vector2i(1280, 720)
var _capture_view: Viewport
var _stage: Node
var _night := false


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Visor preview requires a display")
		get_tree().quit(1)
		return
	for argument: String in OS.get_cmdline_user_args():
		if argument == "--1080":
			_size = Vector2i(1920, 1080)
		elif argument == "--1440":
			_size = Vector2i(2560, 1440)
	_night = "--night" in OS.get_cmdline_user_args()
	_capture_view = get_viewport()
	_stage = self
	if _night:
		get_window().mode = Window.MODE_WINDOWED
		get_window().size = Vector2i(640, 360)
		var view := SubViewport.new()
		view.size = _size
		view.size_2d_override = Vector2i(1280, 720)
		view.size_2d_override_stretch = true
		view.own_world_3d = true
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(view)
		_capture_view = view
		_stage = view
	else:
		get_window().size = _size
	get_window().title = "Visor Preview"
	_hud = Scene.instantiate() as Visor
	_stage.add_child(_hud)
	if "--bench" in OS.get_cmdline_user_args():
		await _benchmark()
		get_tree().quit()
		return
	_make_yard()
	if _night:
		await _night_pictures()
		get_tree().quit(1 if _failed else 0)
		return
	if "--interactive" in OS.get_cmdline_user_args():
		_fixture(true)
		return
	_fixture(true)
	await _capture("bright")
	_fixture(false)
	await _capture("dark")
	_hud.set_match_state({"phase": "ended", "scores": [5, 3], "winner": 0, "rematch_votes": [false, true]}, 0)
	await _capture("victory")
	get_tree().quit(1 if _failed else 0)


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_tree().quit()


func _fixture(bright: bool) -> void:
	_environment.background_color = Color("#bac7cd") if bright else Color("#29323c")
	_environment.ambient_light_color = Color("#c0cbd1") if bright else Color("#8999ac")
	_environment.ambient_light_energy = 0.72 if bright else 0.20
	_environment.fog_light_color = Color("#bac7cd") if bright else Color("#303944")
	_key.light_energy = 0.94 if bright else 0.25
	_key.light_color = Color("#ffe5c4") if bright else Color("#a2b6cc")
	_camera.position = Vector3(0.5, 2.9 if bright else 2.15, 9.8)
	_camera.look_at(Vector3(-0.23 if bright else 0.85, 2.5, -15))
	_hud.set_match_state({"phase": "playing", "scores": [2, 1], "time_left": 103}, 0)
	_hud.set_player_state({"rig": 0, "ammo": 24, "fuel": 0.69} if bright else {
		"rig": 1, "ammo": 3, "transfer_ready": 0.44, "wall_ctx": "GRAB",
		"reloading": true, "reload_progress": 0.59,
	})
	_hud.set_health(150 if bright else 48)
	_hud._health_age = 2.0
	_hud._instruments.queue_redraw()
	if not bright:
		_hud.flash_hit(false)
		_hud.show_damage_from(1.12)
		_hud.set_process(false)


func _capture(state: String) -> void:
	for index: int in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var picture := _capture_view.get_texture().get_image()
	var folder := "res://../../../shots/night/interface" if _night else "res://../../shots/visor"
	var path := ProjectSettings.globalize_path("%s_%s_%dp.png" % [folder, state, _size.y]).simplify_path()
	var error := picture.save_png(path)
	if error != OK or picture.get_size() != _size:
		_failed = true
		push_error("Capture %s got %s (error %d)" % [state, picture.get_size(), error])
	else:
		print("Saved ", path)


func _make_yard() -> void:
	_environment = Environment.new()
	_key = DirectionalLight3D.new()
	_camera = Camera3D.new()
	_shader.code = SURFACE
	_environment.background_mode = Environment.BG_COLOR
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.fog_enabled = true
	_environment.fog_density = 0.015
	var world := WorldEnvironment.new()
	world.environment = _environment
	_stage.add_child(world)
	_stage.add_child(_key)
	_key.rotation_degrees = Vector3(-34, -47, 0)
	_key.shadow_enabled = true
	_key.directional_shadow_max_distance = 58
	_stage.add_child(_camera)
	_camera.fov = 62
	_camera.current = true
	_box(Vector3(0, -0.23, -14), Vector3(36, 0.42, 80), Color("#646563"))
	for index: int in range(13):
		var z := 11.0 - index * 4.0
		_box(Vector3(0, -0.006, z), Vector3(19, 0.016, 0.036), Color("#383c3d"))
		for x: float in [-3.7, 3.7]:
			_box(Vector3(x, 0.006, z), Vector3(0.08, 0.012, 2.4), Color("#9e8c6d"))
	for side: float in [-1.0, 1.0]:
		for index: int in 5:
			var z := -index * 8.2 + 2.5
			var height := 6.8 + (index % 3) * 1.5
			_box(Vector3(side * 9.0, height * 0.5, z), Vector3(7.8, height, 7.98), Color("#8a8478"))
			_box(Vector3(side * 5.18, 0.43, z), Vector3(0.33, 0.86, 7.8), Color("#454947"))
			_box(Vector3(side * 5.18, height - 0.34, z), Vector3(0.34, 0.30, 8.14), Color("#42484b"))
			_box(Vector3(side * 4.97, height * 0.5, z - 3.84), Vector3(0.45, height, 0.46), Color("#5b5a52"))
			if index % 2 == 0:
				_box(Vector3(side * 5.0, 2.0, z), Vector3(0.11, 2.6, 4.0), Color("#52534e"))
				for strip: int in 10:
					_box(Vector3(side * 4.92, 0.81 + strip * 0.24, z), Vector3(0.10, 0.048, 3.84), Color("#74766e"))
			if index == 0 or index == 2:
				_box(Vector3(side * 5.0, 3.85, z), Vector3(0.50, 0.23, 1.2), Color("#403b32"))
				_box(Vector3(side * 4.87, 3.69, z), Vector3(0.22, 0.12, 0.85), Color("#ead1a5"), true)
				_lamp(Vector3(side * 4.55, 3.54, z), Color("#f1c494"), 1.4, 7.5)
	_box(Vector3(0, 5.1, -22.5), Vector3(10.2, 0.69, 3.72), Color("#626762"))
	_box(Vector3(0, 5.8, -21), Vector3(10.3, 0.22, 0.10), Color("#4b4d43"))
	for i: int in 9:
		_box(Vector3(i * 1.2 - 4.8, 5.58, -21), Vector3(0.065, 0.89, 0.065), Color("#504c40"))
	_box(Vector3(-2.85, 0.64, -10.0), Vector3(1.90, 1.28, 2.38), Color("#69664e"))
	_box(Vector3(2.9, 0.84, -15), Vector3(1.42, 1.68, 2.16), Color("#77664f"))
	for rail: float in [-0.71, 0.71]:
		_box(Vector3(-2.85 + rail, 0.65, -8.80), Vector3(0.12, 1.26, 0.11), Color("#474b43"))


func _box(at: Vector3, size: Vector3, color: Color, lit: bool = false) -> void:
	var item := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	item.mesh = mesh
	item.position = at
	if lit:
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = color
		item.material_override = material
	else:
		if not _materials.has(color):
			var material := ShaderMaterial.new()
			material.shader = _shader
			material.set_shader_parameter("tint", color)
			_materials[color] = material
		item.material_override = _materials[color]
	_stage.add_child(item)


func _lamp(at: Vector3, color: Color, energy: float, reach: float) -> void:
	var lamp := OmniLight3D.new()
	lamp.position = at
	lamp.light_color = color
	lamp.light_energy = energy
	lamp.omni_range = reach
	_stage.add_child(lamp)


func _benchmark() -> void:
	var view := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	_hud.set_match_state({"phase": "playing", "scores": [4, 3], "time_left": 75}, 0)
	_hud.set_health(28)
	var cpu := PackedFloat64Array()
	var gpu := PackedFloat64Array()
	for pass_index: int in 6:
		var visible_hud := pass_index % 2 == 1
		_hud.visible = visible_hud
		var cpu_total := 0.0
		var gpu_total := 0.0
		for frame: int in 100:
			await get_tree().process_frame
			if visible_hud:
				_hud.set_player_state({"rig": 1, "ammo": 4, "wall_ctx": "GRAB", "transfer_ready": frame / 100.0, "reloading": true, "reload_progress": frame / 100.0})
				_hud.show_damage_from(frame * 0.013)
				_hud.flash_hit(true)
			await RenderingServer.frame_post_draw
			if frame >= 20:
				cpu_total += RenderingServer.viewport_get_measured_render_time_cpu(view)
				gpu_total += RenderingServer.viewport_get_measured_render_time_gpu(view)
		cpu.append(cpu_total / 80.0)
		gpu.append(gpu_total / 80.0)
	print("Visor benchmark %s: alternating off/on CPU ms %s, GPU ms %s" % [_size, Array(cpu), Array(gpu)])


func _night_pictures() -> void:
	var w := Visor.Tuning.Weapon
	_fixture(true)
	_hud.set_primary(w.RIFLE)
	_hud.set_weapon_ammo(w.RIFLE, 24)
	_hud.set_weapon_ammo(w.PISTOL, 9)
	for shot: Array in [["rifle", w.RIFLE], ["pistol", w.PISTOL], ["knife", w.KNIFE], ["sniper", w.SNIPER]]:
		_hud.set_weapon(shot[1])
		_hud._process(1.0)
		await _capture(shot[0])
	_hud.set_weapon_ammo(w.SNIPER, 1)
	_hud.set_player_state({"ads": true})
	_hud.set_scoped(true)
	await _capture("scoped")
	_hud.set_scoped(false)
	_hud.set_player_state({"ads": false})

	# Dark street: the switch latch, a reload, hurt health and the Practice banner.
	_fixture(false)
	_hud.set_process(false)
	_hud.set_weapon(w.PISTOL)
	_hud._process(0.05)
	await _capture("switch_dark")
	_hud.set_weapon(w.RIFLE)
	_hud._process(1.0)
	_hud.set_player_state({"reloading": true, "reload_progress": 0.6})
	_hud.set_health(137)
	_hud.show_banner("1 Jetpack   2 Climber", 30.0)
	await _capture("reload_banner_dark")

	# The damage numbers: rifle body, rifle head, sniper body, sniper head kill.
	_hud.show_banner("", 0.0)
	var feedback: Control = preload("res://ui/hit_feedback/hit_feedback.tscn").instantiate()
	_stage.add_child(feedback)
	for bright: bool in [true, false]:
		_fixture(bright)
		feedback.forget()
		feedback.clear()
		var forward := -_camera.global_basis.z
		var right := _camera.global_basis.x
		var at := _camera.global_position + forward * 12.0
		feedback.hit(at - right * 6.0, 13, false, 0)
		feedback.hit(at - right * 2.0, 25, false, 1, true)
		feedback.hit(at + right * 2.0, 75, false, 2)
		feedback.hit(at + right * 5.0 + Vector3.UP * 2.0, 150, true, -1, true)
		feedback.set_process(false)
		await _capture("hits_%s" % ("bright" if bright else "dark"))
	feedback.hide()

	_hud.hide()
	var menu: Control = preload("res://ui/main_menu.tscn").instantiate()
	_stage.add_child(menu)
	await _capture("menu")
	menu.hide()
	_hud.show()
	var pause: Control = preload("res://ui/pause_menu.tscn").instantiate()
	_stage.add_child(pause)
	_hud.set_scoped(true) # The match draws the menu over the crosshair.
	pause.set_paused(true)
	await _capture("pause")
