extends Node
## Starts Practice in a window, waits, turns fast several times and prints the worst frame of each turn
## and the steady frame time at rest (the slow state shows there).
## User args: --vsync (the slow state shows with it: compare "rest" and "after"), --shots (save
## pictures), --tag=name, --noblur, --full, --soon (turn at once), --cold (a shader the driver has
## never seen)

const Main := preload("res://main.tscn")
const Match := preload("res://game/match_scene.gd")
const Visor := preload("res://ui/visor/visor_hud.gd")

const SIZE := Vector2i(1920, 1080)
const TURNS := 5
const TURN_SECONDS := 0.3
const TURN_RATE := 9.0 # Radians per second.

var _rest_gpu := 0.0
var _rest_cpu := 0.0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	get_window().mode = Window.MODE_WINDOWED
	DisplayServer.window_set_size(SIZE)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	OS.low_processor_usage_mode = false
	get_window().grab_focus()
	if "--vsync" in args:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	if "--full" in args:
		get_window().mode = Window.MODE_FULLSCREEN
	var main := Main.instantiate()
	add_child(main)
	main._practice()
	var deadline := Time.get_ticks_msec() + 15000
	var local: Node = null
	var swapped := false
	while Time.get_ticks_msec() < deadline and local == null:
		await get_tree().process_frame
		var m: Match = main._match
		if "--cold" in args and m != null and m._hud != null and not swapped:
			swapped = true
			_uncache(m._hud as Visor)
		if m != null and is_instance_valid(m._local) and m._local.input_enabled:
			local = m._local
	if local == null:
		get_tree().quit(1)
		return
	if "--noblur" in args:
		Settings.motion_blur = false
	var view := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	await get_tree().create_timer(0.1 if "--soon" in args else 2.0).timeout
	var rest := await _sample(1.5, local, 0.0)
	var visor := main._match._hud as Visor
	var before_paints := visor._frames
	print("PROBE screen %s at %.0f Hz" % [DisplayServer.screen_get_size(), DisplayServer.screen_get_refresh_rate()])
	var turns: Array[String] = []
	var later := 0.0
	var first := 0.0
	for i in TURNS:
		var t := await _sample(TURN_SECONDS, local, TURN_RATE * (1.0 if i % 2 == 0 else -1.0))
		var worst: float = t.max()
		turns.append("%.1f" % worst)
		if i == 0:
			first = worst
		else:
			later = maxf(later, worst)
		await _sample(0.6, local, 0.0)
	print("PROBE blur painted before first turn %d, during turns %d" % [before_paints, visor._frames - before_paints])
	var after := await _sample(1.5, local, 0.0)
	print("PROBE rest median %.2f worst %.1f | after %.2f | first turn %.1f | later %.1f | turns %s | gpu %.2f cpu %.2f" %
		[_median(rest), rest.max(), _median(after), first, later, ",".join(turns), _rest_gpu, _rest_cpu])
	if "--shots" in args:
		await _shots(local, args)
	Net.leave()
	get_tree().quit()


# A source the driver has never seen, so its first draws are as cold as on a new machine.
func _uncache(visor: Visor) -> void:
	var shader := Shader.new()
	shader.code = visor._glass.shader.code.replace("COLOR = vec4(color, 1.0);",
		"COLOR = vec4(color + float(%d) * 1e-12, 1.0);" % (Time.get_unix_time_from_system() as int % 1000000))
	visor._glass.shader = shader


func _sample(seconds: float, local: Node, rate: float) -> Array:
	var times: Array = []
	var gpu := 0.0
	var cpu := 0.0
	var view := get_viewport().get_viewport_rid()
	await RenderingServer.frame_post_draw
	var last := Time.get_ticks_usec()
	var start := last
	while last - start < int(seconds * 1000000.0):
		await get_tree().process_frame
		if rate != 0.0:
			var motion := InputEventMouseMotion.new()
			var step := (Time.get_ticks_usec() - last) / 1000000.0
			motion.screen_relative = Vector2(rate * maxf(step, 0.001), 0.0) / Settings.look_scale(false)
			local._unhandled_input(motion)
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(view)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(view)
	if rate == 0.0 and seconds > 1.0:
		_rest_gpu = gpu / times.size()
		_rest_cpu = cpu / times.size()
	return times


func _median(values: Array) -> float:
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[sorted.size() / 2]


# One picture at rest and one with a fixed turn blur, from a fixed pose.
func _shots(local: Node, args: PackedStringArray) -> void:
	var tag := "now"
	for a in args:
		if a.begins_with("--tag="):
			tag = a.trim_prefix("--tag=")
	var dir := ProjectSettings.globalize_path("res://../../shots/hitch").simplify_path()
	var visor := get_child(0)._match._hud as Visor
	Settings.motion_blur = true
	local.yaw = 0.6
	local.pitch = 0.0
	Engine.time_scale = 0.0 # Freeze the world; the grain still moves with the clock.
	for i in 6:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(tag + "_rest.png"))
	await _force_blur(visor, 6)
	get_viewport().get_texture().get_image().save_png(dir.path_join(tag + "_turn.png"))
	Engine.time_scale = 1.0


# Holds a constant turn blur for some frames, so it is the same before and after.
func _force_blur(visor: Visor, frames: int) -> void:
	RenderingServer.frame_pre_draw.disconnect(visor._track_camera)
	var camera := get_viewport().get_camera_3d()
	var pose := camera.get_global_transform_interpolated()
	var before := Transform3D(Basis(Vector3.UP, -0.03) * pose.basis, pose.origin)
	visor._camera_id = camera.get_instance_id()
	visor._camera_pose = before
	visor._frame_usec = Time.get_ticks_usec() - 8000
	visor._held_meshes.clear()
	visor._track_camera()
	for i in frames:
		await RenderingServer.frame_post_draw
	RenderingServer.frame_pre_draw.connect(visor._track_camera)
