extends RefCounted
## The two cameras that show the whole fight: a side-on overview that keeps both bots in frame, and a
## top-down map with pan and zoom. Each returns [eye, target, fov] and sets `up` for the look.

const EYE_OVER_ROOFS := 4.0
const ELEVATIONS: Array[float] = [0.5, 0.8, 1.05, 1.3]
const SWINGS: Array[float] = [0.0, 0.6, -0.6, PI, PI + 0.6, PI - 0.6]
const RETHINK := 0.4 # seconds between looks for a better side
const TOP_FOV := 45.0
const JUMP := 10.0 # metres the middle of the fight may move in one frame before the camera cuts

var bound := 50.0
var roof := 0.0 # the tallest thing in the map; the overview eye stays above it
var pan := Vector2.ZERO
var zoom := 1.0

var _mid := Vector3.ZERO
var _axis := 0.0 # azimuth square to the line between the bots
var _azimuth := 0.0
var _elevation := 0.8
var _distance := 30.0
var _want_azimuth := 0.0
var _want_elevation := 0.8
var _wait := 0.0
var _next_azimuth := 0.0
var _next_elevation := 0.8
var _query := PhysicsRayQueryParameters3D.new()


func setup(arena: Node, map_bound: float) -> void:
	bound = map_bound
	roof = 0.0
	for body: Node in arena.find_children("*", "StaticBody3D", true, false):
		if (body as StaticBody3D).collision_layer & 1 == 0:
			continue
		for shape: Node in body.get_children():
			var made := shape as CollisionShape3D
			if made != null and made.shape is BoxShape3D:
				roof = maxf(roof, made.global_position.y + (made.shape as BoxShape3D).size.y * 0.5)


## a and b are the feet of the two bots. fresh cuts straight to the answer.
func overview(a: Vector3, b: Vector3, delta: float, fresh: bool, aspect: float, space: PhysicsDirectSpaceState3D) -> Array:
	var mid := (a + b) * 0.5 + Vector3.UP
	var line := Vector2(b.x - a.x, b.z - a.z)
	# The azimuth of a horizontal offset is atan2(x, z); square to the line is a quarter turn on.
	if line.length() > 2.0:
		_axis = atan2(line.x, line.y) + PI * 0.5
	var distance := 18.0 + 0.9 * a.distance_to(b)
	# A new life jumps across the map: cut to it, so neither bot is ever out of the picture.
	fresh = fresh or mid.distance_to(_mid) > JUMP
	_wait -= delta
	if fresh or _wait <= 0.0:
		_wait = RETHINK
		_choose(a + Vector3.UP, b + Vector3.UP, mid, distance, fresh, space)
	var blend := 1.0 if fresh else 1.0 - exp(-1.8 * delta)
	_azimuth = lerp_angle(_azimuth, _want_azimuth, blend)
	_elevation = lerpf(_elevation, _want_elevation, blend)
	_distance = lerpf(_distance, distance, blend)
	_mid = _mid.lerp(mid, 1.0 if fresh else 1.0 - exp(-4.0 * delta))
	var eye := _place(_mid, _azimuth, _elevation, _distance)
	return [eye, _mid, _fit(eye, _mid, a, b, aspect)]


## The place on the circle, held inside the walls and above every roof.
func _place(mid: Vector3, azimuth: float, elevation: float, distance: float) -> Vector3:
	var flat := cos(elevation) * distance
	var eye := mid + Vector3(sin(azimuth) * flat, sin(elevation) * distance, cos(azimuth) * flat)
	var edge := bound - 1.0
	return Vector3(clampf(eye.x, -edge, edge), maxf(eye.y, roof + EYE_OVER_ROOFS), clampf(eye.z, -edge, edge))


# Sees both first; then stays on this side, low enough to read as a side view and far enough from the walls.
func _choose(a: Vector3, b: Vector3, mid: Vector3, distance: float, fresh: bool, space: PhysicsDirectSpaceState3D) -> void:
	var best := -INF
	for swing: float in SWINGS:
		var azimuth := _axis + swing
		for elevation: float in ELEVATIONS:
			var eye := _place(mid, azimuth, elevation, distance)
			var score := 100.0 * (int(_sees(space, eye, a)) + int(_sees(space, eye, b)))
			score -= elevation * 25.0 + absf(sin(angle_difference(_axis, azimuth))) * 30.0
			score -= maxf(0.0, distance - eye.distance_to(mid))
			if not fresh:
				score -= absf(angle_difference(_want_azimuth, azimuth)) * 12.0 + absf(_want_elevation - elevation) * 10.0
			if score > best:
				best = score
				_next_azimuth = azimuth
				_next_elevation = elevation
	_want_azimuth = _next_azimuth
	_want_elevation = _next_elevation


func _sees(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> bool:
	_query.from = from
	_query.to = to
	_query.collision_mask = 1 # buildings; the boundary is see-through
	return space.intersect_ray(_query).is_empty()


# The vertical field of view that holds both bodies, head to foot, with a margin.
func _fit(eye: Vector3, target: Vector3, a: Vector3, b: Vector3, aspect: float) -> float:
	var to_view := Basis.looking_at(target - eye).inverse()
	var widest := 0.0
	for point: Vector3 in [a, a + Vector3.UP * 2.0, b, b + Vector3.UP * 2.0]:
		var at := to_view * (point - eye)
		var depth := maxf(-at.z, 0.5)
		widest = maxf(widest, maxf(absf(at.y), absf(at.x) / aspect) / depth)
	return clampf(rad_to_deg(2.0 * atan(widest * 1.3)), 28.0, 120.0)


## North up, the whole map at zoom 1.
func top(move: Vector2, zooming: float, delta: float) -> Array:
	zoom = clampf(zoom * exp(zooming * delta), 0.25, 1.2)
	pan = (pan + move * bound * zoom * delta).clamp(Vector2(-bound, -bound), Vector2(bound, bound))
	var height := bound * 1.12 * zoom / tan(deg_to_rad(TOP_FOV * 0.5))
	var target := Vector3(pan.x, 0.0, pan.y)
	return [target + Vector3.UP * maxf(height, roof + EYE_OVER_ROOFS), target, TOP_FOV]
