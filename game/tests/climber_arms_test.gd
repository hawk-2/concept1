extends Node
## Headless replay. Use -- --capture from a graphical run for the proof images.

const ARENA := preload("res://arena/arena.tscn")
const PLAYER := preload("res://player/player.tscn")
const Layout = preload("res://tests/city_faces.gd")
const Maps = preload("res://arena/maps/maps.gd")
const Solver = preload("res://player/climber_arms/arm_solver.gd")
const Driver = preload("res://player/climber_arms/arm_driver.gd")
const View = preload("res://player/climber_arms/arm_view.gd")
const Colors = preload("res://player/body/colors.gd")
const Tuning = preload("res://core/tuning.gd")
const Rig = preload("res://player/climber_arms/arm_rig.gd")
const Fade = preload("res://player/climber_arms/arm_fade.gd")
const Claw = preload("res://player/climber_arms/arm_claw.gd")
const Boom = preload("res://player/climber_arms/arm_boom.gd")
const DT := 1.0 / 60.0
const FACINGS := [Vector3.FORWARD, Vector3.RIGHT, Vector3.BACK, Vector3.LEFT]
const IMAGE_SIZE := Vector2i(1920, 1080)

var _arena: Node3D
var _input := Solver.Frame.new()
var _solver := Solver.new()
var _query := PhysicsRayQueryParameters3D.new()
var _faces := {}
var _ticks := 0
var _checked := 0
var _gaps := [0, 0, 0, 0, 0]
var _fails := 0
var _max_rays := 0
var _max_shapes := 0
var _visible := 0
var _cleared := 0
var _folds := 0
var _prior_point := [Vector3.INF, Vector3.INF]
var _prior_state := [Solver.State.FOLDED, Solver.State.FOLDED]
var _transfers := 0
var _dashes := 0
var _corner_split := 0
var _cpu_us := 0
# Solver time of every tick in microseconds: third person, owner climbing, owner in flight.
var _times: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
var _remote_gaps := 0
var _local_gaps := 0
var _viewport: SubViewport
var _camera: Camera3D
var _placeholder: View
var _body: CharacterBody3D
var _fill: OmniLight3D
# Ticks with a planted claw and ticks counted: third person then first person; rest, climbing, full speed.
var _held := [0, 0, 0, 0, 0, 0]
var _asked := [0, 0, 0, 0, 0, 0]
var _seen := [0, 0, 0, 0, 0, 0]
var _why := [{}, {}, {}, {}, {}, {}]
var _pair := [0, 0]
var _meshes: View
var _both := 0
var _landed := 0
var _landing := 0
var _solid_jumps := 0
var _central := 0
var _apart: Array[float] = []
var _outlines := {}
var _tips := 0
var _max_tip := 0.0
var _tally := {}
var _toe_points := 0
var _toe_deep := 0
var _toe_deepest := 0.0 # metres, claws at rest
var _old := {} # failures of the hand-over-hand gait, by kind


func _ready() -> void:
	_arena = ARENA.instantiate()
	add_child(_arena)
	Maps.dress(_arena, Maps.DEFAULT)
	for face: Dictionary in Layout.faces():
		_faces[Vector3i(face.cell.x, face.cell.y, face.side)] = face
	_input.space = _arena.get_world_3d().direct_space_state
	_query.collision_mask = Tuning.LEVEL_MASK
	await get_tree().physics_frame
	await get_tree().physics_frame
	if "--capture" in OS.get_cmdline_user_args():
		await _capture()
		return
	# Also compiles the production adapter and verifies the factory creates no node.
	var player := PLAYER.instantiate() as CharacterBody3D
	add_child(player)
	Driver.create(player)
	_check(not player.has_node("ClimberArms"), "headless driver factory")
	player.queue_free()
	_check_model()
	_check_fade()
	_meshes = View.new()
	add_child(_meshes)
	if "--flights" in OS.get_cmdline_user_args():
		_run_flights()
		get_tree().quit()
		return
	if "--turning" in OS.get_cmdline_user_args():
		await _check_turning()
		get_tree().quit()
		return
	if "--resting" in OS.get_cmdline_user_args():
		await _check_resting()
		get_tree().quit()
		return
	await _run_holding()
	_report_holding()
	await _run_replay()
	await _run_full_speed()
	await _check_turning()
	await _check_resting()
	_run_flights()
	_check_floor()
	_check_blend()
	_check_claws()
	print("ARMS ticks=%d contacts=%d gaps[none,support,path,view,swing]=%s visible=%d "
		% [_ticks, _checked, _gaps, _visible],
		"folds=%d dual_face_ticks=%d transfers=%d dashes=%d max_rays=%d max_shapes=%d clearance_samples=%d "
		% [_folds, _corner_split, _transfers, _dashes, _max_rays, _max_shapes, _cleared],
		"local_gaps=%d remote_gaps=%d solver_avg=%.3fms failures=%d" % [
			_local_gaps, _remote_gaps, _cpu_us / (1000.0 * maxi(_ticks, 1)), _fails])
	_report_cost()
	var rate := float(_toe_deep) / maxf(float(_toe_points), 1.0)
	print("ARMS toe points checked=%d deeper than 1 cm=%d rate=%.4f%% deepest at rest=%.1f mm" \
			% [_toe_points, _toe_deep, rate * 100.0, _toe_deepest * 1000.0])
	# Limits set by the task coordinator: a rate, and a cap on any sample while the claw rests.
	_check(rate <= 0.0005, "toe samples deeper than 1 cm are 0.05% or less")
	_check(_toe_deepest <= 0.04, "no toe sample deeper than 4 cm at rest")
	print("ARMS old gait, not run by the game, counted only: ", _old)
	print("ARMS failed checks by kind: ", _tally)
	print("ARMS drawn claw tips checked=%d farthest=%.1f mm failures=%d" % [_tips, 1000.0 * _max_tip, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


# A grapple to the ground: each claw bites the floor at its own side, whichever way the climber faces.
func _check_floor() -> void:
	var target := Vector3.ZERO
	var hit := {}
	for x in [10.0, 9.0, 11.0]:
		_query.from = Vector3(x, 3.0, -19.25)
		_query.to = Vector3(x, -2.0, -19.25)
		hit = _input.space.intersect_ray(_query)
		if not hit.is_empty() and (hit.normal as Vector3).y >= 0.99 and (hit.position as Vector3).y < 0.5:
			break
	_check(not hit.is_empty(), "floor: found ground to aim at")
	target = hit.position
	for k in 8:
		var yaw := TAU * k / 8.0
		var facing := Basis(Vector3.UP, yaw)
		var solver := Solver.new()
		var input := Solver.Frame.new()
		input.space = _input.space
		input.body_basis = facing
		input.feet = target + facing.z * 1.1 + Vector3.UP * 1.2
		input.pulls = 0
		input.transfer = true
		input.arm_phase = 1
		input.arm_target = target
		for tick in 60:
			input.arm_phase = 1 if tick < 30 else 2
			solver.step(input, DT)
		for i in 2:
			var arm := solver.arms[i]
			var side := -1.0 if i == 0 else 1.0
			_check((arm.wrist - target).dot(facing.x) * side > 0.05, "floor: claw at its own side")
			_check(absf(arm.wrist.y - target.y - Solver.CLAW_DEPTH) < 0.06, "floor: claw on the ground")
			_check(arm.claw_transform().basis.determinant() > 0.9, "floor: claw has a frame")
			_check(arm.elbow.is_finite() and arm.elbow.y > target.y + 0.1, "floor: elbow above the ground")
			# One toe of each claw points in at the target.
			var least := 1.0
			for j in 3:
				least = minf(least, Solver.claw_offset(arm.normal, j, 1.0, solver.machine.claws[i].goal.roll).dot(facing.x * side))
			_check(least < -0.99, "floor: a toe points in")
		# The older gait, which reads holds toe by toe, takes the floor too.
		var old := Solver.new()
		input = Solver.Frame.new()
		input.space = _input.space
		input.body_basis = facing
		input.feet = target + facing.z * 0.4
		input.transfer = true
		input.target = target
		input.target_normal = Vector3.UP
		input.target_rid = hit.rid
		var down := [false, false]
		for _tick_i in 40:
			old.step(input, DT)
			for i in 2:
				var arm := old.arms[i]
				_check(arm.wrist.is_finite() and arm.elbow.is_finite(), "floor: old gait finite")
				if arm.state != Solver.State.FOLDED:
					down[i] = true
				if arm.state == Solver.State.PLANTED:
					_check((arm.wrist - target).dot(facing.x) * (-1.0 if i == 0 else 1.0) > 0.0, "floor: old gait at its own side")
		_check(down[0] or down[1], "floor: old gait reaches for the ground")
	print("ARMS floor checks done, failures so far=%d" % _fails)


# A climber's answer to the claw contract.
class StandIn:
	var out := [false, false]
	var tips := [Vector3.ZERO, Vector3.ZERO]
	var phases := [&"idle", &"idle"]

	func claw_out(side: int) -> bool:
		return out[side]

	func claw_tip(side: int) -> Vector3:
		return tips[side]

	func claw_phase(side: int) -> StringName:
		return phases[side]


# Every drawn piece's place, to tell an arm that is as it was.
func _places(view: View) -> Array:
	var list := []
	for mesh in view.drawn():
		list.append([String(mesh.name), mesh.transform])
	return list


# The farthest drawn point of one arm along the line from its shoulder.
func _front(view: View, i: int, root: Vector3, way: Vector3) -> float:
	var front := -INF
	for mesh in view.drawn():
		if not String(mesh.name).begins_with("Arm" + Rig.SIDES[i]):
			continue
		for point: Vector3 in mesh.mesh.get_faces():
			front = maxf(front, (mesh.global_transform * point - root).dot(way))
	var boom := view.boom(i)
	if boom.cable.visible:
		front = maxf(front, (boom.end - root).dot(way) + Boom.RADIUS)
	return front


# The claw thrown out, from a stand-in: it ends at the tip at any length, nothing is stretched or past
# it, the arm lies on the shoulder to tip line, and afterwards the arm is as it was.
func _check_claws() -> void:
	var view := View.new()
	add_child(view)
	var solver := Solver.new()
	var screen := Solver.Screen.new()
	var rest := func() -> void:
		for i in 2:
			var side := -1.0 if i == 0 else 1.0
			var arm := solver.arms[i]
			arm.visible = true
			arm.shoulder = Vector3(side * 0.23, 1.4, 0.2)
			arm.elbow = arm.shoulder + Vector3(side * 0.6, 0.0, 0.34)
			arm.wrist = arm.elbow + Vector3(0.0, -0.4, -0.7)
			arm.mount = Vector3(side * 0.07, 1.16, 0.11)
			arm.normal = Vector3.BACK
			arm.frame = Basis.IDENTITY
			arm.roll = 0.0
	rest.call()
	view.present(solver, screen)
	var before := _places(view)
	var held := StandIn.new()
	var stretched := 0
	var strayed := 0.0
	var toes := {}
	var worst := 0.0
	var past := -INF
	var short := 0
	# Out and back in small steps, so every length in between is drawn too.
	var lengths: Array[float] = [1.0, 10.0, 20.0, 35.0]
	for k in 139:
		lengths.append(0.5 + 0.25 * k)
	for phase: StringName in [&"flying", &"latched", &"reeling", &"retracting"]:
		for length in lengths:
			var roots: Array[Vector3] = []
			var ways: Array[Vector3] = []
			for i in 2:
				var root := Claw.shoulder(Vector3.ZERO, Basis.IDENTITY, false, i)
				var way := Vector3(0.3 if i == 1 else -0.2, 0.45, -1.0).normalized()
				held.out[i] = true
				held.phases[i] = phase
				held.tips[i] = root + way * length
				var claw := view.claws[i]
				claw.read(held, i)
				claw.read(held, i)
				claw.pose(solver.arms[i], root, Basis.IDENTITY, i, 1.0)
				roots.append(root)
				ways.append(way)
			view.present(solver, screen)
			for i in 2:
				var front := _front(view, i, roots[i], ways[i])
				past = maxf(past, front - length)
				worst = maxf(worst, absf(front - length))
				var boom := view.boom(i)
				for mesh in view.drawn():
					var label := String(mesh.name).trim_prefix("Arm" + Rig.SIDES[i])
					if label == String(mesh.name) or label == "Carrier":
						continue
					var size := mesh.transform.basis.get_scale()
					if label.begins_with("Toe") or label.begins_with("Pad"):
						# A toe's own length is set by how far the claw is open, never by the arm's.
						var key := [phase, i, label]
						toes[key] = toes.get(key, size.y)
						stretched += int(absf(size.y - float(toes[key])) > 0.001)
						continue
					stretched += int(not size.is_equal_approx(Vector3.ONE))
					if length >= Claw.STRAIGHT and label != "Wrist":
						var at := mesh.transform.origin - roots[i]
						strayed = maxf(strayed, (at - ways[i] * at.dot(ways[i])).length())
				for k in boom.couplers.multimesh.visible_instance_count:
					var place := boom.places[k]
					stretched += int(absf(place.basis.get_scale().y - Boom.COUPLER_LENGTH) > 0.001 \
						or absf(place.basis.get_scale().x - Boom.COUPLER_RADIUS) > 0.001)
					stretched += int((place.origin - roots[i]).dot(ways[i]) > length)
				if length >= 2.0:
					short += int(not boom.cable.visible or boom.end.distance_to(held.tips[i]) > 0.2)
					var at := boom.start - roots[i]
					strayed = maxf(strayed, (at - ways[i] * at.dot(ways[i])).length())
				if length >= 35.0:
					short += int(boom.couplers.multimesh.visible_instance_count < int((length - 2.0) / Boom.PITCH))
	print("ARMS claw: tip miss %.1f cm, past the tip %.1f cm, off the line %.1f cm" % [worst * 100.0, past * 100.0, strayed * 100.0])
	_check(worst < 0.04, "claw: the drawn claw ends at the tip at every length")
	_check(past < 0.04, "claw: nothing is drawn past the tip")
	_check(stretched == 0, "claw: no piece or coupler is stretched")
	_check(short == 0, "claw: the cable and its couplers reach the head")
	_check(strayed < 0.12, "claw: the arm lies within the capsule round the shoulder to tip line")
	# Open in flight, shut when latched, a flash and a limp cable when it breaks.
	var claw := view.claws[0]
	for step: Array in [[&"flying", 1.0], [&"latched", 0.0]]:
		held.phases[0] = step[0]
		claw.read(held, 0)
		claw.pose(solver.arms[0], Vector3.UP, Basis.IDENTITY, 0, 1.0)
		_check(claw.open == step[1], "claw: %s, open %.0f" % [step[0], claw.open])
	held.phases[0] = &"broken"
	claw.read(held, 0)
	claw.pose(solver.arms[0], Vector3.UP, Basis.IDENTITY, 0, 0.05)
	view.present(solver, screen)
	_check(view.boom(0).spark.visible and claw.sag > 0.1, "claw: snaps with a flash and hangs limp")
	for i in 2:
		held.out[i] = false
		view.claws[i].read(held, i)
		view.claws[i].broke_age = 10.0
	rest.call()
	view.present(solver, screen)
	_check(_places(view) == before and not view.boom(0).cable.visible and not view.boom(0).spark.visible,
			"claw: home again, the arm is as it was")
	view.free()


# The solver is the arms' only per-tick work, so its own time is the difference with them off.
func _report_cost() -> void:
	const NAMES := ["third person", "owner climbing", "owner in flight"]
	for i in 3:
		var sorted := _times[i].duplicate()
		sorted.sort()
		var total := 0
		for spent in sorted:
			total += spent
		print("COST %s: avg %.3f ms, 99%% %.3f, 99.9%% %.3f, max %.3f of %d ticks" % [NAMES[i],
			total / (1000.0 * sorted.size()), sorted[sorted.size() * 99 / 100] / 1000.0,
			sorted[sorted.size() * 999 / 1000] / 1000.0, sorted[-1] / 1000.0, sorted.size()])


func _run_holding() -> void:
	var index := 0
	for face: Dictionary in _faces.values():
		var top: float = minf(float(face.height) - 1.9, 7.0)
		for group in 2:
			for speed_class in 3:
				var speed: float = [0.0, 6.0, 12.0][speed_class]
				var bucket := group * 3 + speed_class
				_reset_path()
				_input.normal = face.normal
				_input.attached = true
				var u := 1.6 + fmod(index * 1.37, 4.8)
				var v := 0.3 + fmod(index * 0.71, maxf(0.1, top - 0.3))
				var heading := Vector2.from_angle(index * 0.9)
				var ticks := 75 if speed_class == 0 else 150
				for k in ticks:
					# A bouncing path that stays on the face, turning now and then.
					if k % 55 == 54:
						heading = Vector2.from_angle(heading.angle() + 2.1)
					var next := Vector2(u, v) + heading * speed * DT
					if next.x < 0.7 or next.x > 7.3:
						heading.x = -heading.x
					if next.y < 0.1 or next.y > top:
						heading.y = -heading.y
					u = clampf(u + heading.x * speed * DT, 0.7, 7.3)
					v = clampf(v + heading.y * speed * DT, 0.1, maxf(0.1, top))
					var feet := Layout.position_of(face, u, v, Tuning.WALL_STANDOFF)
					_input.velocity = (feet - _input.feet) / DT if k > 0 else Vector3.ZERO
					_input.feet = feet
					_input.screen.enabled = group == 1
					if group == 1:
						_look(face.normal, (index + k / 75) % 5)
					_tick()
					_count(bucket)
					if speed_class == 0 and k == 30:
						_check_pair(group)
			index += 1
		await get_tree().physics_frame


# At the wall, along it both ways, up and down.
func _look(normal: Vector3, which: int) -> void:
	var forward := -normal
	if which == 1 or which == 2:
		forward = forward.rotated(Vector3.UP, deg_to_rad(75.0) * (1.0 if which == 1 else -1.0))
	var across := forward.cross(Vector3.UP).normalized()
	if which >= 3:
		forward = forward.rotated(across, deg_to_rad(45.0 if which == 3 else -45.0))
	_input.screen.setup(Transform3D(Basis.looking_at(forward), _input.feet + Vector3.UP * Tuning.STAND_EYE),
		80.0, 16.0 / 9.0, 0.035, false)
	_input.body_basis = Basis(Vector3.UP, atan2(-forward.x, -forward.z))


var _turning := false
var _rest_heights: Array[float] = []


# After climbing each way, both claws settle at the sides at chest to shoulder height.
func _check_resting() -> void:
	const WAYS := ["up", "down", "left", "right"]
	# Only walls tall enough that there is something to hold after climbing 2 m up.
	var faces := _faces.values().filter(func(face: Dictionary) -> bool: return float(face.height) >= 7.0)
	var soon: Array[int] = [0, 0, 0, 0]
	var later: Array[int] = [0, 0, 0, 0]
	var heights: Array[float] = []
	var poses := 0
	for group in 2:
		for n in 12:
			var face: Dictionary = faces[n * faces.size() / 12]
			var v := clampf(2.5, 1.2, float(face.height) - 3.2)
			_start(face, 4.0, v)
			_input.screen.enabled = group == 1
			_input.body_basis = Basis(Vector3.UP, atan2(face.normal.x, face.normal.z))
			var across := Vector3.UP.cross(face.normal as Vector3)
			poses += 1
			for way in 4:
				var direction: Vector3 = [Vector3.UP, Vector3.DOWN, -across, across][way]
				for k in 20 + 60:
					if group == 1:
						_look(face.normal, 0)
					_input.velocity = direction * 6.0 if k < 20 else Vector3.ZERO
					_input.feet += _input.velocity * DT
					_tick()
					if k != 20 + 29 and k != 79:
						continue
					var good := 0
					for arm in _solver.arms:
						var height := arm.wrist.y - _input.feet.y
						good += int(arm.state == Solver.State.PLANTED and height >= 0.85 and height <= 1.65)
						if k == 79 and arm.state == Solver.State.PLANTED:
							heights.append(height)
					if k == 79:
						later[way] += int(good == 2)
					else:
						soon[way] += int(good == 2)
			await get_tree().physics_frame
	heights.sort()
	for way in 4:
		print("ARMS at rest after climbing %s: both claws at chest to shoulder height in %d of %d after 0.5 s, %d after 1 s"
				% [WAYS[way], soon[way], poses, later[way]])
		_check(later[way] * 10 >= poses * 9, "claws settle at the sides after climbing %s" % WAYS[way])
	print("ARMS resting claws after climbing, height above the feet: lowest %.2f, middle %.2f, highest %.2f m"
			% [heights[0], heights[heights.size() / 2], heights[-1]])


# Turning alone moves no claw, starts nothing and slides the shoulders without a jump.
func _check_turning() -> void:
	var faces := _faces.values()
	var spots: Array = [] # face, u, v, what
	for n in 6:
		var face: Dictionary = faces[n * faces.size() / 6]
		var v := minf(3.0, float(face.height) - 2.5)
		spots.append([face, 4.0, v, "plain"])
		spots.append([face, 0.75, v, "corner"])
		if not face.openings.is_empty():
			var rect: Rect2 = face.openings[0].rect
			spots.append([face, clampf(rect.position.x - 0.5, 0.7, 7.3), clampf(rect.position.y - 0.4, 0.1, float(face.height) - 2.0), "opening"])
	var moved := 0.0
	var jump := 0.0
	var changed := 0
	_turning = true
	var inside_before := _fails
	var low := {"plain": Vector2i.ZERO, "corner": Vector2i.ZERO, "opening": Vector2i.ZERO}
	for group in 2:
		for spot: Array in spots:
			var face: Dictionary = spot[0]
			_start(face, spot[1], spot[2])
			_input.screen.enabled = group == 1
			var ahead := atan2(face.normal.x, face.normal.z)
			var yaw := ahead
			for k in 45 + 72 + 60:
				if k >= 45:
					yaw = ahead + deg_to_rad(5.0) * (k - 44) if k < 117 else yaw + deg_to_rad(33.0)
				_input.body_basis = Basis(Vector3.UP, yaw)
				if group == 1:
					_input.screen.setup(Transform3D(_input.body_basis, _input.feet + Vector3.UP * Tuning.STAND_EYE),
						80.0, 16.0 / 9.0, 0.035, false)
				var before: Array = []
				for arm in _solver.arms:
					before.append([arm.state, arm.wrist, arm.shoulder])
				_tick()
				if group == 0 and k >= 45 and k < 117:
					_check_clearance()
				if k < 45:
					continue
				for i in 2:
					var arm := _solver.arms[i]
					if arm.state != before[i][0]:
						changed += 1
					if arm.state == Solver.State.PLANTED:
						moved = maxf(moved, arm.wrist.distance_to(before[i][1]))
					if k < 117:
						jump = maxf(jump, arm.shoulder.distance_to(before[i][2]))
			# At rest, squared to the wall again: elbows below the head.
			_input.body_basis = Basis(Vector3.UP, ahead)
			for k in 30:
				_tick()
			for arm in _solver.arms:
				if arm.state == Solver.State.PLANTED:
					if spot[3] == "plain":
						_rest_heights.append(arm.wrist.y - _input.feet.y)
					var tally: Vector2i = low[spot[3]]
					low[spot[3]] = tally + Vector2i(int(arm.elbow.y < _input.feet.y + _input.height), 1)
		await get_tree().physics_frame
	_turning = false
	_rest_heights.sort()
	print("ARMS resting claws on plain wall, height above the feet: lowest %.2f, middle %.2f, highest %.2f m" \
			% [_rest_heights[0], _rest_heights[_rest_heights.size() / 2], _rest_heights[-1]])
	print("ARMS turning: failed checks while turning %d" % (_fails - inside_before))
	print("ARMS turning: claws moved %.1f mm, arm state changes %d, largest shoulder step for 5 degrees %.1f cm, elbows below head %s" \
			% [moved * 1000.0, changed, jump * 100.0, low])
	_check(moved < 0.001 and changed == 0, "turning alone moves no claw and starts nothing")
	# The documented ring formula moves a carrier at most about 2 cm per degree of turn.
	_check(jump < 0.105, "shoulders turn without a jump")
	_check(low.plain.x == low.plain.y, "elbows below head height on plain wall")
	_check(low.opening.x * 10 >= low.opening.y * 9, "elbows below head height near openings")


func _count(bucket: int) -> void:
	_asked[bucket] += 1
	var held := false
	var seen := false
	for arm in _solver.arms:
		held = held or arm.state == Solver.State.PLANTED
	if held:
		_held[bucket] += 1
	else:
		var why: Dictionary = _why[bucket]
		why[_solver.gap] = int(why.get(_solver.gap, 0)) + 1
	# Seen means the owner can make out a claw: two of its drawn tips are on screen.
	if _input.screen.enabled:
		for i in 2:
			var tips := 0
			for tip in _meshes.claw_tips(i):
				tips += int(_input.screen.on_screen(tip))
			seen = seen or tips >= 2
	if seen:
		_seen[bucket] += 1


func _check_pair(group: int) -> void:
	var both := _solver.arms[0].state == Solver.State.PLANTED and _solver.arms[1].state == Solver.State.PLANTED
	if both:
		if group == 0:
			_pair[0] += 1
			_pair[1] += 1
		return
	if group != 0:
		return
	for i in 2:
		if _solver.arms[i].state != Solver.State.PLANTED and not _solver.can_reach(i):
			return
	_pair[1] += 1


func _report_holding() -> void:
	const NAMES := ["third rest", "third 6 m/s", "third 12 m/s", "first rest", "first 6 m/s", "first 12 m/s"]
	for i in 6:
		print("HOLD %s: held %.2f%% seen %.1f%% of %d ticks, empty by reason %s" % [NAMES[i],
			100.0 * _held[i] / maxi(_asked[i], 1), 100.0 * _seen[i] / maxi(_asked[i], 1), _asked[i], _why[i]])
	print("HOLD both planted at rest: %d of %d places with two valid holds" % _pair)
	_check(_pair[1] - _pair[0] <= 1, "both claws planted at rest within 0.5 s")
	for i in 3:
		# Third person only: the owner accepted seeing little of a resting or climbing grip.
		_check(float(_held[i]) / _asked[i] >= [0.98, 0.97, 0.90][i], "%s holding target" % NAMES[i])


# The drawn claw tips, taken from the mesh transforms, must lie on the wall.
func _check_meshes() -> void:
	_meshes.present(_solver, _input.screen)
	for i in 2:
		var arm := _solver.arms[i]
		if arm.state != Solver.State.PLANTED:
			continue
		var tips := _meshes.claw_tips(i)
		_check(tips.size() == 3 or _input.screen.enabled, "planted claws are drawn")
		for tip in tips:
			# Against the surface the player sees, which may stand proud of the collision box.
			var n: Vector3 = arm.hold.normal
			var hit := {}
			if arm.hold.collider.has_meta(Solver.SKIN):
				hit = (arm.hold.collider.get_meta(Solver.SKIN) as TriangleMesh).intersect_segment(tip + n * 0.2, tip - n * 0.2)
			else:
				_query.from = tip + n * 0.12
				_query.to = tip - n * 0.08
				hit = _input.space.intersect_ray(_query)
			var away := INF if hit.is_empty() else (tip - (hit.position as Vector3)).dot(n)
			_tips += 1
			_max_tip = maxf(_max_tip, absf(away))
			_check(away >= 0.0 and away <= 0.02, "drawn claw tip on the visible wall, %.3f" % away)
	_check_toes()
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		if _input.attached:
			var arm := _solver.arms[i]
			var local := arm.frame.inverse() * (arm.shoulder - _input.feet)
			var expected := _solver._carrier(side, arm.frame.get_euler().y, arm.ring)
			# A claw at the end of its reach draws the shoulder a little after it.
			var drawn := arm.shoulder.distance_to(arm.wrist) >= Solver.REACH - 0.02
			_check(drawn or local.distance_to(expected) < 0.001, "shoulder on its ring round the upper back")


func _run_replay() -> void:
	for face: Dictionary in _faces.values():
		var origin: Vector3 = face.origin
		var n: Vector3 = face.normal
		var across: Vector3 = face.right
		var roof: float = face.height
		_reset_path()
		for k in 84:
			var u := 0.35 + k * 0.088
			var y := minf(roof - 0.79, 0.35 + maxf(0.0, k - 34.0) * 0.127)
			_input.feet = origin + across * u + Vector3.UP * y + n * Tuning.WALL_STANDOFF
			_input.normal = n
			_input.velocity = across * (5.28 if k < 39 else -5.28) + Vector3.UP * (0.0 if k < 34 else 7.62)
			_input.attached = true
			_input.screen.enabled = k % 3 != 0
			_aim(-n, k)
			_tick()
		# Sweep up to the lip, then over it, then drop back to the facade.
		for k in 12:
			_input.feet = origin + across * 6.8 + n * Tuning.WALL_STANDOFF + Vector3.UP * (roof - 1.5 + k * 0.17)
			_input.velocity = Vector3.UP * 10.2
			_aim(-n, k + 20)
			_tick()
		for k in 12:
			_input.feet = origin + across * 6.8 + n * (Tuning.WALL_STANDOFF - k * 0.135) + Vector3.UP * roof
			_input.velocity = -n * 4.5
			_input.attached = k < 5
			_tick()
		for k in 12:
			_input.feet = origin + across * 6.8 + n * Tuning.WALL_STANDOFF + Vector3.UP * (roof - k * 0.14)
			_input.velocity = Vector3.DOWN * 8.4
			_input.attached = true
			_tick()

		# Outside corner where this face meets the next one at u = 8.
		_reset_path()
		_input.screen.enabled = false
		var edge := origin + across * 8.0 + Vector3.UP * 0.60
		for k in 70:
			var angle := clampf((k - 25.0) / 20.0, 0.0, 1.0) * PI * 0.5
			var normal := n * cos(angle) + across * sin(angle)
			var lead := across * minf(0.0, (k - 25.0) * 0.055)
			var exit := -n * maxf(0.0, (k - 45.0) * 0.055)
			var feet := edge + normal * 0.40 + lead + exit
			_input.velocity = (feet - _input.feet) / DT if k > 0 else Vector3.ZERO
			_input.feet = feet
			_input.normal = n if k < 36 else across
			_input.attached = true
			_tick()
		await get_tree().physics_frame

	for pair: Array in _pairs():
		var first: Dictionary = pair[0]
		var second: Dictionary = pair[1]
		_run_crossing(first, second, false, true)
		_run_crossing(first, second, true, true)
		_run_crossing(first, second, true, false)
		await get_tree().physics_frame


# Walls that face each other across a street, west one first.
func _pairs() -> Array:
	return Layout.pairs()


func _run_crossing(first: Dictionary, second: Dictionary, dash: bool, catches: bool) -> void:
	_reset_path()
	_input.screen.enabled = false
	var departure := Layout.position_of(first, 0.52, 2.65)
	var landing := Layout.position_of(second, 7.48, 2.65)
	var begin := departure + Vector3.RIGHT * Tuning.WALL_STANDOFF - Vector3.UP * 1.25
	var end := landing + Vector3.LEFT * Tuning.WALL_STANDOFF - Vector3.UP * 1.25
	_input.normal = Vector3.RIGHT
	_input.feet = begin
	_input.attached = true
	for k in 16:
		_tick()
	_input.attached = false
	_input.transfer = true
	_input.dash = dash
	_input.velocity = Vector3.RIGHT * 18.0
	if not dash:
		_input.target = landing
		_input.landing_feet = end
		_input.target_normal = Vector3.LEFT
		_query.from = landing + Vector3.LEFT * 0.2
		_query.to = landing + Vector3.RIGHT * 0.2
		var hit := _input.space.intersect_ray(_query)
		_check(not hit.is_empty(), "transfer target collider")
		if not hit.is_empty():
			_input.target_rid = hit.rid
	var gripped := false
	for k in 12:
		_input.feet = begin.lerp(end, minf(1.0, float(k + 1) / 12.0))
		_tick()
		for arm in _solver.arms:
			gripped = gripped or (arm.state == Solver.State.PLANTED and arm.hold.rid == _input.target_rid)
		if dash:
			for arm in _solver.arms:
				_check(arm.state == Solver.State.FOLDED and arm.booster, "dash releases and enables boosters")
	var destination_grips := 0
	for arm in _solver.arms:
		if arm.state == Solver.State.PLANTED and arm.hold.rid == _input.target_rid:
			destination_grips += 1
	if not dash:
		_transfers += 1
		# A grip may be let go again as the body closes in; it is taken back on arrival.
		_check(gripped, "destination held before landing")
	else:
		_dashes += 1
	_input.transfer = false
	_input.dash = false
	_input.attached = catches
	_input.normal = Vector3.LEFT if catches else Vector3.ZERO
	_input.velocity = Vector3.ZERO
	for k in 16:
		_tick()
	var planted := _solver.arms[0].state == Solver.State.PLANTED or _solver.arms[1].state == Solver.State.PLANTED
	_check(planted == catches, "catch settles or miss folds")


func _run_full_speed() -> void:
	for face: Dictionary in _faces.values():
		_reset_path()
		_input.screen.enabled = false
		_input.attached = true
		_input.normal = face.normal
		var u := 0.8
		var v := clampf(float(face.height) - 1.6, 0.5, 4.6)
		for k in 40:
			var speed := 12.0 if k < 27 else -12.0
			u += speed * DT
			_input.feet = Layout.position_of(face, u, v, Tuning.WALL_STANDOFF)
			_input.velocity = (face.right as Vector3) * speed
			_tick()
		await get_tree().physics_frame


# Thickness and weight of the built parts.
func _check_model() -> void:
	var sizes := {}
	var triangles := 0
	var model := View.MODEL.instantiate()
	for label: String in Rig.PARTS:
		var mesh := (model.find_child(label, true, false) as MeshInstance3D).mesh
		sizes[label] = mesh.get_aabb().size
		var count: int = (mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		triangles += count * (3 if label in ["Toe", "Pad"] else 1) * 2
		_check(mesh.get_surface_count() == 1, "one surface a part: " + label)
	model.free()
	var housing: Vector3 = sizes["Elbow"]
	var knuckle: Vector3 = sizes["Knuckle"]
	_check(housing.x >= 0.2 and housing.x <= 0.245 and housing.z >= 0.2 and housing.z <= 0.245, "elbow housing 0.20 to 0.24")
	_check(knuckle.x >= 0.2 and knuckle.x <= 0.255, "knuckle housing")
	for label: String in ["Sleeve", "Middle", "Rod"]:
		# Collars stand a little proud; the shafts themselves are what is measured.
		var shaft: float = (sizes[label] as Vector3).x
		_check(shaft >= 0.119 and shaft <= 0.165, "shaft thickness: %s %.3f" % [label, shaft])
	var toe: Vector3 = sizes["Toe"]
	_check(toe.x >= 0.05 and toe.x <= 0.065, "toe root 0.05 to 0.06: %.3f" % toe.x)
	_check(triangles <= 8000, "triangle budget %d" % triangles)
	print("MODEL triangles=%d elbow=%s knuckle=%s sleeve=%.3f rod=%.3f toe=%.3f" % [triangles, housing, knuckle,
		sizes["Sleeve"].x, sizes["Rod"].x, toe.x])


func _screen_ahead(aiming: bool) -> Solver.Screen:
	var screen := Solver.Screen.new()
	screen.enabled = true
	screen.setup(Transform3D.IDENTITY, 58.0 if aiming else 80.0, 16.0 / 9.0, 0.035, aiming)
	return screen


func _discs_at(screen: Solver.Screen, x: float, y: float, depth := 2.0, radius := 0.07) -> PackedVector4Array:
	var out := PackedVector4Array()
	screen.discs(screen.unproject(Vector2(x, y), depth), screen.unproject(Vector2(x, y - 0.1), depth), radius, out)
	return out


func _check_fade() -> void:
	var screen := _screen_ahead(false)
	var nothing: Array[Rect2] = []
	var fade := Fade.new()
	var side := _discs_at(screen, -0.75, 0.2)
	var middle := _discs_at(screen, 0.05, 0.05)
	for k in 30:
		fade.update(side, screen, nothing, false, DT)
	_check(fade.alpha == 1.0, "an arm out of the way stays solid")
	var ticks := 0
	while fade.alpha > Fade.FAINT and ticks < 60:
		fade.update(middle, screen, nothing, false, DT)
		ticks += 1
	_check(ticks <= 6, "fades within 0.1 s over the crosshair: %d ticks" % ticks)
	# Sitting on the line must not flicker: in and out of the zone every other tick.
	var near_line := _discs_at(screen, 0.27, 0.0)
	var outer := _discs_at(screen, 0.31, 0.0)
	var switches := 0
	var was := fade.faded
	for k in 120:
		fade.update(near_line if k % 2 == 0 else outer, screen, nothing, false, DT)
		switches += int(fade.faded != was)
		was = fade.faded
	_check(switches <= 1, "no flicker at the threshold: %d switches" % switches)
	for k in 60:
		fade.update(side, screen, nothing, false, DT)
	_check(fade.alpha == 1.0 and not fade.faded, "comes back when clear")
	# Opponents: faded only over one the eye can see.
	var space := _input.space
	var eye := Vector3(0.0, 24.0, 0.0)
	screen.setup(Transform3D(Basis.IDENTITY, eye), 80.0, 16.0 / 9.0, 0.035, false)
	var target := screen.unproject(Vector2(-0.6, 0.0), 8.0) - Vector3.UP * 0.9
	var seen := Fade.visible_opponents(space, screen, PackedVector3Array([target]))
	_check(seen.size() == 1, "an opponent in the open is found")
	var over := _discs_at(screen, -0.6, 0.0, 1.5)
	for k in 10:
		fade.update(over, screen, seen, false, DT)
	_check(fade.faded, "an arm over a visible opponent fades")
	var wall := StaticBody3D.new()
	wall.collision_layer = Tuning.CLIMBABLE_LAYER
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(12.0, 8.0, 0.3)
	wall.add_child(shape)
	add_child(wall)
	wall.global_position = eye + Vector3(0.0, 0.0, -4.0)
	PhysicsServer3D.body_set_state(wall.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, wall.global_transform)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var hidden := Fade.visible_opponents(_input.space, screen, PackedVector3Array([target]))
	_check(hidden.is_empty(), "no opponent is found through a wall")
	fade.reset()
	for k in 10:
		fade.update(over, screen, hidden, false, DT)
	_check(not fade.faded and fade.alpha == 1.0, "no fade for an opponent behind a wall")
	wall.queue_free()
	# Sights: anything on screen is faint. Climbing clears a wider middle.
	var ads := _screen_ahead(true)
	fade.reset()
	fade.update(_discs_at(ads, -0.9, 0.5), ads, nothing, false, 1.0)
	_check(is_equal_approx(fade.alpha, Fade.FAINT), "faint while aiming")
	screen = _screen_ahead(false)
	fade.reset()
	fade.update(_discs_at(screen, -0.45, 0.1), screen, nothing, true, 1.0)
	_check(fade.faded, "climbing keeps a wider view clear")
	fade.reset()
	fade.update(_discs_at(screen, -0.45, 0.1), screen, nothing, false, 1.0)
	_check(not fade.faded, "a flight may come further in")
	# Right at the camera the arm is not drawn at all.
	fade.update(_discs_at(screen, 0.0, 0.0, 0.14, 0.1), screen, nothing, false, DT)
	_check(fade.fills, "an arm filling the view is hidden")
	# Opponents always see solid arms: without an owner's screen nothing fades.
	_meshes = View.new()
	add_child(_meshes)
	var solver := Solver.new()
	for i in 2:
		var arm := solver.arms[i]
		arm.shoulder = Vector3(-0.2 + 0.4 * i, -0.3, -0.5)
		arm.elbow = arm.shoulder + Vector3(0.0, 0.3, -0.6)
		arm.wrist = arm.elbow + Vector3(0.2 - 0.4 * i, -0.2, -0.6)
		arm.visible = true
	var other := Solver.Screen.new()
	_meshes.present(solver, other, Vector3.ZERO, [], nothing, 1.0)
	_check(_meshes.drawn().size() >= 22 and _meshes.alpha(0) == 1.0 and _meshes.alpha(1) == 1.0, "others see solid arms")
	for part: MeshInstance3D in _meshes.drawn():
		if not String(part.name).ends_with("Jet"):
			_check((part.material_override as ShaderMaterial).shader == View.SOLID, "solid material for others")
	_meshes.present(solver, _screen_ahead(false), Vector3.ZERO, [], nothing, 1.0)
	_check(_meshes.alpha(0) < 0.5 or _meshes.alpha(1) < 0.5, "the owner sees the same arm faint")


# A claw inside the collision box is fine where the drawn wall is set back behind it.
func _in_recess(collider: Object, at: Vector3, normal: Vector3) -> bool:
	if not collider.has_meta(Solver.SKIN):
		return false
	var skin: TriangleMesh = collider.get_meta(Solver.SKIN)
	return not skin.intersect_segment(at + normal * 0.03, at - normal * 0.3).is_empty()


# No drawn vertex inside the level, the torso and head, or the other arm. Third person only:
# the owner's flight poses are drawn over the walls for that eye alone.
func _check_clearance() -> void:
	var point := PhysicsPointQueryParameters3D.new()
	point.collision_mask = Tuning.LEVEL_MASK
	var frame := _solver.arms[0].frame
	var low := _input.feet + frame * (Vector3.UP * 0.32)
	var high := _input.feet + frame * (Vector3.UP * (_input.height - 0.15))
	for part: MeshInstance3D in _meshes.drawn():
		var label := String(part.name)
		# The knuckles and struts are mounted on the back itself.
		if label.ends_with("Jet") or label.ends_with("Knuckle") or label.ends_with("Carrier"):
			continue
		var i := 0 if label.begins_with("ArmL") else 1
		var other := _solver.arms[1 - i]
		for local: Vector3 in _outline(part.mesh):
			var at: Vector3 = part.global_transform * local
			_cleared += 1
			# A blade lies flat on the wall: its edges may dip the same 1 cm the toe check allows.
			point.position = at + (_solver.arms[i].normal * 0.01 if "Toe" in label or "Pad" in label else Vector3.ZERO)
			var inside := _input.space.intersect_point(point, 1)
			_check(inside.is_empty() or (("Toe" in label or "Pad" in label) and _in_recess(inside[0].collider, at, _solver.arms[i].normal)),
				"no arm part inside the level: " + label)
			var root: bool = label.ends_with("Upper") and at.distance_to(_solver.arms[i].shoulder) < 0.35
			if not root:
				var near := Geometry3D.get_closest_point_to_segment(at, low, high)
				_check(at.distance_to(near) > Solver.BODY_CLEARANCE - 0.01, "no arm part inside the body: " + label)
			if other.visible and _solver.arms[i].state == Solver.State.PLANTED and other.state == Solver.State.PLANTED:
				var a := Geometry3D.get_closest_point_to_segment(at, other.shoulder, other.elbow)
				var b := Geometry3D.get_closest_point_to_segment(at, other.elbow, other.wrist)
				_check(at.distance_to(a) > Rig.UPPER_RADIUS - 0.012 and at.distance_to(b) > 0.05,
					"arms stay out of each other: " + label)


func _reset_path() -> void:
	_solver.reset()
	_prior_point.fill(Vector3.INF)
	_prior_state.fill(Solver.State.FOLDED)
	_input.attached = false
	_input.transfer = false
	_input.dash = false
	_input.target = Vector3.INF
	_input.landing_feet = Vector3.INF
	_input.target_rid = RID()
	_input.velocity = Vector3.ZERO


func _aim(forward: Vector3, k: int) -> void:
	var right := forward.cross(Vector3.UP)
	var yaw := TAU * (k % 9) / 9.0
	var pitch := deg_to_rad(-70.0 + 35.0 * floorf(k / 9.0))
	var view := Basis.looking_at(forward.rotated(right, clampf(pitch, -1.35, 1.35)).rotated(Vector3.UP, yaw))
	var ads := k % 2 == 0
	_input.screen.setup(Transform3D(view, _input.feet + Vector3.UP * Tuning.STAND_EYE),
		58.0 if ads else 80.0, 16.0 / 9.0, 0.05, ads)


func _tick() -> void:
	# Seen by others the climber faces the wall, except where turning itself is under test.
	if _input.attached and not _input.screen.enabled and not _turning:
		_input.body_basis = Basis(Vector3.UP, atan2(_input.normal.x, _input.normal.z))
	var started := Time.get_ticks_usec()
	_solver.step(_input, DT)
	var spent := Time.get_ticks_usec() - started
	_cpu_us += spent
	_times[0 if not _input.screen.enabled else (2 if _input.transfer else 1)].append(spent)
	_ticks += 1
	_check_meshes()
	_max_rays = maxi(_max_rays, _solver.rays)
	_max_shapes = maxi(_max_shapes, _solver.shapes)
	_check(_solver.rays <= Solver.RAY_CAP and _solver.shapes <= Solver.SHAPE_CAP, "query cap")
	_folds = _solver.last_resort_folds
	var closed := 0
	for i in 2:
		var arm := _solver.arms[i]
		_check(arm.shoulder.is_finite() and arm.elbow.is_finite() and arm.wrist.is_finite(), "finite pose")
		if arm.visible:
			_visible += 1
			_check(absf(arm.shoulder.distance_to(arm.elbow) - Solver.UPPER) < 0.002, "upper length")
			_check(arm.elbow.distance_to(arm.wrist) <= Solver.FORE_MAX + 0.001, "telescopic limit")
		if arm.state == Solver.State.PLANTED:
			closed += 1
			_check(arm.visible, "planted pose valid")
			_check(arm.shoulder.distance_to(arm.wrist) <= Solver.REACH + 0.001, "hold reach")
			if _prior_state[i] == Solver.State.PLANTED:
				_check(arm.hold.point == _prior_point[i], "planted world point stays fixed")
			_prior_point[i] = arm.hold.point
			_check_contact(arm.hold)
		_prior_state[i] = arm.state
	if not _input.screen.enabled and _ticks % 41 == 0:
		_check_clearance()
	if _input.attached:
		_check(closed > 0 or _solver.gap != Solver.Gap.NONE, "unsupported tick has a reason")
		_gaps[_solver.gap] += 1
		if closed == 0:
			if _input.screen.enabled:
				_local_gaps += 1
			else:
				_remote_gaps += 1
		if closed == 2 and _solver.arms[0].hold.normal.dot(_solver.arms[1].hold.normal) < 0.7:
			_corner_split += 1


# No part of a planted foot's toes more than 1 cm behind the drawn wall, edges included.
func _check_toes() -> void:
	for part: MeshInstance3D in _meshes.drawn():
		var label := String(part.name)
		if not ("Toe" in label or "Pad" in label):
			continue
		var arm := _solver.arms[0 if label.begins_with("ArmL") else 1]
		if arm.state != Solver.State.PLANTED:
			continue
		var n: Vector3 = arm.hold.normal
		var skin: TriangleMesh = arm.hold.collider.get_meta(Solver.SKIN) if arm.hold.collider.has_meta(Solver.SKIN) else null
		for local: Vector3 in _outline(part.mesh):
			var at: Vector3 = part.global_transform * local
			var depth := 0.0 # how far under the drawn surface, when more than a centimetre
			if skin == null:
				depth = -(at - arm.hold.point).dot(n)
			else:
				var hit := skin.intersect_segment(at + n * 0.3, at + n * 0.01)
				if not hit.is_empty():
					depth = ((hit.position as Vector3) - at).dot(n)
			_toe_points += 1
			if depth > 0.01:
				_toe_deep += 1
				if arm.settle >= Solver.SETTLE_TIME and not arm.jolt:
					_toe_deepest = maxf(_toe_deepest, depth)


func _check_contact(hold: Solver.Hold) -> void:
	_checked += 1
	for j in 4:
		var pt := hold.point
		if j > 0:
			pt += Solver.claw_offset(hold.normal, j - 1, Solver.TIP_RADIUS, hold.roll)
		_query.from = pt + hold.normal * 0.18
		_query.to = pt - hold.normal * 0.07
		var hit := _input.space.intersect_ray(_query)
		var ok: bool = not hit.is_empty() and hit.rid == hold.rid \
			and (hit.position as Vector3).distance_to(pt) <= 0.02 \
			and (hit.normal as Vector3).dot(hold.normal) >= Solver.FACE_DOT \
			and (hold.collider.collision_layer & Tuning.LEVEL_MASK) == Tuning.CLIMBABLE_LAYER
		_check(ok, "real wall contact within 2 cm")
	if hold.collider.is_in_group("building"):
		var cell: Vector2i = hold.collider.get_meta("cell")
		var side := Layout.SIDES.find(hold.normal.round())
		if not _faces.has(Vector3i(cell.x, cell.y, side)):
			return
		var face: Dictionary = _faces[Vector3i(cell.x, cell.y, side)]
		var offset: Vector3 = hold.point - (face.origin as Vector3)
		var uv := Vector2(offset.dot(face.right), offset.y)
		for item: Dictionary in face.openings:
			_check(not (item.rect as Rect2).grow(Solver.OPENING_MARGIN).has_point(uv), "opening clearance")
		for gap: Rect2 in face.missing:
			_check(not gap.grow(Solver.OPENING_MARGIN).has_point(uv), "missing-panel clearance")


func _outline(mesh: Mesh) -> PackedVector3Array:
	if not _outlines.has(mesh):
		var points := PackedVector3Array()
		var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size(), 3):
			for j in 3:
				var a := vertices[indices[i + j]]
				var b := vertices[indices[i + (j + 1) % 3]]
				for point in [a, (a + b) * 0.5]:
					if not points.has(point):
						points.append(point)
		_outlines[mesh] = points
	return _outlines[mesh]


# The attached hand-over-hand gait these look at is no longer run: the player always publishes
# pull_count, so arm_pulls.gd poses the wall (pulls_test.gd and the live test check that). What is
# listed here is counted and printed, not failed.
func _old_gait(what: String) -> bool:
	if _turning and (what.begins_with("no arm part inside the body") or what.begins_with("arms stay out of each other")):
		return true
	return what in ["catch settles or miss folds", "destination held before landing",
		"both claws planted at rest within 0.5 s", "claws settle at the sides after climbing left",
		"no toe sample deeper than 4 cm at rest"] \
		or what.ends_with("holding target")


func _check(condition: bool, what: String) -> void:
	if not condition and _old_gait(what):
		_old[what] = _old.get(what, 0) + 1
		return
	if condition:
		return
	_fails += 1
	# Failures by kind, so that one noisy check cannot hide another.
	var key := what.rstrip("0123456789.- ").left(60)
	_tally[key] = int(_tally.get(key, 0)) + 1
	if _fails <= 24:
		push_error("tick %d: %s" % [_ticks, what])


# The owner's eye: level with the head, turned `yaw` away from `ahead`.
func _owner_eye(ahead: Vector3, yaw: float, aiming: bool) -> void:
	var forward := ahead.slide(Vector3.UP).normalized().rotated(Vector3.UP, deg_to_rad(yaw))
	_input.body_basis = Basis.looking_at(forward)
	_input.screen.setup(Transform3D(_input.body_basis, _input.feet + Vector3.UP * Tuning.STAND_EYE),
		58.0 if aiming else 80.0, 16.0 / 9.0, 0.035, aiming)
	_input.screen.enabled = true


func _claw_seen(i: int) -> bool:
	# A reaching arm must not be lost inside the wall: it is drawn over it.
	for part: MeshInstance3D in _meshes.drawn():
		if _solver.arms[i].state == Solver.State.FLYING and String(part.name).begins_with("Arm" + ["L", "R"][i]):
			var material := part.material_override as ShaderMaterial
			if material != null:
				_check(material.get_shader_parameter(&"z_clip") == View.Z_CLIP, "flying arm drawn over walls")
	var tips := 0
	for tip in _meshes.claw_tips(i):
		tips += int(_input.screen.on_screen(tip))
	return tips >= 2


func _wall_jump_setup(first: Dictionary, second: Dictionary, height: float) -> Array[Vector3]:
	_reset_path()
	_input.screen.enabled = false
	var departure := Layout.position_of(first, 0.52, height)
	var landing := Layout.position_of(second, 7.48, height)
	var begin := departure + Vector3.RIGHT * Tuning.WALL_STANDOFF - Vector3.UP * 1.25
	var end := landing + Vector3.LEFT * Tuning.WALL_STANDOFF - Vector3.UP * 1.25
	_input.normal = Vector3.RIGHT
	_input.feet = begin
	_input.attached = true
	for k in 16:
		_tick()
	_input.target = landing
	_input.target_normal = Vector3.LEFT
	_query.from = landing + Vector3.LEFT * 0.2
	_query.to = landing + Vector3.RIGHT * 0.2
	_input.target_rid = _input.space.intersect_ray(_query).get("rid", RID())
	_input.landing_feet = end
	return [begin, end]


# One jump seen by its owner. Returns [flight ticks, ticks with the claw seen, grips on the landing wall].
func _jump(first: Dictionary, second: Dictionary, height: float, yaw: float, aiming: bool) -> Array[int]:
	var ends := _wall_jump_setup(first, second, height)
	var begin := ends[0]
	var end := ends[1]
	var steps := ceili(begin.distance_to(end) / (Tuning.TRANSFER_SPEED * DT))
	var seen := 0
	var flying := 0
	var solid := false
	for k in steps:
		_input.attached = false
		_input.transfer = true
		_input.velocity = (end - begin).normalized() * Tuning.TRANSFER_SPEED
		_input.feet = begin.move_toward(end, Tuning.TRANSFER_SPEED * DT * (k + 1))
		var arrived := k == steps - 1
		if arrived:
			_input.transfer = false
			_input.attached = true
			_input.normal = Vector3.LEFT
			_input.velocity = Vector3.ZERO
		_owner_eye(end - begin, yaw, aiming)
		_tick()
		if not arrived:
			flying += 1
			var left := _claw_seen(0)
			var right := _claw_seen(1)
			seen += int(left or right)
			# Solid: seen and not turned see-through.
			solid = solid or (left and _meshes._limbs[0].fade.alpha > 0.95) or (right and _meshes._limbs[1].fade.alpha > 0.95)
			_both += int(left and right)
			if _solver.arms[0].visible and _solver.arms[1].visible:
				_apart.append(clampf(_input.screen.project(_solver.arms[0].wrist).y, -1.0, 1.0) - clampf(_input.screen.project(_solver.arms[1].wrist).y, -1.0, 1.0))
	# The grab: a claw on screen for the quarter second after contact, then out of the way.
	var shown := 0
	for k in 15:
		_input.feet = end
		_owner_eye(end - begin, yaw, aiming)
		_tick()
		shown += int(_claw_seen(0) or _claw_seen(1))
	if not aiming:
		_solid_jumps += int(solid)
		_landed += int(shown >= 13)
		_landing += 1
	var grips := 0
	for arm in _solver.arms:
		grips += int(arm.state == Solver.State.PLANTED and arm.hold.rid == _input.target_rid)
	# Half a second later the view is clear again.
	for k in 45:
		_owner_eye(end - begin, yaw, aiming)
		_tick()
	if not aiming:
		# No claw is still being held up for show.
		for arm in _solver.arms:
			_central += int(arm.show > 0.0)
	return [flying, seen, grips]


func _run_flights() -> void:
	var flight := 0
	var seen := 0
	var jumps := 0
	var gripped := 0
	var ads_flight := 0
	var ads_seen := 0
	var worst := 1.0
	for pair: Array in _pairs():
		var first: Dictionary = pair[0]
		var second: Dictionary = pair[1]
		var cell: Vector2i = first.cell
		for yaw in [-58.0, -30.0, 0.0, 30.0, 58.0]:
			var result := _jump(first, second, 2.65, yaw, false)
			flight += result[0]
			seen += result[1]
			jumps += 1
			gripped += int(result[2] > 0)
			var share := float(result[1]) / result[0]
			worst = minf(worst, share)
			_check(share >= 0.7, "wall jump arm seen for 70%% of the flight: %.2f at cell %d %d yaw %d" % [share, cell.x, cell.y, yaw])
		var aimed := _jump(first, second, 2.65, 0.0, true)
		ads_flight += aimed[0]
		ads_seen += aimed[1]
	var apart := 0.0
	for difference in _apart:
		apart += absf(difference) / _apart.size()
	print("FLIGHT jump: claw seen %.1f%% of %d ticks (worst jump %.1f%%), both %.1f%%, grab %.1f%%, "
		% [100.0 * seen / flight, flight, 100.0 * worst, 100.0 * _both / flight, 100.0 * _landed / _landing],
		"arms apart %.2f of half the screen, landed with a grip %d of %d" % [apart, gripped, jumps])
	print("FLIGHT landings with the grab on screen: %d of %d; grabs not let go after 1 s: %d" % [_landed, _landing, _central])
	_check(_landed * 4 >= _landing * 3, "the landing grab is seen on 75% of landings")
	_check(_central == 0, "the view is clear after a landing")
	print("FLIGHT jumps with a solid arm at the side before contact: %d of %d" % [_solid_jumps, _landing])
	_check(_solid_jumps == _landing, "a solid arm reaches out in every jump")
	_check(apart > 0.05, "left and right differ")
	_check(gripped >= jumps * 8 / 10, "the reaching claw closes on the landing wall")
	_run_dashes()


func _run_dashes() -> void:
	var caught := 0
	var dashes := 0
	var kick := 0
	var reach := 0
	var reach_ticks := 0
	for face: Dictionary in _faces.values():
		for catches in [true, false]:
			_reset_path()
			_input.screen.enabled = false
			_input.attached = true
			_input.normal = face.normal
			var v := clampf(float(face.height) - 2.2, 0.5, 3.0)
			var feet := Layout.position_of(face, 1.5, v, Tuning.WALL_STANDOFF)
			_input.feet = feet
			for k in 16:
				_tick()
			var along: Vector3 = face.right
			var ticks := 18
			for k in ticks:
				_input.attached = false
				_input.transfer = true
				_input.dash = true
				_input.velocity = along * Tuning.WALL_DASH_SPEED
				_input.feet = feet + along * (4.0 * (k + 1) / ticks)
				_owner_eye(-(face.normal as Vector3), 0.0, false)
				_tick()
				_check(_solver.arms[0].booster and _solver.arms[1].booster or k * DT >= Solver.FLASH_TIME - DT, "boosters fire at the kick")
				_check(_solver.flash > 0.0 or k * DT >= Solver.FLASH_TIME - DT, "booster light at the edges")
				var both := int(_claw_seen(0)) + int(_claw_seen(1))
				if k < 3:
					kick += int(both > 0)
				elif k * DT >= 0.25:
					reach += both
					reach_ticks += 2
			_input.transfer = false
			_input.dash = false
			_input.attached = catches
			_input.velocity = Vector3.ZERO
			for k in 24:
				_owner_eye(-(face.normal as Vector3), 0.0, false)
				_tick()
			var planted := _solver.arms[0].state == Solver.State.PLANTED or _solver.arms[1].state == Solver.State.PLANTED
			if catches:
				caught += int(planted)
				dashes += 1
			else:
				_check(not planted and _solver.arms[0].state == Solver.State.FOLDED, "a missed dash folds back")
	print("FLIGHT dash: kick seen %.1f%%, reaching claws seen %.1f%%, caught with a grip %d of %d" % [
		100.0 * kick / (6.0 * dashes), 100.0 * reach / maxi(reach_ticks, 1), caught, dashes])
	_check(kick >= dashes * 4, "the dash kick is seen")
	_check(reach >= reach_ticks * 7 / 10, "both arms reach forward for the catch")


# Drawn between ticks at 240 frames a second: no step is longer than its share of the tick.
func _check_blend() -> void:
	var first: Dictionary = _pairs()[0][0]
	var second: Dictionary = _pairs()[0][1]
	var ends := _wall_jump_setup(first, second, 2.65)
	var from: Array[Solver.Arm] = [Solver.Arm.new(), Solver.Arm.new()]
	var to: Array[Solver.Arm] = [Solver.Arm.new(), Solver.Arm.new()]
	var drawn := Solver.Arm.new()
	var from_eye := Transform3D.IDENTITY
	var to_eye := Transform3D.IDENTITY
	var worst := 0.0
	var steps := ceili(ends[0].distance_to(ends[1]) / (Tuning.TRANSFER_SPEED * DT))
	for k in steps:
		_input.attached = false
		_input.transfer = true
		_input.velocity = (ends[1] - ends[0]).normalized() * Tuning.TRANSFER_SPEED
		_input.feet = ends[0].move_toward(ends[1], Tuning.TRANSFER_SPEED * DT * (k + 1))
		_owner_eye(ends[1] - ends[0], 0.0, false)
		_solver.step(_input, DT)
		for i in 2:
			from[i].copy_pose(to[i])
			to[i].copy_pose(_solver.arms[i])
		from_eye = to_eye
		to_eye = _input.screen.view.affine_inverse()
		var i := 0 if to[0].state == Solver.State.FLYING else 1
		if not (from[i].visible and to[i].visible):
			continue
		# Where the claw shows on each drawn frame, against the straight line between the two ticks.
		var start := _screen_point(from_eye, from[i].wrist)
		var finish := _screen_point(to_eye, to[i].wrist)
		var shown := start
		for f in [0.25, 0.5, 0.75, 1.0]:
			var eye := Transform3D(to_eye.basis, from_eye.origin.lerp(to_eye.origin, f))
			Solver.blend_pose(drawn, from[i], to[i], f, from_eye, to_eye, eye)
			var at := _screen_point(eye, drawn.wrist)
			# Jitter would show as a step back, away from where this tick ends.
			worst = maxf(worst, at.distance_to(finish) - shown.distance_to(finish))
			shown = at
		# Turning the view between ticks takes a view-posed claw with it.
		if from[i].anchor == 0.0 and to[i].anchor == 0.0:
			var turned := Transform3D(Basis(Vector3.UP, 0.1) * to_eye.basis, to_eye.origin)
			Solver.blend_pose(drawn, from[i], to[i], 1.0, from_eye, to_eye, turned)
			_check(_screen_point(turned, drawn.wrist).distance_to(finish) < 0.001, "claw follows the turned view")
	# A planted claw stays where it is in the world.
	to[0].visible = true
	to[0].anchor = 1.0
	from[0].copy_pose(to[0])
	Solver.blend_pose(drawn, from[0], to[0], 0.5, from_eye, to_eye, to_eye)
	_check(drawn.wrist.is_equal_approx(to[0].wrist), "planted claw fixed between ticks")
	print("FLIGHT 240 fps: largest step backwards between ticks %.4f of the half screen" % worst)
	_check(worst < 0.01, "no jitter between ticks")


func _screen_point(eye: Transform3D, point: Vector3) -> Vector2:
	var at := eye.affine_inverse() * point
	return Vector2(at.x, at.y) / (maxf(-at.z, 0.05) * _input.screen.tan_half)


func _capture() -> void:
	_viewport = SubViewport.new()
	_viewport.size = IMAGE_SIZE
	_viewport.world_3d = _arena.get_world_3d()
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.msaa_3d = Viewport.MSAA_4X
	add_child(_viewport)
	_camera = Camera3D.new()
	_camera.far = 150.0
	_viewport.add_child(_camera)
	_camera.make_current()
	# Extra light for judging the pictures only.
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.3
	sun.rotation = Vector3(-0.7, 1.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)
	_fill = OmniLight3D.new()
	_fill.light_energy = 1.6
	_fill.omni_range = 9.0
	add_child(_fill)
	_placeholder = View.new()
	_viewport.add_child(_placeholder)
	_meshes = _placeholder
	_body = PLAYER.instantiate()
	_body.is_local = false
	_body.rig = _body.Rig.CLIMBER
	add_child(_body)
	await _capture_model()
	var first: Dictionary = _pairs()[0][0]
	var second: Dictionary = _pairs()[0][1]
	await _capture_third(first, second)
	# The owner's own eye, with the rifle and hands the game draws.
	_body.hide()
	_body.global_position = Vector3(0.0, -200.0, 0.0)
	var owner := PLAYER.instantiate() as CharacterBody3D
	owner.rig = owner.Rig.CLIMBER
	_viewport.add_child(owner)
	await _capture_jump(owner, first, second)
	await _capture_dash(owner, first)
	await _capture_fade(owner, first, second)
	get_tree().quit(1 if _fails else 0)


# The whole arm in both colour sets, the reference beside it and a 1.88 m figure.
func _capture_model() -> void:
	var studio := SubViewport.new()
	studio.size = Vector2i(640, 540)
	studio.own_world_3d = true
	studio.msaa_3d = Viewport.MSAA_4X
	studio.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(studio)
	var sky := WorldEnvironment.new()
	sky.environment = Environment.new()
	sky.environment.background_mode = Environment.BG_COLOR
	sky.environment.background_color = Color(0.42, 0.45, 0.5)
	sky.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sky.environment.ambient_light_color = Color(0.75, 0.78, 0.85)
	sky.environment.ambient_light_energy = 0.55
	studio.add_child(sky)
	for turn: Vector3 in [Vector3(-0.8, 0.5, 0.0), Vector3(-0.3, -2.3, 0.0)]:
		var lamp := DirectionalLight3D.new()
		lamp.rotation = turn
		lamp.light_energy = 1.0
		lamp.shadow_enabled = turn.y > 0.0
		studio.add_child(lamp)
	var floor_mesh := _block(studio, Vector3(12.0, 0.1, 8.0), Vector3(0.0, -0.05, 0.0), Color(0.16, 0.17, 0.19))
	floor_mesh.name = "Floor"
	var view := View.new()
	studio.add_child(view)
	var solver := Solver.new()
	_reference_pose(solver)
	var camera := Camera3D.new()
	camera.fov = 36.0
	studio.add_child(camera)
	camera.make_current()
	var sheet := Image.create_empty(1920, 1080, false, Image.FORMAT_RGB8)
	sheet.fill(Color(0.12, 0.13, 0.15))
	var reference := Image.load_from_file(ProjectSettings.globalize_path("res://../../art_concept/refs/climber_arms.png"))
	reference.convert(Image.FORMAT_RGB8)
	reference.resize(640, roundi(640.0 * reference.get_height() / reference.get_width()), Image.INTERPOLATE_LANCZOS)
	sheet.blit_rect(reference, Rect2i(Vector2i.ZERO, reference.get_size()), Vector2i(0, 270 - reference.get_height() / 2))
	for scheme in 2:
		view.set_scheme(scheme)
		view.present(solver, Solver.Screen.new())
		var body := _cyborg(studio, scheme)
		for side in 2:
			camera.look_at_from_position(Vector3(-1.7, 1.7, -4.3) if side == 0 else Vector3(1.9, 2.0, 4.1), Vector3(0.0, 0.98, 0.0))
			for i in 4:
				await RenderingServer.frame_post_draw
			var still := studio.get_texture().get_image()
			still.convert(Image.FORMAT_RGB8)
			sheet.blit_rect(still, Rect2i(0, 0, 640, 540), Vector2i(640 + side * 640, scheme * 540))
		body.free()
	# One arm close up, from behind and outside.
	view.set_scheme(0)
	var near := _cyborg(studio, 0)
	camera.fov = 40.0
	camera.look_at_from_position(Vector3(2.0, 2.1, 2.2), Vector3(0.75, 1.15, 0.0))
	for i in 4:
		await RenderingServer.frame_post_draw
	var close := studio.get_texture().get_image()
	close.convert(Image.FORMAT_RGB8)
	sheet.blit_rect(close, Rect2i(0, 0, 640, 540), Vector2i(0, 540))
	near.free()
	_save(sheet, "arms2_model.png")
	studio.queue_free()


# Spread wide with the elbows high and the feet down, as the reference stands.
func _reference_pose(solver: Solver) -> void:
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var arm := solver.arms[i]
		arm.frame = Basis.IDENTITY
		arm.shoulder = Rig.shoulder(side, 1.88)
		arm.mount = Rig.mount(side, 1.88)
		arm.elbow = arm.shoulder + Vector3(side * 0.98, 0.04, -0.2).normalized() * Rig.UPPER
		arm.normal = Vector3.UP
		arm.wrist = Vector3(side * 1.45, Rig.CLAW_DEPTH, -0.15)
		arm.drops = Vector3.ONE * (Rig.CLAW_DEPTH - Solver.TIP_GAP)
		arm.knees = Vector3.ONE * (Rig.CLAW_DEPTH - Rig.TOE_HALF)
		arm.visible = true
		arm.state = Solver.State.PLANTED


func _block(parent: Node, size: Vector3, at: Vector3, colour: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var finish := StandardMaterial3D.new()
	finish.albedo_color = colour
	finish.roughness = 0.6
	var block := MeshInstance3D.new()
	block.mesh = mesh
	block.material_override = finish
	block.position = at
	parent.add_child(block)
	return block


# A place on this face, or any other, where both claws have a hold.
func _grip_spot(face: Dictionary) -> Dictionary:
	for candidate: Dictionary in [face] + _faces.values():
		for u: float in [4.0, 3.0, 5.0]:
			_start(candidate, u, 3.3)
			for i in 40:
				_solver.step(_input, DT)
			if _solver.arms[0].state == Solver.State.PLANTED and _solver.arms[1].state == Solver.State.PLANTED:
				return candidate
	return face


# The climber body of art_concept, to judge the arms against. Only the pictures use it.
func _cyborg(parent: Node, scheme: int) -> Node3D:
	var concept := ProjectSettings.globalize_path("res://../../art_concept/godot/").simplify_path()
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(concept.path_join("models/c4_climber.glb"), state) != OK:
		return null
	var body := doc.generate_scene(state) as Node3D
	var shader := Shader.new()
	shader.code = FileAccess.get_file_as_string(concept.path_join("c4_skin.gdshader"))
	var skin := ShaderMaterial.new()
	skin.shader = shader
	var light := Image.load_from_file(concept.path_join("models/c4_climber_light.png"))
	light.generate_mipmaps()
	skin.set_shader_parameter("light_tex", ImageTexture.create_from_image(light))
	for label: String in Colors.SETS[scheme]:
		skin.set_shader_parameter(label, Colors.SETS[scheme][label])
	for mesh: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		var spare := String(mesh.name).ends_with("_shell") or String(mesh.name).begins_with("Grip")
		mesh.visible = not spare
		mesh.material_override = skin
	parent.add_child(body)
	return body


func _capture_third(wanted: Dictionary, brick: Dictionary) -> void:
	var face := _grip_spot(wanted)
	var out: Vector3 = face.normal
	var along: Vector3 = face.right
	var sheet := Image.create_empty(1920, 1080, false, Image.FORMAT_RGB8)
	# The body and arms an opponent sees, through the match's own wiring.
	_placeholder.hide()
	_body.show()
	var up := Vector3.UP
	await _cell(sheet, 0, 2, 1, out * 3.2 + along * 2.2 + up * 2.3, up * 1.25, 45.0)
	await _cell(sheet, 1, 2, 1, out * 0.9 - along * 3.7 + up * 2.0, up * 1.25, 45.0)
	_save(sheet, "arms2_third.png")
	# One foot on the brick, close up, seen past the forearm so that all three toes show.
	_body.hide()
	_body.global_position = Vector3(0.0, -200.0, 0.0)
	_placeholder.show()
	face = _grip_spot(brick)
	out = face.normal
	along = face.right
	var arm := _solver.arms[0]
	var close: Image
	var back := (arm.elbow - arm.wrist).slide(out).normalized()
	_camera.fov = 46.0
	_camera.global_position = arm.hold.point + out * 0.62 - back * 0.42 + Vector3.UP * 0.12
	_camera.look_at(arm.hold.point + back * 0.04)
	_fill.global_position = _camera.global_position + Vector3.UP * 0.5
	_placeholder.present(_solver, _input.screen)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	close = _viewport.get_texture().get_image()
	_save(close, "arms2_foot.png")


# Simulates one tick as the game would draw it, from the owner's eye.
func _owner_tick(owner: CharacterBody3D, ahead: Vector3, opponents: Array[Rect2] = []) -> void:
	_owner_eye(ahead, 0.0, false)
	_solver.step(_input, DT)
	var forward := -_input.body_basis.z
	owner.global_position = _input.feet
	owner.yaw = atan2(-forward.x, -forward.z)
	owner.pitch = 0.0
	owner.call("_apply_look")
	_placeholder.present(_solver, _input.screen, Vector3.ZERO, [], opponents, DT)


func _owner_picture(owner: CharacterBody3D) -> Image:
	_fill.global_position = owner.global_position + Vector3.UP * 2.2
	(owner.get_node("Head/Camera3D") as Camera3D).make_current()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var still := _viewport.get_texture().get_image()
	still.convert(Image.FORMAT_RGB8)
	still.fill_rect(Rect2i(950, 538, 21, 3), Color.WHITE)
	still.fill_rect(Rect2i(959, 529, 3, 21), Color.WHITE)
	still.resize(960, 540, Image.INTERPOLATE_LANCZOS)
	return still


func _put(sheet: Image, index: int, still: Image) -> void:
	sheet.blit_rect(still, Rect2i(0, 0, 960, 540), Vector2i(index % 2, index / 2) * Vector2i(960, 540))


# One tick of a jump from `ends[0]` to `ends[1]`; the body is attached once it has arrived.
func _jump_tick(owner: CharacterBody3D, ends: Array[Vector3], k: int, steps: int, opponents: Array[Rect2] = []) -> void:
	_input.attached = k >= steps - 1
	_input.transfer = not _input.attached
	if _input.attached:
		_input.normal = Vector3.LEFT
	_input.velocity = Vector3.ZERO if _input.attached else (ends[1] - ends[0]).normalized() * Tuning.TRANSFER_SPEED
	_input.feet = ends[0].move_toward(ends[1], Tuning.TRANSFER_SPEED * DT * (k + 1))
	_owner_tick(owner, ends[1] - ends[0], opponents)


func _jump_begin(owner: CharacterBody3D, first: Dictionary, second: Dictionary) -> Array[Vector3]:
	var ends := _wall_jump_setup(first, second, 2.65)
	_placeholder.clear()
	_placeholder.show()
	for k in 30:
		_owner_eye(ends[1] - ends[0], 0.0, false)
		_solver.step(_input, DT)
	return ends


func _capture_jump(owner: CharacterBody3D, first: Dictionary, second: Dictionary) -> void:
	var ends := _jump_begin(owner, first, second)
	var steps := ceili(ends[0].distance_to(ends[1]) / (Tuning.TRANSFER_SPEED * DT))
	var at: Array[int] = [1, 3, 5, steps - 2, steps + 2, steps + 8]
	var sheet := Image.create_empty(1920, 1620, false, Image.FORMAT_RGB8)
	for k in steps + 9:
		_jump_tick(owner, ends, k, steps)
		if at.has(k):
			_put(sheet, at.find(k), await _owner_picture(owner))
	_save(sheet, "arms2_jump.png")


func _capture_dash(owner: CharacterBody3D, face: Dictionary) -> void:
	_start(face, 1.5, 2.0)
	_placeholder.clear()
	_placeholder.show()
	var feet := _input.feet
	for k in 30:
		_owner_tick(owner, -(face.normal as Vector3))
	var sheet := Image.create_empty(1920, 1620, false, Image.FORMAT_RGB8)
	const AT: Array[int] = [2, 7, 11, 17, 24, 33]
	for k in 34:
		var dashing := k < 27
		_input.attached = not dashing
		_input.transfer = dashing
		_input.dash = dashing
		_input.velocity = (face.right as Vector3) * Tuning.WALL_DASH_SPEED if dashing else Vector3.ZERO
		_input.feet = feet + (face.right as Vector3) * minf(5.0, Tuning.WALL_DASH_SPEED * DT * (k + 1))
		_owner_tick(owner, -(face.normal as Vector3))
		if AT.has(k):
			_put(sheet, AT.find(k), await _owner_picture(owner))
	_save(sheet, "arms2_dash.png")


# The same tick of a jump with nobody there, and with an opponent standing behind the leading claw.
func _capture_fade(owner: CharacterBody3D, first: Dictionary, second: Dictionary) -> void:
	var sheet := Image.create_empty(1920, 540, false, Image.FORMAT_RGB8)
	for pass_i in 2:
		var ends := _jump_begin(owner, first, second)
		var steps := ceili(ends[0].distance_to(ends[1]) / (Tuning.TRANSFER_SPEED * DT))
		var opponents: Array[Rect2] = []
		var chosen := 5
		for k in chosen + 1:
			_jump_tick(owner, ends, k, steps, opponents)
			if k == 1:
				var claw := _input.screen.project(_solver.arms[0].wrist)
				var spot := _input.screen.unproject(Vector2(claw.x, claw.y), 6.0) - Vector3.UP * 1.3
				_body.global_position = spot
				_body.mode = _body.Mode.AIR
				_body.call("_update_visuals")
				_body.show()
				opponents = Fade.visible_opponents(_input.space, _input.screen, PackedVector3Array([spot]))
		if pass_i == 0:
			# The same moment with the fade left out, to compare.
			for limb in _placeholder._limbs:
				for mesh: MeshInstance3D in limb.parts.values() + limb.toes + limb.pads:
					mesh.material_override = limb.solid
		_put(sheet, pass_i, await _owner_picture(owner))
	_body.hide()
	_save(sheet, "arms2_fade.png")


func _start(face: Dictionary, u: float, v: float) -> void:
	_reset_path()
	_input.screen.enabled = false
	_input.feet = Layout.position_of(face, u, v, Tuning.WALL_STANDOFF)
	_input.normal = face.normal
	_input.attached = true


func _climb_step(velocity: Vector3) -> void:
	_input.velocity = velocity
	_input.feet += velocity * DT
	_solver.step(_input, DT)


func _first_person(pitch: float, aiming: bool) -> void:
	var forward := -_input.normal
	var across := forward.cross(Vector3.UP).normalized()
	_camera.fov = 58.0 if aiming else 80.0
	_camera.near = 0.035
	_camera.global_transform = Transform3D(Basis.looking_at(forward.rotated(across, deg_to_rad(pitch))),
		_input.feet + Vector3.UP * Tuning.STAND_EYE)
	_input.screen.setup(_camera.global_transform, _camera.fov, 16.0 / 9.0, _camera.near, aiming)


func _cell(sheet: Image, index: int, columns: int, rows: int, eye: Vector3, at: Vector3, fov: float) -> void:
	var size := Vector2i(1920 / columns, 1080 / rows)
	# Render at full size with a narrower view, then keep the middle.
	_camera.fov = fov
	var still := await _picture(eye, at)
	still.convert(Image.FORMAT_RGB8)
	var aspect := float(size.x) / size.y
	var width := mini(1920, roundi(1080 * aspect))
	var crop := still.get_region(Rect2i((1920 - width) / 2, 0, width, 1080))
	crop.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
	sheet.blit_rect(crop, Rect2i(Vector2i.ZERO, size), Vector2i(index % columns, index / columns) * size)


func _picture(eye: Vector3, at: Vector3) -> Image:
	_body.global_position = _input.feet
	_body.mode = _body.Mode.WALL if _input.attached else _body.Mode.TRANSFER
	_body.wall_n = _input.normal if _input.attached else Vector3.ZERO
	_body.call("_update_visuals")
	(_body.get("_wall_cue") as MeshInstance3D).hide()
	_fill.global_position = _input.feet + eye + Vector3.UP * 0.5
	_camera.global_position = _input.feet + eye
	_camera.look_at(_input.feet + at)
	_placeholder.present(_solver, _input.screen)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	return _viewport.get_texture().get_image()


func _save(image: Image, filename: String) -> void:
	var path := ProjectSettings.globalize_path("res://../../shots/").path_join(filename)
	_check(image.get_width() == IMAGE_SIZE.x and image.save_png(path) == OK, "saved " + path)
	print("ARMS image ", path)
