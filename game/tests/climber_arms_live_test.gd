extends Node
## A practice match played through the normal inputs: taps from wall to wall, a held long reach and a tap at the sky.
## One arm goes out. As drawn it must be at the target by the bite and stay there until the body hangs from it,
## while the other keeps near the body.

const Main := preload("res://main.tscn")
const Player := preload("res://player/player.gd")
const Solver := preload("res://player/climber_arms/arm_solver.gd")
const Rig := preload("res://player/climber_arms/arm_rig.gd")
const Tuning := preload("res://core/tuning.gd")
const Claw := preload("res://player/climber_arms/arm_claw.gd")

const CLOSE := 0.03
# In physics ticks. Nothing here may wait without an end: a run that hangs says less than one that fails.
const READY_TICKS := 1200 # the match loaded, spawned and under control
const RUN_TICKS := 5400 # the whole test; the script itself takes about 1500

var _match
var _player: Player
var _look_dir := Vector3.ZERO
var _pace := 5.0
var _late: Node
var _fails := 0
var _ran := 0 # ticks
var _done := false
var _plants := 0 # claw_planted signals so far
# The reach being watched.
var _side := -1 # of the claw that is out
var _long := false
var _phase := &"idle"
var _target := Vector3.ZERO
var _before := 0 # plants when the reach began
var _short := INF # the drawn claw to the target on the last tick of its flight
var _bit := Vector3.INF # the drawn claw at the bite
var _moved := 0.0 # how far it shifted during the pull and settle
var _others := 0.0 # the longest the other arm was meanwhile
var _back := -1 # ticks since a reach that found nothing
var _sides := {}
var _bites := 0
var _longs := 0
var _misses := 0
var _pose := Solver.Arm.new()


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
	Settings.map = "concrete"
	Settings.rig = Player.Rig.CLIMBER # as the menu does; practice goes back to this one after any other request
	main._practice()
	if not await _until(func() -> bool: return is_instance_valid(main._match) and is_instance_valid(main._match._local) \
			and main._match._local.rig == Player.Rig.CLIMBER and main._match._local.input_enabled):
		_give_up("practice never gave a climber under control in %d ticks" % READY_TICKS)
		return
	_match = main._match
	_player = _match._local
	_player.look_without_capture = true
	await _climb_script()
	_check(_bites >= 2, "the script made transfers that bit (%d)" % _bites)
	_check(_longs == 1, "the held key made one long reach (%d)" % _longs)
	_check(_sides.size() == 2, "the arms take turns")
	_check(_misses >= 1, "the script made a reach that found nothing (%d)" % _misses)
	_end()


func _end() -> void:
	if _done:
		return
	_done = true
	print("LIVE climber arms: %d failures" % _fails)
	Net.leave()
	get_tree().quit(1 if _fails > 0 else 0)


func _give_up(why: String) -> void:
	_check(false, why)
	_end()


# False when it has not come true within READY_TICKS.
func _until(ready: Callable) -> bool:
	for i in READY_TICKS:
		if ready.call():
			return true
		await get_tree().physics_frame
	return false


func _late_script() -> GDScript:
	var script := GDScript.new()
	script.source_code = "extends Node\n\nfunc _physics_process(_delta: float) -> void:\n\tget_parent().measure()\n"
	script.reload()
	return script


# From the street west of the spire: up its wall, across to the terminal and back.
func _climb_script() -> void:
	_player.global_position = Vector3(-9.0, 0.05, 5.0)
	_player.velocity = Vector3.ZERO
	_face(Vector3(1.0, 0.0, 0.0))
	await _wait(1.0)
	await _tap(&"grab")
	await _wait(1.0)
	await _hold({&"move_forward": 1.0}, 0.6)
	await _wait(0.8)
	# Jump off to the wall across the street, and cross again from there.
	_face(Vector3(-1.0, 0.1, 0.0))
	await _wait(0.8)
	await _tap(&"jump")
	await _wait(2.5)
	_face(Vector3(1.0, 0.1, 0.0))
	await _wait(0.8)
	await _tap(&"grab")
	await _wait(3.0)
	# Back over the street on the long claw, with the key held down.
	_face(Vector3(-1.0, 0.15, 0.0))
	await _wait(1.6)
	await _hold({&"grab": 1.0}, 2.0)
	await _wait(0.5)
	# Straight up from the wall: nothing to reach.
	_face(Vector3(0.1, 1.0, 0.0))
	await _wait(0.8)
	await _tap(&"grab")
	await _wait(1.0)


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
	_ran += 1
	if _ran == RUN_TICKS: # also when a script error has ended the script above
		_give_up("the test was not over after %d ticks" % RUN_TICKS)
	if not is_instance_valid(_player) or not _player.input_enabled:
		return
	var dir := _look_dir.normalized()
	var yaw := wrapf(atan2(-dir.x, -dir.z) - _player.yaw, -PI, PI)
	var pitch := asin(clampf(dir.y, -1.0, 1.0)) - _player.pitch
	var motion := InputEventMouseMotion.new()
	motion.screen_relative = Vector2(-yaw, -pitch) * (1.0 - exp(-_pace * delta)) / Settings.look_scale(false)
	_player._unhandled_input(motion)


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
	var climber := _player.wall_climber
	_check(not (climber.claw_out(0) and climber.claw_out(1)), "never both arms at once")
	if _back >= 0:
		_back += 1
		# One tick past the snap back, neither forearm may still be drawn out.
		if _back > ceili(Tuning.TRANSFER_SNAP_BACK_TIME * 60.0) + 1:
			for i in 2:
				_check(not driver._view.claws[i].out and _length(arms[i]) <= Solver.REACH + CLOSE,
					"an arm is back after a reach at nothing (%.2f m out)" % _length(arms[i]))
			_back = -1
	var side := 0 if climber.claw_out(0) else (1 if climber.claw_out(1) else -1)
	var phase: StringName = climber.claw_phase(side) if side >= 0 else &"idle"
	if side >= 0 and _side < 0:
		_side = side
		_long = climber.is_long_reach()
		_sides[side] = true
		_before = _plants
		_bit = Vector3.INF
		_moved = 0.0
		_others = 0.0
	if side >= 0:
		_check(side == _side, "the arm that went out is the one that holds")
		_others = maxf(_others, _length(arms[1 - side]))
		var front := _front(driver, side)
		var claw: Claw = driver._view.claws[side]
		if phase == &"flying":
			_target = climber.claw_tip(side) if _long else _player.arm_target
			_short = front.distance_to(_target)
		elif phase == &"latched" and _phase == &"flying":
			_bites += 1
			_longs += int(_long)
			_bit = front
			_target = climber.claw_tip(side)
			_check(_short < CLOSE, "the claw reaches its target by the last tick of its flight (%.1f cm short)" % (_short * 100.0))
			var off := _off(front, claw.surface)
			_check(off < CLOSE and front.distance_to(_target) < 0.6,
				"the claw is on the far wall in the bite (%.1f cm off it, %.1f cm beside)" % [off * 100.0, front.distance_to(_target) * 100.0])
			_check(_plants - _before >= 1, "claw_planted fired for the bite")
		elif phase == &"latched" or phase == &"reeling":
			_moved = maxf(_moved, front.distance_to(_bit))
			# And on the meshes: the last frame drew it there too.
			var seen: Solver.Arm = driver._drawn[side]
			if phase == &"reeling" and _phase == phase:
				_check(_worn(seen, claw).distance_to(_bit) < CLOSE, "the drawn arm holds the wall during the pull (%.1f cm off)" % (_worn(seen, claw).distance_to(_bit) * 100.0))
		elif phase == &"retracting" and _phase == &"flying":
			_misses += 1
			_check(_plants == _before, "a reach at nothing plants nothing")
			_check(_short < CLOSE, "an empty tap goes out the whole way (%.1f cm short)" % (_short * 100.0))
	elif _side >= 0:
		if _bit.is_finite():
			_check(_moved < 0.001, "the claw stays fixed in pull and settle (moved %.1f mm)" % (_moved * 1000.0))
			_check(_others < Solver.REACH + CLOSE, "the other arm stays by the body (%.2f m)" % _others)
			# The body hangs from that claw: no jump to another hold. A swing to a better one may just be lifting off.
			var slack := 0.2 if arms[_side].state == Solver.State.SWINGING else CLOSE
			var hold: Vector3 = arms[_side].wrist - arms[_side].normal * Claw.CLOSED_REACH
			_check(_player.mode != Player.Mode.WALL or hold.distance_to(_bit) < slack,
				"the claw keeps its hold when the body is there (%.1f cm away)" % (hold.distance_to(_bit) * 100.0))
			print("LIVE %s %d, arm %d: %.1f cm short, moved %.1f mm, other arm %.2f m" % ["long reach" if _long else "transfer", _bites, _side, _short * 100.0, _moved * 1000.0, _others])
		else:
			_back = 0
		_side = -1
	_phase = phase


func _length(arm: Solver.Arm) -> float:
	return arm.shoulder.distance_to(arm.wrist) if arm.visible else 0.0


# The front of the thrown claw, posed as the view poses it, at the end of this tick.
func _front(driver: Node, side: int) -> Vector3:
	var claw: Claw = driver._view.claws[side]
	claw.blend(1.0)
	claw.pose(_pose, driver._claw_root(side), _player.global_basis, side, 0.0)
	return _worn(_pose, claw)


func _worn(arm: Solver.Arm, claw: Claw) -> Vector3:
	return arm.wrist - arm.normal * lerpf(Claw.CLOSED_REACH, Claw.OPEN_REACH, claw.open)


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
