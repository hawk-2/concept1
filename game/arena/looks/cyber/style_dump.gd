extends Node
## Writes each city look (meshes, materials, light) and one posed player as JSON,
## for art/facade/style_render.py to picture without a window.
## godot --headless --path game res://arena/looks/cyber/style_dump.tscn -- <folder>

const ARENA := preload("res://arena/arena.tscn")
const Layout := preload("res://arena/maps/cyber_layout.gd")
const CyberLook := preload("cyber_look.gd")
const Styles := preload("styles.gd")
const GridLayout := preload("res://arena/maps/grid_layout.gd")
const Cyborg := preload("res://player/body/cyborg.gd")
const Colors := preload("res://player/body/colors.gd")


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var folder: String = OS.get_cmdline_user_args()[0]
	_save(folder.path_join("body.json"), _body())
	for style: String in Styles.SETS:
		CyberLook.style = style
		var arena := ARENA.instantiate()
		arena.layout = Layout
		add_child(arena)
		CyberLook.new().apply(arena)
		await get_tree().process_frame
		_save(folder.path_join(style + ".json"), _scene(arena))
		arena.free()
	CyberLook.style = "dusk"
	# The grid map in its own look.
	var second := ARENA.instantiate()
	second.layout = GridLayout
	add_child(second)
	CyberLook.style = "grid"
	CyberLook.new().apply(second)
	await get_tree().process_frame
	_save(folder.path_join("grid_map.json"), _scene(second))
	CyberLook.style = "dusk"
	get_tree().quit()


func _save(path: String, data: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	print("Saved ", path)


func _scene(arena: Node3D) -> Dictionary:
	var meshes := []
	var contacts := {}
	for node: MeshInstance3D in arena.find_children("*", "MeshInstance3D", true, false):
		if not node.is_visible_in_tree() or node.mesh == null:
			continue
		var material := node.material_override
		if material == null:
			material = node.mesh.surface_get_material(0)
		var entry := _arrays(node.mesh, node.global_transform)
		if material is ShaderMaterial:
			var look := material as ShaderMaterial
			entry.shader = look.shader.resource_path.get_file().get_basename()
			var map: Variant = look.get_shader_parameter(&"contacts")
			if map != null and contacts.is_empty():
				var image := (map as ImageTexture).get_image()
				contacts = {"size": image.get_width(), "span": look.get_shader_parameter(&"span"),
					"bytes": Marshalls.raw_to_base64(image.get_data())}
		else:
			entry.shader = "flat"
			entry.color = _rgb((material as StandardMaterial3D).albedo_color)
		meshes.append(entry)
	var environment := (arena.get_node("WorldEnvironment") as WorldEnvironment).environment
	var sky := environment.sky.sky_material as ShaderMaterial
	var params := {}
	for label: String in Styles.SETS[CyberLook.style].sky_set:
		var value: Variant = sky.get_shader_parameter(label)
		params[label] = [value.x, value.y, value.z] if value is Vector3 else value
	var paving := {}
	var ground: Dictionary = Styles.SETS[CyberLook.style].ground_set
	for label: String in ground:
		var value: Variant = ground[label]
		paving[label] = [value.x, value.y, value.z] if value is Vector3 else value
	var sun := arena.get_node("Sun") as DirectionalLight3D
	var toward := sun.global_basis.z
	return {"meshes": meshes, "contacts": contacts, "paving": paving,
		"sky": {"shader": sky.shader.resource_path.get_file().get_basename(), "set": params},
		"ambient": _rgb(environment.ambient_light_color), "ambient_energy": environment.ambient_light_energy,
		"fog": _rgb(environment.fog_light_color), "fog_density": environment.fog_density,
		"fog_begin": environment.fog_depth_begin, "fog_end": environment.fog_depth_end,
		"fog_curve": environment.fog_depth_curve,
		"sun": _rgb(sun.light_color), "sun_energy": sun.light_energy, "sun_toward": [toward.x, toward.y, toward.z]}


## The heavy body with its rifle, standing at the origin and facing -Z.
func _body() -> Dictionary:
	var body := Cyborg.new()
	body.rig = 0
	body.slot = 0
	add_child(body)
	var motion := Cyborg.Motion.new()
	for i in 60:
		body.pose(motion, 1.0 / 60.0)
	var parts := []
	for label: String in ["Skin", "Rifle"]:
		var node := body.root.get_node(label) as MeshInstance3D
		var entry := _arrays(node.mesh, body.root.transform)
		var bones: PackedVector4Array = (node.material_override as ShaderMaterial).get_shader_parameter(&"bones")
		var rows := []
		for row in bones:
			rows.append([row.x, row.y, row.z, row.w])
		entry.bones = rows
		parts.append(entry)
	var paint := {}
	var set_: Dictionary = Colors.SETS[0]
	for label: String in set_:
		paint[label] = _rgb(set_[label]) if set_[label] is Color else set_[label]
	body.free()
	return {"parts": parts, "paint": paint}


func _arrays(mesh: Mesh, at: Transform3D) -> Dictionary:
	var out := {"v": [], "n": [], "c": [], "uv": [], "uv2": [], "i": []}
	var base := 0
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for point in points:
			out.v.append([point.x, point.y, point.z])
		for normal: Vector3 in arrays[Mesh.ARRAY_NORMAL]:
			out.n.append([normal.x, normal.y, normal.z])
		if arrays[Mesh.ARRAY_COLOR] != null:
			for color: Color in arrays[Mesh.ARRAY_COLOR]:
				out.c.append([color.r, color.g, color.b, color.a])
		for pair in [[Mesh.ARRAY_TEX_UV, "uv"], [Mesh.ARRAY_TEX_UV2, "uv2"]]:
			if arrays[pair[0]] != null:
				for value: Vector2 in arrays[pair[0]]:
					out[pair[1]].append([value.x, value.y])
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(points.size()))
		for index in indices:
			out.i.append(base + index)
		base += points.size()
	var basis := at.basis
	out.at = [basis.x.x, basis.y.x, basis.z.x, at.origin.x, basis.x.y, basis.y.y, basis.z.y, at.origin.y,
		basis.x.z, basis.y.z, basis.z.z, at.origin.z]
	return out


func _rgb(color: Color) -> Array:
	return [color.r, color.g, color.b]
