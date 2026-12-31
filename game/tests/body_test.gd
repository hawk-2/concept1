extends Node3D
## The drawn bodies: every state on both rigs and both colour sets, planted feet, hands on the rifle, boosters,
## outline, and how far the body leaves the hit capsule. The poses are plain maths, so this runs headless.

const Cyborg = preload("res://player/body/cyborg.gd")
const Rig = preload("res://player/body/body_rig.gd")
const Colors = preload("res://player/body/colors.gd")
const Tuning = preload("res://core/tuning.gd")
const ArmRig = preload("res://player/climber_arms/arm_rig.gd")
const Solver = preload("res://player/climber_arms/arm_solver.gd")
const PLAYER := preload("res://player/player.tscn")
const STEP := 1.0 / 120.0
const HEAD := [Rig.HEAD]
const TRUNK := [Rig.PELVIS, Rig.ABDOMEN, Rig.CHEST]
const LIMBS := [Rig.UPPER_L, Rig.UPPER_R, Rig.FORE_L, Rig.FORE_R, Rig.HAND_L, Rig.GRIP_L, Rig.GRIP_R, Rig.THIGH_L, Rig.THIGH_R,
	Rig.SHIN_L, Rig.SHIN_R, Rig.FOOT_L, Rig.FOOT_R]

var _failures := 0
var _clouds: Array[Dictionary] = [{}, {}] # part -> corner points of its outline shell


func _ready() -> void:
	if "turning" in OS.get_cmdline_user_args():
		_read_shell(1)
		_test_turning()
		get_tree().quit(0 if _failures == 0 else 1)
		return
	await _test_headless()
	for kind in 2:
		_read_shell(kind)
	for kind in 2:
		for slot in 2:
			_test_states(kind, slot)
		_test_feet(kind)
	_test_turning()
	_test_boosters()
	_test_dress()
	_test_feet_on_wall()
	_test_held_outline()
	_test_knife()
	_test_death()
	await _test_own_shadow()
	await _test_claws()
	_test_cost()
	print("Body checks finished with %d failure(s)." % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _check(good: bool, text: String) -> void:
	print(("PASS " if good else "FAIL ") + text)
	if not good:
		_failures += 1


func _body(kind: int, slot: int, outlined := true) -> Cyborg:
	var body := Cyborg.new()
	body.rig = kind
	body.slot = slot
	body._outlined = outlined
	body.set_process(false)
	add_child(body)
	return body


func _motion(mode: int, velocity := Vector3.ZERO, more := {}) -> Cyborg.Motion:
	var m := Cyborg.Motion.new()
	m.mode = mode as Cyborg.Mode
	m.velocity = velocity
	for key: String in more:
		m.set(key, more[key])
	return m


func _run(body: Cyborg, m: Cyborg.Motion, seconds: float, each := Callable()) -> void:
	for _i in roundi(seconds / STEP):
		m.position += m.velocity * STEP
		body.pose(m, STEP)
		if each.is_valid():
			each.call()


func _test_headless() -> void:
	if DisplayServer.get_name() != "headless":
		return
	var players: Array[Node] = []
	for local: bool in [true, false]:
		var player := PLAYER.instantiate()
		player.is_local = local
		player.rig = 1
		player.position.y = 50.0
		add_child(player)
		players.append(player)
	for _i in 5:
		await get_tree().process_frame
	var clean := Cyborg._cache.is_empty() and Cyborg.create(self, 0, 0, true) == null
	for player in players:
		clean = clean and player.figure == null and not player.has_node("ClimberArms")
		player.queue_free()
	_check(clean, "Headless runs create no body and load no mesh, shader or arm")
	await get_tree().process_frame


func _read_shell(kind: int) -> void:
	var arrays := (Cyborg.fetch(Cyborg.KINDS[kind] + "_shell.res") as Mesh).surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var parts: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	for i in points.size():
		var part := roundi(parts[i].x)
		if not _clouds[kind].has(part):
			_clouds[kind][part] = PackedVector3Array()
		_clouds[kind][part].append(points[i])


# Metres by which the farthest point of these parts leaves the server's hit capsule.
func _outside(body: Cyborg, list: Array, crouched: bool) -> float:
	var height := (Tuning.CROUCH_HEIGHT if crouched else Tuning.STAND_HEIGHT) + Tuning.HIT_PADDING * 2.0
	var low := Tuning.HIT_RADIUS - Tuning.HIT_PADDING
	var high := maxf(low, height - Tuning.HIT_PADDING - Tuning.HIT_RADIUS)
	var worst := -INF
	for part: int in list:
		if body.parts[part].basis.determinant() < 0.5:
			continue # the spare hand
		for point: Vector3 in _clouds[body.rig].get(part, PackedVector3Array()):
			var at := body.parts[part] * point
			worst = maxf(worst, at.distance_to(Vector3(0.0, clampf(at.y, low, high), 0.0)) - Tuning.HIT_RADIUS)
	return worst


func _test_states(kind: int, slot: int) -> void:
	var states := {
		"stand": _motion(0), "walk": _motion(0, Vector3(0, 0, -2.0)), "run": _motion(0, Vector3(0, 0, -Tuning.GROUND_SPEED)),
		"strafe": _motion(0, Vector3(Tuning.GROUND_SPEED, 0, 0)), "back": _motion(0, Vector3(0, 0, Tuning.GROUND_SPEED)),
		"crouch": _motion(0, Vector3.ZERO, {"crouched": true}), "rise": _motion(1, Vector3(0, 5, -3)), "fall": _motion(1, Vector3(0, -12, -3)),
		"aim up": _motion(0, Vector3.ZERO, {"pitch": 1.2, "ads": true}), "aim down": _motion(0, Vector3.ZERO, {"pitch": -1.2, "ads": true}),
		"reload": _motion(0, Vector3.ZERO, {"reloading": true}),
	}
	if kind == 0:
		states["hover"] = _motion(2)
		for way: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN]:
			states["boost %s" % way] = _motion(2, way * Tuning.BOOST_SPEED, {"boost": true})
	else:
		var wall := {"wall": Vector3.BACK}
		states["wall"] = _motion(3, Vector3.ZERO, wall)
		states["climb"] = _motion(3, Vector3.UP * Tuning.CLIMB_SPEED, wall)
		states["wall run"] = _motion(3, Vector3.RIGHT * Tuning.CLIMB_SPEED, wall)
		states["wall, facing out"] = _motion(3, Vector3.ZERO, {"wall": Vector3.BACK, "yaw": 2.6})
		states["dash"] = _motion(4, Vector3(Tuning.WALL_DASH_SPEED, 0, 3.0))
	var broken := ""
	var loose := 0.0
	var report := ""
	var body := _body(kind, slot)
	for label: String in states:
		var m: Cyborg.Motion = states[label]
		m.position = body._at # one after the other, so every change is a blend as in play
		var most := [-INF, -INF, -INF]
		var hands := [0.0]
		var gaps := [0.0]
		var bad := [false]
		var time := [0.0]
		var look := func() -> void:
			time[0] += STEP
			for part in body.parts:
				bad[0] = bad[0] or not part.is_finite()
			if time[0] < 0.6:
				return
			var gun := body.parts[Rig.WEAPON]
			# No gap at wrist or ankle either: the limb itself must reach.
			for i in 2:
				var hand := body.parts[Rig.GRIP_L + i]
				hands[0] = maxf(hands[0], (body.parts[Rig.FORE_L + i] * (Vector3.DOWN * Rig.FOREARM)).distance_to(hand.origin))
				gaps[0] = maxf(gaps[0], (body.parts[Rig.SHIN_L + i] * (Vector3.DOWN * Rig.SHIN)).distance_to(body.parts[Rig.FOOT_L + i].origin))
			hands[0] = maxf(hands[0], body.parts[Rig.GRIP_R].origin.distance_to(gun * body._grip_r.origin))
			if not m.reloading:
				hands[0] = maxf(hands[0], body.parts[Rig.GRIP_L].origin.distance_to(gun * body._grip_l.origin))
			if slot == 0:
				for k in 3:
					most[k] = maxf(most[k], _outside(body, [HEAD, TRUNK, LIMBS][k], m.crouched))
		_run(body, m, 1.6 if slot == 0 else 1.0, look)
		if bad[0]:
			broken += label + " "
		if hands[0] > 0.01 or gaps[0] > 0.01:
			print("     %s: hand %.1f cm, ankle %.1f cm" % [label, hands[0] * 100, gaps[0] * 100])
		loose = maxf(loose, maxf(hands[0], gaps[0]))
		if slot == 0:
			report += "\n     %-22s head %5.1f  trunk %5.1f  limbs %5.1f" % [label, most[0] * 100, most[1] * 100, most[2] * 100]
			_check(most[0] <= 0.03 and most[1] <= 0.10, "%s %s: head and trunk stay in the hit capsule" % [Cyborg.KINDS[kind], label])
	_check(broken.is_empty(), "%s slot %d: every state is finite %s" % [Cyborg.KINDS[kind], slot, broken])
	_check(loose < 0.01, "%s slot %d: hands on the rifle and limbs closed within 1 cm (%.2f cm)" % [Cyborg.KINDS[kind], slot, loose * 100])
	if slot == 0:
		print("     Centimetres outside the hit capsule (negative is inside), %s:%s" % [Cyborg.KINDS[kind], report])
	body.free()


# A planted boot's ball must stay where it touched down, as drawn, in every direction and through starts and stops.
func _test_feet(kind: int) -> void:
	var worst := 0.0
	var steps := 0
	var planted_share := 0
	var frames := 0
	for angle in 8:
		for speed: float in [2.0, Tuning.GROUND_SPEED]:
			var body := _body(kind, 0)
			var way := Vector3.FORWARD.rotated(Vector3.UP, angle * PI / 4.0)
			var held: Array = [null, null]
			for part: Array in [[Vector3.ZERO, 0.4], [way * speed, 1.6], [Vector3.ZERO, 0.8]]:
				var m := _motion(0, part[0])
				m.position = body._at
				for _i in roundi(part[1] / STEP):
					m.position += m.velocity * STEP
					body.pose(m, STEP)
					frames += 1
					planted_share += 1 if body.planted[0] or body.planted[1] else 0
					for i in 2:
						var ball := body._at + body.parts[Rig.FOOT_L + i] * Rig.BALL
						if not body.planted[i]:
							held[i] = null
						elif held[i] == null:
							held[i] = ball
							steps += 1
						else:
							worst = maxf(worst, (ball - (held[i] as Vector3)).length())
			body.free()
	_check(worst < 0.03, "%s: planted feet slide under 3 cm per step (%.2f cm over %d steps)" % [Cyborg.KINDS[kind], worst * 100, steps])
	print("     a foot is on the ground in %d%% of the frames" % (100 * planted_share / frames))


# Hauled up a wall, at any facing, both boots stay by it.
func _test_feet_on_wall() -> void:
	for kind in 2:
		var far := 0.0
		for yaw: float in [0.0, 1.2, -1.2, 2.6]:
			var body := _body(kind, 1)
			_run(body, _motion(3, Vector3.UP * Tuning.CLIMB_SPEED, {"wall": Vector3.BACK, "yaw": yaw}), 1.0)
			for i in 2:
				far = maxf(far, body.parts[Rig.FOOT_L + i].origin.z + Tuning.WALL_STANDOFF)
			body.free()
		_check(far < 0.28, "%s climbing: the farther ankle is %d cm off the wall" % [Cyborg.KINDS[kind], roundi(far * 100)])


# ---------------- turning on a wall ----------------
const TURN_WALL := Vector3.BACK
# Where the claws hold: out to the side, and height over the feet. Left, then right.
const HOLDS := [[Vector2(0.95, 1.35), Vector2(0.95, 1.35)], [Vector2(0.80, 1.15), Vector2(1.10, 1.65)], [Vector2(1.25, 1.55), Vector2(0.85, 1.00)]]


# One frame of a climber on the wall with its back arms hung on, as the player and back_arms.gd do it.
func _cling(body: Cyborg, arms: Node, held: Array, m: Cyborg.Motion, claws: Array) -> void:
	body.pose(m, STEP)
	var chest := body.parts[Rig.CHEST]
	for i in 2:
		held[i].wrist = claws[i]
		held[i].normal = TURN_WALL
		arms._hang_arm(held[i], chest, body, i, STEP)


func _claws(hold: Array) -> Array:
	var plane := -TURN_WALL * (Tuning.WALL_STANDOFF - ArmRig.CLAW_DEPTH)
	var across := Vector3.UP.cross(TURN_WALL)
	return [plane - across * hold[0].x + Vector3.UP * hold[0].y, plane + across * hold[1].x + Vector3.UP * hold[1].y]


static func _apart(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> float:
	var near := Geometry3D.get_closest_points_between_segments(a, b, c, d)
	return near[0].distance_to(near[1])


# Room between a back arm and the drawn body, in metres; less than nothing is inside it.
func _room(body: Cyborg, arm: Object, list: Array) -> float:
	var least := INF
	for part: int in list:
		for point: Vector3 in _clouds[1].get(part, PackedVector3Array()):
			var at := body.parts[part] * point
			for link: Array in [[arm.shoulder, arm.elbow, 0.055], [arm.elbow, arm.wrist, 0.055]]:
				least = minf(least, at.distance_to(Geometry3D.get_closest_point_to_segment(at, link[0], link[1])) - link[2])
	return least


func _test_turning() -> void:
	var script := load("res://player/body/back_arms.gd") as GDScript
	var arms := script.new() as Node
	var held := [Solver.Arm.new(), Solver.Arm.new()]
	var wall_yaw := atan2(TURN_WALL.x, TURN_WALL.z)
	var least := {"head": INF, "trunk": INF, "elbow to wall": INF, "arm to arm": INF, "leg to leg": INF, "body to wall": INF, "below the crown": INF, "beside the view": INF}
	var where := {}
	var hands := 0.0
	var claw := 0.0
	var short := INF
	var long := 0.0
	var twist := 0.0
	var outside := [-INF, -INF]
	for h in HOLDS.size():
		var claws := _claws(HOLDS[h])
		var body := _body(1, 0)
		body.hold = Vector2.ONE
		for p: float in [0.0, 0.8, -0.8]:
			for step in 72:
				var turn := step * TAU / 72.0
				var m := _motion(3, Vector3.ZERO, {"wall": TURN_WALL, "yaw": wall_yaw + turn, "pitch": p})
				for _i in 80 if step == 0 else 45:
					_cling(body, arms, held, m, claws)
				var now := {"head": INF, "trunk": INF, "elbow to wall": INF, "below the crown": INF, "beside the view": INF, "body to wall": INF}
				for i in 2:
					now["head"] = minf(now["head"], _room(body, held[i], HEAD))
					now["trunk"] = minf(now["trunk"], _room(body, held[i], TRUNK))
					now["elbow to wall"] = minf(now["elbow to wall"], held[i].elbow.z + Tuning.WALL_STANDOFF)
					now["below the crown"] = minf(now["below the crown"], body.parts[Rig.HEAD].origin.y + 0.2 - held[i].elbow.y)
					var way: Vector3 = held[i].elbow - body.parts[Rig.HEAD].origin
					now["beside the view"] = minf(now["beside the view"], way.angle_to(Vector3(-sin(m.yaw), 0.0, -cos(m.yaw))) - deg_to_rad(50.0))
					claw = maxf(claw, held[i].wrist.distance_to(claws[i]))
					var reach: float = held[i].elbow.distance_to(claws[i])
					short = minf(short, reach)
					long = maxf(long, reach)
					hands = maxf(hands, body.parts[Rig.GRIP_L + i].origin.distance_to(body.parts[Rig.WEAPON] * (body._grip_l if i == 0 else body._grip_r).origin))
					hands = maxf(hands, (body.parts[Rig.FORE_L + i] * (Vector3.DOWN * Rig.FOREARM)).distance_to(body.parts[Rig.GRIP_L + i].origin))
				for part: int in HEAD + TRUNK:
					for point: Vector3 in _clouds[1].get(part, PackedVector3Array()):
						now["body to wall"] = minf(now["body to wall"], (body.parts[part] * point).z + Tuning.WALL_STANDOFF)
				# The shoulders themselves pass each other on their two rails, so the links count from below them.
				var roots := [held[0].shoulder.lerp(held[0].elbow, 0.3), held[1].shoulder.lerp(held[1].elbow, 0.3)]
				now["arm to arm"] = minf(_apart(roots[0], held[0].elbow, roots[1], held[1].elbow), minf(
					_apart(roots[0], held[0].elbow, held[1].elbow, held[1].wrist), _apart(held[0].elbow, held[0].wrist, roots[1], held[1].elbow)))
				var knees := [body.parts[Rig.SHIN_L].origin, body.parts[Rig.SHIN_R].origin]
				var hips := [body.parts[Rig.THIGH_L].origin, body.parts[Rig.THIGH_R].origin]
				var feet := [body.parts[Rig.FOOT_L].origin, body.parts[Rig.FOOT_R].origin]
				now["leg to leg"] = minf(minf(_apart(hips[0], knees[0], hips[1], knees[1]), _apart(knees[0], feet[0], knees[1], feet[1])),
					minf(_apart(hips[0], knees[0], knees[1], feet[1]), _apart(hips[1], knees[1], knees[0], feet[0])))
				for key: String in now:
					if now[key] < least[key]:
						least[key] = now[key]
						where[key] = "hold %d, turn %d, pitch %.1f" % [h, roundi(rad_to_deg(turn)), p]
				twist = maxf(twist, absf(angle_difference(body._hip_yaw, body._chest_yaw)))
				outside[0] = maxf(outside[0], _outside(body, HEAD, false))
				outside[1] = maxf(outside[1], _outside(body, TRUNK, false))
		body.free()
	for key: String in least:
		print("     least %-16s %6.1f %s  (%s)" % [key, rad_to_deg(least[key]) if key == "beside the view" else least[key] * 100, "deg" if key == "beside the view" else "cm", where[key]])
	_check(claw == 0.0, "Turning on a wall, 72 ways and three pitches: the claws move %.3f cm" % (claw * 100))
	_check(least["head"] > 0.0 and least["trunk"] > 0.0, "No back arm passes through the head or the trunk")
	_check(least["arm to arm"] > 0.10 and least["elbow to wall"] > 0.09, "The arms stay clear of each other and out of the wall")
	_check(least["below the crown"] > 0.0, "Both elbows stay below the top of the head")
	_check(short >= ArmRig.FORE_MIN and long <= ArmRig.FORE_MAX, "Every forearm is a length it can have (%.2f to %.2f m)" % [short, long])
	_check(hands < 0.01, "Both hands stay on the rifle (%.2f cm)" % (hands * 100))
	_check(least["leg to leg"] > 0.10 and least["body to wall"] > 0.0 and twist < 1.05, "No crossed legs, no body in the wall, the waist turns %d degrees at most" % rad_to_deg(twist))
	_check(outside[0] <= 0.03 and outside[1] <= 0.10, "Head and trunk stay in the hit capsule all round (%.1f and %.1f cm)" % [outside[0] * 100, outside[1] * 100])
	# Moving turns: the furthest any joint goes in one frame, against what the turn itself asks for.
	for course: Array in [["a slow turn", 60.0, 6.0], ["a flick of 180 degrees in 0.1 s", 1800.0, 0.1], ["a constant spin", 720.0, 3.0], ["a very fast spin", 1800.0, 2.0]]:
		var body := _body(1, 0)
		body.hold = Vector2.ONE
		var claws := _claws(HOLDS[1])
		var m := _motion(3, Vector3.ZERO, {"wall": TURN_WALL, "yaw": wall_yaw + 0.1})
		for _i in 90:
			_cling(body, arms, held, m, claws)
		var last := []
		var most := 0.0
		var what := ""
		var moved := 0.0
		var fine := true
		var loose := 0.0
		var turned := roundi(course[2] / STEP)
		for tick in turned + 80:
			if tick < turned:
				m.yaw += deg_to_rad(course[1]) * STEP
			_cling(body, arms, held, m, claws)
			var points := []
			for part in Rig.WEAPON:
				if part not in [Rig.HAND_L, Rig.HAND_R, Rig.BOOSTER_L, Rig.BOOSTER_R]:
					points.append([Rig.PARTS[part], body.parts[part].origin])
			for i in 2:
				moved = maxf(moved, held[i].wrist.distance_to(claws[i]))
				loose = maxf(loose, body.parts[Rig.GRIP_L + i].origin.distance_to(body.parts[Rig.WEAPON] * (body._grip_l if i == 0 else body._grip_r).origin))
				points.append(["back elbow", held[i].elbow])
				points.append(["back shoulder", held[i].shoulder])
			for k in points.size():
				fine = fine and (points[k][1] as Vector3).is_finite()
				# The back elbow has its own swing over the head on top of the turn.
				var far: float = 0.0 if last.is_empty() else points[k][1].distance_to(last[k][1]) - (0.07 if points[k][0] == "back elbow" else 0.0)
				if points[k][0] == "back shoulder":
					# By its formula a carrier passes behind the back up to 1 / (1 - RING_TURN) times as fast as the chest turns.
					far -= deg_to_rad(course[1]) * STEP * (ArmRig.RING_RADIUS / (1.0 - ArmRig.RING_TURN) - 0.75)
				if far > most:
					most = far
					what = "%s at %d degrees" % [points[k][0], roundi(rad_to_deg(angle_difference(wall_yaw, m.yaw)))]
			last = points
		# Half a metre from the axis, plus a boot's own step of about 1.5 cm a frame at 120 a second.
		var allowed := deg_to_rad(course[1]) * STEP * 0.75 + 0.04
		_check(fine and most < allowed and moved == 0.0 and loose < 0.01, "%s: no jump (%s, %.1f cm in a frame, %.1f allowed), claws %.2f cm, hands %.2f cm" % [
			(course[0] as String).capitalize(), what, most * 100, allowed * 100, moved * 100, loose * 100])
		body.free()
	arms.free()


func _test_boosters() -> void:
	var body := _body(0, 0)
	_run(body, _motion(0), 0.3)
	_check(body.fire == Vector2.ZERO and not body._flames.visible, "No flame on the ground")
	_run(body, _motion(2), 0.5)
	_check(body.fire.x > 0.9 and body.fire.y > 0.9 and body._flames.visible, "Both boosters burn in a hover")
	var hover := body._jet_shapes[0].x
	var before := body.rail
	var m := _motion(2, Vector3.RIGHT * Tuning.BOOST_SPEED, {"boost": true})
	var slid := [0]
	var lit := [0]
	var last := [before]
	_run(body, m, 0.6, func() -> void:
		if body.rail != last[0]:
			slid[0] += 1
			if slid[0] > 6 and body._slide_time < body._slide_span and body.fire != Vector2.ZERO:
				lit[0] += 1
		last[0] = body.rail)
	_check(slid[0] > 10 and lit[0] == 0, "A new direction cuts the flames while the boosters slide (%d frames)" % slid[0])
	_check(not body.rail.is_equal_approx(before) and body.fire.x > 0.9, "They fire again at their new places")
	_check(body._jet_shapes[0].x > hover * 1.8, "The flame is much stronger in a boost")
	for i in 2:
		var push := body.parts[Rig.BOOSTER_L + i].basis.y.normalized()
		_check(push.dot(Vector3.RIGHT) > 0.8, "Booster %d pushes the way the body goes" % i)
	body.free()


func _test_dress() -> void:
	var opponent := _body(1, 1)
	var own := _body(1, 0, false)
	_check(opponent._shell != null and opponent._shell.visible and opponent._shell.mesh != null, "An opponent has the outline")
	_check(own._shell == null, "Your own body has none")
	for body: Cyborg in [opponent, own]:
		_check(body._skin_look.get_shader_parameter("armor_color") == Colors.of(body.slot, 0)["armor_color"]
			and body._skin_look.get_shader_parameter("glow_color") == Colors.of(body.slot, 0)["glow_color"], "Slot %d wears black and its own lights" % body.slot)
		body.dress(body.rig, body.slot, 1)
		_check(body._skin_look.get_shader_parameter("armor_color") == Colors.FINISHES[1]["armor_color"]
			and body._gun_look.get_shader_parameter("armor_color") == Colors.FINISHES[1]["armor_color"]
			and body._skin_look.get_shader_parameter("glow_color") == Colors.of(body.slot, 0)["glow_color"], "Slot %d turns white and keeps its lights" % body.slot)
	_check(opponent.meshes().size() <= 6, "At most six draws for body and outline")
	opponent.free()
	own.free()
	var kept: String = Settings.armour
	Settings.armour = "black"
	var target := _body(0, 1)
	target._opposite = true
	_run(target, _motion(0), 0.1)
	_check(target.armour == 1, "A body nobody dressed wears what the player did not pick")
	Settings.armour = "white"
	_run(target, _motion(0), 0.1)
	_check(target.armour == 0, "and follows a new pick")
	Settings.armour = kept
	target.free()
	var player := PLAYER.instantiate()
	player.is_local = true
	Settings.armour = "white"
	_check(player.armour_id() == 1, "Your own player wears the saved pick")
	player.is_local = false
	_check(player.armour_id() == Net.opponent_armour, "The other player wears what their game sent")
	Settings.armour = kept
	player.free()


# Box of the weapon and magazine vertices of a mesh, in the gun's own space.
func _weapon_box(mesh: Mesh) -> AABB:
	var arrays := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var parts: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var box := AABB()
	var first := true
	for i: int in arrays[Mesh.ARRAY_INDEX]:
		if roundi(parts[i].x) >= Rig.WEAPON:
			box = AABB(points[i], Vector3.ZERO) if first else box.expand(points[i])
			first = false
	return box


func _test_held_outline() -> void:
	for kind in 2:
		var body := _body(kind, 1)
		_run(body, _motion(0), 0.3)
		var rifle := body._shell.mesh
		for weapon: int in [Tuning.Weapon.PISTOL, Tuning.Weapon.KNIFE, Tuning.Weapon.SNIPER]:
			_run(body, _motion(0, Vector3.ZERO, {"weapon": weapon}), 1.5)
			var name: String = Tuning.WEAPONS[weapon]["name"]
			var line := _weapon_box(body._shell.mesh)
			var gun := _weapon_box(body._gun.mesh)
			_check(line.position.is_equal_approx(gun.position) and line.size.is_equal_approx(gun.size),
					"With the %s the outline carries it and no rifle: %s against %s" % [name, line, gun])
			_check(body._shell.mesh.get_surface_count() == 1 and body.meshes().size() <= 6, "The %s outline adds no draw" % name)
		_run(body, _motion(0, Vector3.ZERO, {"weapon": Tuning.Weapon.RIFLE}), 1.5)
		_check(body._shell.mesh == rifle, "The rifle gets its own outline back")
		body.free()


# A blow is heard of as it lands: the body is in the hit pose at once. The two cuts take turns; the
# heavy stab winds up when told in time, and stands outside the chain.
func _test_knife() -> void:
	for kind in 2:
		var label: String = Cyborg.KINDS[kind]
		var body := _body(kind, 0)
		var knife := _motion(0, Vector3.ZERO, {"weapon": Tuning.Weapon.KNIFE})
		_run(body, knife, 1.5)
		_check(body.parts[Rig.HAND_R].basis.x.length() > 0.9 and body.parts[Rig.GRIP_R].basis.x.length() < 0.001,
				"%s: the knife is in the knife's own fist" % label)
		var order: Array[int] = []
		var aged := true
		for i in 4:
			body.shoot()
			aged = aged and body._shot_age == Tuning.KNIFE_HIT_DELAY
			order.append(body._cut)
			_run(body, knife, 0.55)
		_check(aged, "%s: a slash starts at the hit" % label)
		_check(order == [0, 1, 0, 1], "%s: slash and backhand take turns %s" % [label, order])
		body.shoot()
		_run(body, knife, Cyborg.CUT_RESET + 0.1)
		body.shoot()
		_check(body._cut == 0, "%s: after a pause the slash comes first again" % label)
		body.shoot(Tuning.Weapon.KNIFE_HEAVY)
		_check(body._cut == Cyborg.STAB and body._shot_age == Tuning.KNIFE_HEAVY_HIT_DELAY, "%s: a stab heard of at its hit starts there" % label)
		_run(body, knife, 0.3)
		body.shoot()
		_check(body._cut == 0, "%s: the stab takes no turn" % label)
		_run(body, knife, 1.5)
		body.wind_up()
		_run(body, knife, Tuning.KNIFE_HEAVY_HIT_DELAY)
		var age: float = body._shot_age
		body.shoot(Tuning.Weapon.KNIFE_HEAVY)
		_check(is_equal_approx(body._shot_age, age), "%s: a stab seen winding up is not begun again at its hit" % label)
		# Where the blade travels, from the end of the wind-up to the end of the strike.
		var travel: Array[Vector3] = []
		var wound := Vector3.ZERO
		for cut in 3:
			body._cut = cut
			body._shot_age = 0.232 if cut == Cyborg.STAB else 0.065
			wound = body._slash(Transform3D.IDENTITY, Vector3.ZERO, Basis.IDENTITY).origin
			body._shot_age = 0.345 if cut == Cyborg.STAB else 0.17
			travel.append(body._slash(Transform3D.IDENTITY, Vector3.ZERO, Basis.IDENTITY).origin - wound)
		_check(travel[0].x < -0.3 and travel[1].x > 0.3 and travel[2].z < -0.4 and wound.y > 0.4,
				"%s: right to left, left to right, and a stab driven from high up" % label)
		for cut in 3:
			body._cut = cut
			body._shot_age = Cyborg.CUT_DONE[cut]
			_check(body._slash(Transform3D.IDENTITY, Vector3.ZERO, Basis.IDENTITY).is_equal_approx(Transform3D.IDENTITY),
					"%s: cut %d is back on guard by %.2f s" % [label, cut, Cyborg.CUT_DONE[cut]])
		body.free()


func _test_death() -> void:
	var body := _body(0, 0)
	_run(body, _motion(0), 0.3)
	body.power_down()
	_check(not body._shell.visible and body.root.visible, "At death the outline goes at once and the body stays")
	for _i in 100:
		body._process(STEP)
	_check(body._skin_look.get_shader_parameter("power") == 0.0, "The glow dies")
	for _i in 100:
		body._process(STEP)
	_check(not body.root.visible, "The body is gone after 1.5 s")
	body.reset()
	_run(body, _motion(0), 0.1)
	_check(body.root.visible and body._shell.visible and body._skin_look.get_shader_parameter("power") == 1.0, "A respawn is whole again")
	body.free()


# The local body casts and is never drawn; an opponent gets no second body.
func _test_own_shadow() -> void:
	for case: Array in [[0, true], [1, true], [1, false]]:
		var player := PLAYER.instantiate()
		player.is_local = case[1]
		player.rig = case[0]
		player.position.y = 50.0
		add_child(player)
		var arms: Node = load("res://player/body/back_arms.gd").attach(player)
		var shadow := player.get_node("OwnShadow")
		for _i in 6:
			await get_tree().physics_frame
		await get_tree().process_frame
		shadow.draw(STEP)
		var label: String = Cyborg.KINDS[case[0]]
		if not case[1]:
			_check(shadow.figure == null, "An opponent has no second body for its shadow")
			player.queue_free()
			continue
		var seen := ""
		var casting: Array[String] = []
		for node: MeshInstance3D in shadow.figure.root.find_children("*", "MeshInstance3D", true, false):
			if node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				if node.visible:
					casting.append(String(node.name))
			elif node.layers != 0:
				seen += String(node.name) + " "
		var wanted := ["Skin", "Rifle"] + (["BackArms"] if case[0] == 1 else [])
		_check(wanted.all(func(part: String) -> bool: return part in casting), "Local %s casts its shadow: %s" % [label, casting])
		_check(seen.is_empty() and player.figure == null and shadow.figure.root.visible, "Local %s is not drawn to its own camera %s" % [label, seen])
		var doubled := 0
		if case[0] == 1:
			for limb in arms._view._limbs:
				for piece: GeometryInstance3D in limb.root.find_children("*", "GeometryInstance3D", true, false):
					doubled += int(piece.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		_check(doubled == 0, "Local %s: the arms in view cast no second shadow" % label)
		player.show_own_body = true
		shadow.draw(STEP)
		_check(not shadow.figure.root.visible, "Local %s: a camera outside the head has one body, not two" % label)
		player.queue_free()
		await get_tree().process_frame


class StandIn:
	var out := false
	var tip := Vector3.ZERO
	var phase := &"idle"

	func claw_out(side: int) -> bool:
		return out and side == 1

	func claw_tip(_side: int) -> Vector3:
		return tip

	func claw_phase(_side: int) -> StringName:
		return phase


# The right claw thrown out on the third person body and on the local player's shadow.
func _test_claws() -> void:
	for local: bool in [false, true]:
		var player := PLAYER.instantiate()
		player.is_local = local
		player.rig = 1
		player.position.y = 50.0
		add_child(player)
		player.set_physics_process(false)
		var arms: Node = load("res://player/body/back_arms.gd").attach(player)
		var held := StandIn.new()
		arms.claw_source = held
		var figure: Cyborg
		if local:
			var shadow := player.get_node("OwnShadow")
			for _i in 3:
				await get_tree().physics_frame
			await get_tree().process_frame
			shadow.draw(STEP)
			figure = shadow.figure
		else:
			figure = _body(1, 1)
			player.figure = figure
		var label := "shadow" if local else "opponent"
		var draw := func() -> void:
			if local:
				player.get_node("OwnShadow").draw(STEP)
			else:
				figure.pose(_motion(1, Vector3.ZERO, {"position": player.global_position}), STEP)
				arms.hang(0.2)
		var misses := 0.0
		for length: float in [1.0, 10.0, 20.0, 35.0]:
			var way := Vector3(0.3, 0.4, -1.0).normalized()
			var root: Vector3 = arms._claw_root(1)
			held.out = true
			held.phase = &"latched" if length > 10.0 else &"flying"
			held.tip = root + way * length
			for _i in 3:
				await get_tree().physics_frame
				await get_tree().process_frame
				draw.call()
			var view: Object = arms._ghost if local else arms._view
			var pieces: Array[MeshInstance3D] = arms._ghost_pieces if local else arms._pieces
			var front := -INF
			var rod := false
			for i in range(pieces.size() / 2, pieces.size()):
				var place: Transform3D = arms._places[i]
				if String(pieces[i].name).ends_with("Rod"):
					rod = place.basis.get_scale().length() > 0.001
					continue
				for point: Vector3 in pieces[i].mesh.get_faces():
					front = maxf(front, (place * point - root).dot(way))
			misses = maxf(misses, absf(front - length))
			_check(not rod and view.boom(1).cable.visible == (length > 2.0), "%s %.0f m: cable out, rod away" % [label, length])
			var box: AABB = figure._arms.custom_aabb
			_check(box.has_point(held.tip - figure.root.global_position), "%s %.0f m: the claw is inside the culling box" % [label, length])
		_check(misses < 0.05, "%s: the claw ends at the tip at 1, 10, 20 and 35 m (%.1f cm)" % [label, misses * 100.0])
		if local:
			_check(arms._ghost.boom(1).cable.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
				and arms._ghost.boom(1).spark.layers == 0 and arms._view.boom(1).cable.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
				"The thrown arm casts one shadow and is drawn once")
		held.out = false
		for _i in 3:
			await get_tree().physics_frame
			await get_tree().process_frame
			draw.call()
		var home: Object = arms._ghost if local else arms._view
		_check(not home.boom(1).cable.visible and not home.claws[1].out, "%s: claw home, no cable left" % label)
		if not local:
			player.figure = null
			figure.free()
		player.queue_free()
		await get_tree().process_frame


func _test_cost() -> void:
	for kind in 2:
		var body := _body(kind, 0)
		var m := _motion(0, Vector3(0, 0, -5.0)) if kind == 0 else _motion(3, Vector3.UP * 12.0, {"wall": Vector3.BACK})
		_run(body, m, 0.2)
		var best := INF
		for _pass in 5:
			var start := Time.get_ticks_usec()
			_run(body, m, 1.0)
			best = minf(best, (Time.get_ticks_usec() - start) / 120.0)
		_check(best < 150.0, "%s: one pose costs %.0f us" % [Cyborg.KINDS[kind], best])
		body.free()
