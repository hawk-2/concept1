extends RefCounted
## Sizes, pivots and part names of the arms. art/climber_arms/build_arms.py builds to these.

# Body space: feet at the origin, -Z forward. Heights are measured down from the top of the capsule.
const SHOULDER_SIDE := 0.23
const SHOULDER_BACK := 0.21
const SHOULDER_DROP := 0.4
# The owner's own shoulders sit lower, so a raised arm never passes right beside the eye.
const OWN_SHOULDER_DROP := 0.56
const MOUNT_SIDE := 0.07
const MOUNT_BACK := 0.11
const MOUNT_DROP := 0.64

# Upper link is rigid; the forearm telescopes.
const UPPER := 0.69
const FORE_MIN := 0.46
const FORE_MAX := 1.58
# The elbow is always clearly bent: never opened wider than this between upper arm and forearm.
# The forearm is as short as that allows: the arm bends first and slides out only when bending is not enough.
const BENT_MAX := 2.2340 # 128 degrees
# Forearm limits for a claw on the wall: at rest and turning, climbing flat out, and beside openings.
const FORE_REST := 0.80
const FORE_RUN := 1.0
const FORE_EDGE := 1.1
# Wrist to wall when a claw is planted, and claw tip spread around the hold point.
const CLAW_DEPTH := 0.13
const TIP_RADIUS := 0.235
# Each toe is a short strut from the hub to a joint, then a blade lying on the wall.
const ROOT_RADIUS := 0.055
const JOINT_RADIUS := 0.115
# Half height and half width of a toe.
const TOE_HALF := 0.024
const TOE_WIDE := 0.032

# Capsule radii used for clearance and screen cover: shafts, housings and foot.
const UPPER_RADIUS := 0.072
const FORE_RADIUS := 0.072
const ELBOW_RADIUS := 0.118
const KNUCKLE_RADIUS := 0.12
const HUB_RADIUS := 0.09
const PRONG_RADIUS := 0.034
# Widest a claw gets around its axis; used for clearance between the arms.
const GRIP_RADIUS := 0.255
# The foot's hub against the body; the toes lie in the wall's plane, well clear of it.
const FOOT_BODY := 0.18
# Lengths of the two telescoping sections.
const SECTION := 0.46

const PARTS := ["Knuckle", "Carrier", "Upper", "Elbow", "Sleeve", "Middle", "Rod", "Wrist", "Toe", "Pad"]
const SIDES := ["L", "R"]


# Each shoulder is a carrier on its own ring around the upper back, in the space of the chest: x right,
# y above the chest joint, z back. `chest_yaw` is the chest's turn (0 faces -Z), `normal` points out of
# the wall held, `side` is -1 for the arm holding the wall's left seen facing it, +1 for its right.
# `hold` fades from the resting place on the back (0) to the wall-side place (1). No state, no jumps.
const RING_RADIUS := 0.325
const RING_TURN := 0.7 # how far a carrier turns towards its own side of the wall
const RING_HEIGHT := 0.245
const RING_SPLIT := 0.075 # the left ring above, the right below, so the carriers pass each other
const RING_REST := 0.764 # radians from straight back at rest


static func ring(chest_yaw: float, normal: Vector3, side: float, hold: float) -> Vector3:
	var turn := Basis(Vector3.UP, chest_yaw)
	var across := Vector3.UP.cross(normal).normalized() if absf(normal.y) < 0.99 else turn.x
	var way := turn.inverse() * (turn.z + across * (side * RING_TURN))
	var angle := lerpf(side * RING_REST, atan2(way.x, way.z), clampf(hold, 0.0, 1.0))
	return Vector3(sin(angle) * RING_RADIUS, RING_HEIGHT - side * RING_SPLIT * hold, cos(angle) * RING_RADIUS)


# The forearm's length for this shoulder to wrist distance.
static func fore(distance: float) -> float:
	var rise := UPPER * sin(BENT_MAX)
	var need := sqrt(maxf(distance * distance - rise * rise, 0.0)) + UPPER * cos(BENT_MAX)
	return clampf(maxf(need, absf(distance - UPPER) + 0.008), FORE_MIN, FORE_MAX)


# The farthest a claw can be with this forearm and the elbow still bent.
static func reach(length: float) -> float:
	var along := length - UPPER * cos(BENT_MAX)
	var rise := UPPER * sin(BENT_MAX)
	return sqrt(along * along + rise * rise)


# How far an arm with this elbow stays outside `keep`, capsules as start, end, radius; negative is inside.
static func room(shoulder: Vector3, elbow: Vector3, wrist: Vector3, keep: Array) -> float:
	var least := 1.0
	var root := shoulder.lerp(elbow, 0.2)
	for part: Array in keep:
		var a: Vector3 = part[0]
		var b: Vector3 = part[1]
		var r: float = part[2]
		var at := Geometry3D.get_closest_points_between_segments(root, elbow, a, b)
		least = minf(least, at[0].distance_to(at[1]) - r - UPPER_RADIUS)
		at = Geometry3D.get_closest_points_between_segments(elbow, wrist, a, b)
		least = minf(least, at[0].distance_to(at[1]) - r - FORE_RADIUS)
		var near := Geometry3D.get_closest_point_to_segment(elbow, a, b)
		least = minf(least, elbow.distance_to(near) - r - ELBOW_RADIUS)
	return least


static func shoulder(side: float, height: float, own: bool = false) -> Vector3:
	return Vector3(side * SHOULDER_SIDE, height - (OWN_SHOULDER_DROP if own else SHOULDER_DROP), SHOULDER_BACK)


static func mount(side: float, height: float) -> Vector3:
	return Vector3(side * MOUNT_SIDE, height - MOUNT_DROP, MOUNT_BACK)


# One of the three toes: root, joint, tip. `offset` is claw_offset() at TIP_RADIUS. `drop` and
# `knee` are how far below the wrist the tip and the joint lie; a negative drop means open claws.
static func prong(wrist: Vector3, normal: Vector3, offset: Vector3, drop: float, knee: float) -> PackedVector3Array:
	var out := offset / TIP_RADIUS
	var root := wrist - normal * 0.01 + out * ROOT_RADIUS
	if drop < 0.0:
		return PackedVector3Array([root, wrist + normal * 0.012 + out * 0.15, wrist - normal * 0.03 + out * 0.265])
	return PackedVector3Array([root, wrist - normal * knee + out * JOINT_RADIUS, wrist - normal * drop + offset])
