extends SceneTree
## Bakes the first-person models into the game: each arm as one skinned mesh, the rifle and the light maps as they are.
## godot --headless --path game -s ../art/first_person/make_view.gd, then import.

const Hand = preload("res://combat/hands/rigid_hand.gd")
const HANDS := "res://combat/hands/"
const RIFLE := "res://combat/rifle/"

var _models := ProjectSettings.globalize_path("res://").path_join("../art/first_person/models/").simplify_path()


func _init() -> void:
	for kind: String in ["heavy", "climber"]:
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		assert(doc.append_from_file(_models.path_join(kind + "_hand.glb"), state) == OK)
		var model := doc.generate_scene(state) as Node3D
		for side: String in ["right", "left"]:
			var mesh := _arm(model, side.left(1).to_upper())
			assert(ResourceSaver.save(mesh, "%s%s_%s.res" % [HANDS, kind, side], ResourceSaver.FLAG_COMPRESS) == OK)
			print("%s %s: %d triangles" % [kind, side, mesh.surface_get_array_index_len(0) / 3])
		model.free()
		_copy(kind + "_light.png", HANDS)
	_copy("rifle_light.png", RIFLE)
	_copy("rifle.glb", RIFLE)
	quit()


func _copy(file: String, folder: String) -> void:
	assert(DirAccess.copy_absolute(_models.path_join(file), ProjectSettings.globalize_path(folder + file)) == OK)


func _arm(model: Node3D, prefix: String) -> ArrayMesh:
	var labels: Array[String] = ["Palm", "Forearm"]
	for finger: String in Hand.FINGERS:
		for k in 3:
			labels.append(finger + str(k + 1))
	labels.append("Upper")
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var indices := PackedInt32Array()
	for bone in labels.size():
		var source := (model.find_child(prefix + labels[bone], true, false) as MeshInstance3D).mesh.surface_get_arrays(0)
		var first := points.size()
		points.append_array(source[Mesh.ARRAY_VERTEX])
		normals.append_array(source[Mesh.ARRAY_NORMAL])
		colors.append_array(source[Mesh.ARRAY_COLOR])
		uvs.append_array(source[Mesh.ARRAY_TEX_UV])
		for _i in points.size() - first:
			bones.append_array([bone, 0, 0, 0])
			weights.append_array([1.0, 0.0, 0.0, 0.0])
		for index: int in source[Mesh.ARRAY_INDEX]:
			indices.append(first + index)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
