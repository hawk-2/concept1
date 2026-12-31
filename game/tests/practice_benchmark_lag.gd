extends Node
## Frame times at fixed spots on a 2560x1440 window, vsync off.
## User args: --rig=N --spots (all spots) --costs (switch things off at street level) --pic=name.png

const Main := preload("res://main.tscn")
const SPOTS := [
	["roof", Vector3(6.0, 14.0, 18.0), 0.6, -0.45],
	["mid", Vector3(6.0, 5.0, 16.0), 0.0, -0.15],
	["street", Vector3(6.0, 0.05, 22.0), 0.0, 0.0],
	["street_down", Vector3(6.0, 0.05, 22.0), 0.25, -0.35],
	["wall", Vector3(4.9, 0.05, 2.0), PI * 0.5, 0.05],
]

var _match: Node
var _player: Node
var _spot := 2
var _moving := false
var _time := 0.0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var rig := 0
	var shot := ""
	for arg in args:
		if arg.begins_with("--rig="):
			rig = int(arg.trim_prefix("--rig="))
		if arg.begins_with("--pic="):
			shot = arg.trim_prefix("--pic=")
	process_physics_priority = 100
	get_window().mode = Window.MODE_WINDOWED
	DisplayServer.window_set_size(Vector2i(2560, 1440))
	get_window().position = DisplayServer.screen_get_position()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	Settings.focus_cap = false
	Settings.adaptive = false
	var main := Main.instantiate()
	add_child(main)
	main._practice()
	var asked := false
	while true:
		await get_tree().process_frame
		_match = main._match
		if _match == null or not is_instance_valid(_match._local) or not _match._local.input_enabled:
			continue
		_player = _match._local
		if _player.rig == rig:
			break
		if not asked:
			Net.request_rig(rig)
			asked = true
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	await _wait(1.5)
	print("window %s | 3D scale %.3f | msaa %d" % [get_window().size, get_viewport().scaling_3d_scale, get_viewport().msaa_3d])
	if args.has("--adapt"):
		await _adaptive()
	if args.has("--spots"):
		for i in SPOTS.size():
			_spot = i
			Settings.adaptive = false
			await _wait(0.4)
			await _measure("%s fixed" % SPOTS[i][0], 1.5)
			Settings.adaptive = true
			await _wait(4.5)
			await _measure("%s adaptive" % SPOTS[i][0], 1.5)
			print("%s settled at %d lines" % [SPOTS[i][0], int(Settings.lines)])
	if args.has("--focus"):
		Settings.focus_cap = true
		var other := Window.new()
		other.force_native = true
		other.size = Vector2i(200, 100)
		add_child(other)
		get_window().mode = Window.MODE_MINIMIZED
		await _wait(0.8)
		var frames := Engine.get_process_frames()
		var ticks := Engine.get_physics_frames()
		await _wait(2.0)
		print("minimized: os focus %s | cap %d | %.0f fps | %.0f physics ticks/s" % [DisplayServer.window_is_focused(), Engine.max_fps,
			(Engine.get_process_frames() - frames) / 2.0, (Engine.get_physics_frames() - ticks) / 2.0])
		other.queue_free()
		get_window().mode = Window.MODE_WINDOWED
		get_window().grab_focus()
		await _wait(0.8)
		print("restored: os focus %s | cap %d" % [DisplayServer.window_is_focused(), Engine.max_fps])
	if args.has("--costs"):
		_spot = 2
		_moving = false
		await _costs()
	if shot != "":
		_spot = 2
		_moving = false
		await _wait(1.0)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../../shots/" + shot))
	Net.leave()
	get_tree().quit()


func _adaptive() -> void:
	var view := get_viewport()
	_spot = 2
	# Worst frame with and without one resolution step, alternated.
	var calm := 0.0
	var stepped := 0.0
	for i in 6:
		calm = maxf(calm, (await _times(0.5)).max())
		Settings.lines = 1010.0 if i % 2 == 0 else 1080.0
		Settings._apply_render_scale()
		stepped = maxf(stepped, (await _times(0.5)).max())
	print("step hitch: worst frame %.2f ms without a step, %.2f ms with" % [calm, stepped])
	Settings.lines = 1080.0
	Settings._apply_render_scale()
	Settings.mist = false
	await _wait(0.3)
	var off := await _times(1.0)
	Settings.mist = true
	await _wait(0.3)
	var on := await _times(1.0)
	off.sort()
	on.sort()
	print("mist on %.2f ms | off %.2f ms" % [on[on.size() / 2], off[off.size() / 2]])
	for moving: bool in [false, true]:
		_moving = moving
		Settings.adaptive = false
		await _wait(0.4)
		await _measure("fixed %s" % ("moving" if moving else "still"), 2.0)
		Settings.adaptive = true
		await _wait(6.0)
		await _measure("adaptive %s" % ("moving" if moving else "still"), 2.0)
		print("settled at %d lines" % int(Settings.lines))


func _costs() -> void:
	var view := get_viewport()
	var arena: Node3D = _match._arena
	var look: Node3D = arena.get_node("RuinLook")
	var sun: DirectionalLight3D = arena.get_node("Sun")
	var small: Array = ["Fittings", "Debris", "Cables", "RubbleBanks"].map(func(n: String) -> Node: return look.get_node_or_null(n)).filter(func(n: Node) -> bool: return n != null)
	var hud: CanvasLayer = _match._hud.get_parent() as CanvasLayer
	var scale := view.scaling_3d_scale
	var flat := StandardMaterial3D.new()
	flat.albedo_color = Color(0.2, 0.19, 0.18)
	var swaps := {}
	for kind: String in ["shell", "glass", "ground"]:
		var list := []
		for node: MeshInstance3D in look.get_node("City").find_children("*", "MeshInstance3D", true, false):
			for i in node.get_surface_override_material_count():
				var material := node.get_surface_override_material(i) as ShaderMaterial
				if material != null and material.shader.resource_path.get_file() == kind + ".gdshader":
					list.append([node, i, material])
		swaps[kind] = list
	var swap := func(kind: String, off: bool) -> void:
		for entry: Array in swaps[kind]:
			(entry[0] as MeshInstance3D).set_surface_override_material(entry[1], flat if off else entry[2])
	var tests := {
		"shell": func(off: bool) -> void: swap.call("shell", off),
		"glass": func(off: bool) -> void: swap.call("glass", off),
		"ground": func(off: bool) -> void: swap.call("ground", off),
		"aniso": func(off: bool) -> void: view.anisotropic_filtering_level = Viewport.ANISOTROPY_DISABLED if off else Viewport.ANISOTROPY_4X,
		"shadowmap": func(off: bool) -> void: RenderingServer.directional_shadow_atlas_set_size(2048 if off else 4096, true),
		"shadowsoft": func(off: bool) -> void: RenderingServer.directional_soft_shadow_filter_set_quality((1 if off else 2) as RenderingServer.ShadowQuality),
		"msaa": func(off: bool) -> void: view.msaa_3d = Viewport.MSAA_DISABLED if off else Viewport.MSAA_2X,
		"mist": func(off: bool) -> void: Settings.mist = not off,
		"street": func(off: bool) -> void:
			for node: MeshInstance3D in arena.get_node("Level").find_children("*", "MeshInstance3D", true, false):
				if node.material_override is ShaderMaterial:
					node.visible = not off,
	}
	for label: String in tests:
		var on: Array[float] = []
		var off: Array[float] = []
		for round in 2:
			tests[label].call(false)
			await _wait(0.25)
			on.append_array(await _times(0.7))
			tests[label].call(true)
			await _wait(0.25)
			off.append_array(await _times(0.7))
		tests[label].call(false)
		on.sort()
		off.sort()
		print("cost %-9s on %.2f ms | off %.2f ms | saves %.2f" % [label, on[on.size() / 2], off[off.size() / 2], on[on.size() / 2] - off[off.size() / 2]])


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _times(seconds: float) -> Array[float]:
	var times: Array[float] = []
	await RenderingServer.frame_post_draw
	var last := Time.get_ticks_usec()
	var end := last + int(seconds * 1e6)
	while last < end:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
	return times


func _measure(label: String, seconds: float) -> void:
	var rid := get_viewport().get_viewport_rid()
	var gpu := 0.0
	var cpu := 0.0
	var times: Array[float] = []
	await RenderingServer.frame_post_draw
	var last := Time.get_ticks_usec()
	var end := last + int(seconds * 1e6)
	while last < end:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(rid) + RenderingServer.get_frame_setup_time_cpu()
	times.sort()
	print("%-18s median %.2f | p95 %.2f | gpu %.2f | cpu %.2f | draws %d | tris %d" % [label, times[times.size() / 2],
		times[int(times.size() * 0.95)], gpu / times.size(), cpu / times.size(),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_player):
		return
	_time += delta
	var spot: Array = SPOTS[_spot]
	var at: Vector3 = spot[1]
	var yaw: float = spot[2]
	if _moving:
		at += Vector3(0.0, 0.0, sin(_time * 2.0) * 2.5) if _spot != 4 else Vector3(0.0, 0.0, sin(_time * 3.0) * 1.2)
		yaw += sin(_time * 2.6) * 0.8
	_player.global_position = at
	_player.velocity = Vector3.ZERO
	_player.yaw = yaw
	_player.pitch = spot[3]
