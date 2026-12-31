extends Node
## A practice match played through the normal inputs: wall transfers, a dash and a reach at the sky.
## The arms must follow the phases movement publishes, from the reach to the settled claws.

const Main := preload("res://main.tscn")
const Player := preload("res://player/player.gd")
const Solver := preload("res://player/climber_arms/arm_solver.gd")
const Rig := preload("res://player/climber_arms/arm_rig.gd")
const Tuning := preload("res://core/tuning.gd")

const CLOSE := 0.03

var _match
var _player: Player
var _look := Vector3.ZERO
var _look_dir := Vector3.ZERO
var _pace := 5.0
var _goal := Vector3.INF
var _late: Node
var _fails := 0
var _plants := 0 # claw_planted signals so far
# The transfer being watched.
var _phase := 0
var _target := Vector3.ZERO
var _before := 0 # plants when the reach began
var _short: Array[float] = [INF, INF] # each claw's nearest tip to the target, on the last reach tick
var _bit: Array[Vector3] = [] # the wrists at the bite
var _moved := 0.0 # how far a claw shifted during the pull and settle
var _back := -1 # ticks since a reach that found nothing
var _bites := 0
var _misses := 0


func _ready() -> void:
	process_physics_priority = -10
	_late = Node.new()
	_late.process_physics_priority = 100
	_late.set_script(_late_script())
	add_child(_late)
	var main := Main.instantiate()
	add_child(main)
	await _wait(0.5)
	Settings.practice_opponent = 0 # the saved choice may be a bot; this test needs the still target
	Settings.map = "ruin"
	main._practice()
	while not (is_instance_valid(main._match) and is_instance_valid(main._match._local) and main._match._local.input_enabled):
		await get_tree().physics_frame
	_match = main._match
	Net.request_rig(Player.Rig.CLIMBER)
	while not (is_instance_valid(_match._local) and _match._local.rig == Player.Rig.CLIMBER and _match._local.input_enabled):
		await get_tree().physics_frame
	_player = _match._local
	_player.look_without_capture = true
	await _climb_script()
	_check(_bites >= 2, "the script made transfers that bit (%d)" % _bites)
	_check(_misses >= 1, "the script made a reach that found nothing (%d)" % _misses)
	print("LIVE climber arms: %d failures" % _fails)
	Net.leave()
	get_tree().quit(1 if _fails > 0 else 0)


func _late_script() -> GDScript:
	var script := GDScript.new()
	script.source_code = "extends Node\n\nfunc _physics_process(_delta: float) -> void:\n\tget_parent().measure()\n"
	script.reload()
	return script


func _climb_script() -> void:
	# Roof to the far wall.
	_face(Vector3(0.5, 0.0, -1.0))
	await _wait(0.8)
	_goal = Vector3(2.6, 6.0, 11.0)
	_at(Vector3(8.0, 6.3, 10.0))
	await _wait(1.0)
	_goal = Vector3.INF
	await _tap(&"grab")
	await _wait(1.0)
	await _hold({&"move_forward": 0.6}, 0.8)
	await _wait(0.8)
	# Jump off, catch the next wall, and cross again from there.
	_face(Vector3(-1.0, 0.2, 0.6))
	await _wait(0.6)
	await _tap(&"jump")
	await _wait(2.5)
	_face(Vector3(-0.26, 0.3, -0.97))
	await _wait(0.8)
	await _tap(&"grab")
	await _wait(3.0)
	# Straight up from the wall: nothing to reach.
	_face(Vector3(-0.1, 1.0, 0.0))
	await _wait(0.8)
	await _tap(&"grab")
	await _wait(1.0)


func _at(point: Vector3) -> void:
	_look = point
	_look_dir = Vector3.ZERO


func _face(direction: Vector3) -> void:
	_look_dir = direction


func _wait(seconds: float) -> void:
	for i in roundi(seconds * 60.0):
		await get_tree().physics_frame


func _tap(action: StringName) -> void:
	Input.action_press(action)
	await _wait(0.05)
	Input.action_release(action)


func _hold(actions: Dictionary, seconds: float) -> void:
	for action: StringName in actions:
		Input.action_press(action, actions[action])
	await _wait(seconds)
	for action: StringName in actions:
		Input.action_release(action)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_player) or not _player.input_enabled:
		return
	var eye := _player.get_eye_position()
	var dir := _look_dir.normalized() if _look_dir != Vector3.ZERO else eye.direction_to(_look)
	var yaw := wrapf(atan2(-dir.x, -dir.z) - _player.yaw, -PI, PI)
	var pitch := asin(clampf(dir.y, -1.0, 1.0)) - _player.pitch
	var motion := InputEventMouseMotion.new()
	motion.screen_relative = Vector2(-yaw, -pitch) * (1.0 - exp(-_pace * delta)) / Settings.look_scale(false)
	_player._unhandled_input(motion)
	if _goal.is_finite():
		var to := _goal - _player.global_position
		var wish := (Vector3(to.x, 0.0, to.z) * 1.6).limit_length().rotated(Vector3.UP, -_player.yaw)
		_axis(&"move_right", wish.x)
		_axis(&"move_left", -wish.x)
		_axis(&"move_back", wish.z)
		_axis(&"move_forward", -wish.z)


func _axis(action: StringName, value: float) -> void:
	if value > 0.02:
		Input.action_press(action, minf(value, 1.0))
	else:
		Input.action_release(action)


# After the player and the arms have moved this tick.
func measure() -> void:
	if not is_instance_valid(_player) or _player.rig != Player.Rig.CLIMBER:
		return
	# Headless runs make no arms, so they are attached by hand.
	if _player._back_arms == null:
		_player._back_arms = load("res://player/body/back_arms.gd").attach(_player)
		_player._back_arms.claw_planted.connect(func(_point: Vector3, _normal: Vector3, _speed: float) -> void:
			_plants += 1)
		return
	var driver = _player._back_arms
	if driver._tick < 0:
		return
	var arms: Array = driver._solver.arms
	var phase: int = _player.arm_phase
	if _back >= 0:
		_back += 1
		# One tick past the snap back, neither forearm may still be drawn out.
		if _back > ceili(Tuning.TRANSFER_SNAP_BACK_TIME * 60.0) + 1:
			for arm: Solver.Arm in arms:
				var length := arm.shoulder.distance_to(arm.wrist)
				_check(not arm.visible or length <= Solver.REACH + CLOSE,
					"an arm is back after a reach at nothing (%.2f m out)" % length)
			_back = -1
	if phase == Player.ArmPhase.REACH:
		if _phase != phase:
			_before = _plants
		_target = _player.arm_target
		for i in 2:
			_short[i] = INF
			for tip in _tips(arms[i]):
				_short[i] = minf(_short[i], tip.distance_to(_drawn(_target, arms[i].normal)))
	elif _phase == Player.ArmPhase.REACH:
		for i in 2:
			_check(_short[i] < CLOSE, "claw %d reaches arm_target by the last reach tick (%.1f cm short)" % [i, _short[i] * 100.0])
		if phase == Player.ArmPhase.NONE:
			_misses += 1
			_back = 0
			_check(_plants == _before, "a reach at nothing plants nothing")
	if phase == Player.ArmPhase.BITE and _phase != phase:
		_bites += 1
		_moved = 0.0
		_bit = [arms[0].wrist, arms[1].wrist]
		for i in 2:
			var off := INF
			var away := INF
			for tip in _tips(arms[i]):
				off = minf(off, _off(tip, arms[i].normal))
				away = minf(away, tip.distance_to(_target))
			_check(off < CLOSE and away < 0.6, "claw %d is on the far wall in the bite (%.1f cm off it)" % [i, off * 100.0])
	if phase >= Player.ArmPhase.PULL:
		for i in _bit.size():
			_moved = maxf(_moved, arms[i].wrist.distance_to(_bit[i]))
	if phase == Player.ArmPhase.NONE and _phase >= Player.ArmPhase.BITE:
		_check(_plants - _before == 1, "claw_planted fired once for the bite (%d)" % (_plants - _before))
		_check(_moved < 0.001, "the claws stay fixed in pull and settle (moved %.1f mm)" % (_moved * 1000.0))
		print("LIVE transfer %d: short %.1f / %.1f cm, claws moved %.1f mm" % [_bites, _short[0] * 100.0, _short[1] * 100.0, _moved * 1000.0])
		_bit = []
	_phase = phase


# Where the solver puts the three toe tips.
func _tips(arm: Solver.Arm) -> PackedVector3Array:
	var tips := PackedVector3Array()
	for j in 3:
		var offset := Solver.claw_offset(arm.normal, j, Solver.TIP_RADIUS, arm.roll)
		tips.append(Rig.prong(arm.wrist, arm.normal, offset, arm.drops[j], arm.knees[j])[2])
	return tips


# The point drawn under a target on a wall: itself, or set back where the face is recessed.
func _drawn(point: Vector3, normal: Vector3) -> Vector3:
	var space := _player.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(point + normal * 0.5, point - normal * 0.5, Tuning.LEVEL_MASK))
	if hit.is_empty() or not (hit.collider as Object).has_meta(Solver.SKIN):
		return point
	var drawn: Dictionary = (hit.collider.get_meta(Solver.SKIN) as TriangleMesh).intersect_segment(point + normal * 0.3, point - normal)
	return point if drawn.is_empty() else drawn.position


# How far this point is from the surface drawn under it.
func _off(tip: Vector3, normal: Vector3) -> float:
	var space := _player.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(tip + normal * 0.5, tip - normal * 0.8, Tuning.LEVEL_MASK))
	if hit.is_empty():
		return INF
	var at: Vector3 = hit.position
	var collider: Object = hit.collider
	if collider.has_meta(Solver.SKIN):
		var drawn: Dictionary = (collider.get_meta(Solver.SKIN) as TriangleMesh).intersect_segment(tip + normal * 0.3, tip - normal * 0.8)
		if not drawn.is_empty():
			at = drawn.position
	return absf((tip - at).dot(normal))


func _check(passed: bool, what: String) -> void:
	if not passed:
		_fails += 1
		print("LIVE FAILED: ", what)
