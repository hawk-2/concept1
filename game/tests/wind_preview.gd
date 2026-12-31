extends Node
## Renders the boost wind over a simple 3D scene, saves screenshots, then quits.

const BoostWind: GDScript = preload("res://ui/boost_wind.gd")
const STEP: float = 1.0 / 60.0
const CENTER: Vector2 = Vector2(0.5, 0.5)
const SIDE: Vector2 = Vector2(-0.6, 0.5)

var _view: SubViewport
var _wind: ColorRect
var _folder: String = ProjectSettings.globalize_path("res://").path_join("../../shots").simplify_path()


func _ready() -> void:
	seed(7)
	_build_view()
	var ok: bool = not _wind.visible
	await _shoot(0.3, CENTER, "wind_center_030")
	await _shoot(1.0, CENTER, "wind_center_100")
	# Neighbouring frames, to judge the motion.
	await _shoot(1.0, CENTER, "wind_center_100_b", 1)
	await _shoot(1.0, CENTER, "wind_center_100_c", 1)
	await _shoot(1.0, SIDE, "wind_side_100")
	await _shoot(1.0, Vector2(0.62, 0.3), "wind_up_100")
	_view.size = Vector2i(2560, 1440)
	await _shoot(1.0, CENTER, "wind_center_100_1440p")
	await _measure()
	for i: int in 19:
		_wind.call(&"set_wind", 0.0, CENTER, STEP)
	ok = ok and not _wind.visible
	print("wind preview: idle hiding ", "ok" if ok else "FAILED")
	get_tree().quit(0 if ok else 1)


func _shoot(strength: float, focus: Vector2, file: String, frames: int = 30) -> void:
	for i: int in frames:
		_wind.call(&"set_wind", strength, focus, STEP)
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path: String = _folder.path_join(file + ".png")
	var error: Error = _view.get_texture().get_image().save_png(path)
	print("wind preview: ", path, " ", error_string(error))


## GPU time at 1440p: empty scene, a plain see-through rectangle, then the wind.
func _measure() -> void:
	var plain: ColorRect = ColorRect.new()
	plain.color = Color(1.0, 1.0, 1.0, 0.1)
	plain.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.add_child(plain)
	var rid: RID = _view.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	for mode: String in ["empty", "plain", "wind", "empty", "plain", "wind"]:
		plain.visible = mode == "plain"
		_wind.visible = mode == "wind"
		var times: Array[float] = []
		for i: int in 60:
			await get_tree().process_frame
			if i >= 20:
				times.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
		times.sort()
		print("wind preview: 1440p GPU ms, ", mode, ": ", snappedf(times[20], 0.01))
	plain.queue_free()


func _build_view() -> void:
	_view = SubViewport.new()
	_view.size = Vector2i(1280, 720)
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.own_world_3d = true
	add_child(_view)
	var sky_material: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.16, 0.3, 0.52)
	sky_material.sky_horizon_color = Color(0.6, 0.68, 0.75)
	var sky: Sky = Sky.new()
	sky.sky_material = sky_material
	var environment: Environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	var world: WorldEnvironment = WorldEnvironment.new()
	world.environment = environment
	_view.add_child(world)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, 35.0, 0.0)
	_view.add_child(sun)
	var camera: Camera3D = Camera3D.new()
	camera.position = Vector3(0.0, 6.0, 0.0)
	camera.fov = 80.0
	_view.add_child(camera)
	_add_box(Vector3(0.0, -0.5, -40.0), Vector3(120.0, 1.0, 120.0), Color(0.3, 0.32, 0.36))
	for i: int in 6:
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var tint: Color = Color.from_hsv(float(i) / 6.0, 0.5, 0.55)
		_add_box(Vector3(side * (9.0 + i), 5.0, -12.0 - i * 7.0), Vector3(5.0, 6.0 + i * 2.0, 5.0), tint)
	# Stand-in opponent near the crosshair.
	_add_box(Vector3(1.0, 5.5, -20.0), Vector3(0.8, 1.8, 0.8), Color(0.9, 0.25, 0.15))
	_wind = BoostWind.new() as ColorRect
	_view.add_child(_wind)


func _add_box(at: Vector3, box_size: Vector3, tint: Color) -> void:
	var box: BoxMesh = BoxMesh.new()
	box.size = box_size
	var paint: StandardMaterial3D = StandardMaterial3D.new()
	paint.albedo_color = tint
	box.material = paint
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.mesh = box
	mesh.position = at
	_view.add_child(mesh)
