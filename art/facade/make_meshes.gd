extends SceneTree
## Turns the raw files of build_city.py into Godot meshes with tangents, levels of detail and a shadow caster.
## godot --headless --path game -s ../art/facade/make_meshes.gd -- <mesh folder> [names]

const OUT := "res://arena/looks/ruin/facade/"
## Error of each coarser level in metres; Godot switches where that is about one pixel.
const REACH: Array[float] = [0.014, 0.034, 0.062]


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var folder := args[0]
	for file in DirAccess.get_files_at(folder):
		var label := file.get_basename()
		if file.ends_with(".mesh") and (args.size() < 2 or label in args):
			_convert(folder.path_join(file), label)
	quit()


func _convert(path: String, label: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	var head: Dictionary = JSON.parse_string(file.get_line())
	var mesh := ArrayMesh.new()
	for entry: Dictionary in head.surfaces:
		var count := int(entry.vertices)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = file.get_buffer(count * 12).to_vector3_array()
		arrays[Mesh.ARRAY_NORMAL] = file.get_buffer(count * 12).to_vector3_array()
		arrays[Mesh.ARRAY_TEX_UV] = file.get_buffer(count * 8).to_vector2_array()
		arrays[Mesh.ARRAY_TEX_UV2] = file.get_buffer(count * 8).to_vector2_array()
		arrays[Mesh.ARRAY_COLOR] = file.get_buffer(count * 16).to_color_array()
		var levels: Array[PackedInt32Array] = []
		for size: float in entry.lods:
			levels.append(file.get_buffer(int(size) * 4).to_int32_array())
		arrays[Mesh.ARRAY_INDEX] = levels[0]
		var tool := SurfaceTool.new()
		tool.create_from_arrays(arrays)
		tool.generate_tangents()
		var done := tool.commit_to_arrays()
		assert((done[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() == count)
		var lods := {}
		for i in range(1, levels.size()):
			if levels[i].size() > 0 and levels[i].size() < levels[i - 1].size():
				lods[REACH[i - 1]] = levels[i]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, done, [], lods, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
		mesh.surface_set_name(mesh.get_surface_count() - 1, entry.name)
		if entry.name == "shell" and FileAccess.file_exists(OUT + label + "_openings.json"):
			_skin(arrays[Mesh.ARRAY_VERTEX], levels[1], label)
	ResourceSaver.save(mesh, OUT + label + ".res", ResourceSaver.FLAG_COMPRESS)
	var shadow: Array = head.shadow
	if int(shadow[1]) > 0:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = file.get_buffer(int(shadow[0]) * 4).to_vector3_array()
		arrays[Mesh.ARRAY_INDEX] = file.get_buffer(int(shadow[1]) * 4).to_int32_array()
		var caster := ArrayMesh.new()
		caster.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		ResourceSaver.save(caster, OUT + label + "_shadow.res", ResourceSaver.FLAG_COMPRESS)
	print(label, " ", mesh.get_surface_count(), " surfaces, ", mesh.get_aabb())


# The outer walls alone, a level coarser than drawn, as loose triangles: what a climber's claws close on.
func _skin(points: PackedVector3Array, indices: PackedInt32Array, label: String) -> void:
	var faces := PackedVector3Array()
	for i in range(0, indices.size(), 3):
		var a := points[indices[i]]
		var b := points[indices[i + 1]]
		var c := points[indices[i + 2]]
		var far := minf(minf(maxf(absf(a.x), absf(a.z)), maxf(absf(b.x), absf(b.z))), maxf(absf(c.x), absf(c.z)))
		if far > 3.35 and maxf(maxf(a.y, b.y), c.y) > 0.3:
			faces.append_array([a, b, c])
	var gaps := _gaps(faces, label)
	faces.append_array(gaps)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = faces
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	ResourceSaver.save(mesh, OUT + label + "_skin.res", ResourceSaver.FLAG_COMPRESS)
	print(label, " skin ", faces.size() / 3, " triangles, ", gaps.size() / 6, " gaps closed")


# Rounded corners and the ground line leave slits a claw could fall into. Close them level with the wall beside.
func _gaps(faces: PackedVector3Array, label: String) -> PackedVector3Array:
	const STEP := 0.01
	const NAMES := ["front", "side", "rear", "west"]
	var wall := TriangleMesh.new()
	wall.create_from_faces(faces)
	var top := 0.0
	for point in faces:
		if maxf(absf(point.x), absf(point.z)) < 4.16:
			top = maxf(top, point.y)
	var columns: Array[float] = []
	for i in 1601:
		columns.append(i * 0.005)
	var holes: Array = JSON.parse_string(FileAccess.get_file_as_string(OUT + label + "_openings.json"))
	var out := PackedVector3Array()
	for side in 4:
		var n: Vector3 = [Vector3.BACK, Vector3.RIGHT, Vector3.FORWARD, Vector3.LEFT][side]
		var right := Vector3.UP.cross(n)
		var rects: Array[Rect2] = []
		for hole: Dictionary in holes:
			if hole.face == NAMES[side]:
				rects.append(Rect2(hole.u0, hole.z0, hole.u1 - hole.u0, hole.z1 - hole.z0))
		for row in int(top / STEP):
			var depth := 0.0
			var hits := 0
			var misses := 0
			var last := -1.0 # column of the miss just before, to grow its strip
			var patch := PackedVector3Array()
			for column in columns:
				var at := Vector2(column, (row + 0.5) * STEP)
				if rects.any(func(rect: Rect2) -> bool: return rect.has_point(at)):
					continue
				var on := n * 4.0 + right * (at.x - 4.0) + Vector3.UP * at.y
				var hit := wall.intersect_segment(on + n * 0.2, on - n * 0.185)
				# A ray can slip through the very edge of a corner, so a strip always backs it.
				var corner := row % 4 == 0 and (column < 0.003 or column > 7.997)
				if not hit.is_empty():
					hits += 1
					depth = minf(0.0, ((hit.position as Vector3) - on).dot(n))
					if not corner:
						continue
				if hit.is_empty():
					misses += 1
				if not corner and is_equal_approx(last + 0.005, column):
					for i in [2, 4, 5]:
						patch[patch.size() - 6 + i] += right * 0.005
					last = column
					continue
				last = -1.0 if corner else column
				on += n * (depth - (0.002 if corner else 0.0))
				var u := right * (0.012 if corner else 0.004)
				var v := Vector3.UP * STEP * (2.2 if corner else 0.6)
				patch.append_array([on - u - v, on - u + v, on + u + v, on - u - v, on + u + v, on + u - v])
			# Above the roof there is no wall to mend.
			if hits > misses:
				out.append_array(patch)
	return out
