extends RefCounted
## Draws the held models as the eye sees them, on the CPU, and finds background shut inside their outline.

const SIZE := Vector2i(1280, 720)
const NEAR := 0.01

var part := PackedInt32Array() # per pixel: 0 background, else 1 + index into names
var names: Array[String] = []
var _depth := PackedFloat32Array()


## Every visible ArrayMesh under `view`, back faces culled like view.gdshader.
func draw(view: Node3D, camera: Camera3D) -> void:
	part.resize(SIZE.x * SIZE.y)
	part.fill(0)
	_depth.resize(SIZE.x * SIZE.y)
	_depth.fill(INF)
	names.clear()
	var tall := tan(deg_to_rad(camera.fov * 0.5))
	var eye := camera.global_transform.affine_inverse()
	for mesh: MeshInstance3D in view.find_children("*", "MeshInstance3D", true, false):
		if not mesh.is_visible_in_tree() or not mesh.mesh is ArrayMesh or not mesh.material_override is ShaderMaterial:
			continue
		if (mesh.material_override as ShaderMaterial).shader.resource_path != "res://combat/rifle/view.gdshader":
			continue
		names.append(str(view.get_path_to(mesh)))
		var arrays := mesh.mesh.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: Variant = arrays[Mesh.ARRAY_BONES]
		var skeleton := mesh.get_parent() as Skeleton3D
		var to_eye := eye * mesh.global_transform
		var poses: Array[Transform3D] = []
		if skeleton != null:
			for bone in skeleton.get_bone_count():
				poses.append(to_eye * skeleton.get_bone_global_pose(bone))
		var seen := PackedVector3Array()
		seen.resize(points.size())
		for i in points.size():
			seen[i] = (poses[bones[i * 4]] if skeleton != null else to_eye) * points[i]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for t in range(0, indices.size(), 3):
			_clip([seen[indices[t]], seen[indices[t + 1]], seen[indices[t + 2]]], tall, names.size())


func _clip(corners: Array, tall: float, id: int) -> void:
	var kept := PackedVector3Array()
	for i in 3:
		var a: Vector3 = corners[i]
		var b: Vector3 = corners[(i + 1) % 3]
		if -a.z >= NEAR:
			kept.append(a)
		if (-a.z >= NEAR) != (-b.z >= NEAR):
			kept.append(a.lerp(b, (-NEAR - a.z) / (b.z - a.z)))
	var flat := PackedVector3Array() # pixel x, pixel y, 1 / depth
	for p in kept:
		var k := 0.5 * SIZE.y / (-p.z * tall)
		flat.append(Vector3(SIZE.x * 0.5 + p.x * k, SIZE.y * 0.5 - p.y * k, -1.0 / p.z))
	for i in range(1, flat.size() - 1):
		_fill(flat[0], flat[i], flat[i + 1], id)


func _fill(a: Vector3, b: Vector3, c: Vector3, id: int) -> void:
	var area := (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
	if area <= 0.0:
		return # turned away
	var x0 := maxi(floori(minf(a.x, minf(b.x, c.x))), 0)
	var x1 := mini(ceili(maxf(a.x, maxf(b.x, c.x))), SIZE.x - 1)
	var y0 := maxi(floori(minf(a.y, minf(b.y, c.y))), 0)
	var y1 := mini(ceili(maxf(a.y, maxf(b.y, c.y))), SIZE.y - 1)
	for y in range(y0, y1 + 1):
		var py := y + 0.5
		for x in range(x0, x1 + 1):
			var px := x + 0.5
			var u := (c.x - b.x) * (py - b.y) - (c.y - b.y) * (px - b.x)
			var v := (a.x - c.x) * (py - c.y) - (a.y - c.y) * (px - c.x)
			var w := area - u - v
			if u < -0.001 or v < -0.001 or w < -0.001:
				continue
			var at := y * SIZE.x + x
			var deep := area / (u * a.z + v * b.z + w * c.z)
			if deep < _depth[at]:
				_depth[at] = deep
				part[at] = id


## Background that no path of background joins to the edge of the picture: [pixels, box, parts around it].
func holes() -> Array:
	var open := PackedByteArray()
	open.resize(part.size())
	var queue := PackedInt32Array()
	for x in SIZE.x:
		queue.append_array([x, (SIZE.y - 1) * SIZE.x + x])
	for y in SIZE.y:
		queue.append_array([y * SIZE.x, y * SIZE.x + SIZE.x - 1])
	_spread(queue, open, {})
	var found := []
	for at in part.size():
		if part[at] == 0 and open[at] == 0:
			var around := {}
			var cells := _spread(PackedInt32Array([at]), open, around)
			var box := Rect2i(cells[0] % SIZE.x, cells[0] / SIZE.x, 1, 1)
			for cell in cells:
				box = box.merge(Rect2i(cell % SIZE.x, cell / SIZE.x, 1, 1))
			found.append([cells.size(), box, around.keys().map(func(id: int) -> String: return names[id - 1])])
	return found


func _spread(queue: PackedInt32Array, open: PackedByteArray, around: Dictionary) -> PackedInt32Array:
	var cells := PackedInt32Array()
	while not queue.is_empty():
		var at := queue[queue.size() - 1]
		queue.resize(queue.size() - 1)
		if open[at] == 1:
			continue
		if part[at] != 0:
			around[part[at]] = true
			continue
		open[at] = 1
		cells.append(at)
		if at % SIZE.x > 0:
			queue.append(at - 1)
		if at % SIZE.x < SIZE.x - 1:
			queue.append(at + 1)
		if at >= SIZE.x:
			queue.append(at - SIZE.x)
		if at < part.size() - SIZE.x:
			queue.append(at + SIZE.x)
	return cells


func picture() -> Image:
	var image := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGB8)
	for at in part.size():
		var shade := Color.WHITE
		if part[at] > 0:
			shade = Color.from_hsv(fmod(part[at] * 0.17, 1.0), 0.6, clampf(0.12 / _depth[at], 0.15, 1.0))
		image.set_pixel(at % SIZE.x, at / SIZE.x, shade)
	return image
