extends CharacterBody3D

signal fire_requested(origin: Vector3, dir: Vector3)
signal reload_started()
## A claw or its arm stopped a shot, on either player; only the own player tells. mine: it was this player's claw.
## total counts up to Tuning.CLAW_BREAK, where the arm breaks.
signal claw_guarded(at: Vector3, mine: bool, amount: int, total: int, broken: bool)

enum Rig { JETPACK, CLIMBER }
enum Mode { GROUND, AIR, FLY, WALL, TRANSFER }
enum ArmPhase { NONE, REACH, BITE, PULL, SETTLE }
enum WeaponSlot { PRIMARY, PISTOL, KNIFE }

const Tuning = preload("res://core/tuning.gd")
const PlayerCommand = preload("res://player/player_command.gd")
const Carbine = preload("res://combat/carbine.gd")
const Jetpack = preload("res://player/jetpack.gd")
const CameraMotion = preload("res://player/camera_motion.gd")
const ClawGuard = preload("res://combat/claw_guard.gd")
const WallClimber = preload("res://player/wall_climber.gd")
const Cyborg = preload("res://player/body/cyborg.gd") # loads no mesh by itself
const Colors = preload("res://player/body/colors.gd")

const FLAG_CROUCH := 1 << 0
const FLAG_ADS := 1 << 1
const FLAG_BOOST := 1 << 2
const FLAG_RELOAD := 1 << 3
## Keys and buttons that must be pressed anew in a new life. WASD may stay down.
const FRESH_ACTIONS: Array[StringName] = [&"fire", &"ads", &"jump", &"ascend", &"descend", &"crouch", &"grab"]
## A move this long inside one tick is a teleport and is drawn at once.
const DRAW_SNAP := 2.0
## The highest lip walked up without a jump.
const STEP_HEIGHT := 0.2
## How far past a lip the body is set, so it rests on top and not on the edge.
const STEP_REACH := 0.15
## On foot the body follows a ramp down. Climbing moves must not be pulled to the floor.
const FOOT_SNAP := 0.15

var rig: int = Rig.JETPACK:
	set(value):
		rig = value
		if is_node_ready():
			if rig != Rig.CLIMBER:
				wall_climber.reset()
				arm_target = Vector3.ZERO
				arm_phase = ArmPhase.NONE
			if _back_arms != null:
				_back_arms.reset()
			_update_visuals()

var is_local: bool = true:
	set(value):
		is_local = value
		_has_remote_state = false
		if is_node_ready():
			_update_presence()

var mode: int = Mode.AIR
var input_enabled: bool = true
var alive: bool = true
var yaw: float
var pitch: float
var crouched: bool
var wall_n: Vector3
var wall_ctx: String
var transfer_ready: float = 1.0 # the dash charge, 1 when ready
var flight_ceiling: float = Tuning.FLIGHT_CEILING_DEFAULT # metres; the match sets it from the map
var drift: Vector3 # level speed the mass keeps on its own, zero when the keys rule alone
var arm_target: Vector3
var arm_phase: int
var pull_count: int
var weapon: int = Tuning.Weapon.RIFLE
var look_without_capture := false # tests have no mouse to capture
var slot := -1 # colours only; -1 asks the session
var show_own_body := false: # for cameras outside the owner's head
	set(value):
		show_own_body = value
		if is_node_ready():
			_update_presence()

@onready var head: Node3D = $Head
@onready var camera: CameraMotion = $Head/Camera3D
@onready var carbine: Carbine = $Head/Camera3D/Carbine
@onready var jetpack: Jetpack = $Jetpack
@onready var wall_climber: WallClimber = $WallClimber

@onready var _collider: CollisionShape3D = $CollisionShape3D
@onready var _capsule: CapsuleShape3D = _collider.shape
@onready var _body: Node3D = $BodyVisual
var _boost_trail: Node3D # shown while a remote body reports boost
var _wall_cue: MeshInstance3D # shown while the body holds a wall, where it touches; draws nothing
var figure: Cyborg # made when it is first seen
var _back_arms: Node # climber_arms on the body; none where nothing is drawn
var _claw_guard: ClawGuard # rings on struck arms, on the own player only
var _motion := Cyborg.Motion.new()
var _hurt_health := 0
var _hit_way: Vector3
var _stand_probe: CapsuleShape3D = CapsuleShape3D.new()
var _mouse_motion: Vector2
var _weapon_slot: int = WeaponSlot.PRIMARY
var _last_weapon_slot := -1
var _pending_weapon_slot := -1
var _seq: int
var _stale: int # bit by FRESH_ACTIONS: down since before this life
var _has_remote_state: bool
var _remote_position: Vector3
var _remote_yaw: float
var _remote_pitch: float
var _remote_flags: int
var _recoil_climb: float # recoil still to settle back from
# The view is drawn between the last two ticks; the simulation never sees these.
var _from_position: Vector3
var _to_position: Vector3
var _from_yaw: float
var _to_yaw: float
var _tick_frame := -10
var _stepping: bool
var _draw_offset: Vector3 # remote body only
var _draw_turn: float


func _ready() -> void:
	# Pose the camera before anything else reads it in the same frame.
	process_priority = -10
	# Test the added head and shoulder volume without touching the supporting floor.
	_stand_probe.radius = Tuning.BODY_RADIUS
	_stand_probe.height = Tuning.STAND_HEIGHT - Tuning.CROUCH_HEIGHT + Tuning.BODY_RADIUS
	_build_body()
	yaw = rotation.y
	_apply_look()
	camera.fov = Settings.fov
	_update_presence()
	if Cyborg.can_draw():
		_back_arms = load("res://player/body/back_arms.gd").attach(self)
	fire_requested.connect(_on_own_shot)
	Net.shot_fired.connect(_on_shot)
	Net.heavy_swing_started.connect(_on_heavy_swing)
	Net.health_changed.connect(_on_health)
	Net.claw_hit.connect(_on_claw_hit)
	add_to_group(&"fighters")
	_claw_guard = ClawGuard.new()
	add_child(_claw_guard)


func _unhandled_input(event: InputEvent) -> void:
	if not _look_live():
		return
	if event is InputEventMouseMotion:
		_mouse_motion += event.screen_relative
	elif event.is_action_pressed(&"weapon_primary"):
		_pending_weapon_slot = WeaponSlot.PRIMARY
	elif event.is_action_pressed(&"weapon_pistol"):
		_pending_weapon_slot = WeaponSlot.PISTOL
	elif event.is_action_pressed(&"weapon_knife"):
		_pending_weapon_slot = WeaponSlot.KNIFE
	elif event.is_action_pressed(&"weapon_last") and _last_weapon_slot >= 0:
		_pending_weapon_slot = _last_weapon_slot
	elif event.is_action_pressed(&"weapon_previous"):
		_scroll_weapon(-1)
	elif event.is_action_pressed(&"weapon_next"):
		_scroll_weapon(1)


func _scroll_weapon(direction: int) -> void:
	var from := _pending_weapon_slot if _pending_weapon_slot >= 0 else _weapon_slot
	_pending_weapon_slot = posmod(from + direction, WeaponSlot.KNIFE + 1)


func _select_weapon_slot(requested: int) -> void:
	if requested >= WeaponSlot.PRIMARY and requested <= WeaponSlot.KNIFE and requested != _weapon_slot:
		_last_weapon_slot = _weapon_slot
		_weapon_slot = requested


func _physics_process(delta: float) -> void:
	if not alive or is_local or not _has_remote_state:
		return
	var weight := 1.0 - exp(-Tuning.REMOTE_BLEND_RATE * delta)
	# Drawing between ticks adds half a tick on average; the blend gives that half tick back.
	weight = 1.0 / maxf(1.0, 1.0 / weight - 0.5)
	_begin_tick()
	global_position = global_position.lerp(_remote_position, weight)
	yaw = lerp_angle(yaw, _remote_yaw, weight)
	pitch = lerpf(pitch, _remote_pitch, weight)
	_apply_look()
	wall_climber.blend_net(weight)
	_end_tick()
	_update_visuals()


func _process(delta: float) -> void:
	if not alive:
		return
	_draw_figure.call_deferred(delta)
	if is_local:
		camera.update(self, delta)
		_place_view()
		carbine.view.update(self, delta)
		carbine.show_muzzle()
	elif _has_remote_state:
		_draw_offset = view_position() - global_position
		var turned := lerp_angle(_from_yaw, _to_yaw, Engine.get_physics_interpolation_fraction())
		_draw_turn = angle_difference(yaw, turned) if _is_fresh() else 0.0
		_update_visuals()


## Where the feet are drawn this frame.
func view_position() -> Vector3:
	if not _is_fresh():
		return global_position
	return _from_position.lerp(_to_position, Engine.get_physics_interpolation_fraction())


## Yaw and pitch drawn this frame: the aim plus the mouse travel no tick has taken yet.
func view_look() -> Vector2:
	if not _look_live() or _mouse_motion.is_zero_approx():
		return Vector2(yaw, pitch)
	var turn := _mouse_motion * Settings.look_scale(_held(&"ads"))
	return Vector2(wrapf(yaw - turn.x, -PI, PI), clampf(pitch - turn.y, -Tuning.PITCH_LIMIT, Tuning.PITCH_LIMIT))


## Shots use the tick-start eye and the base camera sway.
func get_shot_origin() -> Vector3:
	var feet := _from_position if _stepping else global_position
	return feet + global_basis * head.position + head.global_basis * camera.shift


func _look_live() -> bool:
	return (is_local and alive and input_enabled
		and (look_without_capture or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED))


# False after a teleport, or when the ticks have stopped: then there is nothing to draw between.
func _is_fresh() -> bool:
	return (Engine.get_physics_frames() - _tick_frame <= 1 and global_position == _to_position
		and _from_position.distance_squared_to(_to_position) < DRAW_SNAP * DRAW_SNAP)


func _begin_tick() -> void:
	_from_position = global_position
	_from_yaw = yaw
	_stepping = true


func _end_tick() -> void:
	_to_position = global_position
	_to_yaw = yaw
	_stepping = false
	_tick_frame = Engine.get_physics_frames()


func _forget_ticks() -> void:
	_tick_frame = -10
	_draw_offset = Vector3.ZERO
	_draw_turn = 0.0


func _place_view() -> void:
	var look := view_look()
	var inverse := head.global_basis.inverse()
	var turned := Basis.from_euler(Vector3(look.y, look.x, 0.0))
	camera.position = inverse * (turned * camera.view_shift + view_position() - global_position)
	camera.basis = inverse * turned * Basis(Vector3.BACK, camera.roll)


# Down, and pressed in this life.
func _held(action: StringName) -> bool:
	return Input.is_action_pressed(action) and (_stale == 0 or (_stale >> FRESH_ACTIONS.find(action)) & 1 == 0)


# The scene owner samples input and calls step once per physics tick.
func sample_command() -> PlayerCommand:
	var cmd := PlayerCommand.new()
	_seq += 1
	cmd.seq = _seq
	cmd.yaw = yaw
	cmd.pitch = pitch
	cmd.primary = Settings.primary
	if _stale != 0:
		for i in FRESH_ACTIONS.size():
			if not Input.is_action_pressed(FRESH_ACTIONS[i]) or Input.is_action_just_pressed(FRESH_ACTIONS[i]):
				_stale &= ~(1 << i)
	if _look_live():
		cmd.move = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
		cmd.jump = _held(&"jump")
		cmd.ascend = _held(&"ascend")
		cmd.descend = _held(&"descend")
		cmd.crouch = _held(&"crouch") and (is_on_floor() or crouched)
		cmd.fire = _held(&"fire")
		cmd.ads = _held(&"ads")
		cmd.jump_pressed = Input.is_action_just_pressed(&"jump")
		cmd.grab = _held(&"grab")
		cmd.grab_pressed = Input.is_action_just_pressed(&"grab")
		cmd.reload_pressed = Input.is_action_just_pressed(&"reload")
		cmd.weapon = _pending_weapon_slot
		_select_weapon_slot(cmd.weapon)
		var sensitivity := Settings.look_scale(cmd.ads)
		cmd.yaw -= _mouse_motion.x * sensitivity
		cmd.pitch -= _mouse_motion.y * sensitivity
	_mouse_motion = Vector2.ZERO
	_pending_weapon_slot = -1
	return cmd


func step(cmd: PlayerCommand, delta: float) -> void:
	if not is_local or not alive or delta <= 0.0:
		return
	if not input_enabled:
		# The carried primary is not an input: a blank one would draw the rifle.
		var primary := cmd.primary
		cmd = PlayerCommand.new()
		cmd.primary = primary
		cmd.yaw = yaw
		cmd.pitch = pitch
	_begin_tick()
	# Pulling down against the climb replaces the automatic return.
	_recoil_climb = maxf(0.0, _recoil_climb + minf(0.0, cmd.pitch - pitch))
	yaw = wrapf(cmd.yaw, -PI, PI)
	pitch = clampf(cmd.pitch, -Tuning.PITCH_LIMIT, Tuning.PITCH_LIMIT)
	_apply_look()
	var can_crouch := is_on_floor() or (rig == Rig.JETPACK and jetpack.flying)
	update_crouch(cmd.crouch and (can_crouch or crouched))

	var active_rig: Node = jetpack if rig == Rig.JETPACK else wall_climber
	if not active_rig.rig_step(self, cmd, delta):
		_step_ground_air(cmd, delta)
	if cmd.crouch and mode == Mode.FLY:
		_set_crouched(true)

	_select_weapon_slot(cmd.weapon)
	carbine.step(self, cmd, delta)
	_read_weapon()
	_settle_recoil(delta)
	_end_tick()
	_update_visuals()


func _read_weapon() -> void:
	var held: Variant = carbine.get(&"weapon")
	weapon = held if held is int else Tuning.Weapon.RIFLE


func add_recoil(turn: Vector2) -> void:
	var before := pitch
	pitch = minf(pitch + turn.y, Tuning.PITCH_LIMIT)
	yaw = wrapf(yaw + turn.x, -PI, PI)
	_recoil_climb += pitch - before
	_apply_look()


func _settle_recoil(delta: float) -> void:
	if _recoil_climb <= 0.0 or not carbine.is_recovering():
		return
	var back := minf(_recoil_climb, Tuning.RECOIL_RETURN * delta)
	_recoil_climb -= back
	pitch -= back
	_apply_look()


func _step_ground_air(cmd: PlayerCommand, delta: float) -> void:
	var grounded := is_on_floor()
	# Walking and air control share the top speed, which the held weapon scales.
	var horizontal: Vector3
	var jumps := cmd.jump_pressed
	if rig == Rig.CLIMBER:
		horizontal = wall_climber.foot_velocity(self, cmd, grounded, delta)
	else:
		horizontal = get_horizontal_move(cmd.move) * speed_scale() \
			* (Tuning.GROUND_CROUCH_SPEED if crouched else Tuning.GROUND_SPEED)
		if grounded:
			horizontal = jetpack.ground_velocity(self, horizontal, delta)
			jumps = jetpack.takes_hop(jumps) or jumps
		else:
			jetpack.leave_floor()
			var level := Vector3(velocity.x, 0.0, velocity.z)
			if drift.is_zero_approx() and level.length() > horizontal.length() + 0.1:
				throw(level)
			horizontal = coast(horizontal, delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if grounded and jumps:
		velocity.y = Tuning.JUMP_SPEED
	else:
		velocity.y -= Tuning.GRAVITY * delta
	# A steep ramp drops as far as the body goes.
	floor_snap_length = maxf(FOOT_SNAP, horizontal.length() * delta) if rig == Rig.CLIMBER else FOOT_SNAP
	var sinking := -velocity.y
	move_and_slide()
	if rig == Rig.JETPACK and not grounded and is_on_floor():
		jetpack.touch(self, cmd, sinking)
	if grounded and velocity.y <= 0.0 and is_on_wall():
		_step_up(horizontal)
	floor_snap_length = 0.0
	mode = Mode.GROUND if is_on_floor() else Mode.AIR


## The body leaves whatever drove it with this velocity. Its level part is kept, up to THROW_SPEED.
func throw(from: Vector3) -> void:
	drift = Vector3(from.x, 0.0, from.z).limit_length(Tuning.THROW_SPEED)


## Level velocity in the air for both rigs: the mass keeps its speed, which fades slowly towards what the keys
## ask and is braked harder when they point against or across it.
func coast(steer: Vector3, delta: float) -> Vector3:
	if drift.is_zero_approx():
		return steer
	if is_on_wall() and drift.dot(get_wall_normal()) < 0.0:
		drift = drift.slide(get_wall_normal())
		drift.y = 0.0
	var along := steer.is_zero_approx() or steer.normalized().dot(drift.normalized()) > 0.7
	drift = drift.move_toward(steer, (Tuning.DRIFT_FADE if along else Tuning.DRIFT_BRAKE) * delta)
	if drift.is_equal_approx(steer) or along and drift.length() <= steer.length():
		drift = Vector3.ZERO
		return steer
	return drift


# The held weapon scales every top speed (Tuning.WEAPONS "speed"), never an acceleration. The same
# held value serves the local player, a simulated copy and a remote body.
func speed_scale() -> float:
	var spec: Dictionary = Tuning.WEAPONS.get(weapon, Tuning.WEAPONS[Tuning.Weapon.RIFLE])
	return spec.get("speed", 1.0)


# Walking into a low lip puts the body on top of it.
func _step_up(way: Vector3) -> void:
	if way.is_zero_approx():
		return
	var up := Vector3.UP * STEP_HEIGHT
	var pose := global_transform
	if test_move(pose, up):
		return
	pose.origin += up
	var ahead := way.normalized() * STEP_REACH
	if test_move(pose, ahead):
		return
	pose.origin += ahead
	var landing := KinematicCollision3D.new()
	if test_move(pose, -up, landing) and landing.get_normal().y >= cos(floor_max_angle) \
			and landing.get_travel().y > -STEP_HEIGHT + 0.01:
		global_position = pose.origin + landing.get_travel()
		apply_floor_snap()


func get_horizontal_move(move: Vector2) -> Vector3:
	return Vector3(move.x, 0.0, move.y).limit_length().rotated(Vector3.UP, yaw)


func update_crouch(requested: bool) -> void:
	if requested == crouched:
		return
	if not requested and not _can_stand():
		return
	_set_crouched(requested)


func _can_stand() -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _stand_probe
	query.transform.origin = global_position + Vector3.UP * (Tuning.STAND_HEIGHT - _stand_probe.height * 0.5)
	query.collision_mask = Tuning.LEVEL_MASK
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _set_crouched(value: bool) -> void:
	if value == crouched:
		return
	crouched = value
	var height := Tuning.CROUCH_HEIGHT if crouched else Tuning.STAND_HEIGHT
	_capsule.height = height
	_collider.position.y = height * 0.5
	head.position.y = Tuning.CROUCH_EYE if crouched else Tuning.STAND_EYE
	_body.scale.y = height / Tuning.STAND_HEIGHT


func get_eye_position() -> Vector3:
	return head.global_position


func get_aim_direction() -> Vector3:
	return -head.global_basis.z.normalized()


func _apply_look() -> void:
	rotation = Vector3(0.0, yaw, 0.0)
	head.rotation.x = pitch


func respawn(xform: Transform3D, new_rig: int, primary := -1) -> void:
	global_position = xform.origin
	yaw = xform.basis.get_euler().y
	pitch = 0.0
	_apply_look()
	velocity = Vector3.ZERO
	drift = Vector3.ZERO
	rig = new_rig
	mode = Mode.AIR
	wall_n = Vector3.ZERO
	wall_ctx = ""
	transfer_ready = 1.0
	arm_target = Vector3.ZERO
	arm_phase = ArmPhase.NONE
	pull_count = 0
	_mouse_motion = Vector2.ZERO
	_stale = 0
	for i in FRESH_ACTIONS.size():
		_stale |= int(Input.is_action_pressed(FRESH_ACTIONS[i])) << i
	_weapon_slot = WeaponSlot.PRIMARY
	_last_weapon_slot = -1
	_pending_weapon_slot = -1
	_has_remote_state = false
	_remote_flags = 0
	_set_crouched(false)
	jetpack.reset()
	wall_climber.reset()
	carbine.reset(primary)
	_read_weapon()
	camera.reset()
	_recoil_climb = 0.0
	_forget_ticks()
	set_alive(true)
	if is_local:
		_claw_guard.warm_up(xform.origin + Vector3.UP)
	if figure != null:
		figure.reset()
	if _back_arms != null:
		_back_arms.reset()


func set_alive(value: bool) -> void:
	if alive and not value and figure != null:
		figure.power_down()
	alive = value
	if not alive:
		velocity = Vector3.ZERO
		drift = Vector3.ZERO
		arm_target = Vector3.ZERO
		arm_phase = ArmPhase.NONE
		if is_node_ready():
			wall_climber.reset()
		_mouse_motion = Vector2.ZERO
		_pending_weapon_slot = -1
		_has_remote_state = false
	_update_presence()


func _update_presence() -> void:
	visible = alive
	_body.visible = alive and (not is_local or show_own_body)
	if figure != null and alive:
		figure.root.visible = _body.visible
	carbine.visible = alive and is_local
	camera.current = is_local
	collision_layer = Tuning.PLAYER_LAYER if alive else 0
	collision_mask = Tuning.LEVEL_MASK if alive and is_local else 0
	if not alive or not is_local:
		wall_climber.clear_marker()
	_update_visuals()


func get_net_state() -> Dictionary:
	var flags := 0
	flags |= FLAG_CROUCH if crouched else 0
	flags |= FLAG_ADS if carbine.ads else 0
	flags |= FLAG_BOOST if rig == Rig.JETPACK and jetpack.boosting else 0
	flags |= FLAG_RELOAD if carbine.is_reloading() else 0
	var state := {
		"pos": global_position, "vel": velocity, "yaw": yaw, "pitch": pitch,
		"mode": mode, "flags": flags if is_local else _remote_flags, "wall_n": wall_n,
		"arm_at": arm_target, "arm": arm_phase + pull_count * 8,
		"weapon": weapon,
	}
	if rig == Rig.CLIMBER:
		wall_climber.write_net(state)
	return state


func apply_net_state(state: Dictionary) -> void:
	if is_local or not alive:
		return
	_remote_position = state["pos"]
	_remote_yaw = state["yaw"]
	_remote_pitch = state["pitch"]
	_remote_flags = state["flags"]
	velocity = state["vel"]
	mode = state["mode"]
	wall_n = state["wall_n"]
	weapon = state.get("weapon", Tuning.Weapon.RIFLE)
	arm_target = state.get("arm_at", Vector3.ZERO)
	var packed_arm: int = state.get("arm", 0)
	arm_phase = packed_arm & 7
	pull_count = (packed_arm >> 3) & 4095
	wall_climber.read_net(state)
	_set_crouched((_remote_flags & FLAG_CROUCH) != 0)
	if not _has_remote_state or global_position.distance_to(_remote_position) > Tuning.REMOTE_SNAP_DISTANCE:
		global_position = _remote_position
		yaw = _remote_yaw
		pitch = _remote_pitch
		_apply_look()
		_forget_ticks()
	_has_remote_state = true
	if _back_arms != null:
		_back_arms.snapshot_received()
	_update_visuals()


func get_hud_state() -> Dictionary:
	return {
		"rig": rig, "fuel": jetpack.fuel, "ammo": carbine.ammo, "mag": Tuning.MAGAZINE_SIZE,
		"reloading": carbine.is_reloading(), "ads": carbine.ads, "wall_ctx": wall_ctx,
		"reload_progress": carbine.reload_progress(),
		"transfer_ready": transfer_ready, "speed": _get_speed(),
		"long_ready": wall_climber.long_ready(), "reach_lock": wall_climber.reach_lock(),
		"winch": wall_climber.winch_load(),
	}


## The claws away from the body, on the own climber and on the remote copy alike. side 0 left, 1 right.
func claw_out(side: int) -> bool:
	return wall_climber.claw_out(side)


func claw_tip(side: int) -> Vector3:
	return wall_climber.claw_tip(side)


func claw_phase(side: int) -> StringName:
	return wall_climber.claw_phase(side)


func _get_speed() -> float:
	if not alive:
		return 0.0
	if not is_local or mode == Mode.WALL or mode == Mode.TRANSFER:
		return velocity.length()
	return get_real_velocity().length()


func set_ammo(n: int) -> void:
	carbine.set_ammo(n)


func _build_body() -> void:
	_boost_trail = Node3D.new()
	_body.add_child(_boost_trail)
	_wall_cue = MeshInstance3D.new()
	_body.add_child(_wall_cue)
	_wall_cue.set_as_top_level(true)
	# The cue uses world space and inherits visibility from BodyVisual.


func _update_visuals() -> void:
	_boost_trail.visible = is_boosting()
	var wall_horizontal := Vector3(wall_n.x, 0.0, wall_n.z)
	var under := WallClimber.is_under(wall_n)
	_wall_cue.visible = rig == Rig.CLIMBER and mode == Mode.WALL and (under or not wall_horizontal.is_zero_approx())
	_body.position = global_basis.inverse() * _draw_offset
	_body.rotation = Vector3(0.0, _draw_turn, 0.0)
	if _wall_cue.visible and under:
		# Hanging, the body is upright and touches above its head.
		var height := Tuning.CROUCH_HEIGHT if crouched else Tuning.STAND_HEIGHT
		_wall_cue.global_position = global_position + _draw_offset + Vector3.UP * (height + WallClimber.HANG_GAP)
		_wall_cue.look_at(_wall_cue.global_position + wall_n, Vector3.FORWARD)
	elif _wall_cue.visible:
		var facing := Basis.looking_at(-wall_horizontal).get_euler().y
		_body.rotation = Vector3(-Tuning.WALL_LEAN, facing - yaw, 0.0)
		_wall_cue.global_position = global_position + _draw_offset + Vector3.UP - wall_n.normalized() * Tuning.BODY_RADIUS
		_wall_cue.look_at(_wall_cue.global_position + wall_n)
	elif rig == Rig.CLIMBER and mode == Mode.TRANSFER:
		_body.rotation.x = -Tuning.WALL_LEAN


func is_boosting() -> bool:
	return rig == Rig.JETPACK and (jetpack.boosting if is_local else (_remote_flags & FLAG_BOOST) != 0)


## 0 black, 1 white plates: this player's own pick, or what the other player's game sent.
## A forced slot (tools, films) has black for slot 0 and white for slot 1.
func armour_id() -> int:
	if slot >= 0:
		return slot
	return Colors.armour_index(Settings.armour) if is_local else Net.opponent_armour


## The player slot whose colours this body wears.
func color_slot() -> int:
	if slot >= 0:
		return slot
	if Net.my_slot < 0:
		return 0 if is_local else 1
	return Net.my_slot if is_local else 1 - Net.my_slot


# After every _process of this frame, so the view and the interpolated place are settled.
func _draw_figure(delta: float) -> void:
	if not alive or not _body.visible or not is_inside_tree():
		return
	if figure == null:
		figure = Cyborg.create(self, rig, color_slot(), not is_local, armour_id())
		if figure == null:
			return
	if figure.rig != rig or figure.slot != color_slot() or figure.armour != armour_id():
		figure.dress(rig, color_slot(), armour_id())
	figure.root.show()
	var look := view_look() if is_local else Vector2(yaw + _draw_turn, pitch)
	_motion.position = view_position()
	_motion.yaw = look.x
	_motion.pitch = look.y
	_motion.velocity = velocity
	_motion.mode = mode as Cyborg.Mode
	# The body has no pose for hanging yet: it is not told of a wall it would have to brace against.
	_motion.wall = Vector3.ZERO if WallClimber.is_under(wall_n) else wall_n
	_motion.boost = is_boosting()
	_motion.ads = carbine.ads if is_local else (_remote_flags & FLAG_ADS) != 0
	_motion.reloading = carbine.is_reloading() if is_local else (_remote_flags & FLAG_RELOAD) != 0
	_motion.crouched = crouched
	figure.pose(_motion, delta)
	if _back_arms != null and not is_local:
		_back_arms.hang(delta)


func _on_own_shot(_origin: Vector3, _dir: Vector3) -> void:
	if figure != null:
		figure.shoot()


func _on_shot(shooter: int, origin: Vector3, end: Vector3, hit: bool, _head := false, _weapon := 0, _killed := false) -> void:
	if figure == null or not alive:
		return
	if not is_local and shooter == color_slot():
		figure.shoot(_weapon)
	elif hit and shooter != color_slot():
		_hit_way = origin.direction_to(end)


func _on_heavy_swing(slot: int) -> void:
	if figure != null and alive and not is_local and slot == color_slot():
		figure.wind_up()


func _on_claw_hit(victim: int, shooter: int, amount: int, total: int, broken: bool, at: Vector3) -> void:
	if is_local and alive:
		_show_claw_guard(victim, shooter, broken, at)
		claw_guarded.emit(at, victim == color_slot(), amount, total, broken)
	if broken and is_local and alive and rig == Rig.CLIMBER and victim == color_slot():
		wall_climber.break_reach(self)


# Sparks, a ring and a clang where the arm was struck, whoever it belongs to.
func _show_claw_guard(victim: int, shooter: int, broken: bool, at: Vector3) -> void:
	if not at.is_finite():
		return
	var back := Vector3.ZERO
	var along := Vector3.ZERO
	for other in get_tree().get_nodes_in_group(&"fighters"):
		if other.color_slot() == shooter:
			back = other.get_eye_position() - at
		if other.color_slot() == victim:
			along = at - (other.global_position + Vector3.UP * Tuning.STAND_EYE)
	if carbine.effects != null:
		for _i in 2 if broken else 1:
			carbine.effects.melee_impact(at, back)
	_claw_guard.strike(at, along, broken)
	# The own knife has already rung on it.
	if carbine.audio != null and not (shooter == color_slot() and weapon == Tuning.Weapon.KNIFE):
		carbine.audio.knife_hit(at, true)


func _on_health(victim: int, hp: int) -> void:
	if figure != null and alive and victim == color_slot() and hp > 0 and hp < _hurt_health:
		figure.hurt(_hit_way)
	if victim == color_slot():
		_hurt_health = hp
