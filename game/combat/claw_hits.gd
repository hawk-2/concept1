extends RefCounted
## The hitboxes of a climber's claws while they are away from the body: a ball at the claw head and a thin capsule
## along the outstretched arm. Tested by sum, so the server can put them where the shooter saw them.

const Tuning = preload("res://core/tuning.gd")
const ArmClaw = preload("res://player/climber_arms/arm_claw.gd")


## Where the drawn arm of that side (0 left, 1 right) starts on a body standing at feet.
static func shoulder(feet: Vector3, yaw: float, crouched: bool, side: int) -> Vector3:
	return ArmClaw.shoulder(feet, Basis(Vector3.UP, yaw), crouched, side)


## Where a shot first strikes a claw or its arm, or INF. sides: bit 0 left, bit 1 right.
static func entry(feet: Vector3, yaw: float, crouched: bool, sides: int, tip: Vector3, origin: Vector3, end: Vector3) -> Vector3:
	var best := _enter(origin, end, tip, tip, Tuning.CLAW_HEAD_RADIUS)
	for side in 2:
		if (sides >> side) & 1 == 0:
			continue
		var at := _enter(origin, end, shoulder(feet, yaw, crouched, side), tip, Tuning.CLAW_ARM_RADIUS)
		if at.is_finite() and (not best.is_finite() or origin.distance_squared_to(at) < origin.distance_squared_to(best)):
			best = at
	return best


static func _enter(origin: Vector3, end: Vector3, low: Vector3, high: Vector3, radius: float) -> Vector3:
	var near: Vector3
	var axis: Vector3
	if low.is_equal_approx(high):
		near = Geometry3D.get_closest_point_to_segment(low, origin, end)
		axis = low
	else:
		var pair := Geometry3D.get_closest_points_between_segments(origin, end, low, high)
		near = pair[0]
		axis = pair[1]
	var apart := near.distance_to(axis)
	if apart > radius:
		return Vector3.INF
	return near.move_toward(origin, sqrt(radius * radius - apart * apart))
