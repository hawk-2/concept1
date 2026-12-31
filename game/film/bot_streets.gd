extends RefCounted
## A shared route graph, sampled from the layout's pedestrian lanes.

const Tuning = preload("res://core/tuning.gd")
const BODY_CLEARANCE := Tuning.BODY_RADIUS + 0.1

const POST_STEP := 2.5

## Places to stand off the ground, and how many of eight sides each has something to crouch behind.
var posts := PackedVector3Array()
var cover := PackedInt32Array()
## Share of roof-to-street lines longer than 20 m that are clear: how much of a sniper's map it is.
var open_sight := 0.3

var _graph := AStar3D.new()
var _points := PackedVector3Array()
var _query := PhysicsRayQueryParameters3D.new()


func _init(layout: Script, space: PhysicsDirectSpaceState3D) -> void:
	_query.collision_mask = Tuning.LEVEL_MASK
	var stride: float = layout.CELL * 0.32
	for lane: Array in layout.LANES:
		var start: Vector2 = lane[0]
		var end: Vector2 = lane[1]
		var steps := ceili(start.distance_to(end) / stride)
		for i in steps + 1:
			var at := start.lerp(end, float(i) / steps)
			var point := Vector3(at.x, 0.0, at.y)
			if _blocked(space, point + Vector3.UP * 0.25, point + Vector3.UP * Tuning.STAND_HEIGHT):
				continue
			var id := _points.size()
			var under_cover := _blocked(space, point + Vector3.UP * Tuning.STAND_HEIGHT,
				point + Vector3.UP * Tuning.STAND_HEIGHT * 4.0)
			_graph.add_point(id, point, 1.0 if under_cover else 2.6)
			for j in id:
				var other := _points[j]
				var d := point.distance_squared_to(other)
				if d > 0.01 and d <= stride * stride * 1.65 and _passable(space, point, other):
					_graph.connect_points(id, j)
				elif d <= 0.01:
					_graph.connect_points(id, j)
			_points.append(point)
	_find_posts(layout, space)
	var clear := 0
	var lines := 0
	for i in 400:
		var from := posts[i * 7 % posts.size()] + Vector3.UP * Tuning.STAND_EYE
		var to := _points[i * 13 % _points.size()] + Vector3.UP
		if from.distance_squared_to(to) > 400.0:
			lines += 1
			clear += int(not _blocked(space, from, to))
	open_sight = float(clear) / maxi(lines, 1)


# Sampled once from the rays a body would feel, plus every marked landing deck.
func _find_posts(layout: Script, space: PhysicsDirectSpaceState3D) -> void:
	var bound: float = layout.BOUND - 1.0
	var at := -bound
	var spots := PackedVector3Array()
	while at <= bound:
		var across := -bound
		while across <= bound:
			spots.append(Vector3(at, 13.4, across))
			across += POST_STEP
		at += POST_STEP
	for part: Array in layout.perch_parts():
		if String(part[0]).begins_with("Perch"):
			var deck: AABB = part[1]
			spots.append(Vector3(deck.get_center().x, deck.end.y + 0.6, deck.get_center().z))
	var inside := PhysicsPointQueryParameters3D.new()
	inside.collision_mask = Tuning.LEVEL_MASK
	for spot in spots:
		_query.from = spot
		_query.to = Vector3(spot.x, 2.6, spot.z)
		var hit := space.intersect_ray(_query)
		if hit.is_empty() or (hit["normal"] as Vector3).y < 0.9:
			continue
		var feet: Vector3 = hit["position"]
		inside.position = feet + Vector3.UP * 0.9
		if feet.y > 12.2 or not space.intersect_point(inside, 1).is_empty() \
				or _blocked(space, feet + Vector3.UP * 0.1, feet + Vector3.UP * 2.0):
			continue
		var footed := true
		for way: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
			var near := feet + way * 0.6
			footed = footed and _blocked(space, near + Vector3.UP * 0.4, near + Vector3.DOWN * 0.3)
		if not footed:
			continue
		var walls := 0
		var chest := feet + Vector3.UP * 0.7
		for i in 8:
			walls += int(_blocked(space, chest, chest + Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 8.0) * 3.5))
		posts.append(feet)
		cover.append(walls)


func path(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> PackedVector3Array:
	var start := _entrance(space, from)
	var end := _graph.get_closest_point(Vector3(to.x, 0.0, to.z))
	if start < 0 or end < 0:
		return PackedVector3Array()
	return _graph.get_point_path(start, end, true)


func _entrance(space: PhysicsDirectSpaceState3D, feet: Vector3) -> int:
	var best := INF
	var entry := -1
	for i in _points.size():
		var at := _points[i]
		at.y = feet.y
		var d := feet.distance_squared_to(at)
		if d < best and _passable(space, feet, at):
			best = d
			entry = i
	return entry


func _passable(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> bool:
	var right := (to - from).normalized().cross(Vector3.UP) * BODY_CLEARANCE
	var chest := Vector3.UP * 0.9
	return not _blocked(space, from + chest + right, to + chest + right) \
		and not _blocked(space, from + chest - right, to + chest - right)


func _blocked(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> bool:
	_query.from = from
	_query.to = to
	return not space.intersect_ray(_query).is_empty()
