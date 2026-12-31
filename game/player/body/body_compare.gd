extends Node3D
## The first body set beside the plated one: sizes, triangle counts and pictures into the shots folder.
## Run windowed: res://player/body/body_compare.tscn (headless prints the numbers only). Closes itself.

const Cyborg = preload("res://player/body/cyborg.gd")
const ModelSet = preload("res://player/body/model_set.gd")
const Rig = preload("res://player/body/body_rig.gd")
const ArmView = preload("res://player/climber_arms/arm_view.gd")
const Solver = preload("res://player/climber_arms/arm_solver.gd")
const Tuning = preload("res://core/tuning.gd")
const CELL := Vector2i(320, 760)
const SIZED := ["Chest", "Abdomen", "Pelvis", "UpperArmR", "ForearmR", "ThighR", "ShinR"]

var _camera := Camera3D.new()
var _view := SubViewport.new()


func _ready() -> void:
	get_window().title = "Body Compare"
	get_tree().create_timer(90.0).timeout.connect(get_tree().quit.bind(1))
	_measure()
	if DisplayServer.get_name() != "headless":
		_studio()
		for kind in 2:
			await _sheet(kind)
		await _arm_sheet()
	ModelSet.plated = ModelSet.PLATED
	get_tree().quit()


func _measure() -> void:
	var folder := ProjectSettings.globalize_path("res://").path_join("../art/cyborg/models/").simplify_path()
	for kind: String in Cyborg.KINDS:
		for set_index in 2:
			ModelSet.plated = set_index == 1
			var label := "%s %s" % [kind, ["old", "new"][set_index]]
			var doc := GLTFDocument.new()
			var state := GLTFState.new()
			doc.append_from_file(folder.path_join(("plated/" if set_index else "") + "c4_%s.glb" % kind), state)
			var model := doc.generate_scene(state)
			var text := ""
			for part: String in SIZED:
				var size := (model.find_child(part, true, false) as MeshInstance3D).mesh.get_aabb().size
				text += "  %s %.3f x %.3f" % [part, size.x, size.z]
			model.free()
			print(label, " width x depth (m):", text)
			var body := _body(0 if kind == "heavy" else 1, 0)
			var low := INF
			var high := -INF
			var side := [INF, -INF]
			var arrays := (Cyborg.fetch(kind + ".res") as Mesh).surface_get_arrays(0)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var parts: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
			for i in points.size():
				var part := roundi(parts[i].x)
				var at := body.parts[part] * points[i]
				low = minf(low, at.y)
				high = maxf(high, at.y)
				if part == Rig.PAULDRON_L or part == Rig.PAULDRON_R:
					side = [minf(side[0], at.x), maxf(side[1], at.x)]
			var count := 0
			for file: String in [kind + ".res", kind + "_shell.res"] + (["arms.res", "arms_shell.res"] if kind == "climber" else []):
				var mesh: Mesh = Cyborg.fetch(file)
				var triangles := (mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
				text = "%s %d" % [file, triangles]
				print(label, " triangles ", text)
				count += triangles
			print(label, " height %.3f m, shoulders %.3f m, triangles with outline %d" % [high - low, side[1] - side[0], count])
			body.free()


func _body(kind: int, slot: int) -> Cyborg:
	var body := Cyborg.new()
	body.rig = kind
	body.slot = slot
	body._outlined = true
	body.set_process(false)
	add_child(body)
	var m := Cyborg.Motion.new()
	for _i in 120:
		body.pose(m, 1.0 / 120.0)
	return body


func _studio() -> void:
	_view.size = CELL
	_view.msaa_3d = Viewport.MSAA_4X
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.own_world_3d = false
	add_child(_view)
	_view.add_child(_camera)
	_camera.make_current()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.30, 0.31, 0.33)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.55, 0.58, 0.65)
	environment.ambient_light_energy = 0.9
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	for light: Array in [[Vector3(-0.6, 2.6, 0.0), 1.6], [Vector3(-0.3, -0.9, 0.0), 0.8]]:
		var sun := DirectionalLight3D.new()
		sun.rotation = light[0]
		sun.light_energy = light[1]
		add_child(sun)


func _shot(sheet: Image, index: int, focus: Vector3, way: Vector3, far: float, fov := 24.0) -> void:
	_camera.fov = fov
	_camera.look_at_from_position(focus + way.normalized() * far, focus)
	_camera.force_update_transform()
	for _i in 3:
		await RenderingServer.frame_post_draw
	var image := _view.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	sheet.blit_rect(image, Rect2i(Vector2i.ZERO, CELL), Vector2i(index * CELL.x, 0))


func _save(sheet: Image, label: String) -> void:
	var folder := ProjectSettings.globalize_path("res://").path_join("../../../shots/night").simplify_path()
	sheet.save_png(folder.path_join(label + ".png"))
	print("Saved ", label)


# Front, side and three-quarter, each as old then new.
func _sheet(kind: int) -> void:
	var sheet := Image.create_empty(CELL.x * 6, CELL.y, false, Image.FORMAT_RGB8)
	for set_index in 2:
		ModelSet.plated = set_index == 1
		var body := _body(kind, kind)
		var ways := [Vector3(0, 0.06, -1), Vector3(1, 0.06, 0), Vector3(0.7, 0.2, -0.75)]
		for view in 3:
			await _shot(sheet, view * 2 + set_index, Vector3(0, 0.95, 0), ways[view], 4.8)
		sheet.fill_rect(Rect2i(Vector2i(set_index * CELL.x * 2, 0), Vector2i(2, CELL.y)), Color.BLACK)
		body.free()
	_save(sheet, "characters_" + Cyborg.KINDS[kind])


# The climber on a wall with its back arms out, from behind and from the side; both colour sets.
func _arm_sheet() -> void:
	var sheet := Image.create_empty(CELL.x * 6, CELL.y, false, Image.FORMAT_RGB8)
	var driver := (load("res://player/body/back_arms.gd") as GDScript).new() as Node
	var view := ArmView.new()
	add_child(view)
	view.hide()
	for set_index in 2:
		ModelSet.plated = set_index == 1
		var body := _body(1, 0)
		body.hold = Vector2.ONE
		var held := [Solver.Arm.new(), Solver.Arm.new()]
		var m := Cyborg.Motion.new()
		m.mode = Cyborg.Mode.WALL
		m.wall = Vector3.BACK
		for _i in 200:
			body.pose(m, 1.0 / 120.0)
			for i in 2:
				held[i].wrist = Vector3((i * 2 - 1) * 0.95, 1.35, -(Tuning.WALL_STANDOFF - 0.13))
				held[i].normal = Vector3.BACK
				held[i].visible = true
				driver._hang_arm(held[i], body.parts[Rig.CHEST], body, i, 1.0 / 120.0)
		var places: Array[Transform3D] = []
		for i in 2:
			view._pose(view._limbs[i], held[i], true)
			for label: String in Rig.ARM_PARTS:
				places.append(view._limbs[i].root.get_node(String(view._limbs[i].root.name) + label).transform)
		body.show_arms(places)
		var ways := [Vector3(0, 0.15, 1), Vector3(1, 0.15, 0.1), Vector3(0.75, 0.3, 0.65)]
		for angle in 3:
			await _shot(sheet, angle * 2 + set_index, Vector3(0, 1.2, 0), ways[angle], 6.0, 30.0)
		sheet.fill_rect(Rect2i(Vector2i(set_index * CELL.x * 2, 0), Vector2i(2, CELL.y)), Color.BLACK)
		body.free()
	driver.free()
	_save(sheet, "characters_back_arms")
