extends Node
## Arena checks from docs/CONTRACTS.md and GAME_DESIGN.md "Arena rules work".
## Run: godot --headless --path game res://tests/arena_test.tscn

const ARENA := preload("res://arena/arena.tscn")
const ArenaScript := preload("res://arena/arena.gd")
const RuinLayout := preload("res://arena/maps/ruin_layout.gd")
const CyberLayout := preload("res://arena/maps/cyber_layout.gd")
const Tuning := preload("res://core/tuning.gd")
const RuinLook := preload("res://arena/looks/ruin/ruin_look.gd")
const CyberLook := preload("res://arena/looks/cyber/cyber_look.gd")
const RuinStructures := preload("res://arena/looks/ruin/facade/structures.gd")
const CyberPlates := preload("res://arena/looks/cyber/plates.gd")
const SPEED := 19.5
const RADIUS := 0.35
const TOL := 0.05
const STAND := 1.6 # least flat top to stand on, each way
const REACH := 25 # metres of flight on part of a tank
const BANDS: Array[float] = [2.0, 5.0, 8.5] # floors of the low, middle and high landings
const EYE_BANDS: Array[Vector2] = [Vector2(1.35, 1.85), Vector2(0.65, 0.95)]

var _fails := 0
var _arena: Node3D


func _ready() -> void:
	await _test_map("Ruin", RuinLayout)
	await _test_map("Cyber", CyberLayout)
	print("RESULT: %s (%d failed)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func _test_map(label: String, layout: Script) -> void:
	print("ARENA ", label)
	_arena = ARENA.instantiate()
	_arena.layout = layout
	add_child(_arena)
	await get_tree().physics_frame
	await get_tree().physics_frame

	_test_buildings()
	_test_spawns()
	_test_center_blocks_sightline()
	_test_spawn_exits()
	_test_boundary()
	_test_street_lanes()
	_test_landmarks()
	_test_roof_lips()
	_test_perches()
	_test_landing_reach()
	await _test_perch_lanes()
	await _test_drop()
	await _test_fast_bodies()
	if layout == CyberLayout:
		await _test_cyber_transfers()
	_test_eye_heights()
	await _test_shot_boxes()
	_arena.queue_free()
	await _arena.tree_exited



## What stops a shot must be what is seen. Dresses the map, so it runs after the other checks.
func _test_shot_boxes() -> void:
	var cyber: bool = _arena.layout == CyberLayout
	(CyberLook if cyber else RuinLook).new().apply(_arena)
	await get_tree().physics_frame

	# Each prop, structure part and perch against its own drawing.
	var drawn_parts := {}
	var layout: Script = _arena.layout
	var parts: Array = layout.perch_parts()
	for r in range(1, layout.ROW_NAMES.size() + 1):
		for c in range(1, layout.COLUMNS + 1):
			parts.append_array(layout.parts_at(Vector2i(c, r)))
	for part: Array in parts:
		var painter: RefCounted = CyberPlates.new() if cyber else RuinStructures.new()
		drawn_parts[part[0]] = (painter.build_boxes([part]) as Mesh).get_aabb()
	for i: int in layout.ROOF_PROPS.size():
		var visual := _arena.get_node("RuinLook/City/RoofProp%d" % i) as MeshInstance3D
		drawn_parts["RoofProp%d" % i] = visual.transform * visual.mesh.get_aabb()
	var proud: Array[String] = []
	for label: String in drawn_parts:
		var body := _arena.get_node("Level/" + label) as StaticBody3D
		var size := _box_of(body)
		# Structure parts are compared unturned, about their place in the lot.
		var at := body.position
		if body.has_meta("cell"):
			var cell: Vector2i = body.get_meta("cell")
			at -= _arena.cell_center(cell.x, cell.y)
		if not (drawn_parts[label] as AABB).grow(TOL).encloses(AABB(at - size * 0.5, size)):
			proud.append(label)
	_check("every prop, structure and perch box is inside its drawing plus 5 cm",
		proud.is_empty() and not drawn_parts.is_empty(), "%d boxes %s" % [drawn_parts.size(), ", ".join(proud)])
	_test_shot_sightlines()


## From every 0.5 m of every flat top, eye 1.6 m up, to four heights on the practice target:
## a ray the drawn triangles leave clear must not go more than 5 cm into a collision box.
func _test_shot_sightlines() -> void:
	var faces := PackedVector3Array()
	for visual: MeshInstance3D in _arena.find_children("*", "MeshInstance3D", true, false):
		if visual.mesh == null or not visual.is_visible_in_tree() \
				or visual.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY \
				or visual.get_parent().is_in_group("boundary"):
			continue
		faces.append_array(visual.global_transform * visual.mesh.get_faces())
	var drawn := TriangleMesh.new()
	drawn.create_from_faces(faces)

	var space := _arena.get_world_3d().direct_space_state
	var near := PhysicsShapeQueryParameters3D.new()
	var ball := SphereShape3D.new()
	ball.radius = 0.06
	near.shape = ball
	near.collision_mask = 1
	var target: Vector3 = _arena.get_target_transform().origin
	var rays := 0
	var eaten := {}
	for body: StaticBody3D in _arena.get_node("Level").find_children("*", "StaticBody3D", false, false):
		if body.collision_layer != 1 or body.is_in_group("ground") or body.global_basis.y.y < 0.999:
			continue
		var size := _box_of(body)
		for i in int(size.x / 0.5):
			for j in int(size.z / 0.5):
				var top := body.global_transform * Vector3((i + 0.5) * 0.5 - size.x * 0.5,
					size.y * 0.5, (j + 0.5) * 0.5 - size.z * 0.5)
				var eye := top + Vector3.UP * Tuning.STAND_EYE
				# No standing inside, or right against, another box.
				near.transform = Transform3D(Basis(), eye)
				if not space.intersect_shape(near, 1).is_empty() or _solid(space, top + Vector3.UP * 0.9):
					continue
				for height: float in [0.3, 0.9, 1.45, 1.7]:
					var to := target + Vector3.UP * height
					rays += 1
					var blocker := _eater(drawn, eye, to)
					if blocker != "":
						eaten[blocker] = int(eaten.get(blocker, 0)) + 1
	_check("no shot at the target from a roof is stopped by something not drawn",
		eaten.is_empty() and rays > 0, "%d rays; %s" % [rays, eaten])

	# And between any two places a body can be: the one target grazes few edges.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var spots: Array[Vector3] = []
	while spots.size() < 4000:
		var edge: float = _arena.layout.BOUND - 0.5
		var x := rng.randf_range(-edge, edge)
		var z := rng.randf_range(-edge, edge)
		var ground := _ray(Vector3(x, 29.0, z), Vector3(x, -1.0, z), 1)
		if ground.is_empty():
			continue
		near.transform = Transform3D(Basis(), (ground.position as Vector3) + Vector3.UP * rng.randf_range(0.2, 1.7))
		if space.intersect_shape(near, 1).is_empty():
			spots.append(near.transform.origin)
	var between := {}
	for i in 150000:
		var blocker := _eater(drawn, spots[rng.randi() % spots.size()], spots[rng.randi() % spots.size()])
		if blocker != "":
			between[blocker] = int(between.get(blocker, 0)) + 1
	_check("no shot between two standing places is stopped by something not drawn", between.is_empty(), str(between))


## The body that stops a ray the drawing leaves clear, more than 5 cm inside its box; "" if none.
func _eater(drawn: TriangleMesh, from: Vector3, to: Vector3) -> String:
	var hit := _ray(from, to, 1)
	if hit.is_empty() or not drawn.intersect_segment(from, to).is_empty():
		return ""
	var blocker := hit.collider as StaticBody3D
	var core := _box_of(blocker) - Vector3.ONE * TOL * 2.0
	var deep: bool = AABB(-core * 0.5, core).intersects_segment(blocker.to_local(from), blocker.to_local(to)) != null
	return str(blocker.name) if deep else ""


## Nothing a player can stand beside may top out near the eye, where they look along it and
## see clear while the shot grazes it: not 1.35 to 1.85 m above their feet, nor 0.65 to 0.95 crouched.
func _test_eye_heights() -> void:
	var space := _arena.get_world_3d().direct_space_state
	var room := PhysicsShapeQueryParameters3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = Tuning.BODY_RADIUS
	capsule.height = Tuning.CROUCH_HEIGHT
	room.shape = capsule
	room.collision_mask = 1
	var bad := {}
	var pieces := 0
	for body: StaticBody3D in _arena.get_node("Level").find_children("*", "StaticBody3D", false, false):
		if not (body.is_in_group("structure") or body.is_in_group("cover") or body.is_in_group("perch")):
			continue
		pieces += 1
		for top: Vector3 in _open_tops(space, body):
			for band: Vector2 in EYE_BANDS:
				for reach: float in [0.45, 0.8]:
					for turn in 8:
						var out := Vector3(reach, 0.0, 0.0).rotated(Vector3.UP, turn * PI / 4.0)
						var from := top + out + Vector3.DOWN * (band.x + 0.001)
						var down := _ray(from, from + Vector3.DOWN * (band.y - band.x), 1)
						if down.is_empty() or (down.normal as Vector3).y < 0.99:
							continue
						var feet: Vector3 = down.position
						room.transform = Transform3D(Basis(), feet + Vector3.UP * (capsule.height * 0.5 + 0.02))
						if not space.intersect_shape(room, 1).is_empty():
							continue
						var key := "%s over %s" % [body.name, (down.collider as Node).name]
						bad[key] = snappedf(top.y - feet.y, 0.01)
	_check("no piece tops out at standing or crouched eye height beside a place to stand",
		bad.is_empty() and pieces > 0, "%d pieces; %s" % [pieces, bad])


## Points of a body's top face with nothing on them. A pitched box counts by its high edge.
func _open_tops(space: PhysicsDirectSpaceState3D, body: StaticBody3D) -> Array[Vector3]:
	var half := _box_of(body) * 0.5
	var found: Array[Vector3] = []
	var nx := ceili(half.x * 2.0 / 0.25) + 1
	var nz := ceili(half.z * 2.0 / 0.25) + 1
	var high := -INF
	for i in nx:
		for j in nz:
			var at := body.global_transform * Vector3(lerpf(-half.x, half.x, i / float(nx - 1)) * 0.998,
				half.y, lerpf(-half.z, half.z, j / float(nz - 1)) * 0.998)
			high = maxf(high, at.y)
			# Buried, or filling under a slab, is not a top.
			if not _solid(space, at + Vector3.UP * 0.03) and _ray(at + Vector3.UP * 0.01, at + Vector3.UP * 0.3, 1).is_empty():
				found.append(at)
	return found.filter(func(at: Vector3) -> bool: return at.y > high - 0.02)


func _check(what: String, ok: bool, detail: String = "") -> void:
	print("%s %s%s" % ["PASS" if ok else "FAIL", what, (": " + detail) if detail != "" else ""])
	if not ok:
		_fails += 1


func _box_of(body: StaticBody3D) -> Vector3:
	var shape := (body.get_child(0) as CollisionShape3D).shape as BoxShape3D
	return shape.size if shape != null else Vector3.ZERO


func _test_buildings() -> void:
	var primaries := {}
	var parts := {}
	for building: StaticBody3D in get_tree().get_nodes_in_group("building"):
		primaries[building.get_meta("cell")] = building
	for part: StaticBody3D in get_tree().get_nodes_in_group("structure"):
		parts[[part.get_meta("cell"), part.get_meta("part")]] = part
	var expected_count := 0
	var expected_parts := 0
	var mismatches: Array[String] = []
	var layout: Script = _arena.layout
	for r in range(1, layout.ROW_NAMES.size() + 1):
		for c in range(1, layout.COLUMNS + 1):
			var cell := Vector2i(c, r)
			var origin: Vector3 = _arena.cell_center(c, r)
			var bounds: AABB = layout.primary_bounds(cell)
			var name: String = _arena.cell_name(c, r)
			if bounds.has_volume():
				expected_count += 1
				var actual_height: float = _arena.building_height(c, r)
				if not _matches_box(primaries.get(cell), origin, bounds, Vector3.ZERO) or not is_equal_approx(actual_height, bounds.end.y):
					mismatches.append(name)
			elif primaries.has(cell):
				mismatches.append(name + " should be open")
			for part: Array in layout.parts_at(cell):
				expected_parts += 1
				if not _matches_box(parts.get([cell, part[0]]), origin, part[1], ArenaScript.part_rotation(part)):
					mismatches.append(part[0])
	_check("one primary collision body per occupied lot", primaries.size() == expected_count, str(expected_count))
	_check("primary and supplemental boxes match the layout", mismatches.is_empty() and parts.size() == expected_parts, ", ".join(mismatches))
	var outside: Array[String] = []
	for body: StaticBody3D in primaries.values() + parts.values():
		var size: Vector3 = _box_of(body)
		var bounds := body.transform * AABB(-size * 0.5, size)
		var edge: float = layout.BOUND - 2.0
		var inside_x := bounds.position.x >= -edge - TOL and bounds.end.x <= edge + TOL
		var inside_z := bounds.position.z >= -edge - TOL and bounds.end.z <= edge + TOL
		# A ramp's pitched plate starts under the floor.
		var low := -TOL if body.global_basis.y.y > 0.999 else -2.0
		var inside_y: bool = bounds.position.y >= low and bounds.end.y <= layout.CEILING + TOL
		if not (inside_x and inside_z and inside_y):
			outside.append(str(body.name))
	for perch: StaticBody3D in get_tree().get_nodes_in_group("perch"):
		var half := _box_of(perch) * 0.5
		var span := perch.transform * AABB(-half, half * 2.0)
		var edge: float = layout.BOUND - 2.0
		if maxf(absf(span.position.x), absf(span.end.x)) > edge + TOL or maxf(absf(span.position.z), absf(span.end.z)) > edge + TOL:
			outside.append(str(perch.name))
	_check("building geometry fits inside the playable envelope", outside.is_empty(), ", ".join(outside))


func _matches_box(body: StaticBody3D, origin: Vector3, bounds: AABB, rotation: Vector3) -> bool:
	return (
		body != null
		and _box_of(body).is_equal_approx(bounds.size)
		and body.position.is_equal_approx(origin + bounds.get_center())
		and body.rotation.is_equal_approx(rotation)
	)



func _test_spawns() -> void:
	var layout: Script = _arena.layout
	for slot in range(2):
		var xform: Transform3D = _arena.get_spawn_transform(slot)
		var want := Basis.looking_at(layout.SPAWN_DIRECTIONS[slot], Vector3.UP)
		_check("spawn %d feet and facing match the layout" % slot,
			xform.origin.is_equal_approx(layout.SPAWNS[slot]) and xform.basis.z.is_equal_approx(want.z), str(xform.origin))
		var feet: Vector3 = xform.origin
		var hit := _ray(feet + Vector3(0.0, 0.5, 0.0), feet + Vector3(0.0, -0.5, 0.0), 1)
		var cell: Vector2i = (hit.get("collider") as StaticBody3D).get_meta("cell") if not hit.is_empty() else Vector2i.ZERO
		_check("spawn %d stands on a building roof" % slot, cell == _spawn_cell(slot), str(cell))
	var target: Vector3 = _arena.get_target_transform().origin
	_check("target spot is on a solid roof", not _ray(target + Vector3.UP, target + Vector3.DOWN, 1).is_empty(), str(target))


func _spawn_cell(slot: int) -> Vector2i:
	var at: Vector3 = _arena.layout.SPAWNS[slot] / _arena.layout.CELL
	return Vector2i(roundi(at.x) + 3, roundi(at.z) + 3)


## No point of one spawn's body sees the other's, and on the cyber map no straight
## flight joins them, at any height the jetpack can reach.
func _test_center_blocks_sightline() -> void:
	var seen: Array[String] = []
	var a: Vector3 = _arena.get_spawn_transform(0).origin
	var b: Vector3 = _arena.get_spawn_transform(1).origin
	for from: float in [0.8, 1.6, 1.9]:
		for to: float in [0.1, 0.9, 1.7]:
			if _ray(a + Vector3.UP * from, b + Vector3.UP * to, 1).is_empty():
				seen.append("%.1f to %.1f" % [from, to])
	_check("no line of sight between the spawns", seen.is_empty(), ", ".join(seen))
	var layout: Script = _arena.layout
	if layout != CyberLayout:
		return
	var open: Array[float] = []
	var y := a.y + 0.9
	while y <= layout.JET_CEILING:
		if _ray(Vector3(a.x, y, a.z), Vector3(b.x, y, b.z), 1).is_empty():
			open.append(y)
		y += 0.5
	_check("no level flight straight from spawn to spawn", open.is_empty(), str(open))
	var apart := a.distance_to(b)
	_check("spawns are 60 m apart, more than one tank",
		apart >= 60.0 and apart > Tuning.FLIGHT_SPEED * Tuning.FLIGHT_FUEL_TIME, "%.1f m" % apart)


func _test_spawn_exits() -> void:
	for slot in 2:
		var cell := _spawn_cell(slot)
		var spawn := [cell.x, cell.y, slot]
		var open := 0
		var names := []
		for d in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
			if _arena.is_edge_open(spawn[0], spawn[1], d):
				open += 1
				names.append(str(d))
		_check("spawn %d roof (%s) has at least two open edges" % [spawn[2], _arena.cell_name(spawn[0], spawn[1])],
			open >= 2, "%d open: %s" % [open, ", ".join(names)])


func _test_boundary() -> void:
	var boundary := get_tree().get_nodes_in_group("boundary")
	var ok := boundary.size() == 5
	var detail := "%d boundary nodes" % boundary.size()
	var ok_layer := true
	for b in boundary:
		if b is CollisionObject3D and (b as CollisionObject3D).collision_layer != 2:
			ok_layer = false
	_check("five boundary nodes (4 walls + ceiling)", ok, detail)
	_check("boundary nodes are on layer 2 only", ok_layer and ok)
	var half: float = _arena.layout.BOUND
	var top: float = _arena.layout.CEILING
	var probes := {
		"west": Vector3(-half - 0.5, 15.0, 0.0), "east": Vector3(half + 0.5, 15.0, 0.0),
		"north": Vector3(0.0, 15.0, -half - 0.5), "south": Vector3(0.0, 15.0, half + 0.5),
		"ceiling": Vector3(0.0, top + 0.5, 0.0),
	}
	for side in probes:
		var p: Vector3 = probes[side]
		var on_l2 := _point(p, 2)
		var on_l1 := _point(p, 1)
		var all_boundary := true
		for hit in on_l2:
			if not hit.is_in_group("boundary"):
				all_boundary = false
		_check("boundary present on the %s (layer 2, not layer 1)" % side,
			not on_l2.is_empty() and all_boundary and on_l1.is_empty(),
			"%d layer-2 hits, %d layer-1 hits" % [on_l2.size(), on_l1.size()])
	# A ray up from just below the ceiling must stop on its underside.
	var off := Vector3(half - 1.0, 0.0, half - 1.0)
	var up := _ray(off + Vector3.UP * (top - 1.0), off + Vector3.UP * (top + 1.0), 3)
	_check("ceiling underside is at its height", not up.is_empty() and is_equal_approx((up.position as Vector3).y, top),
		str(up.get("position")))
	for out: Vector3 in [Vector3.RIGHT, Vector3.BACK]:
		var hit := _ray(out * (half - 1.0) + Vector3.UP * 15.0, out * (half + 1.0) + Vector3.UP * 15.0, 3)
		_check("perimeter wall inner face at the bound",
			not hit.is_empty() and absf((hit.position as Vector3).dot(out) - half) < TOL, str(hit.get("position")))
	var wall_mat: Material = load("res://arena/blue_barrier.tres")
	var ok_mat := true
	var ok_faint := true
	for b in boundary:
		var mesh := b.get_child(1) as MeshInstance3D
		if mesh == null or (mesh.mesh as BoxMesh).material == null:
			ok_mat = false
			continue
		var mat: Material = (mesh.mesh as BoxMesh).material
		if b.name == "Ceiling":
			var std := mat as StandardMaterial3D
			if std == null or std.albedo_color.a > 0.2:
				ok_faint = false
		elif mat != wall_mat:
			ok_mat = false
	_check("four walls use the blue barrier material", ok_mat)
	_check("ceiling is faint (alpha <= 0.2)", ok_faint)


func _test_street_lanes() -> void:
	var blocked: Array[String] = []
	for segment: Array in _arena.layout.LANES:
		var a: Vector2 = segment[0]
		var b: Vector2 = segment[1]
		var center := (a + b) * 0.5
		var length := (b - a).abs()
		var size := Vector3(length.x if length.x > 0 else 3.98, 1.8, length.y if length.y > 0 else 3.98)
		var solids := _solids_in(size, Vector3(center.x, 1.0, center.y))
		if not solids.is_empty():
			blocked.append("%s to %s (%s)" % [a, b, ", ".join(solids)])
	var edge: float = _arena.layout.BOUND - 1.0
	for side: float in [-edge, edge]:
		blocked.append_array(_solids_in(Vector3(1.6, 1.8, edge * 2.0), Vector3(side, 1.0, 0.0)))
		blocked.append_array(_solids_in(Vector3(edge * 2.0, 1.8, 1.6), Vector3(0.0, 1.0, side)))
	_check("4 m street corridors and perimeter paths are clear", blocked.is_empty(), ", ".join(blocked))


func _solids_in(size: Vector3, center: Vector3) -> Array[String]:
	var query := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = size
	query.shape = box
	query.transform = Transform3D(Basis(), center)
	query.collision_mask = 3
	var found: Array[String] = []
	for hit in _arena.get_world_3d().direct_space_state.intersect_shape(query, 32):
		found.append(str(hit.collider.name))
	return found



func _test_landmarks() -> void:
	var ok := true
	var detail := ""
	for b in get_tree().get_nodes_in_group("building"):
		var cell: Vector2i = b.get_meta("cell")
		var label := b.get_node_or_null("CellName") as Label3D
		var roof := b.get_node_or_null("Roof") as MeshInstance3D
		var want: String = _arena.cell_name(cell.x, cell.y)
		if label == null or label.text != want or label.font_size < 96:
			ok = false
			detail += " %s label;" % want
		var want_color: Color = _arena.LEVEL_COLORS.get(_arena.building_height(cell.x, cell.y), _arena.PROP_COLOR)
		var material := ((roof.mesh as BoxMesh).material as StandardMaterial3D) if roof != null else null
		if material == null or not material.albedo_color.is_equal_approx(want_color.darkened(0.3)) or material.specular_mode != BaseMaterial3D.SPECULAR_DISABLED:
			ok = false
			detail += " %s tint;" % want
		var tint_differs := false
		var others := [3.0, 6.0, 9.0, 12.0]
		others.erase(_arena.building_height(cell.x, cell.y))
		for other in others:
			if (_arena.LEVEL_COLORS[other] as Color).is_equal_approx(want_color):
				tint_differs = true
		if tint_differs:
			ok = false
			detail += " %s tint shared;" % want
	for marker in get_tree().get_nodes_in_group("spawn_marker"):
		var slot: int = marker.get_meta("slot")
		if not marker.position.is_equal_approx(_arena.get_spawn_transform(slot).origin + Vector3(0.0, 0.06, 0.0)):
			ok = false
			detail += " marker %d;" % slot
	_check("every roof has a large cell-name label and a height tint", ok, detail)
	_check("two spawn markers at the spawn feet", get_tree().get_nodes_in_group("spawn_marker").size() == 2)


## Behind every roof edge a climber can come over there is 1.2 m of clear roof,
## unless the face carries straight on upwards. Layouts name the exceptions.
func _test_roof_lips() -> void:
	var space := (_arena as Node3D).get_world_3d().direct_space_state
	var strip := BoxShape3D.new()
	var blocked := {}
	for body in _arena.get_node("Level").find_children("*", "StaticBody3D", false, false):
		if body.collision_layer != 1 or body.is_in_group("ground") or _listed(body.name):
			continue
		var size: Vector3 = _box_of(body)
		var frame: Transform3D = body.global_transform
		if frame.basis.y.y < 0.999 or minf(size.x, size.z) < 0.5:
			continue
		for out: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
			var along := Vector3.UP.cross(out)
			var reach := size.dot(out.abs()) * 0.5
			var width := size.dot(along.abs())
			for i in ceili(width / 0.4):
				var offset := -width * 0.5 + (i + 0.5) * width / ceili(width / 0.4)
				var lip := Vector3(0, size.y * 0.5, 0) + out * reach + along * offset
				# Only real edges: open just outside and above, and not a ledge inside another box.
				if _solid(space, frame * (lip + out * 0.1 + Vector3(0, -0.1, 0))) \
						or _solid(space, frame * (lip - out * 0.05 + Vector3(0, 0.15, 0))):
					continue
				strip.size = Vector3(0.02, 1.6, 0.02)
				var query := PhysicsShapeQueryParameters3D.new()
				query.shape = strip
				query.collision_mask = 1
				for step in 11:
					var inward := 0.1 + step * 0.1
					query.transform = frame * Transform3D(Basis(), lip - out * inward + Vector3(0, 0.95, 0))
					for found: Dictionary in space.intersect_shape(query, 4):
						var other := found.collider as Node
						if other != body and not _listed(other.name):
							blocked["%s behind the lip of %s" % [other.name, body.name]] = true
	_check("every reachable roof has 1.2 m of clear landing behind its lip",
		blocked.is_empty(), ", ".join(blocked.keys()))


## Middles of every 1.6 m square on a body's flat top with room for a standing body.
func _stands(body: StaticBody3D) -> Array[Vector3]:
	var found: Array[Vector3] = []
	var size := _box_of(body)
	if not body.global_basis.y.is_equal_approx(Vector3.UP) or minf(size.x, size.z) < STAND - TOL:
		return found
	var space := _arena.get_world_3d().direct_space_state
	var room := BoxShape3D.new()
	room.size = Vector3(STAND - TOL, 1.85, STAND - TOL)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = room
	query.collision_mask = 3
	var nx := floori((size.x - STAND + TOL) / 0.4) + 1
	var nz := floori((size.z - STAND + TOL) / 0.4) + 1
	for i in nx:
		for j in nz:
			var at := Vector3((i - (nx - 1) * 0.5) * 0.4, size.y * 0.5, (j - (nz - 1) * 0.5) * 0.4)
			var top := body.global_transform * at
			query.transform = Transform3D(body.global_basis, top + Vector3.UP * (room.size.y * 0.5 + 0.03))
			if space.intersect_shape(query, 1).is_empty():
				found.append(top)
	return found


func _test_perches() -> void:
	var layout: Script = _arena.layout
	var bad: Array[String] = []
	var names := {}
	for part: Array in layout.perch_parts():
		var body := _arena.get_node_or_null("Level/" + str(part[0])) as StaticBody3D
		if not _matches_box(body, Vector3.ZERO, part[1], Vector3.ZERO):
			bad.append("%s missing" % part[0])
		elif str(part[0]).begins_with("Perch"):
			names[part[0]] = true
			var top: float = (part[1] as AABB).end.y
			if _stands(body).is_empty():
				bad.append("%s has no 1.6 m square to stand on" % part[0])
			# Thrust fades over the last metres under the ceiling.
			if top > layout.JET_CEILING - Tuning.FLIGHT_CEILING_FADE + TOL:
				bad.append("%s top %.2f is too near the jet ceiling" % [part[0], top])
	for perch: Array in layout.PERCHES:
		if not names.has("Perch" + str(perch[0])):
			bad.append("%s not built" % perch[0])
	_check("every listed perch is solid, standable and under the jet ceiling",
		bad.is_empty() and not names.is_empty(), "%d perches %s" % [names.size(), ", ".join(bad)])
	if layout == CyberLayout:
		return
	_check("jet ceiling is under the arena ceiling", layout.JET_CEILING < layout.CEILING)


## From the street and from every landing spot there is another spot within REACH m of flight,
## at several heights: from the street all three bands on the ruin and two in the city,
## where cover matters more than perches; two from a spot.
func _test_landing_reach() -> void:
	var layout: Script = _arena.layout
	var spots: Array[Array] = []
	for body in _arena.get_node("Level").find_children("*", "StaticBody3D", false, false):
		if body.collision_layer != 1 or body.is_in_group("ground") or str(body.name).begins_with("Parapet"):
			continue
		for at: Vector3 in _stands(body):
			if at.y >= BANDS[0] and at.y <= layout.JET_CEILING - Tuning.FLIGHT_CEILING_FADE + TOL:
				spots.append([at, body])
	var street: Array[String] = []
	var points := 0
	var edge := int(layout.BOUND) - 1
	var want := 2 if layout == CyberLayout else 3
	for x in range(-edge, edge + 1, 2):
		for z in range(-edge, edge + 1, 2):
			var from := Vector3(x, 0.0, z)
			if _solid(_arena.get_world_3d().direct_space_state, from + Vector3.UP):
				continue
			points += 1
			var bands := _bands_near(spots, from, null)
			if bands.size() < want:
				street.append("(%d, %d) has %s" % [x, z, bands.keys()])
	_check("from every street point landings at %d heights are within %d m" % [want, REACH],
		street.is_empty() and points > 0, "%d points; %d short: %s" % [points, street.size(), ", ".join(street.slice(0, 6))])
	var stranded: Array[String] = []
	for spot: Array in spots:
		var bands := _bands_near(spots, spot[0], spot[1])
		if bands.size() < 2:
			stranded.append("%s has %s" % [spot[1].name, bands.keys()])
	_check("from every roof and perch the next landing is within %d m at two heights or more" % REACH,
		stranded.is_empty() and not spots.is_empty(), "%d spots; %s" % [spots.size(), ", ".join(stranded.slice(0, 6))])


func _bands_near(spots: Array[Array], from: Vector3, own: Object) -> Dictionary:
	var bands := {}
	for spot: Array in spots:
		var at: Vector3 = spot[0]
		if spot[1] != own and from.distance_to(at) <= REACH:
			bands[0 if at.y < BANDS[1] else (1 if at.y < BANDS[2] else 2)] = true
	return bands


## Every straight kick-off from a wall to the facing wall that works on the bare map still works
## with the perches in.
func _test_perch_lanes() -> void:
	var body := _make_body(Vector3(_arena.layout.CELL * 0.5, 22.0, _arena.layout.CELL * 0.5))
	var perches := get_tree().get_nodes_in_group("perch")
	var exclude: Array[RID] = []
	for perch: PhysicsBody3D in perches:
		exclude.append(perch.get_rid())
		body.add_collision_exception_with(perch)
	await get_tree().physics_frame
	var space := _arena.get_world_3d().direct_space_state
	var lanes := 0
	var lost := {}
	var walls := get_tree().get_nodes_in_group("building") + get_tree().get_nodes_in_group("structure")
	for wall: StaticBody3D in walls:
		var size := _box_of(wall)
		for out: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
			var normal := wall.global_basis * out
			if absf(normal.y) > 0.01:
				continue
			var along := Vector3.UP.cross(out)
			var width := size.dot(along.abs())
			for i in floori(width / 0.8):
				for j in floori(size.y):
					var at := out * size.dot(out.abs()) * 0.5 + along * ((i + 0.5) * 0.8 - width * 0.5)
					var from: Vector3 = wall.global_transform * (at + Vector3.UP * (j + 0.6 - size.y * 0.5))
					var start := from + normal * Tuning.WALL_STANDOFF - Vector3.UP * 0.9
					if start.y < 0.0 or _solid(space, from + normal * 0.05):
						continue
					var eye := start + Vector3.UP * 1.6
					var query := PhysicsRayQueryParameters3D.create(eye, eye + normal * Tuning.TRANSFER_REACH, 1, exclude)
					var hit := space.intersect_ray(query)
					if hit.is_empty() or (hit.normal as Vector3).dot(-normal) < 0.98:
						continue
					var finish: Vector3 = hit.position + (hit.normal as Vector3) * Tuning.WALL_STANDOFF - Vector3.UP * 1.6
					var pose := Transform3D(Basis(), start)
					if finish.y < 0.0 or body.test_move(pose, finish - start):
						continue
					lanes += 1
					for perch: PhysicsBody3D in perches:
						body.remove_collision_exception_with(perch)
					var blocked := KinematicCollision3D.new()
					query.exclude = []
					var first := space.intersect_ray(query)
					var who: Object = null
					if body.test_move(pose, finish - start, blocked):
						who = blocked.get_collider()
					elif first.is_empty() or first.rid != hit.rid:
						who = first.get("collider")
					if who != null:
						lost[str(who.name)] = int(lost.get(str(who.name), 0)) + 1
					for perch: PhysicsBody3D in perches:
						body.add_collision_exception_with(perch)
	_check("no perch stands in a wall transfer lane", lost.is_empty() and lanes > 0, "%d lanes; lost %s" % [lanes, lost])
	body.queue_free()


func _listed(body_name: String) -> bool:
	for prefix: String in _arena.layout.UNREACHABLE:
		if body_name.begins_with(prefix):
			return true
	return false


func _solid(space: PhysicsDirectSpaceState3D, at: Vector3) -> bool:
	var query := PhysicsPointQueryParameters3D.new()
	query.position = at
	query.collision_mask = 1
	return not space.intersect_point(query, 1).is_empty()


func _test_drop() -> void:
	var body := _make_body(Vector3(_arena.layout.CELL * 0.5, 22.0, _arena.layout.CELL * 0.5))
	await get_tree().physics_frame
	await get_tree().physics_frame
	var hit := body.move_and_collide(Vector3.DOWN * 40.0)
	body.move_and_collide(Vector3.DOWN * 0.25)
	_check("a capsule dropped in the street lands on the arena floor",
		hit != null and hit.get_collider().is_in_group("ground") and absf(body.position.y) < TOL,
		"feet %.3f" % body.position.y)
	body.queue_free()


func _test_cyber_transfers() -> void:
	var body := _make_body(Vector3(_arena.layout.CELL * 0.5, 22.0, _arena.layout.CELL * 0.5))
	await get_tree().physics_frame
	await get_tree().physics_frame
	for route: Array in CyberLayout.TRANSFERS:
		var wall_a: Vector3 = route[0]
		var wall_b: Vector3 = route[2]
		var normal_a: Vector3 = route[1]
		var normal_b: Vector3 = route[3]
		var start := wall_a + normal_a * Tuning.WALL_STANDOFF - Vector3.UP * 0.9
		var finish := wall_b + normal_b * Tuning.WALL_STANDOFF - Vector3.UP * 0.9
		var eye := start + Vector3.UP * 1.6
		var reach := eye.distance_to(wall_b)
		var target := _ray(eye, wall_b - normal_b * 0.08, 1)
		var clear := not body.test_move(Transform3D(Basis(), start), finish - start)
		var face_matches := (
			not target.is_empty()
			and (target.position as Vector3).distance_to(wall_b) < 0.10
			and (target.normal as Vector3).dot(normal_b) > 0.98
		)
		_check("Cyber transfer reaches the opposite wall at y = %.1f" % wall_a.y,
			reach <= Tuning.TRANSFER_REACH and clear and face_matches, "%.2f m" % reach)
	body.queue_free()
	_test_climbable_sizes()
	await _test_ramps()


## Nothing a claw can reach is thin or fiddly.
func _test_climbable_sizes() -> void:
	var small: Array[String] = []
	for body: StaticBody3D in _arena.get_node("Level").find_children("*", "StaticBody3D", false, false):
		if body.collision_layer != 1 or body.is_in_group("ground"):
			continue
		var size := _box_of(body)
		if minf(size.x, size.z) < 1.5 - TOL or size.y < 1.0 - TOL:
			small.append("%s %s" % [body.name, size])
	_check("every climbable box is 1.5 m each way and 1 m thick", small.is_empty(), ", ".join(small))


## A body walking up each ramp arrives on the block at its head.
func _test_ramps() -> void:
	for ramp: Array in CyberLayout.RAMPS:
		for turn: float in [1.0, -1.0]:
			var foot: Vector3 = ramp[2] * Vector3(turn, 1, turn)
			var walker := _make_body(foot + Vector3(-turn * 1.0, 0.05, 0.0))
			walker.floor_snap_length = 0.3
			for i in 240:
				walker.velocity = Vector3(turn * 5.5, -4.0, 0.0)
				walker.move_and_slide()
				await get_tree().physics_frame
				if (walker.position.x - foot.x) * turn > ramp[3] + 1.0:
					break
			_check("walk up %s%s" % [ramp[1], "" if turn > 0.0 else "South"],
				absf(walker.position.y - float(ramp[4])) < 0.15, str(walker.position))
			walker.queue_free()


func _test_fast_bodies() -> void:
	var cases := {
		"+X into east wall": Vector3.RIGHT,
		"diagonal into the +X/+Z corner": Vector3(1.0, 0.0, 1.0).normalized(),
		"straight up into the ceiling": Vector3.UP,
		"diagonal up into the ceiling": Vector3(1.0, 1.0, 1.0).normalized(),
	}
	for label in cases:
		var dir: Vector3 = cases[label]
		var body := _make_body(Vector3(10.0, 20.0, 10.0))
		await get_tree().physics_frame
		await get_tree().physics_frame
		var start := body.position
		var worst := Vector3.ZERO
		var worst_top := 0.0
		var feet := 100.0
		for i in range(360):
			body.velocity = dir * SPEED
			body.move_and_slide()
			var p := body.position
			worst.x = maxf(worst.x, absf(p.x))
			worst.z = maxf(worst.z, absf(p.z))
			worst_top = maxf(worst_top, p.y + 1.8)
			feet = minf(feet, p.y)
			await get_tree().physics_frame
		body.queue_free()
		var travel := (body.position - start).length()
		var reached := travel > 9.0 if dir.y == 0.0 else body.position.y > 28.0
		var half: float = _arena.layout.BOUND
		var inside := worst.x <= half - RADIUS + TOL and worst.z <= half - RADIUS + TOL \
			and worst_top <= 30.0 + TOL and feet >= -TOL
		_check("fast body (19.5 m/s) stays inside: %s" % label, inside and reached,
			"max |x| %.2f, max |z| %.2f, top %.2f, feet %.2f, reached %s" % [worst.x, worst.z, worst_top, feet, reached])
		await get_tree().physics_frame


func _make_body(pos: Vector3) -> CharacterBody3D:
	var body := CharacterBody3D.new()
	body.collision_layer = 4
	body.collision_mask = 3
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = RADIUS
	cap.height = 1.8
	cs.shape = cap
	cs.position = Vector3(0.0, 0.9, 0.0)
	body.add_child(cs)
	body.position = pos
	add_child(body)
	return body


func _ray(from: Vector3, to: Vector3, mask: int) -> Dictionary:
	return get_viewport().get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(from, to, mask))


func _point(p: Vector3, mask: int) -> Array[Node]:
	var q := PhysicsPointQueryParameters3D.new()
	q.position = p
	q.collision_mask = mask
	var found: Array[Node] = []
	for hit in get_viewport().get_world_3d().direct_space_state.intersect_point(q, 8):
		found.append(hit["collider"] as Node)
	return found
