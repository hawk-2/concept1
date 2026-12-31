extends SceneTree
## Merges the parts of each cyborg into one mesh that the body shader moves part by part.
## godot --headless --path game -s ../art/cyborg/make_bodies.gd [-- arms]
##
## Every vertex stays in its own part's space and carries the part number in UV2.x, so the
## game only sends one transform per part. Reads models/c4_*.glb, writes game/player/body/.

const Rig = preload("res://player/body/body_rig.gd")
const ArmRig = preload("res://player/climber_arms/arm_rig.gd")
const OUT := "res://player/body/"
const ModelSet = preload("res://player/body/model_set.gd")
const ARMS := "res://player/climber_arms/climber_arms.glb"
const RIFLE := "res://combat/rifle/rifle.glb"
## Error in metres of each coarser level. Godot switches where that is under a pixel.
const REACH: Array[float] = [0.003, 0.008, 0.02]
## Stretches of the rifle, as from z, to z, from y, to y.
const RIFLE_SLICES := [[-0.6, -0.345, -1.0, 1.0], [-0.35, -0.25, -1.0, 1.0], [-0.26, -0.12, -1.0, 0.049], [-0.13, 0.095, -1.0, 0.049],
	[-0.13, 0.03, 0.044, 1.0], [0.085, 0.19, -0.05, 1.0], [0.05, 0.18, -1.0, -0.04], [0.18, 1.0, -1.0, 1.0]]
## Pieces that never move on their own ride with the part they are bolted to.
const FIXED := {"Pack": "Chest", "BackMount": "Chest"}

# "plated" bakes the deeper set into player/body/plated/.
var _plated := "plated" in OS.get_cmdline_user_args()
var _models := ProjectSettings.globalize_path("res://").path_join("../art/cyborg/models/" + ("plated/" if _plated else "")).simplify_path()


class Merge:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var parts := PackedVector2Array()
	var levels: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]

	func add(mesh: Mesh, part: int, at: Transform3D, lods: bool) -> void:
		var tool := ImporterMesh.new()
		var arrays := mesh.surface_get_arrays(0)
		tool.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if lods:
			tool.generate_lods(25.0, 60.0, [])
		arrays = tool.get_surface_arrays(0)
		var base := vertices.size()
		var count := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		for i in count:
			vertices.append(at * (arrays[Mesh.ARRAY_VERTEX][i] as Vector3))
			normals.append((at.basis * (arrays[Mesh.ARRAY_NORMAL][i] as Vector3)).normalized())
			colors.append(arrays[Mesh.ARRAY_COLOR][i] if arrays[Mesh.ARRAY_COLOR] != null else Color.WHITE)
			uvs.append(arrays[Mesh.ARRAY_TEX_UV][i] if arrays[Mesh.ARRAY_TEX_UV] != null else Vector2.ZERO)
			parts.append(Vector2(part, 0))
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for level in levels.size():
			var best := indices
			if level > 0:
				for k in tool.get_surface_lod_count(0):
					var coarse := tool.get_surface_lod_indices(0, k)
					if tool.get_surface_lod_size(0, k) <= REACH[level - 1] and coarse.size() < best.size():
						best = coarse
			for index in best:
				levels[level].append(base + index)

	func build(painted := true) -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV2] = parts
		if painted:
			arrays[Mesh.ARRAY_COLOR] = colors
			arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = levels[0]
		var lods := {}
		for i in range(1, levels.size()):
			if levels[i].size() < levels[i - 1].size() * 0.9:
				lods[REACH[i - 1]] = levels[i]
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
		var sizes: Array[int] = []
		for level in levels:
			sizes.append(level.size() / 3)
		print("  ", vertices.size(), " vertices, triangles per level ", sizes)
		return mesh


func _init() -> void:
	if "arms" not in OS.get_cmdline_user_args():
		for kind: String in ["heavy", "climber"]:
			_body(kind)
		if not _plated: # the rifle and the flames are shared
			_rifle()
			_flames()
	_arms()
	quit()


func _open(path: String) -> Node3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	assert(doc.append_from_file(path, state) == OK)
	return doc.generate_scene(state) as Node3D


func _save(resource: Resource, file: String) -> void:
	assert(ResourceSaver.save(resource, OUT + ("plated/" if _plated else "") + file, ResourceSaver.FLAG_COMPRESS) == OK)
	print("saved ", file)


func _body(kind: String) -> void:
	print(kind)
	var model := _open(_models.path_join("c4_%s.glb" % kind))
	var skin := Merge.new()
	var shell := Merge.new()
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var label := String(node.name)
		var outline := label.ends_with("_shell")
		if outline:
			label = label.trim_suffix("_shell")
		var at := Transform3D.IDENTITY
		var step := model.find_child(label, true, false) as Node3D
		while FIXED.has(label):
			at = step.transform * at
			step = step.get_parent() as Node3D
			label = String(step.name)
		var part := Rig.PARTS.find(label)
		assert(part >= 0, label)
		(shell if outline else skin).add(node.mesh, part, at, not outline)
	if kind == "climber":
		_rails(skin)
	_rifle_shell(shell)
	_save(skin.build(), kind + ".res")
	_save(shell.build(false), kind + "_shell.res")
	model.free()


# Two slim rails round the upper back, one per back arm, with the carriers that slide along them.
# Sections run as [out from the rail, up, finish of the face that follows].
func _rails(skin: Merge) -> void:
	var mech := Color(0, 0.2, 0)
	var steel := Color(0, 0.4, 0)
	var edge := Color(0, 1, 1)
	var glow := Color(1, 0, 0)
	var rail := [[-0.006, -0.008, mech], [0.004, -0.008, steel], [0.007, -0.005, mech], [0.007, -0.0014, glow], [0.007, 0.0014, mech],
		[0.007, 0.005, edge], [0.005, 0.008, mech], [-0.006, 0.008, mech]]
	var block := [[-0.011, -0.014, mech], [0.012, -0.014, edge], [0.015, -0.011, mech], [0.021, -0.006, steel], [0.021, 0.006, mech],
		[0.015, 0.011, edge], [0.012, 0.014, mech], [-0.011, 0.014, mech]]
	var chest := Rig.PARTS.find("Chest")
	var spot := _open_spot()
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var height := ArmRig.RING_HEIGHT - side * ArmRig.RING_SPLIT
		skin.add(_sweep(rail, -0.96, 0.96, 14, spot), chest, Transform3D(Basis.IDENTITY, Vector3(0, height, 0)), true)
		skin.add(_sweep(block, -0.13, 0.13, 3, spot), Rig.PARTS.find("CarriageL") + i, Transform3D.IDENTITY, true)
	# Two struts hold both rails to the back.
	var low := -ArmRig.RING_SPLIT - 0.006
	var strut := [[-0.090, low, mech], [-0.004, low, mech], [-0.004, -low, mech], [-0.090, -low, mech]]
	for turn: float in [-0.52, 0.52]:
		skin.add(_sweep(strut, turn - 0.045, turn + 0.045, 1, spot), chest, Transform3D(Basis.IDENTITY, Vector3(0, ArmRig.RING_HEIGHT, 0)), true)


# A section swept round the chest's axis behind the back: round along the sweep, hard edges across it.
func _sweep(section: Array, from: float, to: float, steps: int, spot: Vector2) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var place := func(k: int, turn: float) -> Vector3:
		var r: float = Rig.RING + section[k][0]
		return Vector3(sin(turn) * r, section[k][1], cos(turn) * r)
	var put := func(points: Array, normals: Array, color: Color) -> void:
		var front: bool = (points[1] - points[0]).cross(points[2] - points[0]).dot(normals[0]) < 0.0
		for k: int in ([0, 1, 2] if front else [0, 2, 1]):
			tool.set_color(color)
			tool.set_uv(spot)
			tool.set_normal(normals[k])
			tool.add_vertex(points[k])
	for k in section.size():
		var next := (k + 1) % section.size()
		var face := Vector2(section[next][1] - section[k][1], section[k][0] - section[next][0]).normalized()
		for step in steps:
			var a := lerpf(from, to, float(step) / steps)
			var b := lerpf(from, to, float(step + 1) / steps)
			var na := Vector3(sin(a) * face.x, face.y, cos(a) * face.x)
			var nb := Vector3(sin(b) * face.x, face.y, cos(b) * face.x)
			var p: Array[Vector3] = [place.call(k, a), place.call(k, b), place.call(next, b), place.call(next, a)]
			put.call([p[0], p[1], p[2]], [na, nb, nb], section[k][2])
			put.call([p[0], p[2], p[3]], [na, nb, na], section[k][2])
	for turn: float in [from, to]:
		var n := Vector3(cos(turn), 0.0, -sin(turn)) * (1.0 if turn == to else -1.0)
		for k in range(1, section.size() - 1):
			put.call([place.call(0, turn), place.call(k, turn), place.call(k + 1, turn)], [n, n, n], Color(0, 0.2, 0))
	tool.index()
	return tool.commit()


# The place on the climber's light map furthest from any shadow or glow, for pieces that were not baked.
func _open_spot() -> Vector2:
	var image := Image.load_from_file(_models.path_join("c4_climber_light.png"))
	image.resize(32, 32, Image.INTERPOLATE_TRILINEAR)
	var best := Vector2i.ZERO
	var score := -INF
	for y in 32:
		for x in 32:
			var here := image.get_pixel(x, y)
			if here.r - here.g * 4.0 > score:
				score = here.r - here.g * 4.0
				best = Vector2i(x, y)
	print("light map spot ", best, " ", image.get_pixelv(best))
	return (Vector2(best) + Vector2.ONE * 0.5) / 32.0


func _rifle() -> void:
	print("rifle")
	var model := _open(ProjectSettings.globalize_path(RIFLE))
	var merge := Merge.new()
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		merge.add(node.mesh, Rig.PARTS.find("Magazine" if node.name == &"Magazine" else "Weapon"), node.transform, true)
	_save(merge.build(), "rifle.res")
	model.free()


# The rifle's outline travels with the body's, in one draw. One hull round the whole rifle would fill the
# corners at magazine, sight and grip, so each stretch of it gets its own.
func _rifle_shell(shell: Merge) -> void:
	var model := _open(ProjectSettings.globalize_path(RIFLE))
	for slice: Array in RIFLE_SLICES:
		var points := PackedVector3Array()
		for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			if node.name == &"Magazine":
				continue
			var arrays := node.mesh.surface_get_arrays(0)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for i in indices.size():
				var a := node.transform * vertices[indices[i]]
				var b := node.transform * vertices[indices[i + 1 if i % 3 < 2 else i - 2]]
				var steps := maxi(1, ceili(a.distance_to(b) / 0.008))
				for k in steps:
					var p := a.lerp(b, float(k) / steps)
					if p.z >= slice[0] and p.z <= slice[1] and p.y >= slice[2] and p.y <= slice[3]:
						points.append(p)
		shell.add(_hull_of(points), Rig.PARTS.find("Weapon"), Transform3D.IDENTITY, false)
	var magazine := model.find_child("Magazine", true, false) as MeshInstance3D
	shell.add(_hull(magazine.mesh), Rig.PARTS.find("Magazine"), magazine.transform, false)
	model.free()


# Three soft cones per booster, one inside the other. COLOR: r = heat of the layer, g = softness / 4, b = reach.
func _flames() -> void:
	print("flames")
	var merge := Merge.new()
	for side: String in ["L", "R"]:
		for layer: Array in [[2.0, 1.0, 0.0, 2.6], [1.15, 0.72, 0.5, 1.8], [0.62, 0.42, 1.0, 1.4]]:
			var cone := CylinderMesh.new()
			cone.top_radius = 0.032 * layer[0]
			cone.bottom_radius = 0.032 * 0.12
			cone.height = layer[1]
			cone.radial_segments = 16
			cone.rings = 5
			cone.cap_top = false
			cone.cap_bottom = false
			var arrays := cone.get_mesh_arrays()
			var colors := PackedColorArray()
			for v: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
				# Alpha runs from the nozzle to the tip.
				colors.append(Color(layer[2], layer[3] / 4.0, layer[1], 0.5 - v.y / layer[1]))
			arrays[Mesh.ARRAY_COLOR] = colors
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			merge.add(mesh, Rig.PARTS.find("Booster" + side), Transform3D(Basis.IDENTITY, Vector3(0, -layer[1] * 0.5, 0)), false)
	_save(merge.build(), "flames.res")


# The back arms' parts as their own view places them, once per copy, with a hull round each for the outline.
func _arms() -> void:
	print("arms")
	var model := _open(ProjectSettings.globalize_path(ModelSet.ARMS_PLATED if _plated else ARMS))
	var skin := Merge.new()
	var shell := Merge.new()
	var part := 0
	for side in 2:
		for label: String in Rig.ARM_PARTS:
			var source := model.find_child(label.rstrip("012"), true, false) as MeshInstance3D
			skin.add(source.mesh, part, Transform3D.IDENTITY, true)
			shell.add(_hull(source.mesh), part, Transform3D.IDENTITY, false)
			part += 1
	_save(skin.build(), "arms.res")
	_save(shell.build(false), "arms_shell.res")
	model.free()


# Convex hull of the points furthest out in 26 directions, with soft normals.
func _hull(mesh: Mesh) -> ArrayMesh:
	return _hull_of(mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])


func _hull_of(cloud: PackedVector3Array) -> ArrayMesh:
	var points := PackedVector3Array()
	for x in range(-1, 2):
		for y in range(-1, 2):
			for z in range(-1, 2):
				var way := Vector3(x, y, z).normalized()
				if way.is_zero_approx():
					continue
				var best := cloud[0]
				for point in cloud:
					if point.dot(way) > best.dot(way) + 1e-6:
						best = point
				var fresh := true
				for point in points:
					fresh = fresh and point.distance_to(best) > 0.004
				if fresh:
					points.append(best)
	var middle := Vector3.ZERO
	for point in points:
		middle += point / points.size()
	var normals := PackedVector3Array()
	normals.resize(points.size())
	var indices := PackedInt32Array()
	for a in points.size():
		for b in range(a + 1, points.size()):
			for c in range(b + 1, points.size()):
				var n := (points[b] - points[a]).cross(points[c] - points[a])
				if n.length() < 1e-9:
					continue
				var area := n.length()
				n = n.normalized()
				if n.dot(points[a] - middle) < 0.0:
					n = -n
				var outer := true
				for point in points:
					if n.dot(point - points[a]) > 1e-5:
						outer = false
						break
				if not outer:
					continue
				indices.append_array([a, b, c] if (points[b] - points[a]).cross(points[c] - points[a]).dot(n) < 0.0 else [a, c, b])
				for i: int in [a, b, c]:
					normals[i] += n * area
	for i in normals.size():
		normals[i] = normals[i].normalized() if normals[i].length() > 1e-9 else (points[i] - middle).normalized()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out
