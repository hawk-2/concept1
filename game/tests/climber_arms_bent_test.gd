extends "res://tests/climber_arms_test.gd"
## The arms stay bent and short, and out of the body as it is drawn. Prints the widest elbow and longest
## forearm, and how deep an opponent's arms go into the body, at rest, turning, climbing and in flight.

const BodyRig = preload("res://player/body/body_rig.gd")
const SHOWN := ["Upper", "Elbow", "Sleeve", "Middle", "Rod", "Wrist", "Toe0", "Toe1", "Toe2", "Pad0", "Pad1", "Pad2"]
# Deeper than this into the body shows; nearer than JOINT to the shoulder's ring it is the joint itself.
const SEEN_DEPTH := 0.02
const JOINT := 0.2
const DIRECTIONS := 64

var _figure: Node
var _arms_driver: Node
var _cyborg_script: GDScript
var _hulls := {} # part -> support distance per direction
var _axes := PackedVector3Array()
var _stats := {}
var _order: Array[String] = []
var _edge_spot := false
var _turns_only := false
var _into_wall := 0 # drawn elbows nearer the wall than their own radius
var _elbows := 0


func _ready() -> void:
	_arena = ARENA.instantiate()
	add_child(_arena)
	Look.new().apply(_arena)
	for face: Dictionary in Layout.faces():
		_faces[Vector3i(face.cell.x, face.cell.y, face.side)] = face
	_input.space = _arena.get_world_3d().direct_space_state
	_query.collision_mask = Tuning.LEVEL_MASK
	await get_tree().physics_frame
	await get_tree().physics_frame
	_meshes = View.new()
	add_child(_meshes)
	_meshes.hide()
	_dress()
	if "--capture" in OS.get_cmdline_user_args():
		await _pictures()
		get_tree().quit()
		return
	_build_hulls()
	_turning = true
	if "--climb" in OS.get_cmdline_user_args():
		await _climbs()
		get_tree().quit()
		return
	_turns_only = "--turns" in OS.get_cmdline_user_args()
	for spot: Array in _spots():
		await _run_wall(spot)
	if _turns_only:
		_report()
		get_tree().quit()
		return
	_run_jumps()
	_run_dash()
	_report()
	get_tree().quit()


# The opponent's body and arms, wired as in a match but fed from this test's solver.
func _dress() -> void:
	_body = PLAYER.instantiate()
	_body.is_local = false
	_body.rig = _body.Rig.CLIMBER
	add_child(_body)
	_body.set_process(false)
	_body.set_physics_process(false)
	_cyborg_script = load("res://player/body/cyborg.gd")
	_figure = _body.figure
	if _figure == null:
		_figure = _cyborg_script.new()
		_figure.rig = 1
		_figure.slot = 1
		_body.add_child(_figure)
		_body.figure = _figure
	_arms_driver = _body._back_arms
	if _arms_driver == null:
		_arms_driver = load("res://player/body/back_arms.gd").attach(_body)
		_body._back_arms = _arms_driver
	_arms_driver.set_process(false)
	_arms_driver.set_physics_process(false)
	_arms_driver._process(DT)
	_arms_driver._view.show()


func _build_hulls() -> void:
	for k in DIRECTIONS:
		var y := 1.0 - 2.0 * (k + 0.5) / DIRECTIONS
		var around := k * 2.39996
		_axes.append(Vector3(cos(around) * sqrt(1.0 - y * y), y, sin(around) * sqrt(1.0 - y * y)))
	for file: String in ["climber.res", "rifle.res"]:
		var mesh: Mesh = _cyborg_script.fetch(file)
		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var numbers: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
			for i in vertices.size():
				var part := int(numbers[i].x + 0.5)
				# The rails and boosters are the joint area the arms grow out of.
				if part >= BodyRig.CARRIAGE_L and part < BodyRig.WEAPON:
					continue
				if not _hulls.has(part):
					var empty := PackedFloat32Array()
					empty.resize(DIRECTIONS)
					empty.fill(-INF)
					_hulls[part] = empty
				var support: PackedFloat32Array = _hulls[part]
				for d in DIRECTIONS:
					support[d] = maxf(support[d], vertices[i].dot(_axes[d]))
				_hulls[part] = support


func _spots() -> Array:
	var faces := _faces.values().filter(func(face: Dictionary) -> bool: return float(face.height) >= 7.0)
	var spots: Array = [] # face, u, v
	for n in 8:
		var face: Dictionary = faces[n * faces.size() / 8]
		spots.append([face, 4.0, 2.6])
		spots.append([face, 0.75, 2.6])
		if not face.openings.is_empty():
			var rect: Rect2 = face.openings[0].rect
			spots.append([face, clampf(rect.position.x - 0.5, 0.7, 7.3), clampf(rect.position.y - 0.4, 2.2, float(face.height) - 3.0)])
	return spots


func _go(yaw: float, velocity := Vector3.ZERO) -> void:
	_input.velocity = velocity
	_input.feet += velocity * DT
	_input.body_basis = Basis(Vector3.UP, yaw)
	_tick()
	_hang(yaw)


func _hang(yaw: float) -> void:
	_body.global_position = _input.feet
	var motion = _cyborg_script.Motion.new()
	motion.position = _input.feet
	motion.yaw = yaw
	motion.velocity = _input.velocity
	motion.mode = _body.Mode.WALL if _input.attached else _body.Mode.TRANSFER
	motion.wall = _input.normal if _input.attached else Vector3.ZERO
	_figure.pose(motion, DT)
	_arms_driver._pose = _input
	_arms_driver._tick = Engine.get_physics_frames()
	_arms_driver._to_feet = _input.feet
	for i in 2:
		_arms_driver._from[i].copy_pose(_solver.arms[i])
		_arms_driver._to[i].copy_pose(_solver.arms[i])
	_arms_driver.hang(DT)


func _row(label: String) -> Dictionary:
	if _edge_spot:
		label += ", by edges"
	if not _stats.has(label):
		_order.append(label)
		_stats[label] = {"elbow": 0.0, "fore": 0.0, "own_elbow": 0.0, "own_fore": 0.0, "arms": 0, "long": 0, "edge": 0,
			"looked": 0, "deep": 0, "deepest": 0.0, "joint": 0, "worst": {}}
	return _stats[label]


static func _opened(shoulder: Vector3, elbow: Vector3, wrist: Vector3) -> float:
	return rad_to_deg((shoulder - elbow).angle_to(wrist - elbow))


# `flying` counts arms that reach; otherwise only arms whose claw is on the wall.
func _measure(label: String, flying := false, look := true) -> void:
	var row := _row(label)
	for i in 2:
		var own := _solver.arms[i]
		var arm: Solver.Arm = _arms_driver._drawn[i]
		var holds: bool = float(_figure.hold[i]) > 0.99
		if own.visible and (own.state == Solver.State.PLANTED or (flying and own.state != Solver.State.FOLDED)):
			row.own_elbow = maxf(row.own_elbow, _opened(own.shoulder, own.elbow, own.wrist))
			row.own_fore = maxf(row.own_fore, own.elbow.distance_to(own.wrist))
		if holds or flying:
			var fore := arm.elbow.distance_to(arm.wrist)
			row.elbow = maxf(row.elbow, _opened(arm.shoulder, arm.elbow, arm.wrist))
			row.fore = maxf(row.fore, fore)
			row.arms += 1
			row.long += int(fore > Rig.FORE_REST + 0.01)
			row.edge += int(fore > Rig.FORE_RUN + 0.01)
		if look:
			_overlap(row, i, arm)
			if holds and _input.attached:
				_elbows += 1
				var off := (arm.elbow - _input.feet).dot(_input.normal) + Tuning.WALL_STANDOFF
				_into_wall += int(off < Rig.ELBOW_RADIUS - 0.005)


func _overlap(row: Dictionary, i: int, arm: Solver.Arm) -> void:
	var origin: Vector3 = _figure.root.global_position
	var inverse := {}
	for part: int in _hulls:
		var placed: Transform3D = _figure.parts[part]
		# A part scaled away, like a pulled magazine, is not there.
		if absf(placed.basis.determinant()) > 0.001:
			inverse[part] = placed.affine_inverse()
	var deepest := 0.0
	var into := -1
	var what := ""
	var joint := false
	for label: String in SHOWN:
		var piece: MeshInstance3D = _arms_driver._pieces[i * BodyRig.ARM_PARTS.size() + BodyRig.ARM_PARTS.find(label)]
		var points := _outline(piece.mesh)
		for n in range(0, points.size(), 2):
			var at: Vector3 = piece.transform * points[n]
			for part: int in inverse:
				var local: Vector3 = inverse[part] * (at - origin)
				if local.length_squared() > 0.5:
					continue
				var support: PackedFloat32Array = _hulls[part]
				var depth := INF
				for d in DIRECTIONS:
					depth = minf(depth, support[d] - local.dot(_axes[d]))
					if depth <= SEEN_DEPTH:
						break
				if depth <= SEEN_DEPTH:
					continue
				if label == "Upper" and at.distance_to(arm.shoulder) < JOINT:
					joint = true
				elif depth > deepest:
					deepest = depth
					into = part
					what = label
	row.looked += 1
	row.joint += int(joint)
	row.deep += int(deepest > 0.0)
	if deepest > row.deepest:
		row.deepest = deepest
		row.worst = {"part": BodyRig.PARTS[into], "arm": ["L", "R"][i] + what, "feet": _input.feet,
			"normal": _input.normal, "yaw": rad_to_deg(_input.body_basis.get_euler().y)}


func _attach_at(spot: Array) -> float:
	var face: Dictionary = spot[0]
	_start(face, spot[1], spot[2])
	var ahead := atan2(face.normal.x, face.normal.z)
	_arms_driver.reset()
	_arms_driver._view.show()
	_figure.reset()
	for k in 60:
		_go(ahead)
	return ahead


func _run_wall(spot: Array) -> void:
	_edge_spot = spot[1] != 4.0
	for group in 2:
		_input.screen.enabled = false
		var ahead := _attach_at(spot)
		# The owner's own view has its shoulders lower; the opponent's is what is measured for overlap.
		if group == 1:
			if _turns_only:
				continue
			for k in 60:
				_look(_input.normal, 0)
				_go(ahead)
				if k > 40:
					_measure("own view at rest", false, false)
			continue
		for k in 10:
			_go(ahead)
			_measure("at rest", false, k % 5 == 0)
		# A full turn at a quarter turn a second.
		for k in 240:
			_go(ahead + deg_to_rad(1.5) * (k + 1))
			_measure("slow turn", false, k % 4 == 0)
		# Half a turn in a tenth of a second and back.
		var yaw := ahead
		for k in 52:
			if k < 6:
				yaw += PI / 6.0
			elif k >= 26 and k < 32:
				yaw -= PI / 6.0
			_go(yaw)
			_measure("0.1 s flick", false, true)
		if _turns_only:
			continue
		var across := Vector3.UP.cross(_input.normal)
		for speed: float in [6.0, 12.0]:
			for direction: Vector3 in [Vector3.UP, Vector3.DOWN, -across, across]:
				var ticks := roundi(1.6 / (speed * DT))
				for k in ticks:
					_go(ahead, direction * speed)
					_measure("climbing at %d m/s" % int(speed), false, k % 3 == 0)
				for k in 45:
					_go(ahead)
				_measure("at rest after climbing", false, true)
	await get_tree().physics_frame


func _run_jumps() -> void:
	_edge_spot = false
	for cell_y in range(1, 6):
		for cell_x in range(1, 5):
			if not (_faces.has(Vector3i(cell_x, cell_y, 1)) and _faces.has(Vector3i(cell_x + 1, cell_y, 3))):
				continue # not every plot has a building
			var first: Dictionary = _faces[Vector3i(cell_x, cell_y, 1)]
			var second: Dictionary = _faces[Vector3i(cell_x + 1, cell_y, 3)]
			_input.screen.enabled = false
			_arms_driver.reset()
			_arms_driver._view.show()
			_figure.reset()
			var ends := _wall_jump_setup(first, second, 2.65)
			var steps := ceili(ends[0].distance_to(ends[1]) / (Tuning.TRANSFER_SPEED * DT))
			for k in steps + 30:
				var arrived := k >= steps - 1
				_input.attached = arrived
				_input.transfer = not arrived
				if arrived:
					_input.normal = Vector3.LEFT
				_input.velocity = Vector3.ZERO if arrived else (ends[1] - ends[0]).normalized() * Tuning.TRANSFER_SPEED
				_input.feet = ends[0].move_toward(ends[1], Tuning.TRANSFER_SPEED * DT * (k + 1))
				_owner_eye(ends[1] - ends[0], 0.0, false)
				var way := ends[1] - ends[0]
				var yaw := atan2(-way.x, -way.z)
				_input.body_basis = Basis(Vector3.UP, yaw)
				_tick()
				_hang(yaw)
				_measure("jumps", true, k % 3 == 0)


func _run_dash() -> void:
	var faces := _faces.values().filter(func(face: Dictionary) -> bool: return float(face.height) >= 7.0)
	for n in 8:
		var face: Dictionary = faces[n * faces.size() / 8]
		for side: float in [-1.0, 1.0]:
			_input.screen.enabled = false
			var ahead := _attach_at([face, 4.0 - side * 3.0, 2.6])
			var along: Vector3 = Vector3.UP.cross(face.normal) * side
			for k in 40:
				var flying := k < 20
				_input.attached = not flying
				_input.transfer = flying
				_input.dash = flying
				_go(ahead, along * 18.0 if flying else Vector3.ZERO)
				_measure("dashes", true, k % 3 == 0)


# The opponent from outside: eight facings on a plain wall, six moments of a climb, and the worst overlap.
func _pictures() -> void:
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
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.3
	sun.rotation = Vector3(-0.7, 1.0, 0.0)
	add_child(sun)
	_fill = OmniLight3D.new()
	_fill.light_energy = 1.6
	_fill.omni_range = 9.0
	add_child(_fill)
	_turning = true
	var face: Dictionary = _spots()[0][0]
	var spot := [face, 4.0, 2.6]
	var ahead := _attach_at(spot)
	var out: Vector3 = face.normal
	var along: Vector3 = face.right
	var sheet := Image.create_empty(1920, 1080, false, Image.FORMAT_RGB8)
	for n in 8:
		var yaw := ahead + TAU * n / 8.0
		for k in 45:
			_go(rotate_toward(_input.body_basis.get_euler().y, yaw, deg_to_rad(3.0)))
		await _shot(sheet, n, 4, 2, out * 2.0 + along * 1.2 + Vector3.UP * 2.6)
	_save(sheet, "s_turn.png")
	ahead = _attach_at([face, 4.0, 0.4])
	sheet = Image.create_empty(1920, 1080, false, Image.FORMAT_RGB8)
	# One full cycle at full speed, both arms once: every other tick.
	for k in 4:
		_go(ahead, Vector3.UP * Tuning.CLIMB_SPEED)
	for n in 8:
		for k in 2:
			_go(ahead, Vector3.UP * Tuning.CLIMB_SPEED)
		await _shot(sheet, n, 4, 2, out * 3.6 + along * 1.0 + Vector3.UP * 1.9, 62.0)
	_save(sheet, "s_climb.png")
	# The deepest the slow turn found: the claw on the far side of the body.
	ahead = _attach_at([_faces.values().filter(func(f: Dictionary) -> bool:
			return (f.normal as Vector3).is_equal_approx(Vector3.RIGHT) and float(f.height) >= 7.0)[0], 4.0, 2.6])
	for k in 140:
		_go(ahead + deg_to_rad(1.5) * (k + 1))
	sheet = Image.create_empty(1920, 1080, false, Image.FORMAT_RGB8)
	await _shot(sheet, 0, 2, 1, _input.normal * 1.6 + Vector3.UP * 3.2)
	await _shot(sheet, 1, 2, 1, _input.normal * 2.2 + Vector3.UP.cross(_input.normal) * 1.6 + Vector3.UP * 2.0)
	_save(sheet, "s_overlap.png")


func _shot(sheet: Image, index: int, columns: int, rows: int, eye: Vector3, fov := 40.0) -> void:
	var size := Vector2i(1920 / columns, 1080 / rows)
	_camera.fov = fov
	_camera.global_position = _input.feet + eye
	_camera.look_at(_input.feet + Vector3.UP * 1.2)
	_fill.global_position = _input.feet + eye + Vector3.UP * 0.5
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var still := _viewport.get_texture().get_image()
	still.convert(Image.FORMAT_RGB8)
	var width := mini(1920, roundi(1080.0 * size.x / size.y))
	var crop := still.get_region(Rect2i((1920 - width) / 2, 0, width, 1080))
	crop.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
	sheet.blit_rect(crop, Rect2i(Vector2i.ZERO, size), Vector2i(index % columns, index / columns) * size)


# Flat out every way, a dash and a wall jump's landing: the widest elbow, the farthest claw from its
# shoulder, and how often a claw holds. Both the drawn opponent's arms and the owner's own.
func _climbs() -> void:
	var faces := _faces.values().filter(func(face: Dictionary) -> bool: return float(face.height) >= 7.0)
	var rows := {}
	var ways := {"up": Vector2(0, 1), "down": Vector2(0, -1), "sideways": Vector2(1, 0), "diagonal up": Vector2(1, 1),
			"diagonal down": Vector2(-1, -1)}
	for group in 2:
		for n in 10:
			var face: Dictionary = faces[n * faces.size() / 10]
			var top := float(face.height) - 2.4
			for way: String in ways:
				var step: Vector2 = (ways[way] as Vector2).normalized() * Tuning.CLIMB_SPEED * DT
				var from := Vector2(4.0, top * 0.5 + 0.4)
				from.x = 4.0 - signf(step.x) * 2.5
				if step.y != 0.0:
					from.y = 0.6 if step.y > 0.0 else top
				_input.screen.enabled = false
				var ahead := _attach_at([face, from.x, from.y])
				_input.screen.enabled = group == 1
				var at := from
				var velocity := Vector3.ZERO
				for k in 40:
					var next := at + step
					if next.x < 0.7 or next.x > 7.3 or next.y < 0.2 or next.y > top:
						break
					var before := _input.feet
					at = next
					var feet := Layout.position_of(face, at.x, at.y, Tuning.WALL_STANDOFF)
					velocity = (feet - before) / DT
					if group == 1:
						_look(face.normal, 0)
					_go(ahead, velocity)
					if k >= 2:
						_reach_row(rows, way, group)
				for k in 20:
					_go(ahead)
		await get_tree().physics_frame
		for n in 8:
			var face: Dictionary = faces[n * faces.size() / 8]
			for side: float in [-1.0, 1.0]:
				_input.screen.enabled = false
				var ahead := _attach_at([face, 4.0 - side * 3.0, 2.6])
				_input.screen.enabled = group == 1
				var along: Vector3 = Vector3.UP.cross(face.normal) * side
				for k in 45:
					var flying := k < 20
					_input.attached = not flying
					_input.transfer = flying
					_input.dash = flying
					if group == 1:
						_look(face.normal, 0)
					_go(ahead, along * 18.0 if flying else Vector3.ZERO)
					_reach_row(rows, "dash and catch", group)
		for cell_x in range(1, 5):
			for cell_y in range(1, 6, 2):
				if not (_faces.has(Vector3i(cell_x, cell_y, 1)) and _faces.has(Vector3i(cell_x + 1, cell_y, 3))):
					continue # not every plot has a building
				var first: Dictionary = _faces[Vector3i(cell_x, cell_y, 1)]
				var second: Dictionary = _faces[Vector3i(cell_x + 1, cell_y, 3)]
				_input.screen.enabled = false
				_arms_driver.reset()
				_arms_driver._view.show()
				_figure.reset()
				var ends := _wall_jump_setup(first, second, 2.65)
				var steps := ceili(ends[0].distance_to(ends[1]) / (Tuning.TRANSFER_SPEED * DT))
				for k in steps + 30:
					var arrived := k >= steps - 1
					_input.attached = arrived
					_input.transfer = not arrived
					if arrived:
						_input.normal = Vector3.LEFT
					var way := ends[1] - ends[0]
					_input.velocity = Vector3.ZERO if arrived else way.normalized() * Tuning.TRANSFER_SPEED
					_input.feet = ends[0].move_toward(ends[1], Tuning.TRANSFER_SPEED * DT * (k + 1))
					if group == 1:
						_owner_eye(way, 0.0, false)
					_input.body_basis = Basis(Vector3.UP, atan2(-way.x, -way.z))
					_tick()
					_hang(atan2(-way.x, -way.z))
					if arrived:
						_reach_row(rows, "jump landing", group)
	for label: String in rows:
		var row: Dictionary = rows[label]
		var all: Array = row.reach
		all.sort()
		print("REACH %-28s elbow %4.0f deg | claw from shoulder: most %.2f m, 99%% %.2f, middle %.2f | a claw holds %5.1f%% of %d ticks"
				% [label, row.elbow, all[-1], all[all.size() * 99 / 100], all[all.size() / 2], 100.0 * row.held / row.ticks, row.ticks])


func _reach_row(rows: Dictionary, way: String, group: int) -> void:
	var label := ("own view, " if group == 1 else "seen, ") + way
	if not rows.has(label):
		rows[label] = {"elbow": 0.0, "reach": [], "held": 0, "ticks": 0}
	var row: Dictionary = rows[label]
	var held := false
	for i in 2:
		var own := _solver.arms[i]
		held = held or own.state == Solver.State.PLANTED
		var arm: Solver.Arm = own if group == 1 else _arms_driver._drawn[i]
		# A landing grab that only shows itself is posed in the view.
		if not arm.visible or (group == 1 and (own.state == Solver.State.FOLDED or own.show > 0.0)):
			continue
		row.elbow = maxf(row.elbow, _opened(arm.shoulder, arm.elbow, arm.wrist))
		row.reach.append(arm.shoulder.distance_to(arm.wrist))
	row.ticks += 1
	row.held += int(held)


func _report() -> void:
	print("BENT            elbow  forearm  >0.80 m  >1.00 m | own view elbow forearm | body overlap >2 cm   deepest  at joint")
	for label in _order:
		var row: Dictionary = _stats[label]
		var arms := maxf(row.arms, 1.0)
		var looked := maxf(row.looked, 1.0)
		print("BENT %-34s %4.0f deg %.2f m %5.1f%% %5.1f%% | %4.0f deg %.2f m | %5.1f%% of %d %6.1f cm %5.1f%%"
				% [label, row.elbow, row.fore, 100.0 * row.long / arms, 100.0 * row.edge / arms,
				row.own_elbow, row.own_fore, 100.0 * row.deep / looked, row.looked, 100.0 * row.deepest,
				100.0 * row.joint / looked])
	print("BENT drawn elbows in the wall: %d of %d" % [_into_wall, _elbows])
	for label in _order:
		if not (_stats[label].worst as Dictionary).is_empty():
			print("BENT worst ", label, ": ", _stats[label].worst)
