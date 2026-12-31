extends RefCounted
## The arms move the body: claws follow the timing movement publishes (pull_count, arm_phase, arm_target).
## Climbing: one arm at a time swings ahead and stops dead on the wall as the count steps; the other
## holds and pulls, scraping if it must. A transfer shoots both arms out, bites, hauls and settles.

const Solver = preload("res://player/climber_arms/arm_solver.gd")
const Rig = preload("res://player/climber_arms/arm_rig.gd")
const Tuning = preload("res://core/tuning.gd")

enum { NONE, REACH, BITE, PULL, SETTLE } # player.ArmPhase

# The pull's speed curve, as movement has it.
const CURVE := 3.0 - 6.0 * (1.0 - Tuning.CLIMB_PULL_LOW) / (Tuning.CLIMB_PULL_PEAK - Tuning.CLIMB_PULL_LOW)
const PUNCH := 0.07 # a swing with no warning: the first pull from a hang
const REGRIP := 0.14 # a quiet change of hold
const LIFT := 0.24 # a swinging claw stands this far off the wall
# Where a claw may be, from its own shoulder: along the wall up or down, and from the body's middle.
const HIGH := 1.6
const LOW := -1.45
const NEAR_SIDE := 0.34
const FAR_SIDE := 1.35
# Under a ceiling the claws plant this far to their own side of the body.
const HANG_SIDE := 0.46
const LIP_LEFT := 1.0 # a lip grip this far above its shoulder is let go for the face below
const HANG_IN: Array[float] = [0.0, 0.55, 1.0]
# Places tried round the wanted one: across (own side positive), up.
const SPOTS: Array[Vector2] = [Vector2(0, 0), Vector2(0.18, 0.0), Vector2(0, -0.25), Vector2(-0.14, 0.0),
	Vector2(0.18, -0.5), Vector2(0, 0.25), Vector2(0.4, -0.2), Vector2(0, -0.8)]

# Ways out for an elbow: to its side, up, behind.
const WAYS: Array[Vector3] = [Vector3(1, -0.35, 0.3), Vector3(1, -1, 0), Vector3(1, 0.35, 0), Vector3(1, -0.35, -0.5),
	Vector3(0.3, -1, 0.3), Vector3(0.6, 0.2, 1), Vector3(0.6, 1, 0.4), Vector3(0, 1, 0.8), Vector3(-0.2, 0.4, 1),
	Vector3(1, 1, -0.3), Vector3(0.4, -0.5, 1)]

class Claw:
	var hold := Solver.Hold.new()
	var goal := Solver.Hold.new()
	var grip := Solver.Hold.new() # of a thrown claw, far from the body
	var kept := false # still in that hold: it lets go with a swing, not a scrape
	var held := false
	var swinging := false
	var age := 0.0
	var time := 0.1
	var from := Vector3.ZERO # from the feet
	var loud := false # landing this swing is a plant
	var was := Vector3.ZERO # wrist last tick
	var way := Vector3.ZERO # shoulder to elbow last tick
	var aimed := Vector3.ZERO # feet the swing was aimed from
	var again := false
	var bow := Vector3.ZERO # out round a lip the straight way would cut through

## Claws that planted this tick: [point, normal, speed]. `bites` are the claws of a transfer's bite.
var plants: Array = []
var bites: Array = []
var claws: Array[Claw] = [Claw.new(), Claw.new()]
var _count := -1
var _since := 10.0
var _lead := 0 # the arm that plants at the next step
var _start := Vector3.ZERO # feet at the last step
var _phase := NONE
var _age := 0.0
var _reach_time := 0.1
var _back := 0.0 # seconds left of the arms snapping back
var _bitten := false
var _was_held: Array[bool] = [false, false]


func reset() -> void:
	for claw in claws:
		claw.held = false
		claw.swinging = false
		claw.loud = false
	_count = -1
	_since = 10.0
	_phase = NONE
	_back = 0.0


# Both claws are on the wall and neither is on its way anywhere.
func holding() -> bool:
	return _phase == NONE and _back <= 0.0 and claws[0].held and claws[1].held \
		and not claws[0].swinging and not claws[1].swinging


## Poses both arms and returns true while the wall or a transfer has them.
func drive(s: Solver, delta: float) -> bool:
	var input := s._input
	plants.clear()
	bites.clear()
	if input.pulls < 0:
		return false
	s._chest = s._chest_frame() if input.attached else s._frame
	var yaw := input.body_basis.get_euler().y
	for i in 2:
		var arm := s.arms[i]
		arm.shoulder = input.feet + s._chest * s._carrier(-1.0 if i == 0 else 1.0, yaw, arm.ring)
		arm.frame = s._chest
	var stepped := _count >= 0 and input.pulls != _count
	_count = input.pulls
	_since = 0.0 if stepped else _since + delta
	if input.arm_phase != NONE:
		_transfer(s, delta)
		return true
	if _phase != NONE:
		_end_transfer()
	if _back > 0.0:
		_snap_back(s, delta)
		return true
	if not input.attached or input.dash:
		for claw in claws:
			claw.held = false
			claw.swinging = false
			claw.loud = false
		return false
	_climb(s, delta, stepped)
	return true


# ---------------- climbing ----------------
func _climb(s: Solver, delta: float, stepped: bool) -> void:
	var input := s._input
	var normal := s._wall_normal
	var speed := input.velocity.slide(normal).length()
	var pulling := _since < Tuning.CLIMB_PULL_PERIOD + 0.05 and speed > 0.5
	var head := input.feet + Vector3.UP * (input.height + 0.1)
	var over := not s._hang and s._cast(head, head - normal * (Tuning.WALL_STANDOFF + 0.35)).is_empty()
	if stepped:
		_start = input.feet
		var claw := claws[_lead]
		if claw.swinging and claw.goal.wrist().distance_to(s.arms[_lead].shoulder) <= Solver.REACH:
			claw.loud = true
			claw.age = claw.time
		elif _aim(s, _lead, input.feet, claw.goal):
			_swing(s, _lead, PUNCH, true)
		else:
			# Nothing new to take: the hold it has takes the strain.
			_plant_event(claw.hold, 0.0)
		_lead = 1 - _lead
	for i in 2:
		var claw := claws[i]
		var arm := s.arms[i]
		var side := -1.0 if i == 0 else 1.0
		var across := s._side(i).slide(normal).normalized()
		if over and claw.held and claw.hold.normal.y < 0.7 and not claws[1 - i].swinging:
			var edge := input.feet + across * 0.45 - normal * Tuning.WALL_STANDOFF
			if _lip(s, i, Vector3(edge.x, input.feet.y + 2.3, edge.z), normal, claw.goal):
				_swing(s, i, REGRIP * 0.5, false)
		if not claw.held and not claw.swinging:
			# Just arrived on a wall: straight to a hold, the other a moment behind.
			if _aim(s, i, input.feet, claw.goal):
				var bare := not claws[1 - i].held
				_swing(s, i, delta if bare else REGRIP, false)
		elif claw.held and claw.hold.normal.dot(normal) < 0.7 and not claw.swinging and (claw.hold.normal.y < 0.7 \
				or s._hang or claw.hold.wrist().y - arm.shoulder.y > LIP_LEFT):
			# Round a corner: this claw's face is no longer the one held. A lip is kept until it is far overhead.
			if _aim(s, i, input.feet, claw.goal):
				_swing(s, i, REGRIP, false)
		elif pulling and i == _lead and not claw.swinging and claws[1 - i].held and not claws[1 - i].loud:
			# The free arm goes ahead to where the next step will need it.
			claw.aimed = _ahead(s)
			if _aim(s, i, claw.aimed, claw.goal):
				_swing(s, i, maxf(Tuning.CLIMB_PULL_PERIOD - _since, PUNCH), false)
		elif claw.held and not claw.swinging and not pulling and speed < 0.5 and not claws[1 - i].swinging:
			# Hanging: a claw left far below, above or aside moves to a comfortable hold, once.
			var from := claw.hold.wrist() - arm.shoulder
			var lateral := (claw.hold.wrist() - input.feet).dot(across)
			if from.y < -0.55 or from.y > 0.95 or lateral < NEAR_SIDE - 0.08 or lateral > 1.1 \
					or from.length() > Solver.EDGE_REACH or (s._hang and Vector2(from.x, from.z).length() > 0.8):
				if _aim(s, i, input.feet, claw.goal) and claw.goal.wrist().distance_to(claw.hold.wrist()) > 0.3:
					_swing(s, i, REGRIP, false)
		if claw.swinging:
			# Still ahead of the step: keep aiming until the last third.
			if pulling and i == _lead and not claw.loud and not claw.again and claw.age > claw.time * 0.45:
				# One look back: the aim moves only if the climber has changed course.
				claw.again = true
				var ahead := _ahead(s)
				if (ahead - claw.aimed).length_squared() > 0.16:
					_aim(s, i, ahead, claw.goal)
					claw.aimed = ahead
				claw.time = maxf(Tuning.CLIMB_PULL_PERIOD - _since + claw.age, PUNCH)
			_fly(s, i, delta)
		elif claw.held:
			claw.kept = claw.kept and not pulling
			if not claw.kept:
				_drag(s, i, side)
			_grip(s, i, claw.hold)


# Where the feet will be when the count next steps.
func _ahead(s: Solver) -> Vector3:
	var input := s._input
	var t := clampf(_since / Tuning.CLIMB_PULL_PERIOD, 0.0, 1.0)
	var done := _area(t)
	var full := Tuning.CLIMB_PULL_PERIOD * Tuning.CLIMB_SPEED
	var share := 1.0
	if done > 0.15:
		share = clampf(input.feet.distance_to(_start) / (done * full), 0.0, 1.1)
	return input.feet + input.velocity.slide(s._wall_normal).normalized() * full * (1.0 - done) * share


static func _area(t: float) -> float:
	var span := Tuning.CLIMB_PULL_PEAK - Tuning.CLIMB_PULL_LOW
	return Tuning.CLIMB_PULL_LOW * t + span * t * (1.0 - t * (0.5 * (1.0 + CURVE) - t * CURVE / 3.0))


# A hold for arm i with the feet at `feet`: ahead of the movement, at its own side.
func _aim(s: Solver, i: int, feet: Vector3, into: Solver.Hold) -> bool:
	var input := s._input
	var normal := s._wall_normal
	var across := s._side(i).slide(normal).normalized()
	if s._hang:
		# Overhead: each claw to its own side, reaching well ahead of the way the body goes.
		var on := input.velocity.slide(normal)
		var lead := on.normalized() * 0.55 if on.length() > 0.5 else -s._back * 0.05
		var at := feet + across * HANG_SIDE + lead
		at.y = s._deck_y
		# Coming back under a lip the deck begins further in than that: back the way of the face just left.
		for k in HANG_IN.size():
			if _find(s, i, at - s._face * HANG_IN[k], normal, across, into):
				return true
		return false
	var up := Vector3.UP.slide(normal).normalized()
	var shoulder := s.arms[i].shoulder + (feet - input.feet)
	var way := input.velocity.slide(normal)
	way = way.normalized() if way.length() > 0.5 else Vector3.ZERO
	var height := 0.3
	var lateral := 0.62
	if not way.is_zero_approx():
		var rise := way.dot(up)
		height = rise * 1.35 + 0.55 * (1.0 - absf(rise))
		lateral = clampf(0.55 + way.dot(across) * 0.9, NEAR_SIDE + 0.08, FAR_SIDE - 0.1)
	var want := feet + across * lateral
	want.y = shoulder.y + clampf(height, LOW + 0.2, HIGH - 0.15)
	want -= normal * (want - feet).dot(normal) + normal * Tuning.WALL_STANDOFF
	return _find(s, i, want, normal, across, into)


func _find(s: Solver, i: int, want: Vector3, normal: Vector3, across: Vector3, into: Solver.Hold) -> bool:
	var up := normal.cross(across) if s._hang else Vector3.UP.slide(normal).normalized()
	var other := claws[1 - i]
	for k in SPOTS.size():
		var point := want + across * SPOTS[k].x + up * SPOTS[k].y
		if other.held and other.hold.point.distance_squared_to(point) < 0.14:
			continue
		if _touch(s, i, point, normal, into):
			return true
	return _lip(s, i, want, normal, into)


# A hold on whatever is drawn here, recessed or proud, without laying each toe on it.
func _touch(s: Solver, i: int, point: Vector3, normal: Vector3, into: Solver.Hold) -> bool:
	if not s._sample(point, normal, false):
		return false
	var found := s._candidate
	var height := 0.0
	if found.collider.has_meta(Solver.SKIN):
		var skin: TriangleMesh = found.collider.get_meta(Solver.SKIN)
		var hit := skin.intersect_segment(found.point + found.normal * 0.3, found.point - found.normal * 0.6)
		if hit.is_empty():
			return false
		height = ((hit.position as Vector3) - found.point).dot(found.normal)
	_flat(into, found.point, found.normal, found.rid, found.collider, height, i)
	# Each toe reaches down, or stops short, to what is drawn under its own tip.
	if found.collider.has_meta(Solver.SKIN):
		for k in 3:
			var tip := found.point + Solver.claw_offset(found.normal, k, Rig.TIP_RADIUS, into.roll)
			var under := Solver._height(found.collider.get_meta(Solver.SKIN) as TriangleMesh, tip, found.normal)
			if not is_nan(under):
				into.tips[k] = under
				into.joints[k] = maxf(height, under) + Rig.TOE_HALF
	return true


static func _flat(into: Solver.Hold, point: Vector3, normal: Vector3, rid: RID, collider: CollisionObject3D,
		height: float, i: int) -> void:
	into.point = point
	into.normal = normal
	into.rid = rid
	into.collider = collider
	into.tips = Vector3.ONE * height
	into.joints = Vector3.ONE * (height + Rig.TOE_HALF)
	into.lift = height
	into.roll = 0.5236 * (-1.0 if i == 0 else 1.0)


# Over the top of the wall: the claws hook onto the roof's edge.
func _lip(s: Solver, i: int, want: Vector3, normal: Vector3, into: Solver.Hold) -> bool:
	if normal.y < Solver.CEILING_Y:
		# Below a ceiling there is only the floor to find.
		return false
	var inward := want - normal * 0.14
	var from := Vector3(inward.x, want.y, inward.z)
	var hit := s._cast(from, from + Vector3.DOWN * 2.6)
	if hit.is_empty() or (hit.normal as Vector3).y < 0.7 or (hit.position as Vector3).y > want.y - 0.001:
		return false
	_flat(into, hit.position, hit.normal, hit.rid, hit.collider, 0.0, i)
	return true


# Over the lip there is no wall at head height: both claws go to the edge.
func _swing(s: Solver, i: int, time: float, loud: bool) -> void:
	var claw := claws[i]
	var arm := s.arms[i]
	var at := claw.was if claw.held or claw.swinging else s._fold_wrist(arm, i)
	claw.from = at - s._input.feet
	claw.bow = Vector3.ZERO
	if claw.held and claw.hold.normal.dot(claw.goal.normal) < 0.7:
		# Onto another face. Round a lip the way over is out past both of them.
		var to := claw.goal.wrist()
		if not s._cast(at, to).is_empty():
			var out := claw.hold.normal + claw.goal.normal
			if out.length_squared() < 0.1:
				out = s._face # top to underside: out past the edge
			claw.bow = out.normalized() * (at.distance_to(to) * 0.55 + 0.25)
	claw.swinging = true
	claw.held = false
	claw.kept = false
	claw.loud = loud
	claw.again = false
	claw.age = 0.0
	claw.time = time


func _fly(s: Solver, i: int, delta: float) -> void:
	var claw := claws[i]
	var arm := s.arms[i]
	claw.age += delta
	var p := clampf(claw.age / claw.time, 0.0, 1.0)
	if p >= 1.0 - 0.001:
		var end := claw.goal.wrist()
		var speed := claw.was.distance_to(end) / delta
		claw.hold.copy(claw.goal)
		claw.swinging = false
		claw.held = true
		if claw.loud:
			claw.loud = false
			_plant_event(claw.hold, speed)
		_grip(s, i, claw.hold)
		return
	# Off slowly, then faster all the way in: it stops dead.
	var t := pow(p, 2.2)
	var normal := claw.goal.normal
	var wrist := (s._input.feet + claw.from).lerp(claw.goal.wrist(), t) + normal * (sin(PI * pow(p, 0.7)) * LIFT) \
		+ claw.bow * sin(PI * t)
	arm.state = Solver.State.SWINGING
	arm.drops = Vector3.ONE * -1.0
	_set_arm(s, i, arm.shoulder + (wrist - arm.shoulder).limit_length(Solver.REACH), normal)


# The body has carried a planted claw out of reach: it stays on the wall and scrapes along after it.
func _drag(s: Solver, i: int, side: float) -> void:
	var claw := claws[i]
	var arm := s.arms[i]
	var normal := claw.hold.normal
	if normal.y > 0.7:
		return
	var across := s._side(i).slide(normal).normalized()
	var wrist := claw.hold.wrist()
	var shift := Vector3.ZERO
	var height := wrist.y - arm.shoulder.y
	shift.y = clampf(height, LOW, HIGH) - height
	var lateral := (wrist - s._input.feet).dot(across)
	shift += across * (clampf(lateral, NEAR_SIDE, FAR_SIDE) - lateral)
	var far := wrist + shift - arm.shoulder
	var out := far.dot(normal)
	var along := far - normal * out
	var room := sqrt(maxf(Solver.REACH * Solver.REACH - out * out - 0.02, 0.04))
	shift += along.limit_length(room) - along
	if shift.length_squared() < 0.000025:
		return
	if not _touch(s, i, claw.hold.point + shift, normal, claw.goal) and not _lip(s, i, wrist + shift, normal, claw.goal):
		return
	claw.hold.copy(claw.goal)


func _grip(s: Solver, i: int, hold: Solver.Hold) -> void:
	var arm := s.arms[i]
	# An unmoved claw keeps its toes as they are.
	if arm.state != Solver.State.PLANTED or arm.hold.point != hold.point or arm.hold.lift != hold.lift:
		arm.state = Solver.State.PLANTED
		arm.hold.copy(hold)
		s._close_toes(arm, hold)
		if hold.normal.y > 0.7:
			# The toe over the edge curls down the face.
			for k in 3:
				if Solver.claw_offset(hold.normal, k, 1.0, hold.roll).dot(s._wall_normal) > 0.4:
					arm.drops[k] = Rig.CLAW_DEPTH + 0.13
					arm.knees[k] = 0.04
	_set_arm(s, i, hold.wrist(), hold.normal)


# The arm from its shoulder to this claw: bent as usual, or telescoped far past that.
func _set_arm(s: Solver, i: int, wrist: Vector3, normal: Vector3) -> void:
	var arm := s.arms[i]
	claws[i].was = wrist
	arm.wrist = wrist
	arm.normal = normal
	arm.anchor = 1.0
	arm.visible = true
	arm.has_pose = true
	arm.driven = true
	arm.elbow = _elbow(s, i, wrist)


# The elbow for this claw: as before if that still passes the trunk, else the clearest way out, side first.
# The forearm telescopes to whatever that needs.
func _elbow(s: Solver, i: int, wrist: Vector3) -> Vector3:
	var arm := s.arms[i]
	var low := s._input.feet + s._chest * (Vector3.UP * 0.32)
	var high := s._input.feet + s._chest * (Vector3.UP * (s._input.height - 0.15))
	var shoulder := arm.shoulder
	var ahead := (wrist - shoulder).normalized()
	var side := s._chest.x * (-1.0 if i == 0 else 1.0)
	var back := s._chest.z
	var long := shoulder.distance_to(wrist) > Solver.REACH
	var best := Vector3.ZERO
	var room := -INF
	for k in WAYS.size() + 1:
		var way := claws[i].way
		if k > 0:
			var w := WAYS[k - 1]
			way = (side * w.x + Vector3.UP * w.y + back * w.z + ahead * (1.0 if long else 0.45)).normalized()
		if way.is_zero_approx():
			continue
		var elbow := shoulder + way * Rig.UPPER
		var fore := elbow.distance_to(wrist)
		if not long and (fore > Rig.FORE_MAX or fore < Rig.FORE_MIN - 0.06 or way.angle_to((wrist - elbow) / fore) > Rig.BENT_MAX):
			continue
		var points := Geometry3D.get_closest_points_between_segments(elbow, wrist, low, high)
		var free := points[0].distance_to(points[1]) - Solver.BODY_CLEARANCE - Rig.FORE_RADIUS
		points = Geometry3D.get_closest_points_between_segments(shoulder.lerp(elbow, 0.45), elbow, low, high)
		free = minf(free, points[0].distance_to(points[1]) - Solver.BODY_CLEARANCE - Rig.UPPER_RADIUS)
		# Never into the wall.
		if not long and claws[i].held:
			free = minf(free, (elbow - wrist).dot(claws[i].hold.normal) + Rig.CLAW_DEPTH - Rig.ELBOW_RADIUS)
		if s._hang:
			free = minf(free, s._deck_y - elbow.y - Rig.ELBOW_RADIUS)
		# Under a deck and round its lip neither link may pass through it.
		if (s._hang or s._turned_for < 0.8) and (not s._cast(shoulder, elbow).is_empty() or not s._cast(elbow, wrist).is_empty()):
			free -= 1.0
		# Short forearms are preferred, as arms stay bent and short.
		var score := minf(free, 0.03) - (0.0 if long else maxf(0.0, fore - Rig.fore(shoulder.distance_to(wrist))) * 0.02)
		if score > room:
			room = score
			best = elbow
		if k == 0 and free > 0.02:
			break
	if room == -INF:
		best = Solver._bent(shoulder, wrist, side + Vector3.DOWN * 0.3)
	claws[i].way = (best - shoulder).normalized()
	return best


func _plant_event(hold: Solver.Hold, speed: float) -> void:
	if is_instance_valid(hold.collider):
		plants.append([hold.point + hold.normal * hold.lift, hold.normal, speed])


# ---------------- transfers ----------------
func _transfer(s: Solver, delta: float) -> void:
	var input := s._input
	var phase := input.arm_phase
	if _phase == NONE:
		_launch(s)
	var changed := phase != _phase
	_phase = phase
	_age = delta if changed else _age + delta
	var biting := phase >= BITE and not _bitten
	_bitten = _bitten or phase >= BITE
	for i in 2:
		var claw := claws[i]
		var arm := s.arms[i]
		var goal := claw.goal.wrist()
		if phase == REACH:
			var p := clampf(_age / _reach_time, 0.0, 1.0)
			arm.state = Solver.State.FLYING
			arm.drops = Vector3.ONE * -1.0
			_set_arm(s, i, (input.feet + claw.from).lerp(goal, p * (2.0 - p)) if p < 1.0 else goal, claw.goal.normal)
			if p >= 1.0:
				s._close_toes(arm, claw.goal)
				_set_arm(s, i, goal, claw.goal.normal)
			continue
		arm.state = Solver.State.FLYING
		s._close_toes(arm, claw.goal)
		_set_arm(s, i, goal, claw.goal.normal)
		if phase == SETTLE:
			# The elbows take the stop.
			var ring := exp(-_age / 0.04) * sin(_age * 70.0) * 0.13
			var axis := (goal - arm.shoulder).normalized()
			arm.elbow = arm.shoulder + (arm.elbow - arm.shoulder).rotated(axis.cross(Vector3.UP).normalized(), ring)
		if biting:
			bites.append([claw.goal.point + claw.goal.normal * claw.goal.lift, claw.goal.normal,
				claw.was.distance_to(input.feet) / maxf(_reach_time, delta)])


func _launch(s: Solver) -> void:
	var input := s._input
	var eye := input.feet + Vector3.UP * (input.height - 0.18)
	var way := input.arm_target - eye
	var distance := way.length()
	way /= maxf(distance, 0.001)
	_reach_time = maxf(Tuning.TRANSFER_ARM_TIME * distance / Tuning.TRANSFER_REACH * 0.92, 0.001)
	_bitten = false
	_back = 0.0
	var hit := s._cast(input.arm_target - way * 0.7, input.arm_target + way * 0.7)
	var normal := -way
	if not hit.is_empty():
		normal = hit.normal
	# The same sideways axis the toes are laid out on, so one of them points at the target.
	var across := s._across(normal)
	# Toes on a floor are turned from the world's right (claw_offset), not from the climber's.
	var turned := atan2(across.dot(normal.cross(Vector3.RIGHT)), across.x) if absf(normal.y) >= 0.99 else 0.0
	for i in 2:
		var claw := claws[i]
		var arm := s.arms[i]
		var side := -1.0 if i == 0 else 1.0
		_was_held[i] = claw.held
		claw.from = (claw.was if claw.held or claw.swinging else s._fold_wrist(arm, i)) - input.feet
		claw.swinging = false
		claw.loud = false
		var want := input.arm_target + across * side * Rig.TIP_RADIUS

		if hit.is_empty():
			_flat(claw.goal, want, normal, RID(), null, 0.0, i)
		else:
			_grab_near(s, i, want, normal, across * side, hit, claw.goal)
		# One toe of each claw points in, to close on the target between them.
		claw.goal.roll = PI * 0.5 * side + turned


# A thrown claw has latched at `point`: finds its hold on what is drawn there, and reports the plant.
func latch(s: Solver, i: int, point: Vector3, speed: float, bite: bool) -> bool:
	var way := (point - s.arms[i].shoulder).normalized()
	var hit := s._cast(point - way * 0.4, point + way * 0.4)
	if hit.is_empty() or (hit.normal as Vector3).dot(way) > -0.05:
		return false
	var claw := claws[i]
	var side := -1.0 if i == 0 else 1.0
	_grab_near(s, i, point, hit.normal, s._across(hit.normal) * side, hit, claw.grip)
	var plant := [claw.grip.point + claw.grip.normal * claw.grip.lift, claw.grip.normal, speed]
	(bites if bite else plants).append(plant)
	return true


# The thrown claw is where the body now hangs: it keeps that hold, and climbing goes on from it.
func keep(i: int) -> void:
	var claw := claws[i]
	claw.hold.copy(claw.grip)
	claw.kept = true
	claw.held = is_instance_valid(claw.hold.collider)
	claw.swinging = false
	claw.loud = false
	claw.was = claw.hold.wrist()


const SHALLOW := 0.35 # a recess the claw goes into rather than round
# Places beside a transfer's target: outwards, below, above.
const BESIDE: Array[Vector2] = [Vector2(0.25, 0), Vector2(0, -0.35), Vector2(0, 0.35), Vector2(0.55, 0),
	Vector2(0, -0.7), Vector2(0.9, 0), Vector2(0, 0.7), Vector2(-0.6, 0), Vector2(1.3, 0), Vector2(0, -1.2)]


# A claw on what the eye sees: at the target if that is solid or only a little recessed, else beside
# the opening, and failing that at the back of it. Never on a box face with nothing drawn on it.
func _grab_near(s: Solver, i: int, want: Vector3, normal: Vector3, outward: Vector3, hit: Dictionary,
		into: Solver.Hold) -> void:
	if _touch(s, i, want, normal, into):
		return
	var collider := hit.collider as CollisionObject3D
	var face: Vector3 = want - normal * (want - (hit.position as Vector3)).dot(normal)
	var depth := 0.0
	if collider.has_meta(Solver.SKIN):
		var skin: TriangleMesh = collider.get_meta(Solver.SKIN)
		var drawn := skin.intersect_segment(face + normal * 0.3, face - normal * 2.0)
		depth = ((drawn.position as Vector3) - face).dot(normal) if not drawn.is_empty() else -INF
	if depth >= -SHALLOW:
		_flat(into, face, normal, hit.rid, collider, depth, i)
		return
	# Up the wall; on a floor, ahead.
	var up := normal.cross(s._across(normal))
	for spot in BESIDE:
		if _touch(s, i, want + outward * spot.x + up * spot.y, normal, into) and into.lift >= -SHALLOW:
			return
	_flat(into, face, normal, hit.rid, collider, depth if is_finite(depth) else 0.0, i)


func _end_transfer() -> void:
	if _phase >= PULL:
		for claw in claws:
			claw.hold.copy(claw.goal)
			claw.held = is_instance_valid(claw.goal.collider)
			claw.swinging = false
	else:
		_back = Tuning.TRANSFER_SNAP_BACK_TIME
		_age = 0.0
	_phase = NONE


func _snap_back(s: Solver, delta: float) -> void:
	_back -= delta
	_age += delta
	var p := clampf(_age / Tuning.TRANSFER_SNAP_BACK_TIME, 0.0, 1.0)
	var out: Array[Vector3] = [claws[0].was, claws[1].was]
	for i in 2:
		var claw := claws[i]
		var arm := s.arms[i]
		var rest := claw.hold.wrist() if _was_held[i] else s._fold_wrist(arm, i)
		arm.state = Solver.State.FLYING
		arm.drops = Vector3.ONE * -1.0
		_set_arm(s, i, out[i].lerp(rest, p * p), claw.goal.normal)
		if _back <= 0.0:
			claw.held = _was_held[i]
			claw.was = rest
