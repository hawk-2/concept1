extends Node

signal vaulted() # thrown on over a roof edge
signal corner_whipped() # a dash carried round the lip of a deck
signal cable_caught(speed: float) # the locked cable goes taut and whips the body round
signal winch_released(load: float) # a braced reel goes, 0 to 1
signal plant_jumped(speed: float) # a jump or a drop timed on the bite of a claw

const Tuning = preload("res://core/tuning.gd")
const PlayerCommand = preload("res://player/player_command.gd")
const ClawHits = preload("res://combat/claw_hits.gd")

enum ClawPhase { IDLE, FLYING, LATCHED, REELING, RETRACTING, BROKEN }
const CLAW_PHASES: Array[StringName] = [&"idle", &"flying", &"latched", &"reeling", &"retracting", &"broken"]

# A shorter move onto a held face is made at once.
const SNAP_DISTANCE := 0.1
const SETTLE_OVERSHOOT := 0.06
const PHASE_EPSILON := 0.00001
# Faces meeting at less than this flow into each other under the sideways keys; sharper corners lean first.
const GENTLE_CORNER := deg_to_rad(60.0)
# The most one tick may move the body to bring it back to its standoff.
const HOLD_PUSH_MAX := 0.25
# A side narrower than this gives the claws nothing: no grab, no transfer, and climbing stops at its edge.
const MIN_FACE_WIDTH := 0.4
# Edges of faces leaning more than this (normal y) are not rounded.
const EDGE_MAX_TILT := 0.05
# Walking into a wall takes hold of it: how squarely the keys must point at it, how much past the standoff
# it reaches, how tall the wall must be above the feet, and how long after letting go it waits.
const AUTO_FACING := 0.7
const AUTO_SLACK := 0.05
const AUTO_HEIGHT := Tuning.STAND_EYE
const AUTO_LOCKOUT := 0.35
# Where a mantle may set the body down: distance behind the face, and to either side of straight ahead.
const MANTLE_DEPTHS: Array[float] = [Tuning.WALL_MANTLE_INSET, 0.2, 0.06]
const MANTLE_SHIFTS: Array[float] = [0.0, 0.35, -0.35, 0.7, -0.7]
# A side dash shorter than this is refused, and only a real collision may end one before it.
const DASH_MIN := 1.2
# Ground, roofs and ramps a grapple may land on: anything flat enough to stand on (45 degrees at most).
const FLOOR_MIN_NORMAL_Y := 0.707
# Wall keys follow the view. Within the first angle of facing straight at the wall (or away) they are
# plain up, down, left and right; past the second, along the wall, they are turned a quarter. Blended between.
const WALL_FACING := deg_to_rad(30.0)
const WALL_ALONG := deg_to_rad(60.0)
# Facing the wall, W climbs down only when looking steeply down; it stays so until the view comes back up.
const LOOK_DOWN_ON := deg_to_rad(-55.0)
const LOOK_DOWN_OFF := deg_to_rad(-35.0)
# Undersides. A face this flat and facing down can be hung from, with the same gap above the head as
# between a wall and the body.
const UNDER_MAX_NORMAL_Y := -0.99
const HANG_GAP := Tuning.WALL_STANDOFF - Tuning.BODY_RADIUS
# The most the underside may step down or up and still be followed.
const HANG_STEP := 0.15
# How much of the held direction must lead onto the other surface before the body goes over to it.
const LEAD_ONTO := 0.5
# Held keys keep their way through a corner until they change or the view turns further than this.
const CARRY_VIEW := 0.9 # cosine
# The swing round the lip of a deck: its time, and where the middle of the body ends above the underside.
const SWING_TIME := 0.32
const SWING_RISE := 0.3
# A reel that something stops looks for a way round: how far to the side, and how many times.
const ROUND_STEPS: Array[float] = [0.4, 0.8, 1.4, 2.2, 3.2, 4.5]
const ROUND_WAYS := 8
const ROUND_LIMIT := 6
# Where the body may rest beside a latched spot that it cannot reach squarely.
const BESIDE_STEPS: Array[float] = [0.4, 0.8, 1.2]
# Bends the decay so its mean is exactly one, given the tuned peak and low.
const PULL_CURVE := 3.0 - 6.0 * (1.0 - Tuning.CLIMB_PULL_LOW) / (Tuning.CLIMB_PULL_PEAK - Tuning.CLIMB_PULL_LOW)

class WallHit:
	var point: Vector3
	var normal: Vector3
	var rid: RID
	var collider: CollisionObject3D
	var feet: Vector3 # where the player ends up when flying to this hit
	var legs: Array[Vector3] = [] # moves that bring the body over the face before holding it

	func _init(hit_point: Vector3, hit_normal: Vector3, hit_rid: RID, hit_collider: CollisionObject3D) -> void:
		point = hit_point
		normal = hit_normal
		rid = hit_rid
		collider = hit_collider


# One flat side of a box wall, in world space.
class Face:
	var center: Vector3
	var across: Vector3
	var up: Vector3
	var half_width: float
	var half_height: float

	func top() -> float:
		return center.y + absf(up.y) * half_height

	func bottom() -> float:
		return center.y - absf(up.y) * half_height


var _looking_down: bool
var _marker: Node3D # where a grab would land; visible only while there is one, and drawn by the HUD icon
var _wall_rid: RID
var _departure_rid: RID
var _departure_normal: Vector3
var _departure_plane: float # where the face just left lies along that normal
var _departure_guard: float
var _recharge: float # until the next dash
var _auto_lock: float
var _launch_time: float
var _launch_velocity: Vector3
var _dash_time: float
var _dash_catching: bool
var _dash_from: Vector3
var _destination: WallHit
var _landing_feet: Vector3
var _aim_feet: Vector3 # where the transfer was aimed from; the way from there was clear
var _via_aim: bool # the pull goes back through that spot first
var _stuck_ticks: int
var _transfer_time: float
var _transfer_origin_mode: int
var _snapping_back: bool
var _pull_speed: float
var _pull_arrived: bool
var settle_speed: float
var _pull_clock := Tuning.CLIMB_PULL_PERIOD
var _mantle_path: Array[Vector3] = []
var _glide: Array[Vector3] = [] # positions still to pass on the way to a new grip
var _run_on: bool # walked into the wall: the rest of the glide's last tick goes on up it
var _queued_jump: bool # presses made during the glide, played when it ends
var _queued_side: float
var _queued_grab: bool
var _rounding_corner: bool # past the lean, on the way to the next face
var _back_held: bool # S carried the body around a corner, so it must not start climbing down
var _peek_side: float # which way the body leans past the edge, 0 when it does not
# The edge being leaned round: a point on it, the old face, the way past it and the next face.
var _edge_point: Vector3
var _edge_normal: Vector3
var _edge_past: Vector3
var _edge_far: Vector3
var _edge_angle: float
var _edge_u: float # place on the path round it, see _edge_position
var _edge_way: float # which way the keys run a gentle corner, kept while they and the view are unchanged
var _edge_input: Vector2
var _edge_aim: Vector3
var _edge_rid: RID
var _edge_far_rid: RID
var _carry_way := Vector3.ZERO # where the held keys lead since the body changed surface
var _carry_input: Vector2
var _carry_aim: Vector3
var _swing: Array[Vector3] = [] # feet positions round a lip, the first where it started
var _swing_time: float
var _swing_span := SWING_TIME # how long this one takes
var _swing_length: float
var _swing_normal: Vector3 # of the face the swing ends on
var _swing_rid: RID
var _keys: Vector2 # held on the latest climbing tick
var _under_way: Vector3 # where a dash along an underside is going, zero when none
var _under_keys: Vector2
var _mantle_from: Vector3
var _mantle_back: bool
var _vault: bool # Space during the haul: thrown on over the lip as soon as the feet are above it
var _ledge: WallHit # wall to hold at the end of a drop off a roof
var _drop_input: Vector2 # keys held during that drop
var _was_grounded: bool
var _ray_query := PhysicsRayQueryParameters3D.new()
var _test_collision := KinematicCollision3D.new()
var _shape_query := PhysicsShapeQueryParameters3D.new()
var _lock_rid: RID # the face just left: walking into it holds it again only after _auto_lock
var _lock_normal: Vector3
## On a floor the claws hold, going at climbing speed. A remote copy never sets it: there, mode GROUND says it.
var floor_climbing: bool
# How strongly the arms pull, up to 1 (Tuning.CLIMB_HEAVE_START), and what the body runs out with.
var _heave: float
var _heave_keys: Vector2
var _pace: float
var _full_pull: bool # the latest pull was at full strength
var _under_load: bool # moved by the arms on this tick
var _plant_age := INF # since a climbing claw last bit
var _deck_run: Vector3 # the latest way climbed along an underside, and how long ago
var _deck_run_age: float
# The one claw away from the body, in a short transfer or a long reach.
var _claw_phase: int
var _claw_sides: int # bit 0 left, bit 1 right
var _claw_point: Vector3
var _claw_long: bool
var _claw_serial: int # one more for every reach
var _claw_age: float # since the reach began
var _claw_next := 1 # the side of the latest reach; they take turns
var _claw_way: Vector3
var _claw_left: float # metres the flying claw may still go
var _claw_timer: float
var _claw_span: float # how long the short reach takes
var _claw_seen_point: Vector3 # remote copy: the newest place, blended towards
var _reel: WallHit
var _reel_crouched: bool # the height the place at its end was worked out for
var _reel_time: float
var _winch: float # seconds braced against the latched cable
var _back_down: bool # S on the last tick
var _drum_locked: bool
var _cable: float # its length while locked
var _taut: bool
var _swung: float # seconds on the locked cable
var _reel_top: float # its speed limit now
var _reel_by: Vector3 # a spot to pass first, on the way round something
var _reel_rounds: int # ways round taken so far
var _blocker: WallHit # the climbable face the reel last ran into
var _reach_lock: float # after a break
var _grab: bool # a tap has just ended: the short grab, this tick
var _hold_time: float
var _pressing: bool # the key went down and has had no reach yet
var _key_down: bool # on the last tick
var _cancel: bool # a tap has just called the long claw off
var _tap_waits: bool # a tap made while the claw was still coming home
var long_landings: int # reels that ended in a hold, for the camera


func _ready() -> void:
	_ray_query.collision_mask = Tuning.LEVEL_MASK
	_ray_query.hit_from_inside = true
	_shape_query.collision_mask = Tuning.LEVEL_MASK
	_marker = Node3D.new()
	_marker.name = "WallTarget"
	_marker.top_level = true
	add_child(_marker)


func clear_marker() -> void:
	_marker.hide()


func reset() -> void:
	_wall_rid = RID()
	_departure_rid = RID()
	_departure_normal = Vector3.ZERO
	_departure_guard = 0.0
	_recharge = 0.0
	_auto_lock = 0.0
	_launch_time = 0.0
	_launch_velocity = Vector3.ZERO
	_dash_time = 0.0
	_dash_catching = false
	_destination = null
	_snapping_back = false
	_transfer_time = 0.0
	_pull_speed = 0.0
	_pull_arrived = false
	settle_speed = 0.0
	_pull_clock = Tuning.CLIMB_PULL_PERIOD
	_mantle_path.clear()
	_vault = false
	_clear_glide()
	_rounding_corner = false
	_peek_side = 0.0
	_swing.clear()
	_under_way = Vector3.ZERO
	_carry_way = Vector3.ZERO
	_ledge = null
	_drop_input = Vector2.ZERO
	_back_held = false
	_looking_down = false
	_was_grounded = false
	floor_climbing = false
	_deck_run_age = INF
	_plant_age = INF
	_winch = 0.0
	_claw_phase = ClawPhase.IDLE
	_claw_sides = 0
	_claw_long = false
	_claw_next = 1
	_reel = null
	_blocker = null
	_reach_lock = 0.0
	_grab = false
	_pressing = false
	_key_down = false
	_cancel = false
	_tap_waits = false
	_under_load = false
	clear_marker()


func rig_step(player, cmd: PlayerCommand, delta: float) -> bool:
	floor_climbing = false
	if not _under_load:
		_heave = 0.0
		_pace = 0.0
	_under_load = false
	_reach_lock = maxf(0.0, _reach_lock - delta)
	_deck_run_age += delta
	_plant_age += delta
	_recharge = maxf(0.0, _recharge - delta)
	_auto_lock = maxf(0.0, _auto_lock - delta)
	_departure_guard = maxf(0.0, _departure_guard - delta)
	player.transfer_ready = 1.0 - _recharge / Tuning.DASH_RECHARGE
	_read_grab(player, cmd, delta)
	var handled := _step_long(player, cmd, delta) if _claw_long else false
	if not handled:
		handled = _step_rig(player, cmd, delta)
	_follow_short_claws(player, delta)
	return handled


func _step_rig(player, cmd: PlayerCommand, delta: float) -> bool:
	player.wall_ctx = ""
	clear_marker()

	if player.arm_phase != player.ArmPhase.NONE or _snapping_back:
		# Arms reaching at nothing hold nobody up: climbing and walking carry on meanwhile.
		return _step_transfer(player, delta) if _destination != null else _step_empty_reach(player, cmd, delta)

	match player.mode:
		player.Mode.WALL:
			return _step_wall(player, cmd, delta)
		player.Mode.TRANSFER:
			if not _under_way.is_zero_approx():
				return _step_under_dash(player, delta)
			if _dash_catching:
				return _step_dash(player, delta)
			return _step_launch(player, delta)

	# A missed dash keeps catching walls by itself, and Shift works as in any other fall.
	var searched := false # a failed dash catch has already looked all round this tick
	if _dash_catching:
		if player.mode == player.Mode.GROUND:
			_dash_catching = false
		elif _try_dash_catch(player):
			return true
		else:
			searched = true

	var walked_off: bool = _was_grounded and player.mode == player.Mode.AIR and player.velocity.y <= 0.0
	_was_grounded = player.mode == player.Mode.GROUND
	if walked_off and _plan_ledge_drop(player, cmd.move):
		return _step_wall(player, cmd, delta)

	if not cmd.jump_pressed and not _grab and _walked_into_wall(player, cmd.move, delta):
		return true

	var near: WallHit = null if searched else _find_grab(player)
	var aimed := _find_destination(player, _grab)
	# A close catch takes precedence when both searches land on the same face.
	if aimed and near and _same_face(aimed, near.rid, near.normal):
		aimed = null
	# Looking down at one's own feet beside a wall still means the wall.
	if aimed and near and _is_floor(aimed):
		var away: Vector3 = aimed.feet - player.global_position
		if Vector2(away.x, away.z).length() <= Tuning.WALL_GRAB_REACH:
			aimed = null
	if _grab:
		if aimed:
			return _begin_transfer(player, aimed, delta)
		if near:
			_attach(player, near)
			_show_wall_context(player)
			return true
		return _begin_transfer(player, null, delta)
	var shown := aimed if aimed else near
	if shown:
		player.wall_ctx = "GRAB"
		_show_marker(shown)
	return false


func _step_wall(player, cmd: PlayerCommand, delta: float) -> bool:
	var side := 0.0 if is_zero_approx(cmd.move.x) else signf(cmd.move.x)
	if not _glide.is_empty() or not _swing.is_empty():
		# The wall is already held; only the body is still on its way.
		if cmd.jump_pressed:
			_queued_jump = true
			_queued_side = side
		_queued_grab = _queued_grab or _grab
		if _swing.is_empty():
			_move_glide(player, delta)
		else:
			_move_swing(player, delta)
		if player.mode != player.Mode.WALL:
			return false
		if _run_on and _glide.is_empty() and not _queued_jump and not _queued_grab:
			_run_up(player, cmd.move, delta)
		_show_wall_context(player)
		return true
	var jump: bool = cmd.jump_pressed or _queued_jump
	var grab: bool = _grab or _queued_grab
	if not cmd.jump_pressed and _queued_jump:
		side = _queued_side
	_clear_glide()
	# Under a deck, Space with a direction dashes that way along it; alone it lets go.
	if jump and is_under(player.wall_n):
		var way := _carried(player, cmd.move)
		if way.is_zero_approx():
			way = player.get_horizontal_move(cmd.move)
		if way.length() >= Tuning.WALL_INPUT_MIN:
			if is_zero_approx(_recharge):
				_begin_under_dash(player, way.normalized(), cmd.move)
				return _step_under_dash(player, delta)
			jump = false # still recharging: the claws stay in
		else:
			# Straight down, or on the way it was still climbing when the keys were let go.
			# The tick ends here: the floor last stood on must not turn this press into a jump.
			_leave_wall(player)
			if _deck_run_age <= Tuning.DROP_THROW_TIME:
				_throw(player, _deck_run * _push_off(player))
			else:
				player.velocity = Vector3.ZERO
			return true
	if jump and not _mantle_path.is_empty() and not _mantle_back and _ledge == null \
			and (cmd.move.y < 0.0 or cmd.move.is_zero_approx()):
		_vault = true
		jump = false
	if jump and side != 0.0:
		# While recharging, or with no room to go anywhere, the dash is refused and the claws stay in.
		if is_zero_approx(_recharge) and _dash_room(player, side):
			_begin_dash(player, side)
			return _step_dash(player, delta)
		jump = false
	# With the reach key down, or the long claw out, a jump is only a jump.
	var target := _find_destination(player, true) if grab or jump and not cmd.grab and not _claw_long else null
	if target:
		return _begin_transfer(player, target, delta)
	if jump:
		_begin_launch(player)
		# Ignore nearby faces on the departure tick. The next tick can auto-attach.
		return _step_launch(player, delta, false)
	if grab and _mantle_path.is_empty() and not _rounding_corner:
		return _begin_transfer(player, null, delta)
	if not _mantle_path.is_empty():
		_move_mantle(player, delta)
	elif not _climb(player, cmd.move, delta):
		_drop_off(player)
		return false
	if player.mode == player.Mode.WALL:
		_show_wall_context(player)
	return true


# W/S go along the view's forward laid on the wall, A/D along its right. Looking at the wall, forward
# is up. Looking along it, right is up or down: the key on the wall's side climbs.
func _wall_motion(player, input: Vector2, normal: Vector3, up: Vector3) -> Vector3:
	var side := up.cross(normal).normalized()
	var right: Vector3 = player.global_basis.x
	var ahead: Vector3 = -player.global_basis.z
	# Above zero when the right hand points into the wall.
	var into := -right.dot(normal)
	var along := smoothstep(WALL_FACING, WALL_ALONG, asin(minf(absf(into), 1.0)))
	var turn := along * PI * 0.5
	var right_axis := side * signf(right.dot(side)) * cos(turn) + up * signf(into) * sin(turn)

	if player.pitch < LOOK_DOWN_ON:
		_looking_down = true
	elif player.pitch > LOOK_DOWN_OFF:
		_looking_down = false
	# Angles from straight up: facing the wall, and looking along it.
	var lean := lerpf(PI if _looking_down else 0.0, PI * 0.5 - player.pitch, along)
	var forward_axis := side * signf(ahead.dot(side)) * sin(lean) + up * cos(lean)

	var forward: float = -input.y
	if _back_held and forward < 0.0:
		# S carried the body round a corner: it follows the view alone, with no climb down.
		forward_axis = player.get_aim_direction().slide(normal)
	var wish: Vector3 = forward_axis * forward + right_axis * input.x
	if wish.length() < Tuning.WALL_INPUT_MIN:
		return Vector3.ZERO
	return wish.normalized() * minf(input.length(), 1.0)


# Only a jump, a transfer or the wall really ending takes the climber off it.
func _climb(player, input: Vector2, delta: float) -> bool:
	_keys = input
	if input.y <= 0.0:
		_back_held = false
	if not _swing.is_empty():
		_move_swing(player, delta)
		return player.mode == player.Mode.WALL
	if not is_zero_approx(_peek_side):
		_carry_way = Vector3.ZERO
		_step_edge(player, input, delta)
		return true
	if input.is_zero_approx() and _pace > 0.0:
		_carry_way = Vector3.ZERO # let go: the next press means what it says
		_run_out(player, delta)
		return true
	_load(input)
	var carried := _carried(player, input)
	if is_under(player.wall_n):
		return _climb_under(player, input, carried, delta)
	var normal: Vector3 = player.wall_n
	var side := Vector3.UP.cross(normal).normalized()
	var up := normal.cross(side).normalized()
	var move := carried if not carried.is_zero_approx() else _wall_motion(player, input, normal, up)
	if not _drop_input.is_zero_approx():
		# The keys that walked off the roof must not climb straight back onto it.
		if input.distance_to(_drop_input) > 0.1:
			_drop_input = Vector2.ZERO
		elif move.y > 0.0:
			move = Vector3.ZERO
	# Keys that climb down at the foot of a wall lead on out over the floor.
	# The keys that walked off a roof and reached the floor below are not that: they must be pressed anew.
	if move.y < -0.5 and _drop_input.is_zero_approx() and _on_something(player):
		_leave_wall(player)
		_carry(player, input, Vector3(move.x, 0.0, move.z) + _horizontal(normal) * -move.y)
		# Without this the first step out would be one through the air.
		player.floor_snap_length = Tuning.WALL_CLEARANCE * 2.0
		player.apply_floor_snap()
		player.floor_snap_length = 0.0
		return false
	var lateral := move.dot(side)
	var climbing := move.y > 0.0
	var distance := _climb_distance(player, delta, not move.is_zero_approx())
	var start: Vector3 = player.global_position
	var motion := move * distance
	# Standing on something, a move down into it shakes the body; the sideways part still goes.
	if motion.y < 0.0 and _on_something(player):
		motion.y = 0.0
	# An underside overhead stops the climb one gap short, and the climb goes on out along it.
	var over: WallHit = null
	if motion.y > 0.0:
		over = _above(player, start, motion.y)
		if over and _hang_room(player, start, over):
			var top := _hang_height(player, over.point.y)
			motion.y = minf(motion.y, maxf(top - start.y, -distance))
			if start.y + motion.y < top - 0.001:
				over = null
		else:
			over = null
	# Climbing down off the foot of a face with open air under it goes under.
	if motion.y < 0.0 and move.normalized().y < -LEAD_ONTO and _swing_under(player, motion):
		_move_swing(player, delta)
		return true
	var collision: KinematicCollision3D = player.move_and_collide(motion) if not motion.is_zero_approx() else null
	player.velocity = (player.global_position - start) / delta
	if over and move.normalized().y > LEAD_ONTO and _reach_wall(player, player.global_transform, over.normal):
		var into := move.y
		_take(player, over)
		_carry(player, input, move + (normal - Vector3.UP) * into)
		return true

	# Meeting a new face head-on is an inside corner.
	if collision and not is_zero_approx(lateral):
		var inner := _collision_wall(collision)
		# Not onto a face where the same keys lead straight back into this one: in such a pocket the
		# body would swap between the two every few ticks.
		if inner and inner.normal.dot(normal) < 0.75 and motion.dot(inner.normal) < 0.0 \
				and _wall_motion(player, input, inner.normal, Vector3.UP).dot(normal) > -0.2:
			var correction := _standoff_push(player, player.global_position, inner)
			var pose: Transform3D = player.global_transform
			pose.origin += correction
			if not player.test_move(player.global_transform, correction) and _reach_wall(player, pose, inner.normal):
				_hold_face(player, inner)
				return true

	var wall := _behind(player, player.global_position, _center_height(player), normal)
	if wall:
		if _supports(player, wall, normal):
			_hold_face(player, wall)
			return true
		# A face turning away, which the body is not yet over: round the edge to it.
		if absf(lateral) > 0.001 and _enter_edge(player, side * signf(lateral), signf(lateral), wall):
			player.velocity = (player.global_position - start) / delta
			return true

	if climbing and _plan_mantle(player):
		return true
	if climbing and _rise_to_lip(player, start.y):
		player.velocity = (player.global_position - start) / delta
		return true
	if absf(lateral) > 0.001 and _enter_edge(player, side * signf(lateral), signf(lateral)):
		player.velocity = (player.global_position - start) / delta
		return true

	# A low probe retains handhold at a roof edge if the mantle is obstructed.
	var ledge := _behind(player, player.global_position, Tuning.BODY_RADIUS, normal)
	if ledge and _supports(player, ledge, normal):
		if climbing and player.global_position.y > start.y:
			player.move_and_collide(Vector3.UP * (start.y - player.global_position.y))
			player.velocity = (player.global_position - start) / delta
		_hold_face(player, ledge)
		return true

	# Nothing would hold the body where the move leads. A diagonal may still hold one of its two ways.
	player.move_and_collide(start - player.global_position)
	for part: Vector3 in [up * motion.dot(up), side * motion.dot(side)]:
		if part.length() < 0.01 or part.length() > motion.length() - 0.01:
			continue
		player.move_and_collide(part)
		var still := _behind(player, player.global_position, _center_height(player), normal)
		if still and _supports(player, still, normal):
			_hold_face(player, still)
			player.velocity = (player.global_position - start) / delta
			return true
		player.move_and_collide(start - player.global_position)
	player.velocity = Vector3.ZERO
	for height: float in [_center_height(player), Tuning.BODY_RADIUS]:
		var held := _behind(player, start, height, normal)
		if held and _supports(player, held, normal):
			return true
	var near := _find_grab(player)
	if near:
		_attach(player, near)
		return true
	return false


static func is_under(normal: Vector3) -> bool:
	return normal.y < UNDER_MAX_NORMAL_Y


# The underside over a body standing here, as far as "reach" above where it would be held, or null.
func _above(player, feet: Vector3, reach: float = HANG_STEP) -> WallHit:
	var from := feet + Vector3.UP * _center_height(player)
	var hit := _ray(player, from, from + Vector3.UP * (_center_height(player) + HANG_GAP + reach))
	return null if hit.is_empty() else _under_hit(hit)


func _under_hit(hit: Dictionary) -> WallHit:
	var collider := hit["collider"] as CollisionObject3D
	var normal: Vector3 = hit["normal"]
	if collider == null or (collider.collision_layer & Tuning.LEVEL_MASK) != Tuning.CLIMBABLE_LAYER \
			or not is_under(normal):
		return null
	var shape := _box_shape(collider, hit["position"])
	if shape == null:
		return null
	var size: Vector3 = (shape.shape as BoxShape3D).size
	if minf(size.x, size.z) < MIN_FACE_WIDTH:
		return null
	return WallHit.new(hit["position"], normal, hit["rid"], collider)


func _hang_height(player, under: float) -> float:
	return under - HANG_GAP - _center_height(player) * 2.0


# Whether the body fits hanging from this underside, above these feet.
func _hang_room(player, feet: Vector3, under: WallHit) -> bool:
	return _stands(player, Vector3(feet.x, _hang_height(player, under.point.y), feet.z))


func _take(player, hit: WallHit) -> void:
	player.wall_n = hit.normal
	_wall_rid = hit.rid
	_looking_down = false
	_back_held = false
	_drop_input = Vector2.ZERO


func _carry(player, input: Vector2, way: Vector3) -> void:
	_carry_way = way.normalized()
	_carry_input = input
	_carry_aim = player.get_aim_direction()


# The way the held keys still lead after a change of surface, or zero once they or the view have moved.
func _carried(player, input: Vector2) -> Vector3:
	if _carry_way.is_zero_approx():
		return Vector3.ZERO
	if input.is_zero_approx() or input.distance_to(_carry_input) > 0.1 \
			or player.get_aim_direction().dot(_carry_aim) < CARRY_VIEW:
		_carry_way = Vector3.ZERO
	return _carry_way * minf(input.length(), 1.0)


# Hanging, the keys follow the view laid flat: W goes where you look.
func _climb_under(player, input: Vector2, carried: Vector3, delta: float) -> bool:
	var move: Vector3 = carried if not carried.is_zero_approx() else player.get_horizontal_move(input)
	if move.length() < Tuning.WALL_INPUT_MIN:
		move = Vector3.ZERO
	var distance := _climb_distance(player, delta, not move.is_zero_approx())
	var start: Vector3 = player.global_position
	var motion := move * distance
	# A wall ahead is met one standoff out.
	var ahead: WallHit = null
	if not motion.is_zero_approx():
		var center := _center(player)
		ahead = _wall_ray(player, center, center + motion.normalized() * (Tuning.WALL_STANDOFF * 2.0 + distance))
		if ahead:
			var out := _horizontal(ahead.normal)
			var into := -motion.dot(out)
			var room := maxf((center - ahead.point).dot(out) - Tuning.WALL_STANDOFF, -distance)
			if into > 0.0 and into >= room:
				motion += out * (into - room)
			else:
				ahead = null
	var here := _above(player, start)
	if here and not motion.is_zero_approx() and _above(player, start + motion) == null:
		# The underside ends here. Keys that lead clearly over the lip swing round it; else it is an edge.
		if _swing_out(player, move.normalized(), here.point.y):
			_move_swing(player, delta)
			return true
		var kept := Vector3.ZERO
		for part: Vector3 in [Vector3(motion.x, 0.0, 0.0), Vector3(0.0, 0.0, motion.z)]:
			if _above(player, start + kept + part):
				kept += part
		motion = kept
		ahead = null
	if not motion.is_zero_approx():
		var collision: KinematicCollision3D = player.move_and_collide(motion)
		if collision:
			var rest := collision.get_remainder().slide(collision.get_normal())
			rest.y = 0.0
			player.move_and_collide(rest)
	var held := _above(player, player.global_position)
	if held == null:
		player.move_and_collide(start - player.global_position)
		held = _above(player, start)
		if held == null:
			return false
	var lift: float = _hang_height(player, held.point.y) - player.global_position.y
	if absf(lift) > 0.001:
		player.move_and_collide(Vector3.UP * clampf(lift, -HOLD_PUSH_MAX, HOLD_PUSH_MAX))
	player.wall_n = held.normal
	_wall_rid = held.rid
	player.velocity = (player.global_position - start) / delta
	var run := _horizontal(player.velocity)
	if not motion.is_zero_approx() and (player.velocity as Vector3).length() > Tuning.CLIMBER_FOOT_SPEED * 0.5:
		_deck_run = run
		_deck_run_age = 0.0
	# Down the wall it has come to.
	if ahead and move.normalized().dot(-_horizontal(ahead.normal)) > LEAD_ONTO \
			and _reach_wall(player, player.global_transform, ahead.normal):
		var out := _horizontal(ahead.normal)
		var into := -move.dot(out)
		_take(player, ahead)
		_carry(player, input, move + (out + Vector3.DOWN) * into)
	return true


# The claws let go, and the body shoots along just under the surface for the time of a wall dash.
func _begin_under_dash(player, way: Vector3, input: Vector2) -> void:
	_release_wall(player)
	_under_way = way
	_under_keys = input
	_carry_way = Vector3.ZERO
	player.mode = player.Mode.TRANSFER
	_dash_time = Tuning.WALL_DASH_DURATION
	_spend_dash(player)


func _step_under_dash(player, delta: float) -> bool:
	var start: Vector3 = player.global_position
	var way := _under_way
	var motion := way * Tuning.WALL_DASH_SPEED * delta
	var center := _center(player)
	var ahead := _wall_ray(player, center, center + way * (Tuning.WALL_STANDOFF * 2.0 + motion.length()))
	if ahead:
		var out := _horizontal(ahead.normal)
		var into := -motion.dot(out)
		var room := maxf((center - ahead.point).dot(out) - Tuning.WALL_STANDOFF, -motion.length())
		if into > 0.0 and into >= room:
			motion += out * (into - room)
		else:
			ahead = null
	var here := _above(player, start)
	if here == null:
		_end_under_dash(player)
		return true
	if _above(player, start + motion) == null:
		# Out of ceiling: round the lip onto the side of the deck if it has one there, else it flies off and falls.
		_under_way = Vector3.ZERO
		_keys = _under_keys
		player.mode = player.Mode.WALL
		_take(player, here)
		player.wall_n = here.normal
		if _swing_out(player, way, here.point.y):
			_swing_span = Tuning.HOT_CORNER_TIME
			corner_whipped.emit()
			_move_swing(player, delta)
			return true
		_leave_wall(player)
		player.move_and_collide(motion)
		player.velocity = (player.global_position - start) / delta
		_throw(player, player.velocity)
		return true
	var collision: KinematicCollision3D = player.move_and_collide(motion)
	var held := _above(player, player.global_position)
	if held:
		var lift: float = _hang_height(player, held.point.y) - player.global_position.y
		if absf(lift) > 0.001:
			player.move_and_collide(Vector3.UP * clampf(lift, -HOLD_PUSH_MAX, HOLD_PUSH_MAX))
	player.velocity = (player.global_position - start) / delta
	_dash_time = maxf(0.0, _dash_time - delta)
	# The dash runs into a wall: it takes it, and the keys that drove in lead on down it.
	if ahead and way.dot(-_horizontal(ahead.normal)) > LEAD_ONTO \
			and _reach_wall(player, player.global_transform, ahead.normal):
		var out := _horizontal(ahead.normal)
		var into := -way.dot(out)
		_under_way = Vector3.ZERO
		_attach(player, ahead)
		_carry(player, _under_keys, way + (out + Vector3.DOWN) * into)
		_show_wall_context(player)
	elif collision or ahead or is_zero_approx(_dash_time):
		_end_under_dash(player)
	return true


# Takes the underside again, or lets go where there is none.
func _end_under_dash(player) -> void:
	_under_way = Vector3.ZERO
	var held := _above(player, player.global_position)
	if held == null:
		_leave_wall(player)
		_throw(player, player.velocity)
		return
	_attach(player, held)
	_show_wall_context(player)


# From under a deck out round its lip onto its side.
func _swing_out(player, way: Vector3, under: float) -> bool:
	var center := _center(player)
	var level := Vector3(center.x, under + 0.1, center.z)
	var face := _wall_ray(player, level + way * (Tuning.WALL_STANDOFF + 0.2), level)
	if face == null:
		return false
	var out := _horizontal(face.normal)
	if way.dot(out) < LEAD_ONTO:
		return false
	var lip := level - out * (level - face.point).dot(out)
	lip.y = under
	return _begin_swing(player, [
		lip + out * 0.55 + Vector3.DOWN * 1.1,
		lip + out * Tuning.WALL_STANDOFF + Vector3.DOWN * 0.5,
		lip + out * Tuning.WALL_STANDOFF + Vector3.UP * SWING_RISE], face.normal, face.rid)


# From the foot of a face round its lip to hang below.
func _swing_under(player, motion: Vector3) -> bool:
	var normal: Vector3 = player.wall_n
	var out := _horizontal(normal)
	var center := _center(player)
	if _behind(player, player.global_position + motion, _center_height(player), normal):
		return false
	var lip := center - out * Tuning.WALL_STANDOFF
	var below := lip - out * 0.1 + Vector3.DOWN * 1.6
	var seen := _ray(player, below, below + Vector3.UP * 2.2)
	var under := null if seen.is_empty() else _under_hit(seen)
	if under == null:
		return false
	lip.y = under.point.y
	if center.y - lip.y > SWING_RISE + 0.3:
		return false
	var end := lip - out * 0.1
	end.y = _hang_height(player, lip.y) + _center_height(player)
	return _begin_swing(player, [
		lip + out * Tuning.WALL_STANDOFF + Vector3.DOWN * 0.5,
		lip + out * 0.55 + Vector3.DOWN * 1.1,
		end], under.normal, under.rid)


# "centers" are where the middle of the body passes. Refused unless the whole way is clear.
func _begin_swing(player, centers: Array, normal: Vector3, rid: RID) -> bool:
	var pose: Transform3D = player.global_transform
	var path: Array[Vector3] = [pose.origin]
	var length := 0.0
	for center: Vector3 in centers:
		var feet := center - Vector3.UP * _center_height(player)
		if player.test_move(pose, feet - pose.origin):
			return false
		length += pose.origin.distance_to(feet)
		pose.origin = feet
		path.append(feet)
	if not _stands(player, pose.origin) or _reach_wall(player, pose, normal) == null:
		return false
	_swing = path
	_swing_time = 0.0
	_swing_span = SWING_TIME
	_swing_length = length
	_swing_normal = normal
	_swing_rid = rid
	_carry_way = Vector3.ZERO
	_pull_clock = Tuning.CLIMB_PULL_PERIOD
	player.pull_count = (player.pull_count + 1) & 4095
	return true


# A heavy move: slow to start and to stop, the same whatever is held.
func _move_swing(player, delta: float) -> void:
	_under_load = true
	_pace = 0.0
	_swing_time = minf(_swing_time + delta, _swing_span)
	var along := smoothstep(0.0, _swing_span, _swing_time) * _swing_length
	var passed := 0.0
	var next := _swing[-1]
	for i in range(1, _swing.size()):
		var leg := _swing[i - 1].distance_to(_swing[i])
		if passed + leg >= along:
			next = _swing[i - 1].lerp(_swing[i], (along - passed) / maxf(leg, 0.0001))
			break
		passed += leg
	var start: Vector3 = player.global_position
	var collision: KinematicCollision3D = player.move_and_collide(next - start)
	player.velocity = (player.global_position - start) / delta
	if collision and player.global_position.distance_to(next) > 0.05:
		_leave_wall(player)
		return
	if along >= _swing_length * 0.5:
		player.wall_n = _swing_normal
		_wall_rid = _swing_rid
	if _swing_time >= _swing_span:
		if _swing_span < SWING_TIME:
			_heave = 1.0
		var onto := is_under(_swing_normal)
		var out := _horizontal(_swing[0] - _swing[-1])
		_swing.clear()
		_looking_down = false
		_back_held = false
		_drop_input = Vector2.ZERO
		player.pull_count = (player.pull_count + 1) & 4095
		# The keys that led round keep leading: in under the deck, or up its side.
		if not _keys.is_zero_approx():
			_carry(player, _keys, -out if onto else Vector3.UP)


# The held face behind a point at this height above the feet, or null.
func _behind(player, feet: Vector3, height: float, normal: Vector3) -> WallHit:
	var origin := feet + Vector3.UP * height
	var wall := _wall_ray(player, origin, origin - _horizontal(normal) * Tuning.WALL_TRACK_REACH)
	return wall if wall and wall.normal.dot(normal) > 0.45 else null


func _on_something(player) -> bool:
	return player.test_move(player.global_transform, Vector3.DOWN * Tuning.WALL_CLEARANCE)


# A ray can find a turned face beside the body. Holding it must leave that face behind the body, or the
# next tick goes back to the old one and the body shakes between the two.
func _supports(player, wall: WallHit, normal: Vector3) -> bool:
	if wall.normal.dot(normal) > 0.9999:
		return true
	var pose: Transform3D = player.global_transform
	return _reach_wall(player, _moved(player, pose, _standoff_push(player, pose.origin, wall)), wall.normal) != null


# The climb overshot a lip it cannot get over: stop with the middle of the body just under it.
func _rise_to_lip(player, from_y: float) -> bool:
	var normal: Vector3 = player.wall_n
	var at: Vector3 = player.global_position
	if at.y <= from_y:
		return false
	var feet := Vector3(at.x, from_y, at.z)
	var held := _behind(player, feet, _center_height(player), normal)
	if held == null:
		return false
	var high := at.y
	for i in range(6):
		var mid := Vector3(at.x, (feet.y + high) * 0.5, at.z)
		var wall := _behind(player, mid, _center_height(player), normal)
		if wall:
			feet = mid
			held = wall
		else:
			high = mid.y
	player.move_and_collide(feet - at)
	_hold_face(player, held)
	return true


func _climb_distance(player, delta: float, moving: bool) -> float:
	var period := Tuning.CLIMB_PULL_PERIOD
	if not moving:
		_pull_clock = period
		return 0.0
	_under_load = true
	_heave = minf(1.0, maxf(_heave, Tuning.CLIMB_HEAVE_START) + (1.0 - Tuning.CLIMB_HEAVE_START) * delta / Tuning.CLIMB_HEAVE_RISE)
	var distance := 0.0
	# A lighter weapon runs the whole rhythm faster: the same reach per pull, more pulls a second.
	var remaining := delta * _weapon_speed(player)
	while remaining > PHASE_EPSILON:
		if _pull_clock >= period - PHASE_EPSILON:
			player.pull_count = (player.pull_count + 1) & 4095
			_pull_clock = 0.0
			_plant_age = 0.0
		var step := minf(remaining, period - _pull_clock)
		var start := _pull_clock / period
		_pull_clock += step
		distance += _pull_area(_pull_clock / period) - _pull_area(start)
		remaining -= step
	distance *= period * Tuning.CLIMB_SPEED * _heave
	_full_pull = _heave >= 1.0
	_pace = minf(distance / delta, Tuning.CLIMB_SPEED)
	return distance


# Keys turned back on themselves have to get the body going again.
func _load(input: Vector2) -> void:
	if input.dot(_heave_keys) < -0.2:
		_heave = 0.0
	_heave_keys = input


# One tick less of what is left of the way after the keys were let go.
func _brake(delta: float) -> float:
	_pull_clock = Tuning.CLIMB_PULL_PERIOD
	_heave = 0.0
	_pace = maxf(0.0, _pace - Tuning.CLIMB_SPEED / Tuning.CLIMB_STOP_TIME * delta)
	_under_load = _pace > 0.0
	return _pace


# On the face or underside held, and never off it: at its end the body simply stops.
func _run_out(player, delta: float) -> void:
	var start: Vector3 = player.global_position
	var normal: Vector3 = player.wall_n
	# On from the last tick; a body that was blocked has nothing to run out with.
	var last: Vector3 = player.velocity.slide(normal)
	var motion := last.normalized() * minf(_brake(delta), last.length()) * delta
	var collision: KinematicCollision3D = player.move_and_collide(motion) if not motion.is_zero_approx() else null
	var held: WallHit = _above(player, player.global_position) if is_under(normal) \
		else _behind(player, player.global_position, _center_height(player), normal)
	if held == null or held.normal.dot(normal) < 0.9999 or not _supports(player, held, normal):
		player.move_and_collide(start - player.global_position)
		_pace = 0.0
	elif collision:
		_pace = 0.0
	player.velocity = (player.global_position - start) / delta


# How much the held weapon speeds or slows climbing.
func _weapon_speed(player) -> float:
	return Tuning.WEAPONS[player.weapon].get("speed", 1.0)


func _pull_area(t: float) -> float:
	var span := Tuning.CLIMB_PULL_PEAK - Tuning.CLIMB_PULL_LOW
	return Tuning.CLIMB_PULL_LOW * t + span * t * (1.0 - t * (0.5 * (1.0 + PULL_CURVE) - t * PULL_CURVE / 3.0))


func _corner_wish(player, input: Vector2, across: Vector3, normal: Vector3) -> bool:
	var wish: Vector3 = player.global_basis * Vector3(input.x, 0.0, input.y)
	var ahead := wish.dot(-_horizontal(normal))
	return ahead > Tuning.WALL_CORNER_INPUT and wish.dot(across) > -ahead


# Past the end of a face the body swings round its edge, always one standoff from it, so the claws keep
# a hold. The path runs along the old face, round the edge and onto the next face.
func _enter_edge(player, across: Vector3, side: float, outer: WallHit = null) -> bool:
	var normal: Vector3 = player.wall_n
	var near_normal := _horizontal(normal)
	var center := _center(player)
	if outer == null:
		# Look back around the edge from inside the plane of the old face.
		var corner_origin := center - near_normal * (Tuning.WALL_STANDOFF + Tuning.WALL_CORNER_INSET)
		outer = _wall_ray(player, corner_origin, corner_origin - across * Tuning.WALL_GRAB_REACH)
	if outer == null or outer.normal.dot(across) <= 0.3:
		return false
	# The path round an edge is upright: on a leaning face the body stops at the edge.
	if absf(normal.y) > EDGE_MAX_TILT or absf(outer.normal.y) > EDGE_MAX_TILT:
		return false
	var far_normal := _horizontal(outer.normal)
	var angle := near_normal.angle_to(far_normal)
	var past := far_normal - near_normal * cos(angle)
	if past.length() < 0.3:
		return false
	past = past.normalized()
	# How far the middle of the body is past the edge, measured along the old face.
	var over := ((center - outer.point).dot(far_normal) - Tuning.WALL_STANDOFF * cos(angle)) / sin(angle)
	if over <= 0.0 or over > Tuning.WALL_PEEK:
		return false
	_edge_point = center - near_normal * Tuning.WALL_STANDOFF - past * over
	_edge_normal = near_normal
	_edge_past = past
	_edge_far = far_normal
	_edge_angle = angle
	_edge_rid = _wall_rid
	_edge_far_rid = outer.rid
	_peek_side = side
	_edge_u = minf(Tuning.WALL_STANDOFF * asin(over / Tuning.WALL_STANDOFF), _peek_limit())
	_edge_input = Vector2.INF
	var onto := _edge_position(_edge_u) - center
	onto.y = 0.0
	player.move_and_collide(onto)
	return true


# Path length from the edge: negative on the old face, then round the arc, then along the new face.
func _edge_position(u: float) -> Vector3:
	var radius := Tuning.WALL_STANDOFF
	var arc := radius * _edge_angle
	if u < 0.0:
		return _edge_point + _edge_normal * radius + _edge_past * u
	if u <= arc:
		return _edge_point + (_edge_normal * cos(u / radius) + _edge_past * sin(u / radius)) * radius
	return _edge_point + _edge_far * radius + (-_edge_normal).slide(_edge_far).normalized() * (u - arc)


# As far as a lean goes; beyond this the body is on its way round.
func _peek_limit() -> float:
	return Tuning.WALL_STANDOFF * minf(asin(Tuning.WALL_PEEK / Tuning.WALL_STANDOFF), _edge_angle)


# A lean lasts only while keys push past the edge. Keys that point around the corner, seen from the
# camera, carry on to the next face. Let go and the body comes back onto whichever face is nearer.
func _step_edge(player, input: Vector2, delta: float) -> void:
	var start: Vector3 = player.global_position
	var move := _wall_motion(player, input, _edge_normal, Vector3.UP)
	var turning := _corner_wish(player, input, _edge_past, _edge_normal)
	var near_end := -Tuning.WALL_CORNER_INSET
	var far_end := Tuning.WALL_STANDOFF * _edge_angle + Tuning.WALL_CORNER_INSET
	var limit := _peek_limit()
	# With something standing round the corner there is no turn, and the keys mean what else they can.
	if turning and not _rounding_corner and not _turn_free(player, limit, far_end):
		turning = false
	var wish: Vector3 = player.global_basis * Vector3(input.x, 0.0, input.y)
	var goal := INF
	if _rounding_corner:
		var along := wish.dot(-_edge_normal)
		if absf(along) > Tuning.WALL_INPUT_MIN:
			goal = far_end if along > 0.0 else near_end
	elif turning:
		goal = far_end
	elif move.dot(_edge_past) > 0.1:
		goal = limit
	if _edge_angle < GENTLE_CORNER:
		# No lean: the keys run along the path, read against the face the body is beside.
		var turn := clampf(_edge_u / Tuning.WALL_STANDOFF, 0.0, _edge_angle)
		move = _wall_motion(player, input, _edge_normal.slerp(_edge_far, turn / _edge_angle), Vector3.UP)
		var aim: Vector3 = player.get_aim_direction()
		if _edge_input == Vector2.INF:
			# The keys that brought the body here lead on round.
			_edge_way = 1.0
			_edge_input = input
			_edge_aim = aim
		elif input.distance_to(_edge_input) > 0.1 or aim.dot(_edge_aim) < 0.98:
			var along := move.dot(_edge_past * cos(turn) - _edge_normal * sin(turn))
			_edge_way = signf(along) if absf(along) > 0.1 else 0.0
			_edge_input = input
			_edge_aim = aim
		goal = far_end if _edge_way > 0.0 else (near_end if _edge_way < 0.0 else INF)
		if input.is_zero_approx():
			goal = INF
	var driven := goal != INF
	var distance := _climb_distance(player, delta, driven or not move.is_zero_approx())
	if not driven:
		goal = far_end if _edge_u > (far_end + near_end) * 0.5 else near_end
	var step := distance * minf(input.length(), 1.0) if driven else Tuning.CLIMB_SPEED * _weapon_speed(player) * delta
	var u := move_toward(_edge_u, goal, step)

	# Climbing carries on during a lean, as far as the old face goes.
	var rise := 0.0
	if not _rounding_corner and goal != far_end and not is_zero_approx(move.y):
		rise = move.y * distance
		var probe := _edge_point - _edge_past * Tuning.WALL_CORNER_INSET + _edge_normal * Tuning.WALL_STANDOFF
		probe.y = start.y + rise
		if not _behind(player, probe, _center_height(player), _edge_normal):
			rise = 0.0
		elif rise < 0.0 and _on_something(player):
			rise = 0.0

	if u > limit and not _rounding_corner:
		_back_held = input.y > 0.0

	var motion := _edge_position(u) - _center(player)
	motion.y = rise
	if rise < 0.0:
		# Reaching the floor on the way down must not cut the way round short.
		player.move_and_collide(Vector3.UP * rise)
		motion.y = 0.0
		rise = 0.0
	if not player.move_and_collide(motion):
		_edge_u = u
	else:
		# Something stands in the path round the edge. Climbing may still be free.
		if not is_zero_approx(rise):
			player.move_and_collide(Vector3.UP * rise)
		# Wedged on the way back or half round: take the nearest hold instead of hanging there.
		if (not driven or _rounding_corner) and player.global_position.distance_to(start) < 0.001:
			var near := _find_grab(player)
			if near:
				_attach(player, near)
				player.velocity = Vector3.ZERO
				return
	player.velocity = (player.global_position - start) / delta
	_rounding_corner = _edge_u > limit + 0.001
	var turned := _edge_u > Tuning.WALL_STANDOFF * _edge_angle * 0.5
	player.wall_n = _edge_far if turned else _edge_normal
	_wall_rid = _edge_far_rid if turned else _edge_rid
	if _edge_u >= far_end - 0.001 or _edge_u <= near_end + 0.001:
		_peek_side = 0.0
		_rounding_corner = false


# Whether the body can get from here to the lean's limit and on round the edge.
func _turn_free(player, limit: float, far_end: float) -> bool:
	var at_limit: Transform3D = player.global_transform
	var onto := _edge_position(limit) - _center(player)
	onto.y = 0.0
	if player.test_move(at_limit, onto):
		return false
	at_limit.origin += onto
	return not player.test_move(at_limit, _edge_position(far_end) - _edge_position(limit))


# Walking off a roof swings the player onto the wall below the edge.
func _plan_ledge_drop(player, input: Vector2) -> bool:
	var outward := Vector3(player.velocity.x, 0.0, player.velocity.z).normalized()
	if outward.is_zero_approx():
		return false
	var start: Vector3 = player.global_position
	var probe := start + outward * Tuning.WALL_LEDGE_DROP - Vector3.UP * 0.5
	var wall := _wall_ray(player, probe, probe - outward * Tuning.WALL_LEDGE_DROP * 2.0)
	if wall == null:
		return false
	var face := _face(wall)
	var lip := face.top() if face else start.y
	if face and lip - face.bottom() < Tuning.STAND_HEIGHT:
		return false
	var feet := _target_feet(player, wall)
	var clear := Vector3(feet.x, maxf(start.y, lip + Tuning.WALL_CLEARANCE), feet.z)
	var hang := Vector3(feet.x, lip - Tuning.WALL_LEDGE_DROP, feet.z)
	var clear_pose: Transform3D = player.global_transform
	clear_pose.origin = clear
	if player.test_move(player.global_transform, clear - start) or player.test_move(clear_pose, hang - clear):
		return false
	_mantle_path.assign([clear, hang])
	_ledge = wall
	_drop_input = input
	player.wall_n = wall.normal
	_wall_rid = wall.rid
	player.mode = player.Mode.WALL
	return true


# On foot, walking squarely into a wall that stands above the eyes takes hold of it. Low cover does not.
# The same keys lead straight on up it, in the same tick and the same pull.
func _walked_into_wall(player, input: Vector2, delta: float) -> bool:
	if player.mode != player.Mode.GROUND or player.crouched or input.is_zero_approx():
		return false
	var way := _foot_way(player, input).normalized()
	var center := _center(player)
	var hit := _wall_ray(player, center, center + way * Tuning.WALL_GRAB_REACH)
	if hit == null:
		return false
	var outward := _horizontal(hit.normal)
	var into := way.dot(-outward)
	# As far out as this tick would carry the body past the standoff.
	var ahead := Tuning.CLIMB_SPEED * Tuning.CLIMB_PULL_PEAK * _weapon_speed(player) * delta * into
	if into < AUTO_FACING or (center - hit.point).dot(hit.normal) > Tuning.WALL_STANDOFF + maxf(AUTO_SLACK, ahead):
		return false
	if _auto_lock > 0.0 and hit.rid == _lock_rid and hit.normal.dot(_lock_normal) > 0.75:
		return false
	var head: Vector3 = player.global_position + Vector3.UP * AUTO_HEIGHT
	var above := _wall_ray(player, head, head - outward * Tuning.WALL_GRAB_REACH)
	if above == null or above.normal.dot(hit.normal) < 0.99:
		return false
	var held := _settle(player, hit)
	if held == null:
		return false
	# The run can press the feet a few millimetres into the floor, which would stop the glide dead.
	player.move_and_collide(Vector3.UP * Tuning.WALL_CLEARANCE)
	var clock := _pull_clock
	_attach(player, held)
	_pull_clock = clock
	_carry(player, input, way + (Vector3.UP + outward) * into)
	if not _glide.is_empty():
		_run_on = true
		_move_glide(player, delta)
	if _glide.is_empty():
		_run_up(player, input, delta)
	if player.mode == player.Mode.WALL:
		_show_wall_context(player)
	return true


# What the glide onto the wall left of this tick goes into the climb, so nothing is lost at the foot of it.
func _run_up(player, input: Vector2, delta: float) -> void:
	var left := delta
	if _run_on:
		left -= minf(delta, player.velocity.length() * delta / Tuning.WALL_DASH_SPEED)
	_run_on = false
	if left < 0.001:
		return
	if not _climb(player, input, left):
		_drop_off(player)


# Tries the spot straight ahead first, then nearer the edge, then to either side of whatever is there.
func _plan_mantle(player) -> bool:
	if player.crouched:
		return false
	var inward := -_horizontal(player.wall_n)
	var across := inward.cross(Vector3.UP)
	for shift: float in MANTLE_SHIFTS:
		for depth: float in MANTLE_DEPTHS:
			if _plan_mantle_at(player, inward * (Tuning.WALL_STANDOFF + depth) + across * shift):
				return true
	return false


func _plan_mantle_at(player, offset: Vector3) -> bool:
	var start: Vector3 = player.global_position
	var roof_probe := start + offset
	var roof := _ray(player, roof_probe + Vector3.UP * Tuning.WALL_MANTLE_RISE, roof_probe)
	if roof.is_empty() or (roof["normal"] as Vector3).y < cos(player.floor_max_angle):
		return false
	var land: Vector3 = roof["position"] + Vector3.UP * Tuning.WALL_CLEARANCE
	var lift := Vector3(start.x, land.y, start.z)
	# test_move misses some overlaps just above a roof, so the body must also fit along the way.
	if not _stands(player, land) or not _stands(player, lift.lerp(land, 0.5)):
		return false
	var elevated_pose: Transform3D = player.global_transform
	elevated_pose.origin = lift
	# Verify both legs with the standing capsule before starting the mantle.
	if player.test_move(player.global_transform, lift - start) or player.test_move(elevated_pose, land - lift):
		return false
	_mantle_from = start
	_mantle_back = false
	_vault = false
	_mantle_path.assign([lift, land])
	return true


func _stands(player, feet: Vector3) -> bool:
	_shape_query.shape = player.get_node("CollisionShape3D").shape
	_shape_query.transform.origin = feet + Vector3.UP * _center_height(player)
	return player.get_world_3d().direct_space_state.intersect_shape(_shape_query, 1).is_empty()


func _move_mantle(player, delta: float) -> void:
	_under_load = true
	_pace = 0.0
	var start: Vector3 = player.global_position
	var next := start.move_toward(_mantle_path[0], Tuning.CLIMB_SPEED * _weapon_speed(player) * delta)
	var collision: KinematicCollision3D = player.move_and_collide(next - start)
	player.velocity = (player.global_position - start) / delta
	if collision:
		if _ledge or _mantle_back:
			_mantle_path.clear()
			_leave_wall(player)
		else:
			# Something is in the way after all: back to the grip below the lip.
			_mantle_back = true
			_mantle_path.assign([Vector3(_mantle_from.x, player.global_position.y, _mantle_from.z), _mantle_from])
		return
	if _vault and not _mantle_back and (_mantle_path.size() < 2 or next.is_equal_approx(_mantle_path[0])):
		# The last pull of the arms goes into the jump.
		_vault = false
		var on: Vector3 = -_horizontal(player.wall_n) * Tuning.CLIMB_SPEED * _weapon_speed(player)
		_mantle_path.clear()
		_leave_wall(player)
		_throw(player, on + Vector3.UP * Tuning.VAULT_RISE)
		vaulted.emit()
		return
	if next.is_equal_approx(_mantle_path[0]):
		_mantle_path.pop_front()
		if _mantle_path.is_empty() and _mantle_back:
			_mantle_back = false
		elif _mantle_path.is_empty() and _ledge:
			_hold_face(player, _ledge)
			_ledge = null
		elif _mantle_path.is_empty():
			_leave_wall(player)
			# Settle without advancing the along-wall input over the roof a second time.
			player.velocity = Vector3.DOWN * (Tuning.WALL_CLEARANCE + Tuning.WALL_CLEARANCE) / delta
			player.move_and_slide()
			player.mode = player.Mode.GROUND if player.is_on_floor() else player.Mode.AIR


# With "away_from", only walls that would leave the body well clear of that spot.
func _find_grab(player, away_from: Vector3 = Vector3.INF) -> WallHit:
	var center := _center(player)
	var best: WallHit
	var best_distance := INF
	var settled := {}
	for index in range(Tuning.WALL_GRAB_DIRECTIONS):
		var direction := Vector3.FORWARD.rotated(Vector3.UP, player.yaw + TAU * index / Tuning.WALL_GRAB_DIRECTIONS)
		var hit := _probe_direction(player, direction, settled)
		if hit:
			var distance := center.distance_squared_to(hit.point)
			if distance < best_distance and (away_from == Vector3.INF or _rests_clear(player, hit, away_from)):
				best_distance = distance
				best = hit
	return best


# Whether holding this hit leaves the body about a dash's least distance along the ground from "from".
func _rests_clear(player, hit: WallHit, from: Vector3) -> bool:
	var moved: Vector3 = _hold_path(player, hit)[-1] - from
	return Vector2(moved.x, moved.z).length() >= DASH_MIN - 0.15


# The spots the body passes to take hold of this hit.
func _hold_path(player, hit: WallHit) -> Array[Vector3]:
	var pose: Transform3D = player.global_transform
	var path: Array[Vector3] = []
	for leg: Vector3 in hit.legs:
		pose = _moved(player, pose, leg)
		path.append(pose.origin)
	pose = _moved(player, pose, _standoff_push(player, pose.origin, hit))
	path.append(pose.origin)
	return path


func _probe_direction(player, direction: Vector3, settled: Dictionary = {}) -> WallHit:
	var low: Vector3 = player.global_position + Vector3.UP * Tuning.BODY_RADIUS
	var best: WallHit
	var best_distance := INF
	for origin: Vector3 in [_center(player), low, player.get_eye_position()]:
		var hit := _wall_ray(player, origin, origin + direction * Tuning.WALL_GRAB_REACH)
		if hit and not _is_departure(hit):
			var distance := origin.distance_squared_to(hit.point)
			if distance < best_distance:
				var held := _settle_once(player, hit, settled)
				if held:
					best_distance = distance
					best = held
	return best


# Many rays of one search land on the same face, and settling depends on the face, not the spot.
func _settle_once(player, hit: WallHit, settled: Dictionary) -> WallHit:
	var face := [hit.rid, hit.normal.snapped(Vector3.ONE * 0.001), snappedf(hit.normal.dot(hit.point), 0.01)]
	if not settled.has(face):
		settled[face] = _settle(player, hit)
		return settled[face]
	var earlier: WallHit = settled[face]
	# Held where the body already stands: this spot serves as well as the first one.
	return hit if earlier != null and earlier.legs.is_empty() else earlier


# A touch at a corner can leave the body beside the wall, where it would fall straight off. Returns the
# hit with the moves that put the body over that face or the one next to it, or null if neither holds.
func _settle(player, hit: WallHit) -> WallHit:
	var from: Transform3D = player.global_transform
	var center := _center(player)
	var touched := _horizontal(hit.normal)
	var near := (center - hit.point).dot(hit.normal)
	var push := touched * (Tuning.WALL_STANDOFF - near) / touched.dot(hit.normal)
	if _reach_wall(player, _moved(player, from, push), hit.normal):
		return hit
	var box := _box_shape(hit.collider, hit.point)
	if box == null:
		return null
	var best: WallHit
	var best_cost := INF
	var frame := box.global_transform.orthonormalized()
	for normal: Vector3 in [frame.basis.x, -frame.basis.x, frame.basis.z, -frame.basis.z]:
		if absf(normal.y) > Tuning.WALL_MAX_NORMAL_Y:
			continue
		var face := _face(WallHit.new(hit.point, normal, hit.rid, hit.collider))
		var distance := (center - face.center).dot(normal)
		if distance <= 0.0 or distance > Tuning.WALL_GRAB_REACH:
			continue
		var offset := (center - face.center).dot(face.across)
		var limit := maxf(0.0, face.half_width - Tuning.WALL_CORNER_INSET)
		var along := face.across * (clampf(offset, -limit, limit) - offset)
		var outward := _horizontal(normal)
		var inward := outward * (Tuning.WALL_STANDOFF - distance) / outward.dot(normal)
		var cost := along.length() + inward.length()
		if along.length() > Tuning.WALL_GRAB_REACH or cost >= best_cost:
			continue
		# Back away from the face before sliding, and slide before closing in, to clear the corner.
		var legs: Array[Vector3] = [along, inward]
		if distance < Tuning.WALL_STANDOFF:
			legs.reverse()
		var pose := _moved(player, _moved(player, from, legs[0]), legs[1])
		var held := _reach_wall(player, pose, normal)
		if held:
			held.legs = legs
			best = held
			best_cost = cost
	return best


func _moved(player, from: Transform3D, motion: Vector3) -> Transform3D:
	from.origin += _test_collision.get_travel() if player.test_move(from, motion, _test_collision) else motion
	return from


# What _climb would hold from this pose: the same face behind the middle of the body, or behind the feet.
func _reach_wall(player, pose: Transform3D, normal: Vector3) -> WallHit:
	if is_under(normal):
		var over := _above(player, pose.origin)
		return over if over and _standoff_push(player, pose.origin, over).length() < 0.002 else null
	for i in range(2):
		var height := _center_height(player) if i == 0 else Tuning.BODY_RADIUS
		var origin := pose.origin + Vector3.UP * height
		var wall := _wall_ray(player, origin, origin - _horizontal(normal) * Tuning.WALL_TRACK_REACH)
		if wall and wall.normal.dot(normal) > 0.9999 and _standoff_push(player, pose.origin, wall).length() < 0.002:
			return wall
	return null


func _find_destination(player, verify: bool = false) -> WallHit:
	if not _mantle_path.is_empty() or not _swing.is_empty() or _reach_lock > 0.0:
		return null
	var eye: Vector3 = player.get_eye_position()
	var aim: Vector3 = player.get_aim_direction()
	var seen := _ray(player, eye, eye + aim * Tuning.TRANSFER_REACH)
	if seen.is_empty():
		return null
	var collider := seen["collider"] as CollisionObject3D
	var normal: Vector3 = seen["normal"]
	var hit := WallHit.new(seen["position"], normal, seen["rid"], collider)
	if _is_floor(hit):
		return _floor_destination(player, hit)
	if is_under(normal):
		return _under_destination(player, seen)
	if not _is_wall(collider, seen["position"], normal) or hit.rid == _wall_rid:
		return null
	# The eye may see past an edge which still blocks the body, so also try landing a little higher.
	var from: Transform3D = player.global_transform
	if player.is_on_floor():
		from.origin.y += Tuning.WALL_CLEARANCE
	var face := _face(hit) if absf(hit.normal.y) <= 0.01 else null
	var verify_contact := verify or face == null or face.half_height * 2.0 < Tuning.STAND_HEIGHT
	var target := _target_feet(player, hit)
	var previous := Vector3.INF
	for i in range(7):
		hit.feet = _fit_on_face(target + Vector3.UP * (0.5 * i), face)
		# Once the fit reaches the lip, more lift retries give the same landing.
		if hit.feet == previous:
			break
		previous = hit.feet
		var landing := from
		landing.origin = hit.feet
		if not player.test_move(from, hit.feet - from.origin) and (not verify_contact or _reach_wall(player, landing, hit.normal)):
			return hit
	return null


func _is_floor(hit: WallHit) -> bool:
	return hit.collider != null and hit.normal.y >= FLOOR_MIN_NORMAL_Y


# A spot on the ground or a flat roof to stand on: the body must fit there and the way be clear.
# Right at the foot of a wall it is moved out, toward the player, until the body fits.
func _floor_destination(player, hit: WallHit) -> WallHit:
	var from: Transform3D = player.global_transform
	if player.is_on_floor():
		from.origin.y += Tuning.WALL_CLEARANCE
	# On a slope the round foot of the body needs a little more height.
	var feet := hit.point + Vector3.UP * (Tuning.WALL_CLEARANCE + Tuning.BODY_RADIUS * (1.0 / hit.normal.y - 1.0))
	if not _stands(player, feet):
		feet += _horizontal(from.origin - feet) * (Tuning.BODY_RADIUS + Tuning.WALL_CLEARANCE)
		if not _stands(player, feet):
			return null
	if player.test_move(from, feet - from.origin):
		return null
	hit.feet = feet
	return hit


# A spot to hang from under the aimed point: room below it for the whole body, and a clear way there.
# Beside a pillar or a wall it is moved out to the usual standoff.
func _under_destination(player, seen: Dictionary) -> WallHit:
	var hit := _under_hit(seen)
	if hit == null or hit.rid == _wall_rid:
		return null
	var from: Transform3D = player.global_transform
	if player.is_on_floor():
		from.origin.y += Tuning.WALL_CLEARANCE
	var feet := _clear_of_walls(player, Vector3(hit.point.x, _hang_height(player, hit.point.y), hit.point.z))
	if _above(player, feet) == null or not _stands(player, feet) or player.test_move(from, feet - from.origin):
		return null
	hit.feet = feet
	return hit


# The grapple to a floor ends on foot, holding nothing.
func _land(player, delta: float) -> void:
	_leave_wall(player)
	player.velocity = Vector3.DOWN * (Tuning.WALL_CLEARANCE * 2.0 / delta)
	player.move_and_slide()
	player.velocity = Vector3.ZERO
	player.mode = player.Mode.GROUND if player.is_on_floor() else player.Mode.AIR


func _fit_on_face(feet: Vector3, face: Face) -> Vector3:
	if face == null or face.half_height * 2.0 < Tuning.STAND_HEIGHT:
		return feet
	feet.y = clampf(feet.y, face.bottom() + Tuning.WALL_CLEARANCE, face.top() - Tuning.WALL_LEDGE_DROP)
	var offset := (feet - face.center).dot(face.across)
	var limit := maxf(0.0, face.half_width - Tuning.WALL_CORNER_INSET)
	return feet + face.across * (clampf(offset, -limit, limit) - offset)


func _same_face(hit: WallHit, rid: RID, normal: Vector3) -> bool:
	return hit.rid == rid and hit.normal.dot(normal) > 0.75


# The box of the collider whose surface the hit lies on.
func _box_shape(collider: CollisionObject3D, point: Vector3) -> CollisionShape3D:
	var best: CollisionShape3D
	var best_gap := INF
	for child in collider.get_children():
		var shape := child as CollisionShape3D
		if shape == null or not shape.shape is BoxShape3D:
			continue
		var local := shape.global_transform.orthonormalized().affine_inverse() * point
		var out := local.abs() - (shape.shape as BoxShape3D).size * 0.5
		var gap := absf(out.max(Vector3.ZERO).length() + minf(out[out.max_axis_index()], 0.0))
		if gap < best_gap:
			best_gap = gap
			best = shape
	return best


func _face(hit: WallHit) -> Face:
	var shape := _box_shape(hit.collider, hit.point)
	if shape == null:
		return null
	var half: Vector3 = (shape.shape as BoxShape3D).size * 0.5
	var frame := shape.global_transform.orthonormalized()
	var local := frame.basis.inverse() * hit.normal
	var on_x := absf(local.x) > absf(local.z)
	var face := Face.new()
	face.center = frame * (Vector3(half.x * signf(local.x), 0, 0) if on_x else Vector3(0, 0, half.z * signf(local.z)))
	face.across = frame.basis.z if on_x else frame.basis.x
	face.up = frame.basis.y
	face.half_width = half.z if on_x else half.x
	face.half_height = half.y
	return face


func _target_feet(player, hit: WallHit) -> Vector3:
	var outward := _horizontal(hit.normal)
	var separation := Tuning.WALL_STANDOFF / outward.dot(hit.normal)
	return hit.point + outward * separation - Vector3.UP * _center_height(player)


func _release_wall(player) -> void:
	_lock_face(player)
	_departure_rid = _wall_rid
	_departure_normal = player.wall_n
	_departure_plane = player.wall_n.dot(_center(player)) - Tuning.WALL_STANDOFF
	_wall_rid = RID()
	_ledge = null
	_peek_side = 0.0
	_swing.clear()
	_carry_way = Vector3.ZERO
	_drop_input = Vector2.ZERO
	_departure_guard = Tuning.WALL_DEPARTURE_GUARD
	_mantle_path.clear()
	_rounding_corner = false
	_dash_catching = false
	_clear_glide()
	player.wall_n = Vector3.ZERO
	_pull_clock = Tuning.CLIMB_PULL_PERIOD


func _begin_transfer(player, target: WallHit, delta: float) -> bool:
	if _claw_long:
		_end_long() # the long claw is given up for this one
	player.drift = Vector3.ZERO
	_destination = target
	_transfer_origin_mode = player.mode
	_pull_clock = Tuning.CLIMB_PULL_PERIOD
	_pull_speed = 0.0
	_pull_arrived = false
	settle_speed = 0.0
	_stuck_ticks = 0
	_via_aim = false
	_aim_feet = player.global_position
	if player.is_on_floor():
		_aim_feet.y += Tuning.WALL_CLEARANCE
	var eye: Vector3 = player.get_eye_position()
	if target:
		player.arm_target = target.point
		_landing_feet = target.feet
		player.mode = player.Mode.TRANSFER
	else:
		player.arm_target = eye + player.get_aim_direction() * Tuning.TRANSFER_REACH
	player.arm_phase = player.ArmPhase.REACH
	_transfer_time = Tuning.TRANSFER_ARM_TIME * eye.distance_to(player.arm_target) / Tuning.TRANSFER_REACH
	_claw_span = maxf(_transfer_time, 0.001)
	_claw_next = 1 - _claw_next
	_open_claws(1 << _claw_next, false)
	return _step_transfer(player, delta, true)


func _step_transfer(player, delta: float, starting: bool = false) -> bool:
	if _snapping_back:
		_transfer_time -= delta
		if _transfer_time <= PHASE_EPSILON:
			_snapping_back = false
		_coast_before_pull(player, delta)
		return true

	# Publish each phase for at least one tick, keeping the body under the old hold until bite ends.
	if not starting and _transfer_time <= PHASE_EPSILON:
		match player.arm_phase:
			player.ArmPhase.REACH:
				if _destination == null or not is_instance_valid(_destination.collider):
					_snap_back(player, delta)
					_coast_before_pull(player, delta)
					return true
				player.arm_phase = player.ArmPhase.BITE
				_transfer_time = Tuning.TRANSFER_BITE_TIME
			player.ArmPhase.BITE:
				if not is_instance_valid(_destination.collider) or not _pull_path_clear(player):
					_snap_back(player, delta)
					_coast_before_pull(player, delta)
					return true
				_release_wall(player)
				if player.is_on_floor():
					player.move_and_collide(Vector3.UP * Tuning.WALL_CLEARANCE)
				player.arm_phase = player.ArmPhase.PULL
				# The old reach and bite velocity must not feed into the cable pull.
				player.velocity = Vector3.ZERO

	match player.arm_phase:
		player.ArmPhase.REACH, player.ArmPhase.BITE:
			_transfer_time -= delta
			_coast_before_pull(player, delta)
		player.ArmPhase.PULL:
			if _pull_arrived:
				player.arm_phase = player.ArmPhase.SETTLE
				_transfer_time = Tuning.TRANSFER_SETTLE_TIME
				settle_speed = _pull_speed
				_settle_transfer(player, delta)
			else:
				_pull_to_hold(player, delta)
		player.ArmPhase.SETTLE:
			_settle_transfer(player, delta)
	return true


func _step_empty_reach(player, cmd: PlayerCommand, delta: float) -> bool:
	_transfer_origin_mode = player.mode
	if _snapping_back:
		_transfer_time -= delta
		_snapping_back = _transfer_time > PHASE_EPSILON
	elif _transfer_time <= PHASE_EPSILON:
		_snap_back(player, delta)
	else:
		_transfer_time -= delta
	if player.mode != player.Mode.WALL:
		return false
	if not _glide.is_empty():
		_move_glide(player, delta)
	elif not _mantle_path.is_empty():
		_move_mantle(player, delta)
	elif not _climb(player, cmd.move, delta):
		_drop_off(player)
		return false
	return true


func _pull_path_clear(player) -> bool:
	var from: Transform3D = player.global_transform
	if player.is_on_floor():
		from.origin.y += Tuning.WALL_CLEARANCE
	if not player.test_move(from, _landing_feet - from.origin):
		return true
	# The body dropped during reach and bite. The arms can still haul it back the way the aim was clear.
	var back := from
	back.origin = _aim_feet
	_via_aim = not player.test_move(from, _aim_feet - from.origin) and not player.test_move(back, _landing_feet - _aim_feet)
	return _via_aim


func _coast_before_pull(player, delta: float) -> void:
	if _transfer_origin_mode == player.Mode.AIR:
		player.velocity.y -= Tuning.GRAVITY * delta
		player.move_and_slide()
		if player.is_on_floor():
			_transfer_origin_mode = player.Mode.GROUND
			if player.mode != player.Mode.TRANSFER:
				player.mode = player.Mode.GROUND
	else:
		player.velocity = Vector3.ZERO


func _snap_back(player, delta: float) -> void:
	player.mode = _transfer_origin_mode
	_clear_transfer(player)
	_snapping_back = true
	_transfer_time = Tuning.TRANSFER_SNAP_BACK_TIME - delta


func _pull_to_hold(player, delta: float) -> void:
	if not is_instance_valid(_destination.collider):
		_leave_wall(player)
		return
	var start: Vector3 = player.global_position
	var speed := move_toward(_pull_speed, Tuning.TRANSFER_SPEED, Tuning.TRANSFER_PULL_ACCELERATION * delta)
	var goal := _aim_feet if _via_aim else _landing_feet
	var next := start.move_toward(goal, (_pull_speed + speed) * 0.5 * delta)
	_pull_speed = speed
	var collision: KinematicCollision3D = player.move_and_collide(next - start)
	if collision:
		# A graze slides past. Only no headway at all means the wall is in the way.
		player.move_and_collide(collision.get_remainder().slide(collision.get_normal()))
		var headway: float = start.distance_to(goal) - player.global_position.distance_to(goal)
		_stuck_ticks = _stuck_ticks + 1 if headway < 0.02 else 0
		if _stuck_ticks >= 3:
			# Stalled all but there counts as there.
			if player.global_position.distance_to(_landing_feet) < 0.5:
				_pull_arrived = true
				_via_aim = false
			else:
				_abort_pull(player)
	elif next.is_equal_approx(goal):
		if _via_aim:
			_via_aim = false
		else:
			_pull_arrived = true
	player.velocity = (player.global_position - start) / delta


# The way is blocked after all: take any hold in reach, else drop.
func _abort_pull(player) -> void:
	# A grapple to the floor was a choice to let go, so it takes no other hold.
	var near: WallHit = null if _is_floor(_destination) else _find_grab(player)
	_clear_transfer(player)
	player.velocity = Vector3.ZERO
	if near:
		_attach(player, near)
		_show_wall_context(player)
	else:
		_leave_wall(player)


func _settle_transfer(player, delta: float) -> void:
	if not is_instance_valid(_destination.collider):
		_leave_wall(player)
		return
	var start: Vector3 = player.global_position
	_transfer_time = maxf(0.0, _transfer_time - delta)
	var remaining := _transfer_time / Tuning.TRANSFER_SETTLE_TIME
	var overshoot := SETTLE_OVERSHOOT * remaining * sin(PI * remaining) * settle_speed / Tuning.TRANSFER_SPEED
	# Under a deck the stop runs up into the gap over the head.
	var past := Vector3.UP if is_under(_destination.normal) else -_horizontal(_destination.normal)
	var next := _landing_feet + past * overshoot
	var collision: KinematicCollision3D = player.move_and_collide(next - start)
	player.velocity = (player.global_position - start) / delta
	if _transfer_time <= PHASE_EPSILON:
		if collision and player.global_position.distance_to(_landing_feet) > 0.5:
			_abort_pull(player)
		elif _is_floor(_destination):
			_land(player, delta)
		else:
			_attach(player, _destination)
			_show_wall_context(player)


func _clear_transfer(player) -> void:
	_destination = null
	player.arm_phase = player.ArmPhase.NONE
	player.arm_target = Vector3.ZERO


func _begin_launch(player) -> void:
	_release_wall(player)
	_launch_time = Tuning.WALL_LAUNCH_DURATION
	_launch_velocity = _departure_normal * Tuning.WALL_LAUNCH_SPEED
	player.mode = player.Mode.TRANSFER


func _step_launch(player, delta: float, allow_attach: bool = true) -> bool:
	var start: Vector3 = player.global_position
	_launch_time -= delta
	var motion := _launch_velocity * delta
	_launch_velocity.y -= Tuning.GRAVITY * delta
	var collision: KinematicCollision3D = player.move_and_collide(motion)
	player.velocity = (player.global_position - start) / delta
	if collision:
		var contacted := _collision_wall(collision)
		var held := _settle(player, contacted) if allow_attach and contacted and not _is_departure(contacted) else null
		if held:
			_attach(player, held)
			_show_wall_context(player)
		else:
			_leave_wall(player)
		return true
	if allow_attach:
		var direction := _horizontal(_launch_velocity)
		var hit := _probe_direction(player, direction)
		if hit:
			_attach(player, hit)
			_show_wall_context(player)
			return true
	if _launch_time <= 0.0:
		_leave_wall(player)
		_throw(player, player.velocity)
	return true


# Along the wall only, whatever the view: any push off it was felt as being thrown backwards.
func _dash_velocity(player, side: float) -> Vector3:
	var outward := _horizontal(player.wall_n)
	var direction := (_horizontal(player.global_basis.x) * side).slide(outward)
	# Looking straight along the wall the keys give no way of their own.
	if direction.length() < 0.2:
		direction = Vector3.UP.cross(outward) * side
	return direction.normalized() * Tuning.WALL_DASH_SPEED


func _dash_room(player, side: float) -> bool:
	# Raised a little, so the floor under the feet does not count as in the way.
	var from: Transform3D = player.global_transform
	from.origin.y += Tuning.WALL_CLEARANCE * 4.0
	return not player.test_move(from, _dash_velocity(player, side).normalized() * DASH_MIN)


func _begin_dash(player, side: float) -> void:
	var velocity := _dash_velocity(player, side)
	_begin_launch(player)
	_dash_time = Tuning.WALL_DASH_DURATION
	_dash_catching = true
	_dash_from = player.global_position
	_departure_guard = Tuning.WALL_DASH_DURATION
	_was_grounded = false
	_launch_velocity = velocity
	_spend_dash(player)


func _spend_dash(player) -> void:
	_recharge = Tuning.DASH_RECHARGE
	player.transfer_ready = 0.0


func _step_dash(player, delta: float) -> bool:
	var was_on_floor: bool = player.is_on_floor()
	player.velocity = _launch_velocity
	player.move_and_slide()
	var grounded: bool = player.is_on_floor()
	# A dash can start at floor level. Only a new floor contact, once under way, cuts it short.
	if grounded and not was_on_floor and player.global_position.distance_to(_dash_from) >= DASH_MIN:
		_dash_time = 0.0
	elif _try_dash_catch(player):
		return true
	else:
		_dash_time = maxf(0.0, _dash_time - delta)
	if is_zero_approx(_dash_time):
		if grounded:
			_dash_catching = false
			_was_grounded = true
		player.mode = player.Mode.GROUND if grounded else player.Mode.AIR
		# Still beside the wall it ran along: the claws take it again.
		if not grounded:
			var held := _behind(player, player.global_position, _center_height(player), _departure_normal)
			if held:
				_departure_guard = 0.0
				_attach(player, held)
				_show_wall_context(player)
			else:
				_throw(player, player.velocity)
	return true


func _try_dash_catch(player) -> bool:
	var hit := _find_dash_grab(player)
	if hit == null:
		return false
	_attach(player, hit)
	_show_wall_context(player)
	return true


func _find_dash_grab(player) -> WallHit:
	for index in range(player.get_slide_collision_count()):
		var collision: KinematicCollision3D = player.get_slide_collision(index)
		for contact in range(collision.get_collision_count()):
			var hit := _collision_wall(collision, contact)
			if hit and not _is_departure(hit):
				var held := _settle(player, hit)
				if held:
					return held
	# Nothing was run into, so a wall that is merely near counts only once the dash has gone somewhere.
	if player.global_position.distance_to(_dash_from) < DASH_MIN:
		return null
	return _find_grab(player, _dash_from)


func _attach(player, hit: WallHit) -> void:
	_dash_catching = false
	_clear_glide()
	_mantle_path.clear()
	_rounding_corner = false
	_clear_transfer(player)
	_pull_clock = Tuning.CLIMB_PULL_PERIOD
	_back_held = false
	_peek_side = 0.0
	_swing.clear()
	_under_way = Vector3.ZERO
	_carry_way = Vector3.ZERO
	_drop_input = Vector2.ZERO
	player.drift = Vector3.ZERO
	_move_onto(player, hit)
	player.wall_n = hit.normal
	_wall_rid = hit.rid
	player.mode = player.Mode.WALL
	player.velocity = Vector3.ZERO


# Takes the body over the face and out to its standoff: at once if that is tiny, else as a glide.
func _move_onto(player, hit: WallHit) -> void:
	var from: Transform3D = player.global_transform
	var path := _hold_path(player, hit)
	var last := path[-1]
	if from.origin.distance_to(last) < SNAP_DISTANCE:
		for point: Vector3 in path:
			player.move_and_collide(point - player.global_position)
		return
	# Straight there when nothing is in the way, else around the corner.
	if not player.test_move(from, last - from.origin):
		path = [last]
	_glide = path


func _move_glide(player, delta: float) -> void:
	_under_load = true
	_pace = 0.0
	var start: Vector3 = player.global_position
	var budget := Tuning.WALL_DASH_SPEED * delta
	while budget > 0.0001 and not _glide.is_empty():
		var from: Vector3 = player.global_position
		var next := from.move_toward(_glide[0], budget)
		budget -= from.distance_to(next)
		if player.move_and_collide(next - from):
			_glide.clear()
		elif next.is_equal_approx(_glide[0]):
			_glide.pop_front()
	player.velocity = (player.global_position - start) / delta


func _clear_glide() -> void:
	_glide.clear()
	_run_on = false
	_queued_jump = false
	_queued_side = 0.0
	_queued_grab = false


# The move along the wall normal, flattened, that leaves these feet at the standoff from the face.
func _standoff_push(player, feet: Vector3, hit: WallHit) -> Vector3:
	if is_under(hit.normal):
		var lift := _hang_height(player, hit.point.y) - feet.y
		return Vector3.UP * lift if absf(lift) > 0.001 else Vector3.ZERO
	var outward := _horizontal(hit.normal)
	var distance := (feet + Vector3.UP * _center_height(player) - hit.point).dot(hit.normal)
	var correction := (Tuning.WALL_STANDOFF - distance) / outward.dot(hit.normal)
	return outward * correction if absf(correction) > 0.001 else Vector3.ZERO


func _hold_face(player, hit: WallHit) -> void:
	# A face that comes out in front of the body pushes it back over a few ticks, not in one pop.
	var push := _standoff_push(player, player.global_position, hit).limit_length(HOLD_PUSH_MAX)
	if not push.is_zero_approx():
		player.move_and_collide(push)
	player.wall_n = hit.normal
	_wall_rid = hit.rid


func _lock_face(player) -> void:
	_auto_lock = AUTO_LOCKOUT
	if _wall_rid.is_valid():
		_lock_rid = _wall_rid
		_lock_normal = player.wall_n


# The climb ended by itself. The way the keys lead on over the floor, if any, is kept.
func _drop_off(player) -> void:
	if player.mode == player.Mode.WALL:
		_leave_wall(player)


# Off the claws and into the air with this velocity. The floor and wall last touched on foot are forgotten first,
# or the next tick would walk on them.
func _throw(player, from: Vector3) -> void:
	player.velocity = Vector3.ZERO
	player.move_and_slide()
	player.velocity = from
	player.throw(from)


func _leave_wall(player) -> void:
	_lock_face(player)
	_clear_glide()
	_wall_rid = RID()
	_clear_transfer(player)
	_pull_clock = Tuning.CLIMB_PULL_PERIOD
	_ledge = null
	_peek_side = 0.0
	_swing.clear()
	_under_way = Vector3.ZERO
	_carry_way = Vector3.ZERO
	_rounding_corner = false
	player.wall_n = Vector3.ZERO
	player.mode = player.Mode.AIR


func _show_wall_context(player) -> void:
	var target := _find_destination(player)
	player.wall_ctx = "TRANSFER" if target else ("DROP" if is_under(player.wall_n) else "LAUNCH")
	if target:
		_show_marker(target)


func _show_marker(hit: WallHit) -> void:
	_marker.global_position = hit.point
	_marker.show()


func _wall_ray(player, origin: Vector3, end: Vector3) -> WallHit:
	var hit := _ray(player, origin, end)
	if hit.is_empty():
		return null
	var collider := hit["collider"] as CollisionObject3D
	var normal: Vector3 = hit["normal"]
	if not _is_wall(collider, hit["position"], normal):
		return null
	return WallHit.new(hit["position"], normal, hit["rid"], collider)


func _ray(player, origin: Vector3, end: Vector3) -> Dictionary:
	_ray_query.from = origin
	_ray_query.to = end
	return player.get_world_3d().direct_space_state.intersect_ray(_ray_query)


func _collision_wall(collision: KinematicCollision3D, index: int = 0) -> WallHit:
	var normal := collision.get_normal(index)
	var collider := collision.get_collider(index) as CollisionObject3D
	if not _is_wall(collider, collision.get_position(index), normal):
		return null
	return WallHit.new(collision.get_position(index), normal, collision.get_collider_rid(index), collider)


func _is_wall(collider: CollisionObject3D, point: Vector3, normal: Vector3) -> bool:
	return collider != null and (collider.collision_layer & Tuning.LEVEL_MASK) == Tuning.CLIMBABLE_LAYER \
		and not normal.is_zero_approx() and absf(normal.y) <= Tuning.WALL_MAX_NORMAL_Y \
		and not _narrow(collider, point, normal)


func _is_departure(hit: WallHit) -> bool:
	if _departure_guard <= 0.0:
		return false
	if not _dash_catching:
		return hit.rid == _departure_rid and hit.normal.dot(_departure_normal) > 0.75
	# The wall a dash runs along, of one box or several, is left alone until the dash is over.
	if hit.normal.dot(_departure_normal) > 0.999 and absf(_departure_normal.dot(hit.point) - _departure_plane) < 0.05:
		return true
	return hit.rid == _departure_rid and _departure_guard > Tuning.WALL_DASH_DURATION - Tuning.WALL_DEPARTURE_GUARD


func _center_height(player) -> float:
	return (Tuning.CROUCH_HEIGHT if player.crouched else Tuning.STAND_HEIGHT) * 0.5


func _center(player) -> Vector3:
	return player.global_position + Vector3.UP * _center_height(player)


func _horizontal(vector: Vector3) -> Vector3:
	return Vector3(vector.x, 0.0, vector.z).normalized()


# Whether this side of a box is too narrow to hold.
func _narrow(collider: CollisionObject3D, point: Vector3, normal: Vector3) -> bool:
	var shape := _box_shape(collider, point)
	if shape == null:
		return false
	var size: Vector3 = (shape.shape as BoxShape3D).size
	var local := shape.global_basis.orthonormalized().inverse() * normal
	return (size.z if absf(local.x) > absf(local.z) else size.x) < MIN_FACE_WIDTH


# ---------------- on foot and in the air

# Where the keys lead on foot: on along the way that brought the body here, else by the view.
func _foot_way(player, input: Vector2) -> Vector3:
	var carried := _carried(player, input)
	return carried if not carried.is_zero_approx() else player.get_horizontal_move(input)


## The level velocity of a climber on no wall. Floors the claws hold are climbed like walls: same speed, same
## pulls. A jump leaves with the average climbing speed, and that speed then fades in the air.
func foot_velocity(player, cmd: PlayerCommand, grounded: bool, delta: float) -> Vector3:
	var way := _foot_way(player, cmd.move)
	var scale := _weapon_speed(player)
	if grounded:
		player.drift = Vector3.ZERO
		if not player.crouched and _floor_holds(player):
			if cmd.jump_pressed:
				player.drift = way * _push_off(player)
				_pull_clock = Tuning.CLIMB_PULL_PERIOD
				return player.drift
			floor_climbing = true
			if way.length() >= Tuning.WALL_INPUT_MIN:
				_load(cmd.move)
				return way * _climb_distance(player, delta, true) / delta
			if _pace > 0.0:
				# Running out, but never over a lip.
				var last := Vector3(player.velocity.x, 0.0, player.velocity.z)
				var on := last.normalized() * minf(_brake(delta), last.length())
				var next: Vector3 = player.global_position + on * delta
				if not _ray(player, next + Vector3.UP * 0.3, next + Vector3.DOWN * 0.5).is_empty():
					return on
				_pace = 0.0
			_climb_distance(player, delta, false)
			return Vector3.ZERO
		return way * (Tuning.CLIMBER_CROUCH_SPEED if player.crouched else Tuning.CLIMBER_FOOT_SPEED) * scale
	return player.coast(way * Tuning.CLIMBER_FOOT_SPEED * scale, delta)


# The level speed of a jump off a held floor or deck: more while a claw has just bitten and the arms pull hardest.
func _push_off(player) -> float:
	var speed := Tuning.CLIMB_SPEED * _weapon_speed(player)
	if _plant_age > Tuning.PLANT_JUMP_WINDOW or not _full_pull:
		return speed
	speed = maxf(speed, minf(Tuning.PLANT_JUMP_SPEED * _weapon_speed(player), Tuning.PLANT_JUMP_LIMIT))
	plant_jumped.emit(speed)
	return speed


func _floor_holds(player) -> bool:
	var feet: Vector3 = player.global_position
	var hit := _ray(player, feet + Vector3.UP * 0.3, feet + Vector3.DOWN * 0.5)
	# Past a lip there is nothing under the middle of the body; it still stands on what it stood on.
	return hit.is_empty() or _claws_hold(hit)


# Whether a claw finds a hold where this ray ended.
func _claws_hold(hit: Dictionary) -> bool:
	var collider := hit["collider"] as CollisionObject3D
	return collider != null and (collider.collision_layer & Tuning.LEVEL_MASK) == Tuning.CLIMBABLE_LAYER \
		and not (hit["normal"] as Vector3).is_zero_approx()


# ---------------- the claws away from the body

## side 0 left, 1 right; true while that claw is away from the body.
func claw_out(side: int) -> bool:
	return _claw_phase != ClawPhase.IDLE and (_claw_sides >> side) & 1 == 1


## World position of that claw head; at the shoulder while it is home.
func claw_tip(side: int) -> Vector3:
	return _claw_point if claw_out(side) else _shoulder(get_parent(), side)


func claw_phase(side: int) -> StringName:
	return CLAW_PHASES[_claw_phase if claw_out(side) else ClawPhase.IDLE]


## Whether the claw that is out belongs to a long reach, not a short transfer.
func is_long_reach() -> bool:
	return _claw_long and _claw_phase != ClawPhase.IDLE


## 0 to 1; below 1 only while a broken claw keeps both reaches locked.
func long_ready() -> float:
	return 1.0 - _reach_lock / Tuning.CLAW_LOCK


## Seconds until a broken reach lets the claws out again.
func reach_lock() -> float:
	return _reach_lock


func _shoulder(player, side: int) -> Vector3:
	return ClawHits.shoulder(player.global_position, player.yaw, player.crouched, side)


func _open_claws(sides: int, long: bool) -> void:
	_claw_phase = ClawPhase.FLYING
	_claw_sides = sides
	_claw_long = long
	_drum_locked = false
	_swung = 0.0
	_winch = 0.0
	_claw_serial = (_claw_serial + 1) & 255
	_claw_age = 0.0


# One key, two reaches. Held, it is always the long claw; let go before LONG_REACH_HOLD it was a tap, the short
# grab. Nothing goes out until it is known which. A hold made while a claw is out goes off the moment it is home,
# and so does one whose claw came back with nothing; a hold that has brought the body somewhere is spent.
# S held as it bites winds the winch first (_braces). While the long claw pulls, a tap lets go of it, and nothing else the player does will.
func _read_grab(player, cmd: PlayerCommand, delta: float) -> void:
	_grab = false
	_cancel = false
	# A key that went down unseen, in a menu, is a press too. One from before a respawn never gets here.
	if cmd.grab_pressed or cmd.grab and not _key_down:
		_pressing = true
		_hold_time = 0.0
		_tap_waits = false
	_key_down = cmd.grab
	var home := _claw_phase == ClawPhase.IDLE
	if _tap_waits and home:
		_tap_waits = false
		_grab = true
	if not _pressing:
		return
	if not cmd.grab:
		_pressing = false
		if _hold_time >= Tuning.LONG_REACH_HOLD - PHASE_EPSILON or _reach_lock > PHASE_EPSILON:
			return
		if home:
			_grab = true
		elif _claw_long and (_claw_phase == ClawPhase.LATCHED or _claw_phase == ClawPhase.REELING):
			_cancel = true
		elif _claw_long and _claw_phase == ClawPhase.RETRACTING:
			_tap_waits = true
		return
	_hold_time += delta
	if _hold_time >= Tuning.LONG_REACH_HOLD - PHASE_EPSILON and home and _reach_lock <= PHASE_EPSILON:
		_pressing = false
		_fire_long(player)


func _fire_long(player) -> void:
	_claw_next = 1 - _claw_next
	_open_claws(1 << _claw_next, true)
	var eye: Vector3 = player.get_eye_position()
	var far: Vector3 = eye + player.get_aim_direction() * Tuning.LONG_REACH
	var seen := _ray(player, eye, far)
	_claw_point = _shoulder(player, _claw_next)
	var aim: Vector3 = (far if seen.is_empty() else seen["position"]) - _claw_point
	_claw_way = aim.normalized() if aim.length() > 0.3 else player.get_aim_direction()
	_claw_left = Tuning.LONG_REACH
	_reel = null


# True while the reel moves the body. Until then the claw is only on its way and the body does as it did.
func _step_long(player, cmd: PlayerCommand, delta: float) -> bool:
	_claw_age += delta
	var back := cmd.move.y >= 0.5
	var back_pressed := back and not _back_down
	_back_down = back
	match _claw_phase:
		ClawPhase.FLYING:
			if cmd.grab:
				_fly_claw(player, delta)
			else:
				_claw_phase = ClawPhase.RETRACTING
			if _claw_phase == ClawPhase.RETRACTING:
				_pressing = _key_down # a miss: the hold still wants its reach
		ClawPhase.LATCHED:
			_claw_timer -= delta
			if _cancel or not is_instance_valid(_reel.collider):
				_claw_phase = ClawPhase.RETRACTING
				_winch = 0.0
			elif _braces(player, cmd):
				_winch += delta
				player.velocity = Vector3.ZERO
				return true
			elif _claw_timer <= PHASE_EPSILON:
				_begin_reel(player)
				_step_reel(player, delta)
				return true
		ClawPhase.REELING:
			if _cancel or not is_instance_valid(_reel.collider):
				_let_go(player, delta)
			elif _drum_locked or back_pressed and _can_swing(player):
				_step_swing_cable(player, back, delta)
			else:
				_step_reel(player, delta)
			return true
		ClawPhase.RETRACTING:
			var home := _shoulder(player, _claw_next)
			_claw_point = _claw_point.move_toward(home, Tuning.LONG_RETRACT_SPEED * delta)
			if _claw_point.is_equal_approx(home):
				_end_long()
		ClawPhase.BROKEN:
			_step_broken(player, delta)
	return false


# Pulling back against the cable from a hold or a floor: S, until the winch slips.
func _braces(player, cmd: PlayerCommand) -> bool:
	if cmd.move.y < 0.5 or _winch >= Tuning.WINCH_SLIP - PHASE_EPSILON:
		return false
	if player.mode == player.Mode.WALL:
		return _glide.is_empty() and _swing.is_empty() and _mantle_path.is_empty()
	return player.mode == player.Mode.GROUND and player.is_on_floor()


func _can_swing(player) -> bool:
	return _swung < Tuning.SWING_LIMIT and _claw_point.y - _shoulder(player, _claw_next).y >= Tuning.SWING_ABOVE


# One tick on the locked cable: a free body that cannot get further from the claw than it has been.
func _step_swing_cable(player, back: bool, delta: float) -> void:
	player.wall_ctx = ""
	clear_marker()
	var middle := Vector3.UP * _center_height(player)
	var start: Vector3 = player.global_position
	var velocity: Vector3 = player.velocity
	if not _drum_locked:
		_drum_locked = true
		_taut = false
		_cable = (start + middle).distance_to(_claw_point)
	_swung += delta
	velocity.y -= Tuning.GRAVITY * delta
	var next := start + middle + velocity * delta
	var out := next - _claw_point
	if out.length() > _cable:
		out = out.normalized()
		var pulling := velocity.dot(out)
		if pulling > 0.0:
			var speed := velocity.length()
			velocity -= out * pulling
			if not _taut:
				# The catch turns the speed round the claw instead of killing it.
				_taut = true
				velocity = velocity.normalized() * speed * (1.0 - Tuning.SWING_LOSS)
				cable_caught.emit(speed)
		next = _claw_point + out * _cable
	else:
		_cable = maxf(out.length(), 1.0)
	velocity = velocity.limit_length(Tuning.SWING_SPEED)
	var collision: KinematicCollision3D = player.move_and_collide(next - middle - start)
	if collision:
		velocity = velocity.slide(collision.get_normal())
		player.move_and_collide(collision.get_remainder().slide(collision.get_normal()))
	player.velocity = velocity
	var line := _ray(player, player.global_position + middle, _claw_point.lerp(player.global_position + middle, 0.03))
	if not line.is_empty() or collision and collision.get_normal().y > 0.7:
		_let_go(player, delta) # something crosses the cable, or the feet are down
	elif not back or _swung >= Tuning.SWING_LIMIT or not _can_swing(player):
		_drum_locked = false
		_pull_speed = maxf(0.0, velocity.dot((_reel.feet - player.global_position).normalized()))
		_reel_time = 0.0


## How far the winch is wound up while the body braces, 0 to 1.
func winch_load() -> float:
	return minf(_winch / Tuning.WINCH_FULL, 1.0)


func _fly_claw(player, delta: float) -> void:
	var next := _claw_point + _claw_way * minf(Tuning.LONG_CLAW_SPEED * delta, _claw_left)
	var hit := _ray(player, _claw_point, next)
	if hit.is_empty():
		_claw_left -= _claw_point.distance_to(next)
		_claw_point = next
		if _claw_left <= 0.001:
			_claw_phase = ClawPhase.RETRACTING
		return
	_claw_point = hit["position"]
	_reel = WallHit.new(hit["position"], hit["normal"], hit["rid"], hit["collider"]) if _claws_hold(hit) else null
	# Only where the body can hold as well: a claw that bites always ends in a hold.
	if _reel == null or not _reel_feet(player, _reel):
		_reel = null
		_claw_phase = ClawPhase.RETRACTING
		return
	_claw_phase = ClawPhase.LATCHED
	_claw_timer = Tuning.LONG_BITE_TIME


# Works out where the feet go to hold the latched spot, there or just beside it. False when no body fits.
# The way there is not checked: the reel slides past or goes round what it meets.
func _reel_feet(player, hit: WallHit) -> bool:
	_reel_crouched = player.crouched
	var under := is_under(hit.normal)
	if under and _under_hit({"collider": hit.collider, "normal": hit.normal, "position": hit.point, "rid": hit.rid}) == null:
		return false
	var level := _is_floor(hit)
	if not under and not level and not _is_wall(hit.collider, hit.point, hit.normal):
		return false
	var face := _face(hit) if absf(hit.normal.y) <= 0.01 else null
	var base := Vector3(hit.point.x, _hang_height(player, hit.point.y), hit.point.z) if under \
		else hit.point + Vector3.UP * (Tuning.WALL_CLEARANCE + Tuning.BODY_RADIUS * (1.0 / hit.normal.y - 1.0)) if level \
		else _fit_on_face(_target_feet(player, hit), face)
	hit.feet = _clear_of_walls(player, base) if under else base
	if _holds_at(player, hit):
		return true
	# Beside it: along the wall and up or down, or, on a floor and an underside, first of all towards the body.
	var toward := _horizontal(player.global_position - base)
	if toward.is_zero_approx():
		toward = Vector3.FORWARD
	var across := Vector3.UP.cross(hit.normal).normalized()
	for step: float in BESIDE_STEPS:
		for i in range(ROUND_WAYS):
			var turn := TAU * i / ROUND_WAYS
			var way := toward.rotated(Vector3.UP, turn) if under or level \
				else hit.normal.cross(across).normalized() * cos(turn) + across * sin(turn)
			hit.feet = _fit_on_face(base + way * step, face)
			if level:
				# Over a slope the feet follow it.
				hit.feet.y -= (way * step).dot(hit.normal) / hit.normal.y
			if _holds_at(player, hit):
				return true
	return false


# Whether a body with its feet at hit.feet has room there and is held by the face that was hit, or one like it.
func _holds_at(player, hit: WallHit) -> bool:
	if not _stands(player, hit.feet):
		return false
	if _is_floor(hit):
		var below := _ray(player, hit.feet + Vector3.UP * 0.3, hit.feet + Vector3.DOWN * 0.5)
		return not below.is_empty() and _claws_hold(below) and (below["normal"] as Vector3).dot(hit.normal) > 0.99
	return _reach_wall(player, Transform3D(player.global_basis, hit.feet), hit.normal) != null


# Hanging feet moved out to the usual standoff from the walls beside them.
func _clear_of_walls(player, feet: Vector3) -> Vector3:
	for way: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
		var center := feet + Vector3.UP * _center_height(player)
		var near := _wall_ray(player, center, center + way * Tuning.WALL_STANDOFF)
		if near:
			feet -= way * (Tuning.WALL_STANDOFF - center.distance_to(near.point))
	return feet


func _begin_reel(player) -> void:
	if player.crouched != _reel_crouched:
		_reel_feet(player, _reel)
	_pull_speed = clampf(player.velocity.dot((_reel.feet - player.global_position).normalized()), 0.0, Tuning.LONG_REEL_SPEED)
	var load := winch_load()
	_reel_top = lerpf(Tuning.LONG_REEL_SPEED, Tuning.WINCH_SPEED, load)
	_pull_speed = maxf(_pull_speed, Tuning.LONG_REEL_SPEED * load)
	if load > 0.0:
		winch_released.emit(load)
	_winch = 0.0
	settle_speed = _pull_speed
	_release_wall(player)
	_under_way = Vector3.ZERO
	player.drift = Vector3.ZERO
	_stuck_ticks = 0
	_reel_time = 0.0
	_reel_rounds = 0
	_reel_by = Vector3.INF
	_blocker = null
	if player.is_on_floor():
		player.move_and_collide(Vector3.UP * Tuning.WALL_CLEARANCE)
	player.mode = player.Mode.TRANSFER
	_claw_phase = ClawPhase.REELING


func _step_reel(player, delta: float) -> void:
	player.wall_ctx = ""
	clear_marker()
	if player.crouched != _reel_crouched:
		_reel_feet(player, _reel)
	_reel_time += delta
	var start: Vector3 = player.global_position
	var goal := _reel.feet if _reel_by == Vector3.INF else _reel_by
	var left := start.distance_to(_reel.feet)
	_reel_top = move_toward(_reel_top, Tuning.LONG_REEL_SPEED, Tuning.WINCH_FADE * delta)
	var limit := lerpf(Tuning.LONG_CLAMP_SPEED, _reel_top,
		minf(left / (Tuning.LONG_CLAMP_DISTANCE * _reel_top / Tuning.LONG_REEL_SPEED), 1.0))
	var speed := minf(move_toward(_pull_speed, _reel_top, Tuning.LONG_REEL_ACCELERATION * delta), limit)
	var next := start.move_toward(goal, minf((_pull_speed + speed) * 0.5, limit) * delta)
	_pull_speed = speed
	settle_speed = maxf(settle_speed, speed)
	var collision: KinematicCollision3D = player.move_and_collide(next - start)
	if collision:
		_blocker = _collision_wall(collision)
		player.move_and_collide(collision.get_remainder().slide(collision.get_normal()))
		var headway: float = start.distance_to(goal) - player.global_position.distance_to(goal)
		_stuck_ticks = _stuck_ticks + 1 if headway < start.distance_to(next) * 0.25 else 0
	else:
		_stuck_ticks = 0
	player.velocity = (player.global_position - start) / delta
	if _reel_by != Vector3.INF and player.global_position.distance_to(_reel_by) < 0.01:
		_reel_by = Vector3.INF
	elif player.global_position.distance_to(_reel.feet) < 0.01 or _reel_time > Tuning.LONG_REEL_LIMIT:
		_finish_reel(player, delta)
	elif _stuck_ticks >= 2 and not _find_way_round(player):
		_finish_reel(player, delta)


# The pull runs into something: the nearest spot to the side from which the rest of the way is clear, else the
# one from which the pull gets furthest.
func _find_way_round(player) -> bool:
	_stuck_ticks = 0
	_reel_rounds += 1
	if _reel_rounds > ROUND_LIMIT:
		return false
	var from: Transform3D = player.global_transform
	var ahead := (_reel.feet - from.origin).normalized()
	var best := _reel.feet.distance_to(from.origin) - 0.5
	var found := false
	var side := ahead.cross(Vector3.UP if absf(ahead.y) < 0.9 else Vector3.RIGHT).normalized()
	for step: float in ROUND_STEPS:
		for i in range(ROUND_WAYS):
			var way := side.rotated(ahead, TAU * i / ROUND_WAYS) * step
			if player.test_move(from, way):
				continue
			var pose := from
			pose.origin += way
			if not player.test_move(pose, _reel.feet - pose.origin, _test_collision):
				_reel_by = pose.origin
				return true
			var short := _reel.feet.distance_to(pose.origin + _test_collision.get_travel())
			if short < best:
				best = short
				found = true
				_reel_by = pose.origin
	return found


# At the end of the reel it holds the spot. Stopped for good on the way, it holds what stopped it, or the nearest
# hold, and only with none of them does it drop, without speed.
func _finish_reel(player, delta: float) -> void:
	var hit := _reel
	var blocker := _blocker
	var close: bool = player.global_position.distance_to(hit.feet) < 0.5
	_end_long()
	if close and _is_floor(hit):
		long_landings += 1
		_land(player, delta)
		return
	_departure_guard = 0.0
	var held: WallHit = null
	if close:
		held = _reach_wall(player, _moved(player, player.global_transform, hit.feet - player.global_position), hit.normal)
	if held == null and blocker and is_instance_valid(blocker.collider):
		held = _settle(player, blocker)
	if held == null:
		held = _find_grab(player)
	if held == null:
		held = _above(player, player.global_position, Tuning.WALL_GRAB_REACH)
		if held and not _hang_room(player, player.global_position, held):
			held = null
	if held:
		long_landings += 1
		_attach(player, held)
		_show_wall_context(player)
	else:
		_leave_wall(player)
		player.velocity = Vector3.ZERO


# A tap in the pull: the claw comes home and the body flies on with the speed it has.
func _let_go(player, delta: float) -> void:
	var speed: Vector3 = (player.velocity as Vector3).limit_length(Tuning.WINCH_THROW)
	_leave_wall(player)
	_claw_phase = ClawPhase.RETRACTING
	_reel = null
	player.drift = Vector3(speed.x, 0.0, speed.z)
	player.velocity = speed + Vector3.DOWN * Tuning.GRAVITY * delta
	player.move_and_slide()
	player.mode = player.Mode.GROUND if player.is_on_floor() else player.Mode.AIR


func _end_long() -> void:
	_claw_phase = ClawPhase.IDLE
	_claw_sides = 0
	_claw_long = false
	_reel = null
	_blocker = null


## The claws were shot enough: whatever they were doing ends, the body drops off with a share of its speed, and
## nothing reaches again for CLAW_LOCK seconds. The server decides this; the owner must obey it.
func break_reach(player) -> void:
	_reach_lock = Tuning.CLAW_LOCK
	_pressing = _key_down # still held when the lock ends, it reaches again
	_tap_waits = false
	_winch = 0.0
	if _claw_phase == ClawPhase.IDLE or _claw_phase == ClawPhase.BROKEN:
		return
	var speed: Vector3 = player.velocity * Tuning.CLAW_BREAK_KEEP
	_reel = null
	_snapping_back = false
	_transfer_time = 0.0
	if player.mode == player.Mode.GROUND:
		_clear_transfer(player)
	else:
		_leave_wall(player)
		_dash_catching = false
		player.drift = Vector3(speed.x, 0.0, speed.z)
	player.velocity = speed
	_claw_phase = ClawPhase.BROKEN
	_claw_timer = Tuning.CLAW_BROKEN_TIME


func _step_broken(player, delta: float) -> void:
	var home := _shoulder(player, 0 if _claw_sides == 1 else 1)
	_claw_point = _claw_point.lerp(home, minf(delta / maxf(_claw_timer, delta), 1.0))
	_claw_timer -= delta
	if _claw_timer <= PHASE_EPSILON:
		_end_long()


# A short transfer moves both claws together. Its phases are the arm phases.
func _follow_short_claws(player, delta: float) -> void:
	if _claw_long or _claw_phase == ClawPhase.IDLE:
		return
	_claw_age += delta
	var home := _shoulder(player, _claw_next)
	match player.arm_phase:
		player.ArmPhase.REACH:
			_claw_point = (player.arm_target as Vector3).lerp(home, clampf(_transfer_time / _claw_span, 0.0, 1.0))
		player.ArmPhase.BITE:
			_claw_phase = ClawPhase.LATCHED
			_claw_point = player.arm_target
		player.ArmPhase.PULL, player.ArmPhase.SETTLE:
			_claw_phase = ClawPhase.REELING
			_claw_point = player.arm_target
		_:
			if _claw_phase == ClawPhase.BROKEN:
				_step_broken(player, delta)
			elif _snapping_back:
				_claw_phase = ClawPhase.RETRACTING
				_claw_point = _claw_point.lerp(home, clampf(delta / maxf(_transfer_time, delta), 0.0, 1.0))
			else:
				_claw_phase = ClawPhase.IDLE
				_claw_sides = 0


## What the server and the opponent need of the claws, or nothing while they are home:
## "claw" packs phase + sides * 8 + long * 32 + serial * 64, "claw_at" is the head, "claw_ms" the reach's age.
func write_net(state: Dictionary) -> void:
	if _claw_phase == ClawPhase.IDLE:
		return
	state["claw"] = _claw_phase | _claw_sides << 3 | int(_claw_long) << 5 | _claw_serial << 6
	state["claw_at"] = _claw_point
	state["claw_ms"] = roundi(_claw_age * 1000.0)


func read_net(state: Dictionary) -> void:
	var packed: int = state.get("claw", 0)
	var serial := packed >> 6
	var was_home := _claw_phase == ClawPhase.IDLE
	_claw_phase = mini(packed & 7, ClawPhase.BROKEN)
	_claw_sides = (packed >> 3) & 3
	_claw_long = (packed >> 5) & 1 == 1
	_claw_age = int(state.get("claw_ms", 0)) / 1000.0
	if _claw_phase == ClawPhase.IDLE:
		return
	_claw_seen_point = state.get("claw_at", Vector3.ZERO)
	if was_home or serial != _claw_serial:
		_claw_point = _shoulder(get_parent(), 0 if _claw_sides == 1 else 1)
	_claw_serial = serial


## The remote copy's claw trails its states by the same blend as the body.
func blend_net(weight: float) -> void:
	if _claw_phase != ClawPhase.IDLE:
		_claw_point = _claw_point.lerp(_claw_seen_point, weight)
