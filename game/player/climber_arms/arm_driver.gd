extends Node
## Visual client adapter. Physics runs after movement and interpolation.

const Solver = preload("res://player/climber_arms/arm_solver.gd")
const View = preload("res://player/climber_arms/arm_view.gd")
const Tuning = preload("res://core/tuning.gd")
const Fade = preload("res://player/climber_arms/arm_fade.gd")
const Impacts = preload("res://player/climber_arms/arm_impacts.gd")

## A claw stopped dead on a wall: once per climbing pull and once per transfer bite. For sound and effects.
signal claw_planted(point: Vector3, normal: Vector3, speed: float)

var _player: CharacterBody3D
var _solver: Solver
var _pose: Solver.Frame
var _view: View
var _impacts := Impacts.new()
var _camera: Camera3D
var _render_screen: Solver.Screen
var _was_attached := false
var _remote_dash := false
var _last_remote_tick := -1
var _last_normal := Vector3.ZERO
# The last two ticks' poses and the eyes they were posed for.
var _from: Array[Solver.Arm] = [Solver.Arm.new(), Solver.Arm.new()]
var _to: Array[Solver.Arm] = [Solver.Arm.new(), Solver.Arm.new()]
var _drawn: Array[Solver.Arm] = [Solver.Arm.new(), Solver.Arm.new()]
var _from_eye := Transform3D.IDENTITY
var _to_eye := Transform3D.IDENTITY
var _from_feet := Vector3.ZERO
var _to_feet := Vector3.ZERO
var _tick := -10
var _opponents: Array[Rect2] = []
# Hanging still, the arms hold one pose: it is kept until something moves.
var _still := 0 # ticks on which nothing the solver reads has changed
var _was_input: Array = []
var _resting := false
var _shown_eye := Transform3D.IDENTITY
var _shown_fov := 0.0
var _shown_opponents: Array[Rect2] = []
var _shown_rest := false # the resting pose is already on the meshes


static func create(player: CharacterBody3D) -> void:
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return
	var driver := new()
	driver.name = "ClimberArms"
	driver._player = player
	player.add_child(driver)


func _ready() -> void:
	process_physics_priority = 20
	process_priority = 20
	_solver = Solver.new()
	_pose = Solver.Frame.new()
	_view = View.new()
	_camera = _player.get_node("Head/Camera3D")
	_render_screen = Solver.Screen.new()
	add_child(_view)
	add_child(_impacts)


func reset() -> void:
	_solver.reset()
	_view.clear()
	_tick = -10
	_was_attached = false
	_remote_dash = false
	_last_remote_tick = -1
	_last_normal = Vector3.ZERO
	_still = 0
	_resting = false


func snapshot_received() -> void:
	_last_remote_tick = Engine.get_physics_frames()


func _physics_process(delta: float) -> void:
	var player = _player
	if not player.alive or player.rig != player.Rig.CLIMBER:
		if _view.visible:
			reset()
		return
	_view.show()
	_pose.feet = player.global_position
	_pose.body_basis = player.global_basis
	_pose.height = Tuning.CROUCH_HEIGHT if player.crouched else Tuning.STAND_HEIGHT
	_pose.velocity = player.velocity
	_pose.normal = player.wall_n
	_pose.space = _player.get_world_3d().direct_space_state
	_pose.attached = player.mode == player.Mode.WALL and player.wall_n.length_squared() > 0.5
	_pose.transfer = player.mode == player.Mode.TRANSFER
	_pose.infer_transfer = not player.is_local
	_pose.pulls = player.pull_count
	_pose.arm_phase = player.arm_phase
	_pose.arm_target = player.arm_target
	_pose.target = Vector3.INF
	_pose.landing_feet = Vector3.INF
	_pose.target_normal = Vector3.ZERO
	_pose.target_rid = RID()
	if player.is_local:
		var climber = player.wall_climber
		_pose.dash = _pose.transfer and climber._dash_catching and climber._dash_time > 0.0
		if _pose.transfer and is_instance_valid(climber._destination):
			_pose.target = climber._destination.point
			_pose.landing_feet = climber._destination.feet
			_pose.target_normal = climber._destination.normal
			_pose.target_rid = climber._destination.rid
	else:
		# A remote dash is inferred from launch velocity and the previous wall.
		if _pose.transfer and _was_attached:
			var along := _pose.velocity.slide(_last_normal)
			_remote_dash = along.length() > 15.0 and _pose.velocity.dot(_last_normal) > 0.8 \
				and _pose.velocity.dot(_last_normal) < 5.5 and absf(_pose.velocity.y) < 1.0
		elif not _pose.transfer:
			_remote_dash = false
		var fresh := _last_remote_tick >= 0 and Engine.get_physics_frames() - _last_remote_tick <= 24
		_pose.dash = _remote_dash and fresh
		_pose.attached = _pose.attached and fresh
		_pose.transfer = _pose.transfer and fresh
		if not fresh:
			_pose.arm_phase = 0
		if _pose.attached:
			_last_normal = _pose.normal
	_was_attached = _pose.attached
	_resting = _is_resting()
	if _resting:
		for i in 2:
			_from[i].copy_pose(_to[i])
		_from_eye = _tick_eye()
		_to_eye = _from_eye
		_read_camera(_pose.screen, _to_eye)
		_from_feet = _to_feet
		_tick = Engine.get_physics_frames()
		_find_opponents()
		return
	var eye := _tick_eye()
	_read_camera(_pose.screen, eye)
	_solver.step(_pose, delta)
	_report_plants()
	_find_opponents()
	var fresh := Engine.get_physics_frames() - _tick == 1 and _to_feet.distance_squared_to(_pose.feet) < 4.0
	for i in 2:
		_from[i].copy_pose(_to[i] if fresh else _solver.arms[i])
		_to[i].copy_pose(_solver.arms[i])
	_from_eye = _to_eye if fresh else eye
	_to_eye = eye
	_from_feet = _to_feet if fresh else _pose.feet
	_to_feet = _pose.feet
	_tick = Engine.get_physics_frames()


func _process(delta: float) -> void:
	if not _view.visible or _tick < 0:
		return
	var eye := _camera.get_camera_transform()
	if _resting and _shown_rest and eye == _shown_eye and _camera.fov == _shown_fov and _opponents == _shown_opponents and _view.settled():
		return
	_shown_rest = _resting
	_shown_eye = eye
	_shown_fov = _camera.fov
	_shown_opponents = _opponents
	_read_camera(_render_screen, eye)
	# The same fraction of the tick the player places its view and body with.
	var weight := 1.0
	if Engine.get_physics_frames() - _tick <= 1 and _player.global_position == _to_feet:
		weight = Engine.get_physics_interpolation_fraction()
	for i in 2:
		Solver.blend_pose(_drawn[i], _from[i], _to[i], weight, _from_eye, _to_eye, eye)
	var exhaust := -_pose.velocity.normalized() if _pose.velocity.length_squared() > 0.1 else Vector3.DOWN
	_view.present(_solver, _render_screen, exhaust, _drawn, _opponents, delta)


# Only an opponent the eye can really see may fade an arm, so the fade never gives one away.
func _find_opponents() -> void:
	# Ten looks a second are plenty for a fade.
	if Engine.get_physics_frames() % 6 != 0:
		return
	_opponents = []
	if not _player.is_local:
		return
	var feet := PackedVector3Array()
	for other in _player.get_parent().get_children():
		if other != _player and other is CharacterBody3D and other.has_method("view_position") and other.alive:
			feet.append(other.view_position())
	if not feet.is_empty():
		_opponents = Fade.visible_opponents(_pose.space, _pose.screen, feet)


# Nothing the solver reads has changed for long enough that every swing and fade of a hold is over.
# A full step still runs twice a second, to check the holds.
func _is_resting() -> bool:
	var input: Array = [_pose.feet, _pose.body_basis, _pose.height, _pose.pulls, _pose.attached]
	var quiet: bool = _pose.attached and not _pose.transfer and not _pose.dash and _pose.arm_phase == 0 \
		and _pose.velocity.length_squared() < 0.0001 and input == _was_input
	_was_input = input
	_still = _still + 1 if quiet else 0
	return _still > 45 and _still % 30 != 0 and _solver.machine.holding()


# The eye for the tick just simulated, not the one last drawn.
func _tick_eye() -> Transform3D:
	var player = _player
	if not player.is_local:
		return Transform3D.IDENTITY
	var look := Basis.from_euler(Vector3(player.pitch, player.yaw, 0.0))
	var at: Vector3 = player.head.global_position + look * player.camera.shift
	return Transform3D(look * Basis(Vector3.BACK, player.camera.roll), at)


func _read_camera(screen: Solver.Screen, eye: Transform3D) -> void:
	var player = _player
	screen.enabled = player.is_local
	if not screen.enabled:
		return
	var viewport := _camera.get_viewport().get_visible_rect().size
	var ads: bool = player.carbine.ads or player.carbine.ads_blend > 0.03
	screen.setup(eye, _camera.fov, viewport.x / maxf(viewport.y, 1.0),
		_camera.near, ads, _camera.keep_aspect == Camera3D.KEEP_WIDTH)


# The claws that struck this tick: the signal, and dust, chips and a scar on the wall.
func _report_plants() -> void:
	var machine := _solver.machine
	for plant: Array in machine.plants:
		claw_planted.emit(plant[0], plant[1], plant[2])
		_impacts.burst(plant[0], plant[1])
	if not machine.bites.is_empty():
		var bite: Array = machine.bites[0]
		claw_planted.emit(bite[0], bite[1], bite[2])
		for each: Array in machine.bites:
			_impacts.burst(each[0], each[1])
