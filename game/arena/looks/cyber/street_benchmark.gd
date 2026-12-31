extends Node3D
## The bare dressed city from fixed street cameras, without players.
## godot --path game res://arena/looks/cyber/street_benchmark.tscn -- [--map=ruin] [--style=concrete]
## Headless it only counts what there is to draw.

const ARENA := preload("res://arena/arena.tscn")
const SIZE := Vector2i(1920, 1080)
const FRAMES := 120
const CyberLook := preload("cyber_look.gd")


func _ready() -> void:
	var map := "cyber"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--map="):
			map = arg.get_slice("=", 1)
		if arg.begins_with("--style="):
			(load("res://arena/looks/cyber/cyber_look.gd") as Script).set("style", arg.get_slice("=", 1))
		elif arg.begins_with("--style="):
			CyberLook.style = arg.get_slice("=", 1)
	var layout := load("res://arena/maps/%s_layout.gd" % map) as Script
	var arena := ARENA.instantiate()
	arena.layout = layout
	add_child(arena)
	(load("res://arena/looks/%s/%s_look.gd" % [map, map]) as Script).new().apply(arena)
	var meshes := 0
	var triangles := 0
	for node: MeshInstance3D in arena.find_children("*", "MeshInstance3D", true, false):
		if node.is_visible_in_tree() and node.mesh != null:
			meshes += 1
			triangles += node.mesh.get_faces().size() / 3
	print("%s: %d visible meshes, %d triangles" % [map, meshes, triangles])
	if DisplayServer.get_name() == "headless":
		get_tree().quit()
		return

	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_window().mode = Window.MODE_WINDOWED
	DisplayServer.window_set_size(SIZE)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	OS.low_processor_usage_mode = false
	Settings.focus_cap = false
	Settings.adaptive = false
	var camera := Camera3D.new()
	camera.fov = 80.0
	camera.far = 220.0
	add_child(camera)
	camera.make_current()
	# The first four street runs, and the view from each spawn.
	var views: Array[Array] = []
	for i in 4:
		var lane: Array = layout.LANES[i]
		views.append([Vector3(lane[0].x, 1.6, lane[0].y), Vector3(lane[1].x, 1.6, lane[1].y)])
	for slot in 2:
		var eye: Vector3 = layout.SPAWNS[slot] + Vector3.UP * 1.6
		views.append([eye, eye + layout.SPAWN_DIRECTIONS[slot] * 10.0])
	var all: Array[float] = []
	for view: Array in views:
		camera.look_at_from_position(view[0], view[1])
		for i in 20:
			await RenderingServer.frame_post_draw
		var times: Array[float] = []
		var last := Time.get_ticks_usec()
		for i in FRAMES:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			times.append((now - last) / 1000.0)
			last = now
		all.append_array(times)
		times.sort()
		print("from %s: %d draws, %d primitives, median %.2f ms" % [view[0],
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), times[FRAMES / 2]])
	all.sort()
	print("%s %s %s: median %.2f ms, p95 %.2f ms" % [map, get_viewport().get_visible_rect().size,
		RenderingServer.get_video_adapter_name(), all[all.size() / 2], all[int(all.size() * 0.95)]])
	get_tree().quit()
