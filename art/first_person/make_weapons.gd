extends SceneTree
## Copies the baked views and packs the low meshes for the rigid body shader.
## godot --headless --path game -s ../art/first_person/make_weapons.gd

const Rig = preload("res://player/body/body_rig.gd")
const DESTINATION := "res://combat/weapons/"

var _models := ProjectSettings.globalize_path("res://../art/first_person/models/").simplify_path()


func _init() -> void:
	assert(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DESTINATION)) == OK)
	for label: String in ["rifle", "sniper", "pistol", "knife"]:
		var folder := "res://combat/rifle/" if label == "rifle" else DESTINATION
		_copy(label + ".glb", folder)
		_copy(label + "_light.png", folder)
		_copy(label + "_body_light.png", DESTINATION)
		_save_body(label)
	quit()


func _copy(file: String, folder: String) -> void:
	var err := DirAccess.copy_absolute(_models.path_join(file), ProjectSettings.globalize_path(folder + file))
	assert(err == OK, "Could not copy %s: %d" % [file, err])


func _save_body(label: String) -> void:
	var source := GLTFDocument.new()
	var state := GLTFState.new()
	assert(source.append_from_file(_models.path_join(label + "_body.glb"), state) == OK)
	var model := source.generate_scene(state) as Node3D
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uv := PackedVector2Array()
	var rigid := PackedVector2Array()
	var indices := PackedInt32Array()
	for piece: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var part := Rig.MAGAZINE if piece.name == &"Magazine" else Rig.WEAPON
		for surface in piece.mesh.get_surface_count():
			var input := piece.mesh.surface_get_arrays(surface)
			var first := vertices.size()
			for vertex: Vector3 in input[Mesh.ARRAY_VERTEX]:
				vertices.append(piece.transform * vertex)
				rigid.append(Vector2(part, 0.0))
			for normal: Vector3 in input[Mesh.ARRAY_NORMAL]:
				normals.append((piece.basis * normal).normalized())
			colors.append_array(input[Mesh.ARRAY_COLOR])
			uv.append_array(input[Mesh.ARRAY_TEX_UV])
			for index: int in input[Mesh.ARRAY_INDEX]:
				indices.append(first + index)
	var count := indices.size() / 3
	assert(count > 0 and count < 1500, "%s has %d body triangles" % [label, count])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = rigid
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	assert(ResourceSaver.save(mesh, DESTINATION + label + "_body.res", ResourceSaver.FLAG_COMPRESS) == OK)
	print(label, " body: ", count, " triangles")
	model.free()
