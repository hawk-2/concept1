extends RefCounted
## The owner's view: projection helpers and where arm parts show on screen (-1..1, y up).

var enabled := false
var ads := false
var view := Transform3D.IDENTITY
var tan_half := Vector2(1.0, 0.56)
var near := 0.05

const SCREEN := Rect2(-1.0, -1.0, 2.0, 2.0)


func setup(pose: Transform3D, fov: float, aspect: float, clip: float, aiming: bool,
		keep_width: bool = false) -> void:
	view = pose.affine_inverse()
	var half := tan(deg_to_rad(fov * 0.5))
	tan_half = Vector2(half, half / aspect) if keep_width else Vector2(half * aspect, half)
	near = clip
	ads = aiming


func center_bias(point: Vector3) -> float:
	if not enabled:
		return 0.0
	var at := view * point
	if -at.z <= near:
		return 0.0
	var uv := (Vector2(at.x, at.y) / (-at.z * tan_half)).abs()
	return 1.0 - minf(1.0, maxf(uv.x, uv.y))


func on_screen(point: Vector3) -> bool:
	var at := view * point
	return -at.z > near and absf(at.x) < -at.z * tan_half.x * 0.96 and absf(at.y) < -at.z * tan_half.y * 0.96


# World point that appears at these screen coordinates on the plane, or INF when the view misses it.
func on_plane(uv: Vector2, origin: Vector3, normal: Vector3) -> Vector3:
	var pose := view.affine_inverse()
	var ray := pose.basis * Vector3(uv.x * tan_half.x, uv.y * tan_half.y, -1.0)
	var closing := ray.dot(normal)
	if closing > -0.05:
		return Vector3.INF
	var distance := (origin - pose.origin).dot(normal) / closing
	return pose.origin + ray * distance if distance > near and distance < 3.0 else Vector3.INF


# Screen coordinates of a world point, and its depth in front of the eye.
func project(point: Vector3) -> Vector3:
	var at := view * point
	var depth := maxf(-at.z, 0.01)
	return Vector3(at.x / (depth * tan_half.x), at.y / (depth * tan_half.y), -at.z)


func unproject(uv: Vector2, depth: float) -> Vector3:
	return view.affine_inverse() * Vector3(uv.x * tan_half.x * depth, uv.y * tan_half.y * depth, -depth)


# This screen as it will be once the body has moved by `travel` without turning.
func ahead(from: RefCounted, travel: Vector3) -> void:
	enabled = from.enabled
	ads = from.ads
	near = from.near
	tan_half = from.tan_half
	view = from.view * Transform3D(Basis.IDENTITY, -travel)


# Appends where a capsule shows: centre x, centre y, half width, half height for spheres along it.
# A sphere too close to outline fills the view if any of it could be in front of the eye.
# With `clip` the arm is drawn only from that depth on, and what is nearer counts as nothing.
func discs(start: Vector3, end: Vector3, radius: float, out: PackedVector4Array, clip: float = 0.0) -> void:
	var a := view * start
	var b := view * end
	var count := clampi(ceili(a.distance_to(b) / (radius * 1.2)), 1, 16)
	for k in count + 1:
		var p := a.lerp(b, float(k) / count)
		var z := -p.z
		var r := radius
		if clip > 0.0:
			if z < clip:
				continue
			r = minf(radius, z * 0.8)
		if z + r <= near:
			continue
		if z <= r + near:
			if absf(p.x) - r < tan_half.x * (z + r) and absf(p.y) - r < tan_half.y * (z + r):
				out.append(Vector4(0.0, 0.0, 1.0, 1.0))
			continue
		var q := z * z - r * r
		var center := Vector2(p.x * z, p.y * z) / (q * tan_half)
		var half := Vector2(sqrt(p.x * p.x + q), sqrt(p.y * p.y + q)) * r / (q * tan_half)
		if absf(center.x) - half.x < 1.0 and absf(center.y) - half.y < 1.0:
			out.append(Vector4(center.x, center.y, half.x, half.y))
