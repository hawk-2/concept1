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
	var palm_uv := Vector2.ZERO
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
		if bone == 0:
			palm_uv = uvs[first]
		elif bone == 1:
			# The wrist ring stopped 1 mm short of the socket collar and let light through.
			var moved := 0
			for i in range(first, points.size()):
				if absf(points[i].y + 0.031) < 0.0001:
					points[i].y = -0.0292
					moved += 1
			assert(moved > 0)
	# A dark web between the wrist ball and each wrist guard; without it the eye looks through beside the ball.
	for side: float in [-1.0, 1.0]:
		var middle := Vector3(side * 0.0190, 0.0062, 0.0086)
		var half := Vector3(0.0056, 0.0095, 0.0060)
		for axis in 3:
			for turn: float in [-1.0, 1.0]:
				var n := Vector3.ZERO
				n[axis] = turn
				var u := Vector3.ZERO
				u[(axis + 1) % 3] = turn
				var v := n.cross(u)
				var first := points.size()
				for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
					points.append(middle + (n + u * corner.x + v * corner.y) * half)
					normals.append(n)
					colors.append(Color(0.0, 0.2, 0.0))
					uvs.append(palm_uv)
					bones.append_array([0, 0, 0, 0])
					weights.append_array([1.0, 0.0, 0.0, 0.0])
				for k: int in [0, 2, 1, 0, 3, 2]:
					indices.append(first + k)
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
