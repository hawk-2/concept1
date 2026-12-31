extends RefCounted
## World-space arm poses. The caller owns the physics space and supplies movement state.

const Tuning = preload("res://core/tuning.gd")
const Screen = preload("res://player/climber_arms/arm_screen.gd")
const Fade = preload("res://player/climber_arms/arm_fade.gd")
const Pulls = preload("res://player/climber_arms/arm_pulls.gd")
const OPENINGS := &"climber_arm_openings"
const SKIN := &"climber_arm_skin"
# Claw tips rest this far in front of the drawn surface.
const TIP_GAP := 0.006
# Typical height of the drawn sheets over the collision box, for aiming at the view.
const SKIN_DEPTH := 0.05
const Rig = preload("res://player/climber_arms/arm_rig.gd")
const UPPER := Rig.UPPER
const FORE_MIN := Rig.FORE_MIN
const FORE_MAX := Rig.FORE_MAX
const REACH := 2.06 # Rig.reach(FORE_MAX), so no arm is ever straight
const REST_REACH := 1.33 # Rig.reach(Rig.FORE_REST)
const RUN_REACH := 1.52 # Rig.reach(Rig.FORE_RUN)
const EDGE_REACH := 1.61 # Rig.reach(Rig.FORE_EDGE)
# Climbing: a claw lets go once it trails this far behind its shoulder or is this far from it, and the next
# hold is taken this far ahead of the movement.
const CLIMB_TRAIL := 0.4
const CLIMB_STEP := 1.1
const CLIMB_CAP := 1.3
const CLIMB_AHEAD := 0.65
const CLAW_DEPTH := Rig.CLAW_DEPTH
const TIP_RADIUS := Rig.TIP_RADIUS
# Windows are kept clear by testing each toe; this only covers the toe's own width.
const OPENING_MARGIN := 0.06
# Turns of the three toes tried until all of them lie flat, in radians from the preferred one.
const ROLLS: Array[float] = [0.0, 1.0472, 0.5236, -0.5236]
# A toe joint may stand this far above the wall under it: more means the toe bridges a step.
const BRIDGE := 0.075
# Distances from the foot's axis at which the wall under a toe is read, between hub and tip.
const TOE_SAMPLES: Array[float] = [0.08, 0.095, 0.142, 0.2]
# The drawn wall may stand this far into a toe.
const SINK := 0.007
const STRUT_HALF := 0.028
# The owner's landing grab stays in view this long, then the claws move to resting holds.
const GRAB_TIME := 0.25
# A resting claw holds this far to the side of the body.
const CLAW_SIDE := 0.6
# How much more a hold above or below chest height costs than one farther aside.
const HEIGHT_WEIGHT := 1.6
# Chest to shoulder, above the feet: where a claw rests when the climber stands still.
const LEVEL_LOW := 0.9
const LEVEL_HIGH := 1.6
# How far to its side of the body's middle a claw rests.
const SIDE_LOW := 0.45
const SIDE_HIGH := 0.75
# Where to look for such a hold: out from the usual spot (x) and above or below it (y).
const LEVEL_SPOTS: Array[Vector2] = [Vector2(0.0, 0.0), Vector2(-0.1, 0.15), Vector2(0.1, -0.15), Vector2(-0.12, -0.2),
	Vector2(0.12, 0.2), Vector2(0.0, -0.3), Vector2(-0.15, 0.05), Vector2(0.15, 0.05), Vector2(-0.05, -0.35),
	Vector2(-0.05, 0.27), Vector2(0.14, -0.3), Vector2(0.05, -0.1)]
const CONTACT_TOLERANCE := 0.018
# A wall normal this far down is a ceiling: a deck or an overhang the climber hangs under.
const CEILING_Y := -0.9
const FACE_DOT := 0.985
const UPPER_RADIUS := Rig.UPPER_RADIUS
const FORE_RADIUS := Rig.FORE_RADIUS
const GRIP_RADIUS := Rig.GRIP_RADIUS
const ELBOW_RADIUS := Rig.ELBOW_RADIUS
# Collars stand this far proud of the shafts.
const COLLAR := 0.01
# Search: candidate points tried per tick, shared by both arms. The pattern is spread over ticks.
const PROBES := 6
const HUB_RADIUS := Rig.HUB_RADIUS
# 8 planted rays, 36 candidate rays, up to 8 arrival rays and one remote probe.
const RAY_CAP := 80
# Spots whose toes are laid on the wall per tick, both arms together.
const LAYS := 3
const SHAPE_CAP := 36
# Gait: seconds per reach and metres of travel between steps, walking to full speed.
const STRIDE_MIN := 0.4
const STRIDE_MAX := 1.1
const SWING_SLOW := 0.2
const SWING_FAST := 0.034
const SWING_CATCH := 0.03
const SWING_LIFT := 0.2
const LEAD_TIME := 0.09
const LEAD_MAX := 0.7
const SETTLE_TIME := 0.3
const SETTLE_ANGLE := 0.17
# A landing grab bounces the wrist off the wall and rings the elbow harder; the claws stay put.
const JOLT := 0.16
# The owner stands close to the wall: a small bounce already reads large, and more leaves the view.
const OWN_JOLT := 0.06
const JOLT_ANGLE := 0.4
# Torso and head as one capsule; only the outer part of the upper link is tested against it.
const BODY_CLEARANCE := 0.17

# A claw nearer than this to the body's middle would drag the forearm through the torso.
const OWN_SIDE := 0.34
# No reach lands faster than two ticks.
const MAX_RATE := 0.55
const UPPER_FREE := 0.45
const REPATH_DOT := 0.35
# Search pattern in metres: x away from the body, y up.
# The owner's flights are posed on the screen. Keys: x = time, y = out from the middle, z = up,
# w = metres ahead. The two arms differ in timing and pose.
const JUMP_LEAD: Array[Vector4] = [Vector4(0.0, 1.15, -0.55, 0.65), Vector4(0.42, 0.4, 0.2, 1.3),
	Vector4(0.66, 0.6, 0.04, 1.05)]
const JUMP_TRAIL: Array[Vector4] = [Vector4(0.14, 1.3, -0.8, 0.6), Vector4(0.56, 0.68, -0.14, 1.05),
	Vector4(0.76, 0.84, -0.22, 0.95)]
# Seconds since the dash began; the first key is wherever the claw was.
const DASH_LEAD: Array[Vector4] = [Vector4(0.11, 1.25, -0.45, 0.55), Vector4(0.27, 0.4, 0.2, 1.45),
	Vector4(0.42, 0.62, 0.06, 1.2)]
const DASH_TRAIL: Array[Vector4] = [Vector4(0.17, 1.4, -0.6, 0.5), Vector4(0.36, 0.66, -0.2, 1.1),
	Vector4(0.45, 0.84, -0.26, 1.0)]
# Claw spots tried for a landing: metres beside the middle and above the arriving eye.
const GRAB_VIEW: Array[Vector2] = [Vector2(0.82, -0.2), Vector2(0.86, 0.15), Vector2(0.72, -0.5),
	Vector2(0.94, -0.05), Vector2(0.72, 0.35), Vector2(0.66, -0.2), Vector2(1.04, -0.35), Vector2(1.06, 0.15)]
# Offsets from the resting place beside the landing, outward and up.
const GOAL_SPOTS: Array[Vector2] = [Vector2(0, 0), Vector2(0.15, 0.0), Vector2(-0.15, 0.1), Vector2(0.0, 0.25),
	Vector2(0.0, -0.25), Vector2(0.3, 0.1), Vector2(-0.25, -0.15), Vector2(0.15, 0.45), Vector2(0.2, -0.45),
	Vector2(-0.3, 0.35), Vector2(0.45, -0.15), Vector2(-0.3, -0.45)]
# Alternatives when the body is in the way of a flying pose: x of the view, then depth.
const FLIGHT_TRIES: Array[Vector2] = [Vector2(1.0, 1.0), Vector2(1.25, 1.0), Vector2(1.1, 0.75),
	Vector2(1.45, 1.0), Vector2(1.1, 1.35)]
const FLASH_TIME := 0.25
# A resting claw is verified again this often.
const VERIFY_EVERY := 4
const OFFSETS: Array[Vector2] = [
	Vector2(0, 0), Vector2(0, -0.4), Vector2(0.3, 0), Vector2(-0.3, 0), Vector2(0, 0.4), Vector2(0.3, -0.45),
	Vector2(0, -0.8), Vector2(0.6, 0), Vector2(0.3, 0.45), Vector2(-0.3, -0.5), Vector2(0.6, -0.5), Vector2(0, 0.85),
	Vector2(-0.6, -0.2), Vector2(0, -1.25), Vector2(0.95, -0.1), Vector2(0.55, 0.75), Vector2(-0.55, 0.55),
	Vector2(0.95, -0.7), Vector2(-0.3, -1.1), Vector2(0.45, -1.15), Vector2(1.25, 0.3), Vector2(-0.9, -0.6)]

enum Gap { NONE, NO_SUPPORT, REACH_OR_OBSTRUCTION, VISIBILITY, SWINGING }
enum State { FOLDED, SWINGING, PLANTED, FLYING }

class Frame:
	var feet: Vector3
	var body_basis := Basis.IDENTITY
	var velocity: Vector3
	var normal: Vector3
	var height := Tuning.STAND_HEIGHT
	var attached := false
	var transfer := false
	var infer_transfer := false
	var dash := false
	var active := true
	var target := Vector3.INF
	var landing_feet := Vector3.INF
	var target_normal: Vector3
	var target_rid: RID
	var space: PhysicsDirectSpaceState3D
	# Movement's own timing; pulls below 0 leaves the gait below in charge.
	var pulls := -1
	var arm_phase := 0
	var arm_target := Vector3.ZERO
	var screen := Screen.new()


class Hold:
	var point: Vector3
	var normal := Vector3.BACK
	var rid: RID
	var collider: CollisionObject3D
	var tips := Vector3.ZERO # drawn surface over the box under each claw; negative in a recess
	var joints := Vector3.ONE * Rig.TOE_HALF # height of each toe's joint over the box
	var lift := 0.0 # the highest surface under the foot
	var roll := 0.0 # turn of the three toes about the normal

	func wrist() -> Vector3:
		return point + normal * (CLAW_DEPTH + lift)

	# Wrist-to-tip distance along the normal for one claw.
	func drop(i: int) -> float:
		return CLAW_DEPTH + lift - tips[i] - TIP_GAP

	func knee(i: int) -> float:
		return CLAW_DEPTH + lift - joints[i]

	func copy(from: Hold) -> void:
		point = from.point
		normal = from.normal
		rid = from.rid
		collider = from.collider
		tips = from.tips
		joints = from.joints
		lift = from.lift
		roll = from.roll


class Arm:
	var state := State.FOLDED
	var hold := Hold.new()
	var goal := Hold.new()
	var mount: Vector3
	var shoulder: Vector3
	var elbow: Vector3
	var wrist: Vector3
	var normal := Vector3.BACK
	var frame := Basis.IDENTITY # the body's turn and lean, for the knuckle
	var bend: Vector3
	var start: Vector3
	var heading: Vector3
	var planted_feet: Vector3
	var progress := 0.0
	var duration := SWING_SLOW
	var visible := false
	var booster := false
	var jolt := false # bouncing after a landing grab
	var driven := false # posed to movement's timing: the claw is exactly where it says
	var last_resort := false
	var has_pose := false
	var drops := Vector3.ONE * -1.0 # per claw; negative while open
	var knees := Vector3.ZERO # per toe joint, below the wrist
	var roll := 0.0
	var show := 0.0 # seconds left of the landing grab the owner is shown
	var show_at: Vector3 # where its wrist strikes
	var show_normal := Vector3.BACK
	var show_open := false # no wall in view to strike: the claw hangs in the view instead
	var life := INF # seconds until the body carries this hold out of reach
	var settle := SETTLE_TIME
	var anchor := 1.0 # 0: elbow and claw ride the view; 1: they stay in the world
	var ring := 0.0 # how far the shoulder carrier has gone from its resting place to the wall side
	var kept_elbow := Vector3.INF # the squared pose's elbow and wrist, while the drawn ones are turned
	var kept_wrist := Vector3.INF
	var wait := 0 # ticks before the next search

	# Planted too high, too low, too far out to its side or with the arm drawn out.
	func off_place(feet: Vector3, outward: Vector3) -> bool:
		var from := hold.wrist() - feet
		var lateral := from.dot(outward)
		return from.y < LEVEL_LOW or from.y > LEVEL_HIGH or lateral < SIDE_LOW - 0.05 or lateral > SIDE_HIGH + 0.05 \
				or shoulder.distance_to(hold.wrist()) > REST_REACH

	func copy_pose(from: Arm) -> void:
		state = from.state
		mount = from.mount
		shoulder = from.shoulder
		elbow = from.elbow
		wrist = from.wrist
		normal = from.normal
		frame = from.frame
		jolt = from.jolt
		driven = from.driven
		drops = from.drops
		knees = from.knees
		roll = from.roll
		visible = from.visible
		booster = from.booster
		anchor = from.anchor

	func upper_transform() -> Transform3D:
		return Transform3D(link_basis(elbow - shoulder), shoulder)

	func fore_transform() -> Transform3D:
		return Transform3D(link_basis(wrist - elbow), elbow)

	func claw_transform() -> Transform3D:
		var right := Vector3.UP.cross(normal).normalized() if absf(normal.y) < 0.99 else Vector3.RIGHT
		return Transform3D(Basis(right, normal.cross(right), normal), wrist)

	static func link_basis(axis: Vector3) -> Basis:
		var up := axis.normalized()
		var reference := Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.BACK
		var forward := reference.cross(up).normalized()
		return Basis(up.cross(forward), up, forward)


var arms: Array[Arm] = [Arm.new(), Arm.new()]
var machine := Pulls.new()
var rays := 0
var _lays := 0
var shapes := 0
var gap := Gap.NONE
var last_resort_folds := 0
var _input: Frame
var _candidate := Hold.new()
var _best := Hold.new()
var _ray := PhysicsRayQueryParameters3D.new()
var _capsule := CapsuleShape3D.new()
var _shape := PhysicsShapeQueryParameters3D.new()
var _right := Vector3.RIGHT
var _back := Vector3.BACK
var _other: Arm
var _turn := 0
var _scan := 0
var _transfer_age := 0.0
var _transfer_was := false
var _transfer_lead := 0
var _target: Vector3
var _target_normal: Vector3
var _target_rid: RID
var _remote_rid: RID
var _remote_normal: Vector3
var _old_feet := Vector3.INF
var _frame := Basis.IDENTITY
var _chest := Basis.IDENTITY # the frame the driven arms hang from
var _body_feet: Vector3
var _wall_normal: Vector3
var _wall_plane := Vector3.INF
var _solved_elbow: Vector3
var _solved_bend: Vector3
var _hang := false # under a ceiling
var _deck_y := INF # its underside
var _turned_for := 10.0 # seconds since the surface held changed: the arms are going round a corner or a lip
var _held_normal := Vector3.ZERO
var _face := Vector3.ZERO # out of the last upright surface held
var _search_gap := Gap.NO_SUPPORT
var _motion := Vector3.ZERO
var _delta := 1.0 / 60.0
var flash := 0.0 # booster light at the edges of the view, 1 at the kick
var _flight_age := 0.0
var _flight_total := 0.0
var _flight_rid: RID
var _lead := 0
var _spot: Array[int] = [0, 0]
var _has_goal: Array[bool] = [false, false]
var _flight_from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _dash_age := -1.0
var _share := Fade.new()
var _under := PackedFloat32Array()
var _discs := PackedVector4Array()
var _grab_cover := 0.0
var _level_only := false
var _level_scan := 0


func _init() -> void:
	_ray.collision_mask = Tuning.LEVEL_MASK
	_ray.hit_from_inside = true
	_shape.shape = _capsule
	_shape.collision_mask = Tuning.LEVEL_MASK
	_under.resize(3 * TOE_SAMPLES.size())


func reset() -> void:
	machine.reset()
	for arm in arms:
		arm.state = State.FOLDED
		arm.visible = false
		arm.booster = false
		arm.bend = Vector3.ZERO
		arm.progress = 0.0
		arm.last_resort = false
		arm.has_pose = false
		arm.life = INF
		arm.settle = SETTLE_TIME
		arm.anchor = 1.0
		arm.jolt = false
		arm.show = 0.0
		arm.ring = 0.0
	flash = 0.0
	_flight_rid = RID()
	_dash_age = -1.0
	_hang = false
	_deck_y = INF
	_turned_for = 10.0
	_held_normal = Vector3.ZERO
	_face = Vector3.ZERO
	_old_feet = Vector3.INF
	_wall_plane = Vector3.INF
	_wall_normal = Vector3.ZERO
	_transfer_age = 0.0
	_transfer_was = false
	_remote_rid = RID()


# Holds are chosen and kept with the body squared to the wall, so turning alone changes nothing;
# the drawn shoulders and elbows then follow the chest the player really has.
func step(input: Frame, delta: float) -> void:
	_pose(input, delta)
	if input.attached and input.active and input.space != null:
		_turn_shoulders()


# A shoulder's place from the feet, before the chest's lean: on its ring round the upper back.
func _carrier(side: float, yaw: float, weight: float) -> Vector3:
	var at := Rig.ring(yaw, _wall_normal, side, weight)
	var drop := Rig.OWN_SHOULDER_DROP if _input.screen.enabled else Rig.SHOULDER_DROP
	return Vector3(at.x, _input.height - drop - side * Rig.RING_SPLIT * weight, at.z)


func _turn_shoulders() -> void:
	var yaw := _input.body_basis.get_euler().y
	var frame := _chest_frame()
	if frame.z.dot(_frame.z) > 0.9998:
		return
	var square := _frame
	var back := _back
	var held := gap
	var search := _search_gap
	_frame = frame
	_back = Basis(Vector3.UP, yaw).z
	for i in 2:
		var arm := arms[i]
		if not arm.visible or arm.state == State.FLYING or arm.driven:
			continue
		_other = arms[1 - i]
		var side := -1.0 if i == 0 else 1.0
		arm.kept_elbow = arm.elbow
		arm.kept_wrist = arm.wrist
		arm.shoulder = _input.feet + frame * _carrier(side, yaw, arm.ring)
		arm.frame = frame
		if arm.state == State.FOLDED:
			# At its own side of the wall, clear of the body whichever way the chest looks.
			arm.wrist = _input.feet + _side(i) * 0.72 + Vector3.UP * (_input.height - 0.9)
		# A claw at the far end of its reach draws its shoulder after it; no jump, the forearm is full.
		arm.shoulder = arm.wrist + (arm.shoulder - arm.wrist).limit_length(REACH - 0.01)
		var planted := arm.state == State.PLANTED
		_turned_elbow(arm, i, arm.hold.point if planted else _wall_plane, arm.hold.normal if planted else _wall_normal)
	_frame = square
	_back = back
	gap = held
	_search_gap = search


# Bends a turned arm: the elbow out to its own side and level or low, swung about the shoulder to
# wrist line only as far as it takes to clear the body, the wall and the other arm.
func _turned_elbow(arm: Arm, i: int, plane: Vector3, normal: Vector3) -> void:
	var shoulder := arm.shoulder
	var wrist := arm.wrist
	var axis := wrist - shoulder
	var distance := clampf(axis.length(), 0.12, REACH)
	axis = axis.normalized()
	var pole := (_side(i) * 0.9 + normal * 0.25 + _back * 0.45 + Vector3.DOWN * 0.25).slide(axis).normalized()
	var ceiling := _body_feet.y + _input.height - 0.1
	# If nothing clears everything, the way that comes closest to clearing is taken.
	var fallback := shoulder + axis * distance * 0.5
	var best := -INF
	# A longer forearm only where the shortest finds no way past.
	for step_out in 3:
		var fore := minf(Rig.fore(distance) + 0.16 * step_out, FORE_MAX)
		var along := (UPPER * UPPER + distance * distance - fore * fore) / (2.0 * distance)
		var height := sqrt(maxf(0.0, UPPER * UPPER - along * along))
		for k in 13:
			var turn := 0.49 * ceilf(k * 0.5) * (1.0 if k % 2 == 1 else -1.0)
			var elbow := shoulder + axis * along + pole.rotated(axis, turn) * height
			var room := minf(_body_room(shoulder.lerp(elbow, UPPER_FREE), elbow) - UPPER_RADIUS + 0.008,
					minf(_body_room(elbow, elbow) - ELBOW_RADIUS, _body_room(elbow, wrist) - FORE_RADIUS + 0.008))
			if plane.is_finite():
				room = minf(room, ((elbow - plane).dot(normal) - ELBOW_RADIUS - 0.008) * 3.0)
			if room > best:
				best = room
				fallback = elbow
			if room < 0.0 or elbow.y > ceiling or not _separate(shoulder, elbow, wrist):
				continue
			arm.elbow = elbow
			return
	arm.elbow = fallback


# The elbow for this shoulder and wrist, bent towards `pole`, with no clearance tests.
static func _bent(shoulder: Vector3, wrist: Vector3, pole: Vector3) -> Vector3:
	var axis := wrist - shoulder
	var distance := clampf(axis.length(), 0.12, REACH)
	axis = axis.normalized()
	var fore := Rig.fore(distance)
	var along := (UPPER * UPPER + distance * distance - fore * fore) / (2.0 * distance)
	return shoulder + axis * along + pole.slide(axis).normalized() * sqrt(maxf(0.0, UPPER * UPPER - along * along))


func _pose(input: Frame, delta: float) -> void:
	_input = input
	for arm in arms:
		if arm.kept_elbow.is_finite():
			arm.elbow = arm.kept_elbow
			arm.wrist = arm.kept_wrist
			arm.kept_elbow = Vector3.INF
	rays = 0
	shapes = 0
	_lays = 0
	gap = Gap.NONE
	if not input.active or input.space == null or not input.feet.is_finite():
		reset()
		return
	if _old_feet.is_finite() and _old_feet.distance_squared_to(input.feet) > 9.0:
		reset()
	_old_feet = input.feet
	_body_feet = input.feet
	_transfer_age = _transfer_age + delta if input.transfer and _transfer_was else 0.0
	if input.transfer and not _transfer_was:
		_transfer_lead = _turn
		if arms[_turn].state == State.PLANTED and arms[1 - _turn].state != State.PLANTED:
			_transfer_lead = 1 - _turn
	_transfer_was = input.transfer
	_target = input.target
	_target_normal = input.target_normal
	_target_rid = input.target_rid
	if input.infer_transfer and input.transfer and not input.dash:
		_infer_landing()
	else:
		_remote_rid = RID()
	if input.attached and not input.normal.is_zero_approx():
		_wall_normal = input.normal.normalized()
		_back = Vector3(_wall_normal.x, 0.0, _wall_normal.z).normalized()
		# This estimate protects elbow routes while the body turns around outside corners.
		_wall_plane = input.feet - _wall_normal * Tuning.WALL_STANDOFF
	elif not input.transfer:
		_back = input.body_basis.z
		_wall_plane = Vector3.INF
	_hang = input.attached and _wall_normal.y < CEILING_Y
	if _hang:
		# No wall to take the body's back from, and the surface is found overhead.
		_back = Vector3(input.body_basis.z.x, 0.0, input.body_basis.z.z).normalized()
		_find_deck()
		_wall_plane = Vector3(input.feet.x, _deck_y, input.feet.z)
	_turned_for += delta
	if input.attached:
		if not _held_normal.is_zero_approx() and _held_normal.dot(_wall_normal) < 0.85:
			_turned_for = 0.0
		_held_normal = _wall_normal
		if absf(_wall_normal.y) < 0.5:
			_face = _back
	_delta = delta
	# The same turn and lean as the player's body visual.
	var facing := atan2(_back.x, _back.z) if input.attached else input.body_basis.get_euler().y
	var lean := -Tuning.WALL_LEAN if (input.attached or input.transfer) and not _hang else 0.0
	_frame = Basis.from_euler(Vector3(lean, facing, 0.0))
	_right = _frame.x

	if input.screen.enabled and input.attached and not input.transfer and _flight_rid.is_valid() \
			and (arms[0].state == State.FLYING or arms[1].state == State.FLYING):
		_begin_grab()
	for i in 2:
		var arm := arms[i]
		var side := -1.0 if i == 0 else 1.0
		arm.booster = input.dash
		arm.frame = _frame
		arm.ring = move_toward(arm.ring, 1.0 if input.attached else 0.0, delta * 6.0)
		arm.shoulder = input.feet + _frame * _carrier(side, facing, arm.ring)
		arm.mount = input.feet + _frame * Rig.mount(side, input.height)
		arm.driven = false
		arm.visible = false
		arm.settle = minf(SETTLE_TIME, arm.settle + delta)
		if arm.show > 0.0 and (input.transfer or input.dash or not input.attached):
			arm.show = 0.0
			arm.state = State.FOLDED
		if arm.show > 0.0:
			pass
		elif arm.state == State.FLYING and not input.transfer:
			_arrive(arm, i)
		elif input.dash or not (input.attached or input.transfer):
			arm.state = State.FOLDED
		elif arm.state == State.PLANTED and (input.pulls < 0 or not input.attached) and (not is_instance_valid(arm.hold.collider) \
				or ((input.transfer or (_scan + i * 2) % VERIFY_EVERY == 0) and not _verify(arm.hold))):
			arm.state = State.FOLDED

	if machine.drive(self, delta):
		_flight_rid = RID()
		_dash_age = -1.0
		flash = 0.0
		return
	_scan = (_scan + 1) % 1024
	flash = 0.0
	if not input.dash:
		_dash_age = -1.0
	if input.screen.enabled and input.transfer:
		if input.dash:
			_fly_dash(delta)
			return
		if input.target.is_finite() and input.target_rid.is_valid() and input.landing_feet.is_finite():
			_fly_jump(delta)
			return
	_flight_rid = RID()
	for i in 2:
		_other = arms[1 - i]
		if arms[i].show > 0.0:
			_show_grab(arms[i], i, delta)

	_search_gap = Gap.NO_SUPPORT
	# Planted arms are posed first, so a moving arm can never knock the holding one loose.
	for pass_i in 2:
		var i := (_turn + 1 + pass_i) % 2
		var arm := arms[i]
		_other = arms[1 - i]
		# A claw left too far behind lets go rather than draw the forearm out.
		if arm.state == State.PLANTED and (not _plant_pose(arm, i) or (not input.transfer \
				and arm.shoulder.distance_to(arm.hold.wrist()) > (CLIMB_CAP if _other.state == State.PLANTED \
				and input.velocity.length_squared() > 1.0 else EDGE_REACH + 0.04))):
			arm.state = State.FOLDED

	if input.dash or not (input.attached or input.transfer):
		for i in 2:
			_other = arms[1 - i]
			_fold(arms[i], i, false, delta)
		return

	var speed := input.velocity.length()
	var pace := clampf(speed / Tuning.CLIMB_SPEED, 0.0, 1.0)
	var direction := input.velocity.normalized()
	var duration := lerpf(SWING_SLOW, SWING_FAST, pace)
	var stride := lerpf(STRIDE_MIN, STRIDE_MAX, pace)
	_motion = input.velocity if speed > 0.45 else Vector3.ZERO
	var transfer_target := input.transfer and _target.is_finite() and _target_rid.is_valid()
	for arm in arms:
		arm.life = _hold_time(arm, -1.0 if arm == arms[0] else 1.0, arm.hold.wrist()) if arm.state == State.PLANTED else 0.0
	var probe_budget := PROBES
	var first := _turn
	if transfer_target:
		first = _transfer_lead
	elif arms[1 - _turn].life < arms[_turn].life:
		first = 1 - _turn
	for pass_i in 2:
		var i := (first + pass_i) % 2
		var arm := arms[i]
		_other = arms[1 - i]
		var has_other := _other.state == State.PLANTED
		var toward_destination := transfer_target and i == first
		var search := arm.state == State.FOLDED
		arm.wait = maxi(0, arm.wait - 1)
		# Standing still, a claw left far below the chest or above the head moves up or down, once.
		_level_only = arm.state == State.PLANTED and _other.state != State.SWINGING and not input.transfer and speed < 0.2 \
				and arm.off_place(input.feet, _side(i)) and arm.wait == 0
		if _level_only:
			# Look again soon if nothing is found; after a step, leave the other arm its turn.
			arm.wait = 4
			search = true
		if arm.state == State.PLANTED and has_other and not input.transfer:
			# Step before the hold runs out, but only the arm that runs out first.
			# The claw that trails farther moves first; the other holds meanwhile.
			search = _level_only or (speed > 0.45 and _behind(arm, direction) >= _behind(_other, direction) \
					and (_behind(arm, direction) > 0.0 or arm.life < duration * 2.2 \
					or input.feet.distance_squared_to(arm.planted_feet) >= stride * stride)) \
				or arm.hold.normal.dot(input.normal) < 0.7
		if arm.state == State.PLANTED and toward_destination and arm.hold.rid != _target_rid:
			search = has_other or _transfer_age >= 0.05
		if arm.state == State.SWINGING and not toward_destination and speed > 1.2 and arm.heading.dot(direction) < REPATH_DOT:
			search = true
		if search and (input.attached or toward_destination) and probe_budget > 0:
			# A folded first arm leaves some of the search for its partner.
			var tries := probe_budget
			if pass_i == 0 and arm.state == State.FOLDED and _other.state == State.FOLDED:
				tries = ceili(PROBES * 0.5)
			if _find(arm, i, duration, toward_destination, tries):
				_start_swing(arm, i, direction, duration, toward_destination, has_other)
				if _level_only:
					arm.wait = 20
			elif toward_destination:
				_transfer_lead = 1 - i
			probe_budget -= tries

		if arm.state == State.SWINGING:
			_swing(arm, i, delta, toward_destination)
		if arm.state == State.FOLDED:
			_fold(arm, i, _search_gap == Gap.VISIBILITY, delta)
		elif arm.visible:
			arm.last_resort = false
		# A claw on the move never trails out behind, even where no way for its arm was found this tick.
		if arm.visible and arm.state != State.PLANTED and speed > 1.0 \
				and arm.shoulder.distance_squared_to(arm.wrist) > CLIMB_CAP * CLIMB_CAP:
			arm.wrist = arm.shoulder + (arm.wrist - arm.shoulder).limit_length(CLIMB_CAP)
			arm.elbow = _bent(arm.shoulder, arm.wrist, arm.elbow - arm.shoulder)

	if input.attached and arms[0].state != State.PLANTED and arms[1].state != State.PLANTED:
		gap = Gap.SWINGING if arms[0].state == State.SWINGING or arms[1].state == State.SWINGING else _search_gap


# Past zero, a planted claw is due to move: how far it trails or is drawn out beyond that.
func _behind(arm: Arm, direction: Vector3) -> float:
	var gap_to := arm.hold.wrist() - arm.shoulder
	return maxf(-gap_to.dot(direction) - CLIMB_TRAIL, gap_to.length() - CLIMB_STEP)


# Seconds of travel before a claw at this wrist position falls out of reach.
func _hold_time(arm: Arm, side: float, wrist: Vector3) -> float:
	var speed_squared := _motion.length_squared()
	if speed_squared < 0.01:
		return INF
	var limit := INF
	var closing := _motion.dot(_right) * side
	var height := wrist.y - _input.feet.y
	if closing > 0.01 and height > 0.0 and height < 2.1:
		limit = maxf(0.0, ((wrist - _input.feet).dot(_right) * side - OWN_SIDE) / closing)
	var offset := arm.shoulder - wrist
	var along := offset.dot(_motion)
	var under := along * along - speed_squared * (offset.length_squared() - RUN_REACH * RUN_REACH)
	if under <= 0.0:
		return 0.0
	return clampf((-along + sqrt(under)) / speed_squared, 0.0, limit)


# For tests: whether any point near this arm could be held now, by a much denser search.
func can_reach(i: int) -> bool:
	var arm := arms[i]
	_other = arms[1 - i]
	var across := Vector3.UP.cross(_wall_normal).normalized()
	var base := _input.feet + Vector3.UP * (_input.height - 0.5) + across * CLAW_SIDE * (-1.0 if i == 0 else 1.0)
	for x in range(-6, 8):
		for y in range(-8, 6):
			rays = 0
			shapes = 0
			var point := base + across * (-0.15 if i == 0 else 0.15) * x + Vector3.UP * 0.15 * y
			if not _sample(point, _wall_normal, false) or not _read_surface(_candidate, i):
				continue
			if _other.state == State.PLANTED and _other.hold.point.distance_squared_to(_candidate.point) < 0.12:
				continue
			var wrist := _candidate.wrist()
			if (wrist - _input.feet).dot(_right) * (-1.0 if i == 0 else 1.0) < OWN_SIDE:
				continue
			if _solve(arm, i, wrist, _candidate.normal, _candidate.point, true):
				return true
	return false


func _side(i: int) -> Vector3:
	return _right * (-1.0 if i == 0 else 1.0)


func _infer_landing() -> void:
	var origin := _input.feet + Vector3.UP * (_input.height * 0.5)
	var flight := _input.velocity
	if flight.length_squared() < 14.0 * 14.0:
		_remote_rid = RID()
		return
	var hit := _cast(origin, origin + flight.normalized() * 3.5)
	if not _wall_hit(hit) or (hit.normal as Vector3).dot(flight.normalized()) > -0.25:
		_remote_rid = RID()
		return
	var normal: Vector3 = hit.normal
	if hit.rid == _remote_rid and _remote_normal.dot(normal) > FACE_DOT:
		_target = hit.position
		_target_normal = normal
		_target_rid = hit.rid
	_remote_rid = hit.rid
	_remote_normal = normal


func _find(arm: Arm, i: int, duration: float, destination: bool, tries: int) -> bool:
	var normal := _target_normal if destination else _wall_normal
	var across := _across(normal)
	var up := normal.cross(across)
	var side := -1.0 if i == 0 else 1.0
	# Reach for where the body is going; far ahead at full speed.
	var travel := Vector3.ZERO if destination else _motion.slide(normal)
	var lead := travel.normalized() * minf(travel.length() / Tuning.CLIMB_SPEED * 2.0, 1.0) * CLIMB_AHEAD
	# Out to the side, between chest and shoulder; climbing up, not far above the head.
	lead.y = minf(lead.y, 0.55)
	var base := _input.feet + Vector3.UP * (_input.height - 0.5) + across * side * CLAW_SIDE + lead
	if destination:
		base = _target + across * signf(_side(i).dot(across)) * 0.45
	var moving := travel * duration
	var best_score := INF
	for k in tries:
		var index := k if k < 2 else 2 + (k - 2 + _scan * (PROBES - 2) + i * 5) % (OFFSETS.size() - 2)
		var offset := OFFSETS[index]
		var point := base + across * side * offset.x + up * offset.y
		if _level_only:
			var spot := LEVEL_SPOTS[_level_scan % LEVEL_SPOTS.size()]
			_level_scan += 1
			point = base + across * side * spot.x + up * spot.y
		var probe_normal := normal
		# Probe the perpendicular face when the predicted reach crosses an outside edge.
		if not destination and k == 3 and _scan % 2 == 0:
			probe_normal = across * signf(_motion.dot(across) + side * 0.05)
			point = base - normal * 0.95
		if not _sample(point, probe_normal, destination):
			continue
		if _other.state != State.FOLDED and _other.show <= 0.0:
			var taken := _other.hold.point if _other.state == State.PLANTED else _other.goal.point
			if taken.distance_squared_to(_candidate.point) < 4.0 * GRIP_RADIUS * GRIP_RADIUS:
				continue
		# Cheap reach and side tests before the toes are laid on the wall.
		var rough := _candidate.point + _candidate.normal * CLAW_DEPTH - moving
		if not destination and (arm.shoulder.distance_to(rough) > EDGE_REACH or (rough - _input.feet).dot(_right) * side < OWN_SIDE - 0.02):
			continue
		if _level_only and (rough.y - _input.feet.y < LEVEL_LOW or rough.y - _input.feet.y > LEVEL_HIGH):
			continue
		# Only a spot that could win is worth laying the toes on, and only a few a tick.
		if rough.distance_to(base) * 0.5 + absf(rough.y - base.y) * HEIGHT_WEIGHT + arm.shoulder.distance_to(rough) * 0.8 - 1.8 >= best_score or _lays >= LAYS:
			continue
		_lays += 1
		if not _read_surface(_candidate, i, 2):
			continue
		var wrist := _candidate.wrist()
		if _level_only and (wrist.y - _input.feet.y < LEVEL_LOW or wrist.y - _input.feet.y > LEVEL_HIGH \
				or (wrist - _input.feet).dot(_right) * side > SIDE_HIGH + 0.05 or arm.shoulder.distance_to(wrist) > REST_REACH):
			continue
		if destination and not _landing_clear(arm, i, wrist):
			continue
		# Judge the pose as it will be on arrival, relative to the moving body.
		var arrival := wrist - moving
		var distance := arm.shoulder.distance_to(arrival)
		if not destination and (arrival - _input.feet).dot(_right) * side < OWN_SIDE:
			continue
		if distance > (REACH - 0.02 if destination else EDGE_REACH):
			if not destination or distance > REACH + 1.9 \
					or _input.velocity.dot(wrist - arm.shoulder) <= 0.0:
				_search_gap = maxi(_search_gap, Gap.REACH_OR_OBSTRUCTION)
				continue
		else:
			var was := arm.drops
			arm.drops = _drops(_candidate)
			var fits := _solve(arm, i, arrival, _candidate.normal, _candidate.point, false)
			arm.drops = was
			if not fits:
				continue
		# The nearest of the holds, close beside the body, over a wide or a far one.
		var lateral := (wrist - _input.feet).dot(_right) * side
		var score := wrist.distance_to(base) * 0.5 + distance * 0.8 + absf(wrist.y - base.y) * HEIGHT_WEIGHT \
				+ maxf(0.0, lateral - 0.72) * 1.5 + maxf(0.0, distance - REST_REACH) * 3.0
		if not travel.is_zero_approx():
			score -= minf(_hold_time(arm, side, wrist), 0.45) * 4.0
		if score < best_score:
			_best.copy(_candidate)
			best_score = score
	return best_score < INF


# Wall jump seen by its owner: both arms shoot in from the sides, overshoot and close on the landing.
func _fly_jump(delta: float) -> void:
	var travel := _input.landing_feet - _input.feet
	if _flight_rid != _target_rid:
		_flight_rid = _target_rid
		_flight_age = 0.0
		_flight_total = maxf(travel.length(), 0.1)
		_spot = [0, 0]
		_has_goal = [false, false]
		var at := _input.screen.project(_target + _target_normal * 0.1)
		# The arm on the landing's side leads; the rifle fills the lower right, so left by default.
		_lead = 1 if at.z > 0.0 and at.x > 0.3 else 0
		for arm in arms:
			arm.state = State.FOLDED
			arm.jolt = false
	_flight_age += delta
	# A short jump lasts few ticks: two spots per arm in each.
	for n in 4:
		_pick_goal(n % 2, travel)

	var progress := clampf(1.0 - travel.length() / _flight_total, 0.0, 1.0)
	for n in 2:
		var i := _lead if n == 0 else 1 - _lead
		var arm := arms[i]
		_other = arms[1 - i]
		var keys := JUMP_LEAD if n == 0 else JUMP_TRAIL
		if progress < keys[0].x:
			_fold(arm, i, false, delta)
			continue
		var at := _key(keys, progress)
		arm.state = State.FLYING
		arm.drops = Vector3.ONE * -1.0
		arm.roll = arm.goal.roll if _has_goal[i] else 0.5236 * (-1.0 if i == 0 else 1.0)
		var blend := smoothstep(0.7, 1.0, progress) if _has_goal[i] else 0.0
		_pose_in_view(arm, i, Vector2(at.x, at.y), at.z, _target_normal, blend)


# The dash: both kick back past the edges, then reach ahead for the catch, one after the other.
func _fly_dash(delta: float) -> void:
	_flight_rid = RID()
	if _dash_age < 0.0:
		_dash_age = 0.0
		var view_right := _input.screen.view.affine_inverse().basis.x
		_lead = 1 if _input.velocity.dot(view_right) > 0.0 else 0
		for i in 2:
			var side := -1.0 if i == 0 else 1.0
			var at := _input.screen.project(arms[i].wrist)
			var held := arms[i].visible and at.z > 0.2 and absf(at.x) < 1.2 and absf(at.y) < 0.9
			_flight_from[i] = Vector3(maxf(at.x * side, 0.6), at.y, minf(at.z, 1.3)) if held \
				else Vector3(0.85, 0.0, 0.8)
	else:
		_dash_age += delta
	flash = maxf(0.0, 1.0 - _dash_age / FLASH_TIME)
	for n in 2:
		var i := _lead if n == 0 else 1 - _lead
		var arm := arms[i]
		var from := _flight_from[i]
		var keys: Array[Vector4] = [Vector4(0.0, from.x, from.y, from.z)]
		keys.append_array(DASH_LEAD if n == 0 else DASH_TRAIL)
		var at := _key(keys, _dash_age)
		_other = arms[1 - i]
		arm.state = State.FLYING
		arm.drops = Vector3.ONE * -1.0
		_pose_in_view(arm, i, Vector2(at.x, at.y), at.z, _back, 0.0)


# Screen x, y and depth at this moment of a key track; eased between keys, held after the last.
static func _key(keys: Array[Vector4], time: float) -> Vector3:
	var last := keys[0]
	for key in keys:
		if time <= key.x:
			var t := smoothstep(0.0, 1.0, (time - last.x) / maxf(key.x - last.x, 0.001))
			return Vector3(lerpf(last.y, key.y, t), lerpf(last.z, key.z, t), lerpf(last.w, key.w, t))
		last = key
	return Vector3(last.y, last.z, last.w)


# A claw posed by where it shows on screen, blended towards its real hold near arrival.
func _pose_in_view(arm: Arm, i: int, uv: Vector2, depth: float, normal: Vector3, blend: float) -> void:
	var side := -1.0 if i == 0 else 1.0
	var goal := arm.goal.wrist() if blend > 0.0 else Vector3.ZERO
	arm.booster = _input.dash and _dash_age < FLASH_TIME
	for mix: float in ([blend, blend * 0.5, 0.0] if blend > 0.0 else [0.0]):
		for attempt in FLIGHT_TRIES:
			var wrist := _input.screen.unproject(Vector2(side * uv.x * attempt.x, uv.y), depth * attempt.y)
			if mix > 0.0:
				wrist = wrist.lerp(goal, mix)
				var short := CLAW_DEPTH + arm.goal.lift - (wrist - arm.goal.point).dot(arm.goal.normal)
				wrist += arm.goal.normal * maxf(0.0, short)
			wrist = arm.shoulder + (wrist - arm.shoulder).limit_length(REACH - 0.01)
			# Posed for one eye in mid air: the body and the other arm are what it can hit.
			if _solve(arm, i, wrist, normal, Vector3.INF, false):
				arm.anchor = mix
				_commit(arm, wrist, normal)
				return
	arm.visible = false


# A resting hold on the landing wall: out to this arm's side between chest and shoulder. One try a call.
func _pick_goal(i: int, travel: Vector3) -> void:
	if _has_goal[i] or _spot[i] >= GOAL_SPOTS.size():
		return
	var side := -1.0 if i == 0 else 1.0
	var normal := _target_normal
	var spot := GOAL_SPOTS[_spot[i]]
	_spot[i] += 1
	var across := _across(normal)
	var point := _input.landing_feet + Vector3.UP * (_input.height - 0.5 + spot.y) + across * side * (CLAW_SIDE + spot.x)
	point -= normal * (point - _target).dot(normal)
	if not _sample(point, normal, true) or not _read_surface(_candidate, i):
		return
	if _has_goal[1 - i] and arms[1 - i].goal.point.distance_squared_to(_candidate.point) < 4.0 * GRIP_RADIUS * GRIP_RADIUS:
		return
	var arm := arms[i]
	_other = arms[1 - i]
	if not _fits_on_arrival(arm, i, _candidate):
		return
	arm.goal.copy(_candidate)
	_has_goal[i] = true


# The planted pose as it will be once the body is there: reach and clearance.
func _fits_on_arrival(arm: Arm, i: int, hold: Hold) -> bool:
	var side := -1.0 if i == 0 else 1.0
	# A floor turns nobody: the climber comes down facing as now, upright.
	var flat := absf(hold.normal.y) >= 0.99
	var out := _input.body_basis.z if flat else hold.normal
	var yaw := atan2(out.x, out.z)
	var frame := Basis.from_euler(Vector3(0.0 if flat else -Tuning.WALL_LEAN, yaw, 0.0))
	var kept := [_frame, _right, _back, _body_feet, arm.shoulder, arm.mount, arm.drops, _other.visible]
	_frame = frame
	_right = frame.x
	_back = Vector3(out.x, 0.0, out.z).normalized()
	_body_feet = _input.landing_feet
	var wall := _wall_normal
	_wall_normal = hold.normal
	arm.shoulder = _input.landing_feet + frame * _carrier(side, yaw, 1.0)
	_wall_normal = wall
	arm.mount = _input.landing_feet + frame * Rig.mount(side, _input.height)
	arm.drops = _drops(hold)
	_other.visible = false
	var fits := _solve(arm, i, hold.wrist(), hold.normal, hold.point, true)
	_frame = kept[0]
	_right = kept[1]
	_back = kept[2]
	_body_feet = kept[3]
	arm.shoulder = kept[4]
	arm.mount = kept[5]
	arm.drops = kept[6]
	_other.visible = kept[7]
	return fits


# The flight is over. The leading claw slams in now, the other a moment later, if the body got there.
func _arrive(arm: Arm, i: int) -> void:
	arm.state = State.FOLDED
	if not _input.attached or not _flight_rid.is_valid() or not _has_goal[i]:
		return
	var wrist := arm.goal.wrist()
	if wrist.distance_squared_to(arm.shoulder) > REACH * REACH or not _verify(arm.goal):
		return
	arm.jolt = true
	_close_toes(arm, arm.goal)
	_other = arms[1 - i]
	if not _solve(arm, i, wrist, arm.goal.normal, arm.goal.point, true):
		arm.jolt = false
		return
	arm.hold.copy(arm.goal)
	arm.planted_feet = _input.feet
	arm.state = State.PLANTED
	arm.anchor = 1.0
	arm.settle = 0.0
	_commit(arm, wrist, arm.goal.normal)


# Contact, seen by the owner: one claw strikes the wall where the arriving view shows it at the side.
# The holds that carry the climber are found as usual; this claw joins them afterwards.
func _begin_grab() -> void:
	var normal := _target_normal
	var eye := _input.screen.view.affine_inverse().origin
	# An arm with no resting hold is free to show the blow; its partner keeps the climber up.
	var first := _lead
	if _has_goal[_lead] and not _has_goal[1 - _lead]:
		first = 1 - _lead
	for n in 2:
		var i := first if n == 0 else 1 - first
		var arm := arms[i]
		var side := -1.0 if i == 0 else 1.0
		_other = arms[1 - i]
		for spot in GRAB_VIEW:
			var ray := _input.screen.unproject(spot * Vector2(side, 1.0), 1.0) - eye
			var facing := ray.dot(normal)
			if facing > -0.05:
				continue
			var depth := (_target - eye).dot(normal) / facing
			if depth < 0.45 or depth > 2.0 or not _sample(eye + ray * depth, normal, true):
				continue
			var skin: TriangleMesh = _candidate.collider.get_meta(SKIN) if _candidate.collider.has_meta(SKIN) else null
			var proud := _height(skin, _candidate.point, normal)
			var wrist := _candidate.point + normal * (CLAW_DEPTH + (0.0 if is_nan(proud) else maxf(proud, 0.0)))
			var shoulder := _chest_shoulder(i)
			if wrist.distance_squared_to(shoulder) > REACH * REACH:
				continue
			_grab_elbow(shoulder, wrist, i)
			if _grab_cover > 0.4:
				continue
			_set_grab(arm, wrist, normal, false)
			return
	# Nothing of the wall shows at either side: the claw closes on air at the edge of the view.
	# Failing that, on air at its own side, by whichever arm can be shown without crossing the eye.
	for n in 2:
		var i := first if n == 0 else 1 - first
		var at := _input.screen.unproject(Vector2((-0.72 if i == 0 else 0.72), -0.35), 0.85)
		_grab_elbow(_chest_shoulder(i), at, i)
		if _grab_cover <= 0.4:
			first = i
			break
	var side := -1.0 if first == 0 else 1.0
	_set_grab(arms[first], _input.screen.unproject(Vector2(side * 0.72, -0.35), 0.85),
			_input.screen.view.affine_inverse().basis.z, true)


# The bend that shows least of the arm right before the eye; _grab_cover is its share of the screen.
func _grab_elbow(shoulder: Vector3, wrist: Vector3, i: int) -> Vector3:
	var best := Vector3.ZERO
	_grab_cover = INF
	for n in 4:
		var pole := _side(i) + Vector3.DOWN * 0.3
		match n:
			1: pole = Vector3.DOWN + _side(i) * 0.3
			2: pole = _side(i) + _wall_normal * 0.8 + Vector3.DOWN
			3: pole = _side(i) - _wall_normal * 0.8
		var elbow := _bent(shoulder, wrist, pole)
		_discs.clear()
		_input.screen.discs(shoulder, elbow, Rig.UPPER_RADIUS, _discs)
		_input.screen.discs(elbow, elbow, Rig.ELBOW_RADIUS, _discs)
		_input.screen.discs(elbow, wrist, Rig.FORE_RADIUS, _discs)
		_input.screen.discs(wrist, wrist, Rig.HUB_RADIUS, _discs)
		var cover := _share.share(_discs)
		if cover < _grab_cover:
			_grab_cover = cover
			best = elbow
		if cover < 0.2:
			break
	return best


# Where a shoulder really is, behind the chest the player has, not the squared one holds are judged from.
func _chest_shoulder(i: int) -> Vector3:
	var yaw := _input.body_basis.get_euler().y
	return _input.feet + _chest_frame() * _carrier(-1.0 if i == 0 else 1.0, yaw, arms[i].ring)


# The body leans in to a wall it faces and out with its back to it, and stands upright side on.
func _chest_frame() -> Basis:
	var yaw := _input.body_basis.get_euler().y
	var square_on := absf(cos(yaw - atan2(_back.x, _back.z)))
	return Basis.from_euler(Vector3(0.0 if _hang else -Tuning.WALL_LEAN * square_on, yaw, 0.0))


# The underside overhead. Past its lip there is nothing to meet and the last height stands.
func _find_deck() -> void:
	var from := _input.feet + Vector3.UP * (_input.height * 0.6)
	var hit := _cast(from, from + Vector3.UP * 2.4)
	if _ceiling_hit(hit):
		_deck_y = (hit.position as Vector3).y
	elif not is_finite(_deck_y):
		_deck_y = _input.feet.y + _input.height + 0.2


func _set_grab(arm: Arm, wrist: Vector3, normal: Vector3, open: bool) -> void:
	arm.show = GRAB_TIME
	arm.show_at = wrist
	arm.show_normal = normal
	arm.show_open = open
	arm.state = State.FLYING
	arm.jolt = true


# The blow and the recoil: the claw arrives open, slams in, bounces off the wall and settles.
func _show_grab(arm: Arm, i: int, delta: float) -> void:
	var age := GRAB_TIME - arm.show
	arm.show -= delta
	if arm.show <= 0.001:
		# Then on to its resting hold at this side, if the landing has one.
		arm.show = 0.0
		arm.state = State.FOLDED
		var wrist := arm.goal.wrist()
		if _has_goal[i] and wrist.distance_squared_to(arm.shoulder) <= REACH * REACH and _verify(arm.goal):
			_close_toes(arm, arm.goal)
			if _solve(arm, i, wrist, arm.goal.normal, arm.goal.point, true):
				arm.hold.copy(arm.goal)
				arm.planted_feet = _input.feet
				arm.state = State.PLANTED
				arm.anchor = 1.0
				arm.jolt = false
				arm.settle = SETTLE_TIME
				_commit(arm, wrist, arm.goal.normal)
		return
	var normal := arm.show_normal
	arm.shoulder = _chest_shoulder(i)
	arm.frame = _chest_frame()
	var wrist := arm.show_at + normal * (OWN_JOLT * exp(-age / 0.06) * absf(sin(age * 34.0)))
	wrist = arm.shoulder + (wrist - arm.shoulder).limit_length(REACH - 0.01)
	arm.drops = Vector3.ONE * (-1.0 if arm.show_open or age < 0.02 else CLAW_DEPTH - TIP_GAP)
	arm.knees = Vector3.ONE * (CLAW_DEPTH - Rig.TOE_HALF)
	arm.roll = 0.5236 * (-1.0 if i == 0 else 1.0)
	arm.anchor = 1.0
	_solved_elbow = _grab_elbow(arm.shoulder, wrist, i)
	_solved_bend = _side(i)
	_commit(arm, wrist, normal)


# Between two ticks: body parts move through the world, a view-posed claw rides the drawing eye.
static func blend_pose(into: Arm, from: Arm, to: Arm, weight: float,
		from_eye: Transform3D, to_eye: Transform3D, eye: Transform3D) -> void:
	into.copy_pose(to)
	if not from.visible or not to.visible:
		return
	into.mount = from.mount.lerp(to.mount, weight)
	into.shoulder = from.shoulder.lerp(to.shoulder, weight)
	into.normal = from.normal.lerp(to.normal, weight).normalized() if from.normal.dot(to.normal) > -0.9 else to.normal
	into.elbow = from.elbow.lerp(to.elbow, weight)
	into.wrist = from.wrist.lerp(to.wrist, weight)
	var anchor := lerpf(from.anchor, to.anchor, weight)
	if anchor >= 1.0:
		return
	var from_local := from_eye.affine_inverse()
	var to_local := to_eye.affine_inverse()
	into.elbow = (eye * (from_local * from.elbow).lerp(to_local * to.elbow, weight)).lerp(into.elbow, anchor)
	into.wrist = (eye * (from_local * from.wrist).lerp(to_local * to.wrist, weight)).lerp(into.wrist, anchor)


func _landing_clear(arm: Arm, i: int, wrist: Vector3) -> bool:
	if not _input.landing_feet.is_finite():
		return true
	var low := _input.landing_feet + Vector3.UP * 0.32
	var high := _input.landing_feet + Vector3.UP * (_input.height - 0.15)
	var center := Geometry3D.get_closest_point_to_segment(wrist, low, high)
	if wrist.distance_squared_to(center) < (BODY_CLEARANCE + Rig.FOOT_BODY) * (BODY_CLEARANCE + Rig.FOOT_BODY):
		return false
	var shoulder := arm.shoulder
	arm.shoulder += _input.landing_feet - _input.feet
	_body_feet = _input.landing_feet
	var valid := _solve(arm, i, wrist, _candidate.normal, _candidate.point, false, false, true)
	arm.shoulder = shoulder
	_body_feet = _input.feet
	return valid


# The way along a surface to the climber's right. A floor or roof has no wall to take it from: there it
# is the body's own right.
func _across(normal: Vector3) -> Vector3:
	if absf(normal.y) < 0.99:
		return Vector3.UP.cross(normal).normalized()
	var right := _input.body_basis.x
	return Vector3(right.x, 0.0, right.z).normalized()


func _sample(point: Vector3, normal: Vector3, destination: bool) -> bool:
	# The candidate center and each tip must share the same collider and plane.
	var out := 0.34 if destination else 0.83
	var hit := _cast(point + normal * out, point - normal * 1.18)
	# A grapple may also land on the ground or a flat roof.
	if not _wall_hit(hit) and not (destination and normal.y >= 0.99 and _floor_hit(hit)) \
			and not (normal.y < CEILING_Y and _ceiling_hit(hit)):
		return false
	_candidate.point = hit.position
	_candidate.normal = hit.normal
	_candidate.rid = hit.rid
	_candidate.collider = hit.collider
	if _candidate.normal.dot(normal) < FACE_DOT or (destination and _candidate.rid != _target_rid) \
			or overlaps_opening(_candidate.collider, _candidate.point, _candidate.normal):
		return false
	return true


func _drops(hold: Hold) -> Vector3:
	return Vector3(hold.drop(0), hold.drop(1), hold.drop(2))


# Lays the three toes on the drawn wall under a candidate, turning the foot until none of them
# hangs in the air, bridges a step or sinks into an edge. Without a look the box is what is drawn.
# `turns` limits how many ways round the foot is tried; the search spreads them over ticks.
func _read_surface(hold: Hold, i: int, turns: int = 4) -> bool:
	var preferred := 0.5236 * (-1.0 if i == 0 else 1.0)
	for n in turns:
		var turn := ROLLS[n] if turns == 4 or n == 0 else ROLLS[1 + _scan % 3]
		hold.roll = preferred + turn
		if _verify_tips(hold) and _lay_toes(hold):
			return true
	return false


func _lay_toes(hold: Hold) -> bool:
	var skin: TriangleMesh = hold.collider.get_meta(SKIN) if hold.collider.has_meta(SKIN) else null
	var normal := hold.normal
	var top := 0.0
	var ends := Vector3.ZERO
	# Tips first: most bad turns of the foot fail here, at three rays.
	for k in 3:
		var out := claw_offset(normal, k, 1.0, hold.roll)
		var tip := _height(skin, hold.point + out * TIP_RADIUS, normal)
		# An edge right beside the claw point would swallow the blade's end.
		var beside := normal.cross(out) * 0.008
		if is_nan(tip) or tip < -0.19 or _widest(skin, hold.point + out * TIP_RADIUS, normal, beside) > tip + 0.042 \
				or overlaps_opening(hold.collider, hold.point + out * TIP_RADIUS, normal) \
				or overlaps_opening(hold.collider, hold.point + out * Rig.JOINT_RADIUS, normal):
			return false
		ends[k] = tip
	# The wall under each toe first: how far the foot stands out decides how steep the struts are.
	var joints := Vector3.ZERO
	var count := TOE_SAMPLES.size()
	for k in 3:
		var out := claw_offset(normal, k, 1.0, hold.roll)
		var across := normal.cross(out) * Rig.TOE_WIDE * 0.85
		joints[k] = _widest(skin, hold.point + out * Rig.JOINT_RADIUS, normal, across)
		if is_nan(joints[k]) or absf(ends[k] - joints[k]) > 0.09:
			return false
		top = maxf(top, maxf(ends[k], joints[k]))
		if skin != null:
			for n in count:
				var under := _widest(skin, hold.point + out * TOE_SAMPLES[n], normal, across)
				if is_nan(under):
					return false
				_under[k * count + n] = under
				top = maxf(top, under)
	for k in 4:
		var under := _height(skin, hold.point if k == 0 else hold.point + claw_offset(normal, k - 1, 0.065, hold.roll), normal)
		if not is_nan(under):
			top = maxf(top, under)
	if top >= 0.14:
		return false
	var root := CLAW_DEPTH + top - 0.01
	for k in 3:
		var tip := ends[k]
		var end := tip + TIP_GAP
		var joint := joints[k]
		var knee := joint + Rig.TOE_HALF - 0.001
		if skin != null:
			# The toe is straight from root to joint to tip and has thickness: the joint is raised until
			# no sample stands more than SINK into it.
			for n in count:
				var r := TOE_SAMPLES[n]
				var under := _under[k * count + n]
				if r < Rig.JOINT_RADIUS:
					var u := (r - Rig.ROOT_RADIUS) / (Rig.JOINT_RADIUS - Rig.ROOT_RADIUS)
					var half := STRUT_HALF * _steep((root - knee) / (Rig.JOINT_RADIUS - Rig.ROOT_RADIUS))
					knee = maxf(knee, (under - SINK + half - root * (1.0 - u)) / u)
				else:
					var u := (r - Rig.JOINT_RADIUS) / (TIP_RADIUS - Rig.JOINT_RADIUS)
					var half := _blade_half(u) * _steep((knee - end) / (TIP_RADIUS - Rig.JOINT_RADIUS))
					knee = maxf(knee, (under - SINK + half - u * end) / (1.0 - u))
			# Edges and ribs between the samples: nothing may cross the underside.
			var out := claw_offset(normal, k, 1.0, hold.roll)
			var lifts := 0
			while knee - joint <= BRIDGE and not _toe_clear(skin, hold.point, normal, out, root, knee, end):
				knee += 0.022
				lifts += 1
				if lifts > 1:
					return false
		if knee - joint > BRIDGE:
			return false
		hold.tips[k] = tip
		hold.joints[k] = knee
	hold.lift = top
	return true


static func _steep(slope: float) -> float:
	return sqrt(1.0 + slope * slope)


# Half the blade's thickness, `u` from the joint to the claw point, as it is modelled.
static func _blade_half(u: float) -> float:
	if u < 0.5:
		return lerpf(0.023, 0.017, u * 2.0)
	return lerpf(0.013, 0.001, (u - 0.5) * 2.0)


# Lines along the underside of the strut and the blade, middle and edges.
func _toe_clear(skin: TriangleMesh, point: Vector3, normal: Vector3, out: Vector3,
		root: float, knee: float, end: float) -> bool:
	var across := normal.cross(out) * Rig.TOE_WIDE * 0.85
	var strut := STRUT_HALF * _steep((root - knee) / (Rig.JOINT_RADIUS - Rig.ROOT_RADIUS)) - SINK
	var blade := _steep((knee - end) / (TIP_RADIUS - Rig.JOINT_RADIUS))
	var low := point + out * 0.062 + normal * (lerpf(root, knee, 0.12) - strut)
	var joint := point + out * Rig.JOINT_RADIUS + normal * (knee - _blade_half(0.0) * blade + SINK)
	var half_way := point + out * lerpf(Rig.JOINT_RADIUS, TIP_RADIUS, 0.5) \
			+ normal * (lerpf(knee, end, 0.5) - _blade_half(0.5) * blade + SINK)
	# A little past the claw point, so an edge right beside it is met too.
	var tip := point + out * (TIP_RADIUS + 0.008) + normal * (end + 0.002)
	for side: float in [0.0, -1.0, 1.0]:
		var shift := across * side
		if not skin.intersect_segment(low + shift, joint + shift).is_empty() \
				or not skin.intersect_segment(joint + shift, half_way + shift * 0.75).is_empty() \
				or not skin.intersect_segment(half_way + shift * 0.75, tip + shift * 0.2).is_empty():
			return false
	return true


# The drawn wall's height over the box at this point; NAN where nothing is drawn.
static func _height(skin: TriangleMesh, point: Vector3, normal: Vector3) -> float:
	if skin == null:
		return 0.0
	var hit := skin.intersect_segment(point + normal * 0.3, point - normal * 0.25)
	return NAN if hit.is_empty() else ((hit.position as Vector3) - point).dot(normal)


# The highest of the middle and both edges of a toe; NAN if the middle is over nothing.
static func _widest(skin: TriangleMesh, point: Vector3, normal: Vector3, across: Vector3) -> float:
	var height := _height(skin, point, normal)
	if is_nan(height) or skin == null:
		return height
	for side: float in [-1.0, 1.0]:
		var edge := _height(skin, point + across * side, normal)
		if not is_nan(edge):
			height = maxf(height, edge)
	return height


# Sets an arm's toes to lie as a hold laid them.
func _close_toes(arm: Arm, hold: Hold) -> void:
	arm.drops = _drops(hold)
	arm.knees = Vector3(hold.knee(0), hold.knee(1), hold.knee(2))
	arm.roll = hold.roll


func _start_swing(arm: Arm, i: int, direction: Vector3, duration: float, destination: bool, supported: bool) -> void:
	# Stored relative to the body, so a reach does not trail behind it.
	arm.start = (arm.wrist if arm.has_pose else _fold_wrist(arm, i)) - _input.feet
	arm.goal.copy(_best)
	arm.roll = arm.goal.roll
	arm.heading = direction
	arm.progress = 0.0
	arm.duration = minf(duration, 0.11) if destination else duration
	if not supported and not destination:
		arm.duration = SWING_CATCH
	arm.state = State.SWINGING
	if not destination:
		_turn = 1 - i


func _swing(arm: Arm, i: int, delta: float, destination: bool) -> void:
	var rate := delta / arm.duration
	# Finish before the partner runs out of reach.
	if _other.state == State.PLANTED and not destination:
		rate = maxf(rate, (1.0 - arm.progress) * delta / maxf(_other.life - delta, delta))
	rate = minf(rate, MAX_RATE)
	arm.progress = minf(1.0, arm.progress + rate)
	var normal := arm.goal.normal
	var wrist := arm.goal.wrist()
	var limit := REACH if destination else EDGE_REACH
	var in_reach := wrist.distance_squared_to(arm.shoulder) <= limit * limit
	if arm.progress >= 1.0 and (in_reach or not destination):
		_close_toes(arm, arm.goal)
		if in_reach and _verify(arm.goal) and _solve(arm, i, wrist, normal, arm.goal.point, true):
			arm.hold.copy(arm.goal)
			arm.planted_feet = _input.feet
			arm.state = State.PLANTED
			arm.settle = 0.0
			arm.life = _hold_time(arm, -1.0 if i == 0 else 1.0, wrist)
			_commit(arm, wrist, normal)
			return
		# A landing hold refused from here may still fit from the next tick's place.
		if not destination:
			arm.state = State.FOLDED
		elif in_reach and _other.state == State.PLANTED and _other.hold.rid != arm.goal.rid:
			# Let go of the wall left behind, which is in the way of this one.
			_other.state = State.FOLDED
			_other.visible = false
		return

	# Slow to leave, fastest at contact.
	var t := arm.progress * arm.progress * (1.6 - 0.6 * arm.progress)
	var target := (_input.feet + arm.start).lerp(wrist, t) + normal * (sin(PI * arm.progress) * SWING_LIFT)
	var offset := (target - arm.goal.point).dot(normal)
	target += normal * maxf(0.0, CLAW_DEPTH + arm.goal.lift - offset)
	target = arm.shoulder + (target - arm.shoulder).limit_length(REACH if destination else CLIMB_CAP)
	arm.drops = Vector3.ONE * -1.0
	arm.anchor = 1.0
	if _solve(arm, i, target, normal, arm.goal.point, true):
		_commit(arm, target, normal)


func _plant_pose(arm: Arm, i: int) -> bool:
	var wrist := arm.hold.wrist()
	_close_toes(arm, arm.hold)
	arm.anchor = 1.0
	if arm.jolt and arm.settle >= SETTLE_TIME:
		arm.jolt = false
	if arm.jolt and arm.settle > 0.0:
		var kick := (OWN_JOLT if _input.screen.enabled else JOLT) * exp(-arm.settle / 0.09) * absf(sin(arm.settle * 26.0))
		wrist += arm.hold.normal * kick
		arm.drops += Vector3.ONE * kick
		arm.knees += Vector3.ONE * kick
	if not _solve(arm, i, wrist, arm.hold.normal, arm.hold.point, true):
		return false
	_commit(arm, wrist, arm.hold.normal)
	return true


func _fold_wrist(arm: Arm, i: int) -> Vector3:
	return arm.shoulder + _frame * Vector3((-1.0 if i == 0 else 1.0) * 0.2, -0.5, 0.2)


func _fold(arm: Arm, i: int, forced: bool, delta: float) -> void:
	if forced and not arm.last_resort:
		last_resort_folds += 1
	arm.last_resort = forced
	var goal := _fold_wrist(arm, i)
	arm.drops = Vector3.ONE * -1.0
	var down := (Vector3.UP + _back * 0.35).normalized()
	arm.anchor = 1.0
	var wrist := arm.wrist.lerp(goal, 1.0 - exp(-18.0 * delta)) if arm.has_pose and not forced else goal
	# On the way back the open claw may not sweep through the torso.
	if not _body_clear(wrist, wrist, GRIP_RADIUS + 0.035):
		wrist = goal
	if _solve(arm, i, wrist, _wall_normal if _wall_plane.is_finite() else _back, _wall_plane, true, true):
		_commit(arm, wrist, down)
	elif wrist != goal and _solve(arm, i, goal, _wall_normal if _wall_plane.is_finite() else _back, _wall_plane, true, true):
		_commit(arm, goal, down)
	else:
		arm.visible = false


func _commit(arm: Arm, wrist: Vector3, normal: Vector3) -> void:
	arm.elbow = _solved_elbow
	arm.bend = _solved_bend
	arm.wrist = wrist
	arm.normal = normal
	arm.visible = true
	arm.has_pose = true
	# The elbow rings briefly after a hard contact; lengths and the claw do not change.
	if arm.state == State.PLANTED and arm.settle > 0.0 and arm.settle < SETTLE_TIME:
		var axis := (wrist - arm.shoulder).normalized()
		var angle := (JOLT_ANGLE if arm.jolt else SETTLE_ANGLE) * exp(-arm.settle / 0.05) * cos(arm.settle * 55.0)
		var rung := arm.shoulder + (arm.elbow - arm.shoulder).rotated(axis, angle)
		# The ring may not carry the housing into anything.
		if _clear_housing(rung, wrist) and _clear(arm.shoulder, rung, UPPER_RADIUS + COLLAR) \
				and _clear(rung, wrist, FORE_RADIUS + COLLAR) and _body_clear(rung, rung, ELBOW_RADIUS):
			arm.elbow = rung


func _solve(arm: Arm, i: int, wrist: Vector3, normal: Vector3, plane: Vector3,
		check_geometry: bool, folded: bool = false, future: bool = false) -> bool:
	var shoulder := arm.shoulder
	var axis := wrist - shoulder
	var distance := axis.length()
	if distance < 0.12 or distance > REACH:
		_search_gap = maxi(_search_gap, Gap.REACH_OR_OBSTRUCTION)
		return false
	axis /= distance
	var fore := Rig.fore(distance)
	var along := (UPPER * UPPER + distance * distance - fore * fore) / (2.0 * distance)
	var height := sqrt(maxf(0.0, UPPER * UPPER - along * along))
	var side := _side(i)
	# Elbows out to the sides, level with the shoulder or lower; never hooked over the head.
	var pole := side * 0.9 + normal * 0.25 + _back * 0.45 + Vector3.DOWN * 0.25
	if folded:
		pole = side * 0.7 + _back * 0.6 + Vector3.DOWN * 0.35
	var ceiling := _body_feet.y + _input.height - 0.1
	for route in 4:
		var bend := pole
		match route:
			0:
				if not arm.bend.is_zero_approx() and not folded:
					bend = arm.bend.lerp(pole, 0.18)
			2: bend = side * 0.56 + normal * 0.30 + Vector3.DOWN
			3: bend = side * 0.62 + normal * 0.89
		bend = bend.slide(axis).normalized()
		if bend.is_zero_approx():
			continue
		var elbow := shoulder + axis * along + bend * height
		# A raised elbow only when nothing else reaches.
		if route < 3 and not folded and not future and elbow.y > ceiling and _input.attached:
			continue
		if plane.is_finite() and ((shoulder - plane).dot(normal) < UPPER_RADIUS \
				or (elbow - plane).dot(normal) < ELBOW_RADIUS or (wrist - plane).dot(normal) < FORE_RADIUS):
			continue
		if not _body_clear(shoulder.lerp(elbow, UPPER_FREE), elbow, UPPER_RADIUS) \
				or not _body_clear(elbow, elbow, ELBOW_RADIUS + 0.03) or not _body_clear(elbow, wrist, FORE_RADIUS) \
				or (not folded and not _body_clear(wrist, wrist, GRIP_RADIUS + 0.02 if arm.drops.x < 0.0 else Rig.FOOT_BODY)):
			continue
		if not future and not _separate(shoulder, elbow, wrist):
			continue
		if check_geometry and (not _clear(shoulder, elbow, UPPER_RADIUS + COLLAR) \
				or not _clear(elbow, wrist, FORE_RADIUS + COLLAR) \
				or not _clear_housing(elbow, wrist)):
			continue
		_solved_elbow = elbow
		_solved_bend = bend
		return true
	_search_gap = maxi(_search_gap, Gap.REACH_OR_OBSTRUCTION)
	return false


# How far a segment stays outside the torso and head's clearance.
func _body_room(a: Vector3, b: Vector3) -> float:
	var low := _body_feet + _frame * (Vector3.UP * 0.32)
	var high := _body_feet + _frame * (Vector3.UP * (_input.height - 0.15))
	var points := Geometry3D.get_closest_points_between_segments(a, b, low, high)
	return points[0].distance_to(points[1]) - BODY_CLEARANCE


func _body_clear(a: Vector3, b: Vector3, radius: float) -> bool:
	var low := _body_feet + _frame * (Vector3.UP * 0.32)
	var high := _body_feet + _frame * (Vector3.UP * (_input.height - 0.15))
	return _segments_far(a, b, low, high, BODY_CLEARANCE + radius)


func _separate(a: Vector3, b: Vector3, c: Vector3) -> bool:
	# A reaching arm gives way to a planted one, never the other way round.
	# The claw that only shows the landing grab gets in nobody's way.
	if not _other.visible or _other.show > 0.0:
		return true
	var x := _other.shoulder
	var y := _other.elbow
	var z := _other.wrist
	return _segments_far(a, b, x, y, 2.0 * UPPER_RADIUS) \
		and _segments_far(a, b, y, z, UPPER_RADIUS + GRIP_RADIUS) \
		and _segments_far(b, c, x, y, GRIP_RADIUS + UPPER_RADIUS) \
		and _segments_far(b, c, y, z, 2.0 * GRIP_RADIUS) \
		and _segments_far(b, b, y, y, 2.0 * ELBOW_RADIUS) \
		and _segments_far(b, b, x, y, ELBOW_RADIUS + UPPER_RADIUS) \
		and _segments_far(b, b, y, z, ELBOW_RADIUS + FORE_RADIUS) \
		and _segments_far(y, y, a, b, ELBOW_RADIUS + UPPER_RADIUS) \
		and _segments_far(y, y, b, c, ELBOW_RADIUS + FORE_RADIUS)


static func _segments_far(a: Vector3, b: Vector3, c: Vector3, d: Vector3, distance: float) -> bool:
	var points := Geometry3D.get_closest_points_between_segments(a, b, c, d)
	return points[0].distance_squared_to(points[1]) >= distance * distance


# The elbow housing is longer along the forearm than a ball.
func _clear_housing(elbow: Vector3, wrist: Vector3) -> bool:
	var along := (wrist - elbow).normalized()
	return _clear(elbow - along * 0.03, elbow + along * 0.05, ELBOW_RADIUS + COLLAR)


func _clear(a: Vector3, b: Vector3, radius: float) -> bool:
	if shapes >= SHAPE_CAP:
		return false
	_capsule.radius = radius
	_capsule.height = a.distance_to(b) + 2.0 * radius
	_shape.transform = Transform3D(Arm.link_basis(b - a), (a + b) * 0.5)
	shapes += 1
	return _input.space.intersect_shape(_shape, 1).is_empty()


func _verify(hold: Hold) -> bool:
	if not is_instance_valid(hold.collider) or overlaps_opening(hold.collider, hold.point, hold.normal):
		return false
	if not _at_contact(hold, hold.point):
		return false
	return _verify_tips(hold)


func _verify_tips(hold: Hold) -> bool:
	for i in 3:
		if not _at_contact(hold, hold.point + claw_offset(hold.normal, i, TIP_RADIUS, hold.roll)):
			return false
	return true


static func claw_offset(normal: Vector3, i: int, radius: float, roll: float = 0.0) -> Vector3:
	# A floor or ceiling has no "up" across it; the toes still splay.
	var across := Vector3.UP.cross(normal) if absf(normal.y) < 0.99 else Vector3.RIGHT
	across = across.normalized()
	var up := normal.cross(across)
	var angle := TAU * i / 3.0 + PI * 0.5 + roll
	return (across * cos(angle) + up * sin(angle)) * radius


func _at_contact(hold: Hold, point: Vector3) -> bool:
	var hit := _cast(point + hold.normal * 0.09, point - hold.normal * 0.045)
	return (_wall_hit(hit) or (hold.normal.y >= 0.99 and _floor_hit(hit)) or (hold.normal.y < CEILING_Y and _ceiling_hit(hit))) and hit.rid == hold.rid and (hit.normal as Vector3).dot(hold.normal) >= FACE_DOT \
		and (hit.position as Vector3).distance_squared_to(point) <= CONTACT_TOLERANCE * CONTACT_TOLERANCE


func _cast(from: Vector3, to: Vector3) -> Dictionary:
	if rays >= RAY_CAP:
		return {}
	rays += 1
	_ray.from = from
	_ray.to = to
	return _input.space.intersect_ray(_ray)


static func _wall_hit(hit: Dictionary) -> bool:
	if hit.is_empty():
		return false
	var collider := hit.collider as CollisionObject3D
	var normal: Vector3 = hit.normal
	return collider != null and (collider.collision_layer & Tuning.LEVEL_MASK) == Tuning.CLIMBABLE_LAYER \
		and not normal.is_zero_approx() and absf(normal.y) <= Tuning.WALL_MAX_NORMAL_Y


static func _floor_hit(hit: Dictionary) -> bool:
	if hit.is_empty():
		return false
	var collider := hit.collider as CollisionObject3D
	return collider != null and (collider.collision_layer & Tuning.LEVEL_MASK) != 0 and (hit.normal as Vector3).y >= 0.99


static func _ceiling_hit(hit: Dictionary) -> bool:
	if hit.is_empty():
		return false
	var collider := hit.collider as CollisionObject3D
	return collider != null and (collider.collision_layer & Tuning.LEVEL_MASK) != 0 and (hit.normal as Vector3).y < CEILING_Y


static func overlaps_opening(collider: CollisionObject3D, point: Vector3, normal: Vector3) -> bool:
	# Openings are in the walls, never in a roof.
	if absf(normal.y) > 0.5 or not collider.has_meta(OPENINGS):
		return false
	var faces: Array = collider.get_meta(OPENINGS)
	var local_normal := collider.global_basis.transposed() * normal
	var index := 0 if local_normal.z > 0.5 else (1 if local_normal.x > 0.5 else (2 if local_normal.z < -0.5 else 3))
	var face: Array = faces[index]
	var offset := collider.to_local(point) - (face[0] as Vector3)
	var uv := Vector2(offset.dot(face[1]), offset.y)
	for rect: Rect2 in face[2]:
		if rect.has_point(uv):
			return true
	return false
