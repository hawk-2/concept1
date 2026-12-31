extends Node3D
## Poses the bodies in the live arena and saves contact sheets into ../shots. Closes itself.
## Run windowed: res://player/body/body_preview.tscn -- <sheet names>

const CyberLook = preload("res://arena/looks/cyber/cyber_look.gd")
const Cyborg = preload("res://player/body/cyborg.gd")
const Tuning = preload("res://core/tuning.gd")
const STEP := 1.0 / 120.0

var _camera := Camera3D.new()
var _arena: Node3D
var _folder := ProjectSettings.globalize_path("res://../../shots").simplify_path()
var _sheet: Image
var _cell: Vector2i
var _count := 0
var _columns := 1


func _ready() -> void:
	get_window().title = "Body Preview"
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	_arena = (load("res://arena/arena.tscn") as PackedScene).instantiate()
	add_child(_arena)
	CyberLook.new().apply(_arena)
	add_child(_camera)
	_camera.make_current()
	get_tree().create_timer(100.0).timeout.connect(get_tree().quit.bind(1))
	for _i in 4:
		await get_tree().process_frame
	for label in OS.get_cmdline_user_args():
		if has_method("sheet_" + label):
			await call("sheet_" + label)
	get_tree().quit()


func roof(c: int, r: int) -> Vector3:
	return _arena.cell_center(c, r) + Vector3.UP * _arena.building_height(c, r)


func body(kind: int, slot: int, outlined := false) -> Cyborg:
	var figure: Cyborg = Cyborg.create(self, kind, slot, outlined)
	figure.set_process(false)
	return figure


func motion(at: Vector3, yaw := 0.0, mode := Cyborg.Mode.GROUND, velocity := Vector3.ZERO) -> Cyborg.Motion:
	var m := Cyborg.Motion.new()
	m.position = at
	m.yaw = yaw
	m.mode = mode
	m.velocity = velocity
	return m


## Runs the body on for `time` seconds, moving it by its own velocity.
func advance(figure: Cyborg, m: Cyborg.Motion, time: float) -> void:
	for _i in roundi(time / STEP):
		m.position += m.velocity * STEP
		figure.pose(m, STEP)


func open(columns: int, rows: int, cell: Vector2i) -> void:
	_cell = cell
	_columns = columns
	_count = 0
	_sheet = Image.create(columns * cell.x, rows * cell.y, false, Image.FORMAT_RGB8)


## Takes the middle of the screen into the next cell.
func snap(focus: Vector3, offset: Vector3, fov := 30.0, native := false) -> void:
	_camera.fov = fov
	_camera.look_at_from_position(focus + offset, focus)
	_camera.force_update_transform()
	for _i in 2:
		await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	var full := image.get_size()
	var scale := maxf(float(_cell.x) / full.x, float(_cell.y) / full.y)
	if native: # screen pixels, not shrunk
		scale = 1.0
	var part := Vector2i(Vector2(_cell) / scale)
	var crop := image.get_region(Rect2i((full - part) / 2, part))
	crop.resize(_cell.x, _cell.y, Image.INTERPOLATE_LANCZOS)
	_sheet.blit_rect(crop, Rect2i(Vector2i.ZERO, _cell), Vector2i(_count % _columns, _count / _columns) * _cell)
	_count += 1


func close(label: String) -> void:
	_sheet.save_png(_folder.path_join(label + ".png"))
	print("Saved ", label)


func sheet_stand() -> void:
	open(4, 2, Vector2i(480, 540))
	for kind in 2:
		var at := roof(2, 4)
		var figure := body(kind, kind, true)
		var m := motion(at, 0.0)
		advance(figure, m, 0.5)
		for angle: float in [0.0, PI * 0.5, PI * 0.85, -PI * 0.5]:
			await snap(at + Vector3.UP * 0.98, Vector3(sin(angle) * 5.0, 0.4, -cos(angle) * 5.0), 26.0)
		figure.queue_free()
	close("_b_stand")


func _run_strip(kind: int, slot: int, yaw: float, travel_yaw: float, speed: float, side: float) -> void:
	var way := Vector3(-sin(travel_yaw), 0, -cos(travel_yaw))
	var figure := body(kind, slot)
	var m := motion(roof(2, 4) - way * 3.6, yaw, Cyborg.Mode.GROUND, way * speed)
	advance(figure, m, 0.72 if speed > 2.0 else 1.2)
	for i in 6:
		await snap(m.position + Vector3.UP * 0.95, way.cross(Vector3.UP) * 5.2 * side + Vector3.UP * 0.35, 26.0)
		advance(figure, m, 0.6 / 6.0 if speed > 2.0 else 0.13)
	figure.queue_free()


func sheet_run() -> void:
	open(6, 4, Vector2i(320, 400))
	await _run_strip(0, 0, -PI * 0.5, -PI * 0.5, Tuning.GROUND_SPEED, 1.0)
	await _run_strip(1, 1, -PI * 0.5, -PI * 0.5, Tuning.GROUND_CROUCH_SPEED, 1.0)
	await _run_strip(0, 0, 0.0, -PI * 0.5, Tuning.GROUND_SPEED, 1.0)
	await _run_strip(1, 1, PI * 0.5, -PI * 0.5, Tuning.GROUND_SPEED, 1.0)
	close("_b_run")


func sheet_moves() -> void:
	open(6, 4, Vector2i(320, 400))
	var up := Vector3.UP * 0.95
	var side := Vector3(-0.6, 0.1, 5.2)
	for kind in 2:
		# Jump, rise, fall, land; seen from the front quarter. Then aim up and down, reload, crouch.
		var at := roof(2, 4)
		var figure := body(kind, 1 - kind, true)
		var m := motion(at, -PI * 0.5)
		advance(figure, m, 0.4)
		m.mode = Cyborg.Mode.AIR
		m.velocity.y = Tuning.JUMP_SPEED
		var i := 0
		while m.position.y >= at.y:
			advance(figure, m, STEP)
			m.velocity.y -= Tuning.GRAVITY * STEP
			i += 1
			if i == 12 or i == 72:
				await snap(at + up, side, 28.0)
		m.position.y = at.y
		m.velocity = Vector3.ZERO
		m.mode = Cyborg.Mode.GROUND
		for wait: float in [0.07, 0.10, 0.2]:
			advance(figure, m, wait)
			await snap(at + up, side, 28.0)
		m.pitch = 0.9
		m.ads = true
		advance(figure, m, 0.4)
		await snap(at + up, side, 28.0)
		m.pitch = -0.9
		advance(figure, m, 0.4)
		await snap(at + up, side, 28.0)
		m.pitch = 0.0
		m.ads = false
		m.reloading = true
		for wait: float in [0.2, 0.25, 0.35]:
			advance(figure, m, wait)
			await snap(at + up, side, 28.0)
		m.reloading = false
		m.crouched = true
		advance(figure, m, 0.5)
		await snap(at + up, side, 28.0)
		figure.power_down()
		for _i in 60:
			figure._process(STEP)
		await snap(at + up, side, 28.0)
		figure.queue_free()
	close("_b_moves")


func sheet_jet() -> void:
	open(6, 4, Vector2i(320, 400))
	var at := roof(2, 4) + Vector3.UP * 2.0
	for row in 2:
		for way: Vector3 in [Vector3.ZERO, Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.FORWARD, Vector3.BACK]:
			var figure := body(0, row, true)
			var m := motion(at, 0.0, Cyborg.Mode.FLY)
			advance(figure, m, 0.5)
			m.boost = row == 1 and way != Vector3.ZERO
			m.velocity = way * (Tuning.BOOST_SPEED if m.boost else Tuning.FLIGHT_SPEED)
			for _i in 60:
				m.position = at
				figure.pose(m, STEP)
			await snap(at + Vector3.UP * 0.75, Vector3(1.6, 0.5, 5.6), 28.0)
			await snap(at + Vector3.UP * 0.75, Vector3(4.6, 0.5, -3.4), 28.0)
			figure.queue_free()
	close("_b_jet")


func sheet_climb() -> void:
	open(6, 3, Vector2i(320, 520))
	var n := Vector3.LEFT
	var at := Vector3(-6.5 - Tuning.WALL_STANDOFF, 6.0, 0.0)
	var into := -PI * 0.5
	var up := Vector3.UP * 0.95
	# Hanging still with the aim turned six ways, then six frames up, then along the wall.
	for turn: float in [0.0, -1.2, 1.2, 2.2, -2.2, PI]:
		var figure := body(1, 0, true)
		var m := motion(at, into + turn, Cyborg.Mode.WALL)
		m.wall = n
		advance(figure, m, 0.8)
		await snap(at + up, Vector3(-4.2, 0.9, 2.6), 27.0)
		figure.queue_free()
	for way: Vector3 in [Vector3.UP, Vector3.BACK]:
		var figure := body(1, 1, true)
		var m := motion(at - way * 4.0, into, Cyborg.Mode.WALL, way * Tuning.CLIMB_SPEED)
		m.wall = n
		advance(figure, m, 0.25)
		for _i in 6:
			await snap(m.position + up, Vector3(-4.2, 0.9, 2.6), 27.0)
			advance(figure, m, 0.05)
		figure.queue_free()
	close("_b_climb")


var _puppet: CharacterBody3D
var _state := {}
var _way: Vector3


## A real opponent, driven through the network's own door. Needs --fixed-fps 120.
func puppet(kind: int, slot: int, at: Vector3, yaw: float) -> void:
	_puppet = (load("res://player/player.tscn") as PackedScene).instantiate()
	_puppet.is_local = false
	_puppet.rig = kind
	_puppet.slot = slot
	_puppet.position = at
	add_child(_puppet)
	_state = {"pos": at, "vel": Vector3.ZERO, "yaw": yaw, "pitch": 0.0, "mode": 0, "flags": 0, "wall_n": Vector3.ZERO}


func play(ticks: int) -> void:
	for _i in ticks:
		_state["pos"] += _state["vel"] * STEP
		_puppet.apply_net_state(_state)
		await get_tree().physics_frame


func sheet_arms() -> void:
	open(6, 4, Vector2i(320, 520))
	var n := Vector3.LEFT
	var at := Vector3(-6.5 - Tuning.WALL_STANDOFF, 3.0, 1.0)
	var eye := Vector3(-3.7, 1.0, 3.0)
	var up := Vector3.UP * 1.0
	for slot in 2:
		puppet(1, slot, roof(2, 4), -PI * 0.5)
		await play(60)
		await snap(_puppet.view_position() + up, Vector3(-3.2, 0.7, 4.0), 32.0)
		await snap(_puppet.view_position() + up, Vector3(4.0, 0.7, 3.2), 32.0)
		_state["pos"] = at
		_state["mode"] = 3
		_state["wall_n"] = n
		_state["yaw"] = -PI * 0.5 - 0.7 + slot * 2.0
		await play(60)
		await snap(_puppet.view_position() + up, eye, 36.0)
		_state["vel"] = Vector3.UP * Tuning.CLIMB_SPEED
		await play(20)
		for _i in 3:
			await snap(_puppet.view_position() + up, eye, 36.0)
			await play(6)
		_state["vel"] = Vector3.ZERO
		await play(30)
		await snap(_puppet.view_position() + up, eye, 36.0)
		_state["mode"] = 4
		_state["vel"] = Vector3(-3.0, 0.0, -18.0)
		_state["wall_n"] = Vector3.ZERO
		await play(6)
		for _i in 4:
			await snap(_puppet.view_position() + up, eye + Vector3(0.0, 0.0, 1.5), 36.0)
			await play(9)
		_puppet.set_alive(false)
		for _i in 40:
			await get_tree().process_frame
		await snap(_puppet.figure.root.global_position + up, eye, 40.0)
		_puppet.queue_free()
	close("_b_arms")


# ---------------- the pictures for the owner ----------------
func sheet_b_walk() -> void:
	open(6, 2, Vector2i(320, 540))
	await _run_strip(0, 0, -PI * 0.5, -PI * 0.5, Tuning.GROUND_SPEED, 1.0)
	await _run_strip(1, 1, -PI * 0.5, -PI * 0.5, Tuning.GROUND_SPEED, 1.0)
	close("b_walk")


func sheet_b_jet() -> void:
	open(4, 1, Vector2i(480, 1080))
	var at := roof(2, 4) + Vector3.UP * 2.0
	var shots := [[Vector3.ZERO, 0, Vector3(1.6, 0.5, 4.2)], [Vector3.RIGHT, 0, Vector3(1.6, 0.5, 4.2)],
		[Vector3.UP, 1, Vector3(2.0, 0.2, 4.0)], [Vector3.FORWARD, 1, Vector3(3.2, 0.7, 3.2)]]
	for shot: Array in shots:
		var figure := body(0, shot[1], true)
		var m := motion(at, 0.0, Cyborg.Mode.FLY)
		advance(figure, m, 0.4)
		m.boost = shot[0] != Vector3.ZERO
		m.velocity = shot[0] * Tuning.BOOST_SPEED
		for _i in 60:
			m.position = at
			figure.pose(m, STEP)
		await snap(at + Vector3.UP * 0.85, shot[2], 32.0)
		figure.queue_free()
	close("b_jet")


func sheet_b_climb() -> void:
	open(4, 1, Vector2i(480, 1080))
	puppet(1, 1, Vector3(-6.5 - Tuning.WALL_STANDOFF, 2.0, 1.0), -PI * 0.5 - 1.0)
	var up := Vector3.UP * 1.3
	_state["mode"] = 3
	_state["wall_n"] = Vector3.LEFT
	await play(60)
	await snap(_puppet.view_position() + up, Vector3(-3.3, 0.5, 3.6), 60.0)
	_state["yaw"] = -PI * 0.5 + 2.2
	await play(60)
	await snap(_puppet.view_position() + up, Vector3(-3.3, 0.5, 3.6), 60.0)
	_state["yaw"] = -PI * 0.5
	_state["vel"] = Vector3.UP * Tuning.CLIMB_SPEED
	await play(26)
	await snap(_puppet.view_position() + up, Vector3(-3.0, 0.3, 3.9), 60.0)
	_state["vel"] = Vector3.ZERO
	_state["yaw"] = -0.3
	await play(30)
	_state["mode"] = 4
	_state["vel"] = Vector3(-3.0, 0.0, -18.0)
	_state["wall_n"] = Vector3.ZERO
	await play(30)
	await snap(_puppet.view_position() + Vector3.UP * 0.95, Vector3(-3.7, 0.5, -3.4), 44.0)
	_puppet.queue_free()
	close("b_climb")


func sheet_b_far() -> void:
	open(3, 2, Vector2i(640, 540))
	# On a roof in the light, then down a shaded street.
	for far: float in [10.0, 25.0, 45.0]:
		var at := roof(4, 4)
		var figures: Array[Cyborg] = []
		for slot in 2:
			var figure := body(slot, slot, true)
			advance(figure, motion(at + Vector3(-2.0, 0.0, 2.8 - slot * 1.6), PI * 0.5 + 0.5), 0.5)
			figures.append(figure)
		await snap(at + Vector3(-2.0, 1.2, 2.0), Vector3(-0.96, 0.17, 0.22) * far, 60.0, true)
		for figure in figures:
			figure.queue_free()
	for lane: Array in [[-6.11, 19.0]]:
		for far: float in [10.0, 25.0, 45.0]:
			var figures: Array[Cyborg] = []
			for slot in 2:
				var figure := body(slot, slot, true)
				advance(figure, motion(Vector3(lane[0] - 0.8 + slot * 1.6, 0.0, lane[1] - far), PI + 0.5), 0.5)
				figures.append(figure)
			await snap(Vector3(lane[0], 1.2, lane[1] - far), Vector3(0.0, 0.4, far), 60.0, true)
			for figure in figures:
				figure.queue_free()
	close("b_far")


func sheet_flame() -> void:
	open(1, 1, Vector2i(1200, 900))
	puppet(1, 0, roof(2, 4) + Vector3(0, 1, 0), 0.0)
	_state["mode"] = 3
	_state["wall_n"] = Vector3.LEFT
	await play(20)
	_state["mode"] = 4
	_state["wall_n"] = Vector3.ZERO
	_state["vel"] = Vector3(-3.0, 0.0, -18.0)
	for _i in 20:
		_puppet.apply_net_state(_state)
		await get_tree().physics_frame
	await snap(_puppet.view_position() + Vector3.UP * 1.6, Vector3(-2.2, 0.8, 0.6), 40.0)
	close("_flame")


# ---------------- turning on a wall ----------------
const TURN_AT := Vector3(-16.0 - Tuning.WALL_STANDOFF, 6.0, 12.6)
const TURN_EYE := Vector3(-4.6, 0.7, 1.9)


## A climber holding a wall, looking `turn` radians away from it.
func cling(turn: float, slot := 1, at := TURN_AT) -> void:
	puppet(1, slot, at, -PI * 0.5 + turn)
	_state["mode"] = 3
	_state["wall_n"] = Vector3.LEFT


## The scripted turn, for filming: a slow full circle to the right, a look out and back in two flicks,
## then two quick spins. The claws hold the wall throughout. `each` is awaited once per tick.
func play_turn(each := Callable()) -> void:
	cling(0.0)
	await play(70)
	var start: float = _state["yaw"]
	# Seconds, and the turn reached in half circles.
	for part: Array in [[4.0, -2.0], [0.5, -2.0], [0.1, -3.0], [0.8, -3.0], [0.1, -4.0], [0.8, -4.0], [1.6, -8.0], [0.8, -8.0]]:
		var ticks := roundi(part[0] / STEP)
		var from: float = _state["yaw"]
		for i in ticks:
			_state["yaw"] = lerpf(from, start + part[1] * PI, float(i + 1) / ticks)
			_puppet.apply_net_state(_state)
			await get_tree().physics_frame
			if each.is_valid():
				await each.call()
	_puppet.queue_free()


## Shows the scripted turn in the window: record this one with --write-movie.
func sheet_turn_film() -> void:
	_camera.fov = 42.0
	_camera.look_at_from_position(TURN_AT + Vector3.UP * 1.1 + TURN_EYE, TURN_AT + Vector3.UP * 1.1)
	var claws: Array[Vector3] = []
	var moved := [0.0]
	await play_turn(func() -> void:
		var arms: Node = _puppet.get_node("ClimberArms")
		for i in 2:
			var claw: Vector3 = arms._drawn[i].wrist
			if claws.size() < 2:
				claws.append(claw)
			moved[0] = maxf(moved[0], claw.distance_to(claws[i])))
	print("The claws moved %.4f cm in the whole turn" % (moved[0] * 100.0))


func _turns(label: String, eye: Vector3, middle: Vector3, fov: float, cell := Vector2i(480, 540), columns := 4) -> void:
	open(columns, 8 / columns, cell)
	for i in 8:
		cling(-i * PI / 4.0)
		await play(110)
		await snap(_puppet.view_position() + middle, eye, fov)
		_puppet.queue_free()
	close(label)


func sheet_t_turn() -> void:
	await _turns("t_turn", TURN_EYE, Vector3.UP * 1.15, 32.0)


func sheet_t_turn_top() -> void:
	await _turns("t_turn_top", Vector3(-0.35, 4.6, 0.0), Vector3(0.0, 1.3, 0.0), 30.0)


func sheet_t_sides() -> void:
	open(4, 1, Vector2i(480, 1080))
	var up := Vector3.UP * 1.1
	cling(0.0)
	await play(80)
	await snap(_puppet.view_position() + up, Vector3(-5.0, 0.4, 0.1), 60.0)
	await snap(_puppet.view_position() + up, Vector3(-1.2, 0.3, 4.6), 60.0)
	_puppet.queue_free()
	puppet(1, 1, roof(2, 4), 0.0)
	await play(60)
	await snap(_puppet.view_position() + up, Vector3(0.6, 0.5, 4.2), 60.0)
	_state["yaw"] = -PI * 0.5
	_state["vel"] = Vector3.RIGHT * Tuning.GROUND_SPEED
	await play(78)
	await snap(_puppet.view_position() + up, Vector3(0.0, 0.3, 4.2), 60.0)
	_puppet.queue_free()
	close("t_sides")





## Close on the back, to see the rails and carriers.
func sheet_rails() -> void:
	open(3, 1, Vector2i(640, 1080))
	for turn: float in [0.0, -PI * 0.5]:
		cling(turn)
		await play(110)
		await snap(_puppet.view_position() + Vector3.UP * 1.45, Vector3(-1.5, 0.5, 0.25), 34.0)
		_puppet.queue_free()
	puppet(1, 1, roof(2, 4), 0.0)
	await play(60)
	await snap(_puppet.view_position() + Vector3.UP * 1.1, Vector3(-1.2, 0.1, -3.4), 40.0)
	_puppet.queue_free()
	close("_rails")
