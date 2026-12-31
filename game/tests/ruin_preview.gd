extends Node3D

const RuinLook = preload("res://arena/looks/ruin/ruin_look.gd")
const RifleView = preload("res://combat/rifle_view.gd")
const PLAYER := preload("res://player/player.tscn")

const SIZE := Vector2i(1920, 1080)
const SAMPLES := 240

@onready var _camera: Camera3D = $Camera3D
var _failed := false
var _shot_dir := ProjectSettings.globalize_path("res://../../shots").simplify_path()


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Ruin preview needs a rendering window.")
		get_tree().quit(1)
		return
	get_window().title = "Industrial Ruin Preview"
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	DisplayServer.window_set_size(SIZE)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	OS.low_processor_usage_mode = false
	if DirAccess.make_dir_recursive_absolute(_shot_dir) != OK:
		push_error("Could not create %s" % _shot_dir)
		get_tree().quit(1)
		return

	RuinLook.new().apply($Arena)
	var rifle := RifleView.new()
	_camera.add_child(rifle)
	_pose(Vector3(5.72, 1.68, 18.6), Vector3(6.55, 3.55, -16.0), 57.0)
	var opponent := PLAYER.instantiate()
	opponent.is_local = false
	opponent.position = Vector3(6.07, 0, -21.40)
	opponent.rotation.y = PI
	add_child(opponent)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check_sightline(opponent.position + Vector3.UP * 1.35)
	await _capture("street")
	_pose(Vector3(-5.78, 1.68, 14.45), Vector3(-6.6, 1.90, -25.55), 57.0)
	opponent.position = Vector3(-6.11, 0.0, -25.55)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check_sightline(opponent.position + Vector3.UP * 1.35, true)
	await _capture("street_shade")
	opponent.position = Vector3(6.07, 0, -21.40)
	rifle.hide()
	_pose(Vector3(-2.9, 10.65, 21.20), Vector3(-17.60, 7.35, -12.8), 58.0)
	await _capture("rooftop")
	_pose(Vector3(41.0, 36.0, 48.0), Vector3(-1.9, 2.5, -1.0), 52.0)
	await _capture("aerial")

	rifle.show()
	await _benchmark()
	get_tree().quit(1 if _failed else 0)


func _pose(eye: Vector3, subject: Vector3, fov: float) -> void:
	_camera.position = eye
	_camera.look_at(subject)
	_camera.fov = fov


func _capture(view: String) -> void:
	for i in range(6):
		await RenderingServer.frame_post_draw
	var path := _shot_dir.path_join("ruin_%s.png" % view)
	var image := get_viewport().get_texture().get_image()
	var error := image.save_png(path)
	if error != OK:
		push_error("Could not save %s (error %d)" % [path, error])
		_failed = true
	else:
		print("Saved ", path, " at ", image.get_size())


func _check_sightline(chest: Vector3, demand_shade: bool = false) -> void:
	var eye := _camera.global_position
	var sightline := PhysicsRayQueryParameters3D.create(eye, chest, 3)
	var clear := get_world_3d().direct_space_state.intersect_ray(sightline).is_empty()
	print("%.2f m camera-to-opponent sightline, level obstruction: %s" %
		[eye.distance_to(chest), "none" if clear else "blocked"])
	_failed = _failed or not clear
	if demand_shade:
		var to_sun := ($Arena/Sun as DirectionalLight3D).global_basis.z * 65.0
		var shaded := true
		for point: Vector3 in [eye, chest]:
			var sunlight := PhysicsRayQueryParameters3D.create(point, point + to_sun, 1)
			shaded = shaded and not get_world_3d().direct_space_state.intersect_ray(sunlight).is_empty()
		print("Deep-shade check, direct sun blocked at both eyes and target: ", shaded)
		_failed = _failed or not shaded


func _benchmark() -> void:
	var duration_ms: Array[float] = []
	var previous_frame := Time.get_ticks_usec()
	for i in range(-45, SAMPLES + 1):
		var travel := maxf(0, i) / SAMPLES
		var lateral := sin(travel * TAU * 2.0) * 0.56
		var angle := sin(travel * TAU) * 5.4
		var y := lerpf(1.68, 13.5, smoothstep(0.53, 0.78, travel))
		_pose(Vector3(6.0 + lateral, y, lerpf(18.6, -15.6, travel)),
			Vector3(6.0 + angle, y * 0.70 + 1.40, lerpf(0.0, -37.0, travel)), 57.0)
		await RenderingServer.frame_post_draw
		var finished := Time.get_ticks_usec()
		if i > 0:
			duration_ms.append((finished - previous_frame) / 1000.0)
		previous_frame = finished
	duration_ms.sort()
	var size := Vector2i(get_viewport().get_visible_rect().size)
	var vsync := DisplayServer.window_get_vsync_mode()
	print("Ruin preview %dx%d, vsync mode %d, MSAA mode %d, %s, rifle visible, %d frames" %
		[size.x, size.y, vsync, get_window().msaa_3d, RenderingServer.get_video_adapter_name(), duration_ms.size()])
	print("Frame time median %.2f ms, p95 %.2f ms" %
		[(duration_ms[119] + duration_ms[120]) * 0.5, duration_ms[227]])
	if size != SIZE or vsync != DisplayServer.VSYNC_DISABLED:
		push_error("Benchmark needs 1920x1080 with vsync disabled.")
		_failed = true
