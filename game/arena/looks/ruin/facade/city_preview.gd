extends Node3D
## The new city in the ruin's own street, light, sky and grade.
## godot --path game res://arena/looks/ruin/facade/city_preview.tscn -- [clay] [kinds] [names of views] [at=x,y,z to=x,y,z fov=70 as=name]

const RuinLook := preload("res://arena/looks/ruin/ruin_look.gd")
const City := preload("res://arena/looks/ruin/facade/city.gd")
const EYE := 1.6
## View: eye, point looked at, field of view.
const VIEWS := {
	"street_a": [Vector3(5.4, EYE, 21.5), Vector3(6.6, 3.6, 0.0), 75.0],
	"street_b": [Vector3(-21.0, EYE, -6.6), Vector3(0.0, 3.8, -5.6), 75.0],
	"roofs": [Vector3(-19.0, 17.5, 25.0), Vector3(4.0, 4.0, -4.0), 75.0],
	"wall": [Vector3(-18.0, EYE, 22.6), Vector3(-16.0, 1.2, 24.6), 75.0],
	"shade": [Vector3(6.6, EYE, 9.6), Vector3(4.6, 2.6, 0.0), 75.0],
}

var _camera := Camera3D.new()
var _city: Node3D
var _shots := ProjectSettings.globalize_path("res://../../shots").simplify_path()


func _ready() -> void:
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var args := OS.get_cmdline_user_args()
	var arena := preload("res://arena/arena.tscn").instantiate()
	add_child(arena)
	RuinLook.new().apply(arena)
	_camera.near = 0.035
	_camera.far = 150.0
	add_child(_camera)
	_camera.make_current()
	_grade()
	_city = arena.get_node("RuinLook/City")
	_city.set_clay("clay" in args)
	var custom := {}
	for arg in args:
		if "=" in arg:
			custom[arg.get_slice("=", 0)] = arg.get_slice("=", 1)
	for arg in args: # name|eye|target|fov
		if "|" in arg:
			var q := arg.split("|")
			await _shoot([_vector(q[1]), _vector(q[2]), float(q[3])], q[0])
	if custom.has("at"):
		var view := [_vector(custom.at), _vector(custom.to), float(custom.get("fov", "70"))]
		await _shoot(view, custom.get("as", "_look"))
	for view: String in VIEWS:
		if view in args:
			var figures: Array[Node3D] = []
			if view == "shade":
				figures = [_figure(Vector3(4.75, 0.0, 2.2)), _figure(Vector3(4.6, 0.0, -2.9))]
			await _shoot(VIEWS[view], "g1_" + view)
			for figure in figures:
				figure.queue_free()
	if "memory" in args:
		_memory()
	if "check" in args:
		_check_openings()
		await _check_detail()
	if "contrast" in args:
		await _contrast()
	if "kinds" in args:
		await _kinds(arena)
	get_tree().quit()


func _vector(text: String) -> Vector3:
	var p := text.split_floats(",")
	return Vector3(p[0], p[1], p[2])


# A player-sized figure in black armour, to judge whether it can be seen in the shade.
func _figure(at: Vector3) -> Node3D:
	var root := Node3D.new()
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0.045, 0.045, 0.05)
	black.roughness = 0.38
	black.metallic = 0.5
	for part: Array in [[0.0, 1.71, 0.11, 0.26], [0.0, 1.28, 0.20, 0.62], [-0.27, 1.22, 0.065, 0.66], [0.27, 1.22, 0.065, 0.66],
			[-0.11, 0.46, 0.09, 0.96], [0.11, 0.46, 0.09, 0.96]]:
		var mesh := CapsuleMesh.new()
		mesh.radius = part[2]
		mesh.height = part[3]
		mesh.material = black
		var node := MeshInstance3D.new()
		node.mesh = mesh
		node.position = Vector3(0.0, part[1], part[0])
		root.add_child(node)
	root.position = at
	add_child(root)
	return root


# Every opening must lie on its wall.
func _check_openings() -> void:
	var count := 0
	for column in range(1, 6):
		for row in range(1, 6):
			var cell := Vector2i(column, row)
			for side: Array in City.openings(cell):
				for hole: Rect2 in side[2]:
					count += 1
					if hole.position.x < 0.0 or hole.end.x > 8.0 or hole.position.y < 0.0 or hole.end.y > City.height_at(cell) or not hole.has_area():
						print("bad opening ", cell, hole)
	print("openings checked: ", count)


# Compares full detail with the levels the game picks; a visible step would show as a large difference.
func _check_detail() -> void:
	for view: String in ["street_a", "street_b", "roofs"]:
		_aim(VIEWS[view])
		var shots: Array[Image] = []
		for limit: float in [0.0, 0.0, 1.0]:
			get_viewport().mesh_lod_threshold = limit
			for i in 6:
				await RenderingServer.frame_post_draw
			shots.append(get_viewport().get_texture().get_image())
		var line := view + ": "
		for pair: Array in [["noise", 0, 1], ["levels", 0, 2]]:
			var over := 0
			var total := 0
			for y in range(0, 1080, 3):
				for x in range(0, 1920, 3):
					total += 1
					over += int(absf(shots[pair[1]].get_pixel(x, y).get_luminance() - shots[pair[2]].get_pixel(x, y).get_luminance()) > 0.06)
			line += "%s %.2f %% of pixels differ by over 15/255  " % [pair[0], 100.0 * over / total]
		print(line)
	get_viewport().mesh_lod_threshold = 1.0


# How a black figure stands out from the walls it is seen against: mean brightness (0 to 255) of its pixels
# and of the same pixels without it, for the upper and the lower half.
func _contrast() -> void:
	var worst := 999.0
	for column in 5:
		for row in 5:
			for side in 4:
				var out: Vector3 = City.SIDES[side]
				var middle := Vector3((column - 2) * 12.0, 0.0, (row - 2) * 12.0)
				var spot := middle + out * 4.75 + Vector3.UP.cross(out) * (1.2 if (row + column) % 2 else -2.0)
				if maxf(absf(spot.x), absf(spot.z)) > 28.5 or (column * 7 + row * 3 + side) % 4:
					continue
				var figure := _figure(spot)
				_aim([spot + out * 3.0 + Vector3.UP.cross(out) * 5.0 + Vector3.UP * EYE, spot + Vector3.UP, 40.0])
				var shots: Array[Image] = []
				for state in 3: # as it is, away, and glowing to find its pixels
					figure.visible = state != 1
					if state == 2:
						var glow := StandardMaterial3D.new()
						glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
						glow.albedo_color = Color(0.0, 1.0, 0.0)
						for part: MeshInstance3D in figure.get_children():
							part.material_override = glow
					for i in 3:
						await RenderingServer.frame_post_draw
					shots.append(get_viewport().get_texture().get_image())
				figure.queue_free()
				var sums := [[0.0, 0.0, 0], [0.0, 0.0, 0]]
				for y in range(200, 900, 3):
					for x in range(600, 1320, 3):
						var a := shots[0].get_pixel(x, y).get_luminance()
						var b := shots[1].get_pixel(x, y).get_luminance()
						var key := shots[2].get_pixel(x, y)
						if key.g > key.r + 0.3:
							var half: Array = sums[int(y > 540)]
							half[0] += a
							half[1] += b
							half[2] += 1
				var line := "%s%d side %d:" % ["ABCDE"[row], column + 1, side]
				for half: Array in sums:
					var n := maxf(half[2], 1.0)
					line += "  figure %.0f wall %.0f (%d)" % [half[0] / n * 255.0, half[1] / n * 255.0, half[2]]
					if half[2] > 60:
						worst = minf(worst, (half[1] - half[0]) / n * 255.0)
				print(line)
	print("smallest difference ", snappedf(worst, 0.1))


# The game's grade without its helmet curve.
func _grade() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var copy := BackBufferCopy.new()
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	layer.add_child(copy)
	var material := ShaderMaterial.new()
	material.shader = preload("res://ui/visor/visor_glass.gdshader")
	material.set_shader_parameter(&"bend", Vector2.ZERO)
	material.set_shader_parameter(&"sheen", 0.0)
	var rect := ColorRect.new()
	rect.material = material
	rect.size = Vector2(1920, 1080)
	layer.add_child(rect)


func _aim(view: Array) -> void:
	_camera.position = view[0]
	_camera.look_at(view[1])
	_camera.fov = view[2]


func _shoot(view: Array, file: String) -> void:
	_aim(view)
	for i in 8:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_shots.path_join(file + ".png"))
	print("saved ", file, "; draws ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		", triangles ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))


# All shells next to each other on an empty yard.
func _kinds(arena: Node3D) -> void:
	_city.hide()
	var row := City.new()
	add_child(row)
	row.build([Vector2i(9, 9)] as Array[Vector2i])
	var x := -22.0
	var z := 0.0
	for label: String in City.SHELL_HEIGHTS:
		if not ResourceLoader.exists(City.FOLDER + label + ".res"):
			continue
		var node: MeshInstance3D = row.call("_shell", label, int(x) + 60 & 15, Color.WHITE, Color.WHITE)
		if label == "works": # the tall ones stand behind
			x = -19.0
			z = -15.0
		node.position = Vector3(x, 0.0, z)
		node.rotation.y = -0.5
		row.add_child(node)
		x += 11.0 if z == 0.0 else 12.6
	arena.get_node("RuinLook").hide()
	arena.get_node("Level").hide()
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = PlaneMesh.new()
	(floor_mesh.mesh as PlaneMesh).size = Vector2(300, 120)
	var grey := StandardMaterial3D.new()
	grey.albedo_color = Color(0.12, 0.115, 0.11)
	floor_mesh.material_override = grey
	add_child(floor_mesh)
	(arena.get_node("WorldEnvironment") as WorldEnvironment).environment.fog_enabled = false
	(arena.get_node("Sun") as DirectionalLight3D).directional_shadow_max_distance = 150.0
	await _shoot([Vector3(0.0, 7.5, 31.0), Vector3(0.0, 4.2, -4.0), 48.0], "g1_kinds")


# Video memory of the buildings alone: their pictures and meshes.
func _memory() -> void:
	var own := {}
	for file in DirAccess.get_files_at(City.FOLDER):
		if file.get_extension() == "import":
			var texture := load(City.FOLDER + file.get_basename())
			if texture is TextureLayered:
				# Reading an array back unpacks it, so its compressed file is measured instead.
				var settings := ConfigFile.new()
				settings.load(City.FOLDER + file)
				for key in settings.get_section_keys("remap"):
					if key.begins_with("path"):
						own[file.get_basename()] = FileAccess.open(settings.get_value("remap", key), FileAccess.READ).get_length() / 1048576.0
			elif texture is Texture2D:
				own[file.get_basename()] = (texture as Texture2D).get_image().get_data().size() / 1048576.0
	var total := 0.0
	for file: String in own:
		total += own[file]
	var bytes := 0.0
	var seen := {}
	for node: MeshInstance3D in _city.find_children("*", "MeshInstance3D", true, false):
		var mesh := node.mesh as ArrayMesh
		if seen.has(mesh):
			continue
		seen[mesh] = true
		for i in mesh.get_surface_count():
			var data := RenderingServer.mesh_get_surface(mesh.get_rid(), i)
			for part: String in ["vertex_data", "attribute_data", "index_data"]:
				bytes += (data.get(part, PackedByteArray()) as PackedByteArray).size()
			for lod: Dictionary in data.get("lods", []):
				bytes += (lod.index_data as PackedByteArray).size()
	print("buildings: textures %.0f MB, meshes %.0f MB; " % [total, bytes / 1048576.0], own)
