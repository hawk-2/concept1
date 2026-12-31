extends Node
## The arms move the body: drives the film's climber up walls and across streets and checks the claws.
## godot --headless --path game res://player/climber_arms/pulls_test.tscn  (--film-map=cyber for the city)

const FILM := preload("res://film/film.tscn")
const BackArms = preload("res://player/body/back_arms.gd")
const Player = preload("res://player/player.gd")
const Solver = preload("res://player/climber_arms/arm_solver.gd")
const Rig = preload("res://player/climber_arms/arm_rig.gd")
const Tuning = preload("res://core/tuning.gd")

var film: Node3D
var sim: Player
var driver: Node
var _failed := 0
var _passed := {}
var _events: Array = []
var _steps := 0
var _bites := 0
var _count := -1
var _phase := 0
var _far := 0.0 # the worst claw tip off the wall at a plant
var _due: Array[int] = [] # arms that planted on the last tick
var _measured := 0
var _reach := 0.0 # the worst claw tip short of its target at the end of a reach
var _reach_end := 0.0
var _bare := 0 # ticks on the wall with no claw on it
var _walled := 0
var _through := 1.0 # the least room between an arm and the trunk
var _usec: Array[int] = []
var _phys := 0
var _draw := 0


func _ready() -> void:
	film = FILM.instantiate()
	film.quiet = true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--film-map="):
			film.map = arg.get_slice("=", 1)
	film.stills = ""
	film.reel = false
	add_child(film)
	process_physics_priority = 100
	set_physics_process(false)
	_run.call_deferred()


func _run() -> void:
	var look: RefCounted = (load(film.LOOK % [film.map, film.map]) as Script).new()
	look.apply(film.get_children().filter(func(n: Node) -> bool: return n.has_method("get") and n.get("layout") != null)[0])
	await film._until(func() -> bool: return Net.match_state.get("phase") == "playing", 5.0)
	var up: int = film._climber_slot()
	sim = film.sims[up]
	for bot in film.bots:
		bot.scripted = true
		bot.armed = false
		bot.enter("hold")
	film._place(1 - up, Vector3(-18.0, 0.0, -18.0), 0.0)
	var spots: Dictionary = film.SPOTS.get(film.map, film.SPOTS.ruin)
	var climber = film.bots[up]

	await film._take_wall(up, spots.climb)
	_fit()
	await film._wait(0.4)
	_count = sim.pull_count
	set_physics_process(true)
	await film._wait(0.6)
	for burst in 3:
		climber.enter("climb")
		var from := sim.global_position.y
		await film._until(func() -> bool: return sim.global_position.y > from + 3.2, 1.0)
		climber.enter("hold")
		await film._wait(0.8)
	_check(_steps >= 2, "climbing stepped the count (%d)" % _steps)
	_check(_events.size() == _steps, "claw_planted once per step (%d signals, %d steps)" % [_events.size(), _steps])

	for trip in 2:
		set_physics_process(false)
		await film._take_wall(up, spots.from)
		_fit()
		await film._wait(1.0)
		_count = sim.pull_count
		set_physics_process(true)
		var before := _events.size()
		var steps := _steps
		var bites := _bites
		climber.enter("transfer")
		climber.goal = spots.to[0]
		await film._until(func() -> bool: return sim.arm_phase != 0, 4.0)
		await film._until(func() -> bool: return sim.arm_phase == 0, 3.0)
		climber.enter("hold")
		await film._wait(0.6)
		_check(_bites == bites + 1, "a transfer bit once (%d)" % (_bites - bites))
		_check(_events.size() - before == _bites - bites + _steps - steps, "claw_planted once per bite (%d signals)" % (_events.size() - before))

	_check(_measured > 0 and _far < 0.03, "a claw within 3 cm of the wall at every plant (worst %.1f cm of %d)" % [_far * 100.0, _measured])
	_check(_reach < 0.03, "a claw tip reaches arm_target by the end of the reach (worst %.1f cm)" % (_reach * 100.0))
	_check(_bare <= _walled / 50, "a claw on the wall while hanging or moving on it (%d of %d ticks bare)" % [_bare, _walled])
	_check(_through > -0.02, "no arm passes through the trunk (least room %.1f cm)" % (_through * 100.0))
	_check_windows()
	_usec.sort()
	var total := 0
	for each in _usec:
		total += each
	print("arm update, one climber: avg %.3f ms, 99%% %.3f ms" % [total / 1000.0 / _usec.size(), _usec[_usec.size() * 99 / 100] / 1000.0])
	print("split: tick %.3f draw %.3f ms" % [_phys / 1000.0 / _usec.size(), _draw / 1000.0 / _usec.size()])
	print("Pull checks finished with %d failure(s)." % _failed)
	get_tree().quit(1 if _failed > 0 else 0)


func _physics_process(delta: float) -> void:
	var begun := Time.get_ticks_usec()
	var had := _events.size()
	driver._physics_process(delta)
	var mid := Time.get_ticks_usec()
	driver._process(delta)
	_usec.append(Time.get_ticks_usec() - begun)
	_phys += mid - begun
	_draw += Time.get_ticks_usec() - mid
	var solver: Solver = driver._solver
	var attached: bool = sim.mode == Player.Mode.WALL and sim.arm_phase == 0
	if attached and sim.pull_count != _count:
		_steps += 1
	_count = sim.pull_count
	if sim.arm_phase >= 2 and _phase < 2:
		_bites += 1
		_reach = maxf(_reach, _reach_end)
	if sim.arm_phase == 1:
		var best := INF
		for i in 2:
			for tip: Vector3 in driver._view.claw_tips(i):
				best = minf(best, tip.distance_to(sim.arm_target))
		_reach_end = best
	_phase = sim.arm_phase
	# A plant is measured a tick later: the view blends the last two ticks, so only then is the
	# planted pose the one on screen.
	for i: int in _due:
		var arm := solver.arms[i]
		if arm.state != Solver.State.PLANTED or not arm.visible:
			continue
		var best := INF
		for tip: Vector3 in driver._view.claw_tips(i):
			best = minf(best, _off(tip, arm.normal))
		_far = maxf(_far, best)
		_measured += 1
	_due.clear()
	if _events.size() > had:
		for i in 2:
			var arm := solver.arms[i]
			if arm.state == Solver.State.SWINGING or not arm.visible or arm.drops.x < 0.0:
				continue
			if arm.wrist.distance_to(_events[-1][0]) < 0.4:
				_due.append(i)
	if attached:
		_walled += 1
		var held := false
		for i in 2:
			var arm := solver.arms[i]
			held = held or arm.visible and arm.state == Solver.State.PLANTED
		_bare += int(not held)
	for arm in solver.arms:
		if arm.visible:
			var room := _room(solver, arm.elbow, arm.wrist) - Rig.FORE_RADIUS
			room = minf(room, _room(solver, arm.shoulder.lerp(arm.elbow, 0.45), arm.elbow) - Rig.UPPER_RADIUS)
			_through = minf(_through, room)


# How far this tip is from the surface drawn under it.
func _off(tip: Vector3, normal: Vector3) -> float:
	var space := sim.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(tip + normal * 0.5, tip - normal * 0.8, Tuning.LEVEL_MASK))
	if hit.is_empty():
		return 1.0
	var at: Vector3 = hit.position
	var collider: Object = hit.collider
	if collider.has_meta(Solver.SKIN):
		var drawn: Dictionary = (collider.get_meta(Solver.SKIN) as TriangleMesh).intersect_segment(tip + normal * 0.3, tip - normal * 0.8)
		if not drawn.is_empty():
			at = drawn.position
	return absf((tip - at).dot(normal))


# Aimed into a window, a claw takes what is drawn there or beside it, never the bare box face.
func _check_windows() -> void:
	var solver: Solver = driver._solver
	var tried := 0
	var worst := 0.0
	var proud := 0.0 # how far the box face itself would have left the claw off
	for body: Node in film.find_children("*", "StaticBody3D", true, false):
		if not body.has_meta(Solver.OPENINGS) or not body.has_meta(Solver.SKIN) or tried >= 40:
			continue
		var faces: Array = body.get_meta(Solver.OPENINGS)
		for side in 4:
			var face: Array = faces[side]
			for rect: Rect2 in (face[2] as Array).slice(0, 2):
				var local: Vector3 = (face[0] as Vector3) + (face[1] as Vector3) * rect.get_center().x + Vector3.UP * rect.get_center().y
				var want: Vector3 = (body as Node3D).to_global(local)
				var normal: Vector3 = (body as Node3D).global_basis * [Vector3.BACK, Vector3.RIGHT, Vector3.FORWARD, Vector3.LEFT][side]
				var hit := sim.get_world_3d().direct_space_state.intersect_ray(
					PhysicsRayQueryParameters3D.create(want + normal * 0.6, want - normal * 0.6, Tuning.LEVEL_MASK))
				if hit.is_empty() or hit.collider != body:
					continue
				solver.rays = 0
				var hold := Solver.Hold.new()
				solver.machine._grab_near(solver, 0, want, normal, Vector3.UP.cross(normal).normalized(), hit, hold)
				tried += 1
				# From the face plane inwards: a ray begun inside the box would miss a deep window.
				var skin: TriangleMesh = hold.collider.get_meta(Solver.SKIN)
				var drawn := skin.intersect_segment(hold.point + normal * 0.3, hold.point - normal * 2.0)
				worst = maxf(worst, 1.0 if drawn.is_empty() else absf(((drawn.position as Vector3) - hold.point).dot(normal) - hold.lift))
				proud = maxf(proud, _off(hit.position, normal))
	# The city map has no openings to aim into.
	_check((tried > 0 or film.map != "ruin") and worst < 0.03, "aimed into %d windows, claws sit on the drawn surface (worst %.1f cm; the box face is up to %.1f cm off)" % [tried, worst * 100.0, proud * 100.0])


func _check(condition: bool, what: String) -> void:
	print(("PASS " if condition else "FAIL ") + what)
	_failed += int(not condition)


# The film takes the owner's arms away whenever it places a fighter.
func _fit() -> void:
	driver = BackArms.attach(sim)
	sim._back_arms = driver
	# Stepped by hand, to be timed.
	driver.set_physics_process(false)
	driver.set_process(false)
	driver.claw_planted.connect(func(point: Vector3, normal: Vector3, speed: float) -> void:
		_events.append([point, normal, speed]))


# Outside the trunk and head of the chest the arms hang from.
func _room(solver: Solver, a: Vector3, b: Vector3) -> float:
	var low := sim.global_position + solver._chest * (Vector3.UP * 0.32)
	var high := sim.global_position + solver._chest * (Vector3.UP * (Tuning.STAND_HEIGHT - 0.15))
	var points := Geometry3D.get_closest_points_between_segments(a, b, low, high)
	return points[0].distance_to(points[1]) - Solver.BODY_CLEARANCE
