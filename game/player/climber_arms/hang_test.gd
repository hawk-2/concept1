extends Node3D
## A remote climber goes up a wall, out under a deck, round its lip and back. The claws hold the deck's
## underside, no arm passes through it, and the body hangs below and swings.
## godot --headless --fixed-fps 60 --path game res://player/climber_arms/hang_test.tscn -- [dump folder]

const PLAYER := preload("res://player/player.tscn")
const Cyborg = preload("res://player/body/cyborg.gd")
const Rig = preload("res://player/body/body_rig.gd")
const BackArms = preload("res://player/body/back_arms.gd")
const PoseDump = preload("res://player/body/pose_dump.gd")
const Tuning = preload("res://core/tuning.gd")

const DECK := 5.0 # its underside
const TOP := 6.0
const LIP := 3.0 # how far it stands out from the wall below
const STEP := 1.0 / 60.0

var _player: CharacterBody3D
var _state := {}
var _pulls := 0
var _travelled := 0.0
var _failures := 0
var _through := {} # stage -> ticks on which an arm link was inside the level
var _ticks := {}
var _cost := {} # stage -> [solver microseconds, most rays in a tick]
var _stage := ""
var _panels: Array = []
var _boxes: Array = []
var _capsule := CapsuleShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()
var _sway := 0.0
var _above := -INF


func _ready() -> void:
	for gap: float in [0.12, 0.45]:
		await _route(gap, _panels.is_empty())
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		PoseDump.save(args[0].path_join("hang.json"), _panels)
	print("Hanging checks finished with %d failure(s)." % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _check(good: bool, text: String) -> void:
	print(("PASS " if good else "FAIL ") + text)
	if not good:
		_failures += 1


func _box(low: Vector3, high: Vector3, kind: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = Tuning.CLIMBABLE_LAYER
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = high - low
	shape.shape = box
	body.add_child(shape)
	body.position = (low + high) * 0.5
	add_child(body)
	_boxes.append([[low.x, low.y, low.z], [high.x, high.y, high.z], kind])
	return body


func _route(gap: float, dump: bool) -> void:
	_boxes = []
	var level := [_box(Vector3(-2.5, 0.0, -0.8), Vector3(2.5, DECK, 0.0), "wall"),
		_box(Vector3(-2.5, DECK, -0.8), Vector3(2.5, TOP, LIP), "deck")]
	var out := Tuning.WALL_STANDOFF
	var under := DECK - Tuning.STAND_HEIGHT - gap
	_player = PLAYER.instantiate()
	_player.is_local = false
	_player.rig = _player.Rig.CLIMBER
	_player.slot = 0
	_player.position = Vector3(0.0, 1.2, out)
	add_child(_player)
	_player._back_arms = BackArms.attach(_player)
	var figure := Cyborg.new()
	figure.rig = 1
	figure.slot = 0
	_player.add_child(figure)
	_player.figure = figure
	_state = {"pos": Vector3(0.0, 1.2, out), "vel": Vector3.ZERO, "yaw": 0.0, "pitch": 0.0, "mode": 3, "flags": 0,
		"wall_n": Vector3.BACK, "weapon": Tuning.Weapon.PISTOL}
	_through = {}
	_ticks = {}
	_cost = {}
	_above = -INF
	_sway = 0.0
	var label := "%d cm under the deck" % roundi(gap * 100.0)

	await _hold("wall", 1.0)
	await _move("climb", Vector3(0.0, under, out), 3.0)
	_state["wall_n"] = Vector3.DOWN
	await _move("corner", Vector3(0.0, under, out + 0.35), 2.5, ["corner", 0.5], dump)
	await _move("under", Vector3(0.0, under, LIP - 0.5), 3.0, ["moving", 0.3, 0.55, 0.8], dump)
	await _hold("still", 1.2)
	var arms: Node = _player._back_arms
	var held := 0
	var reach := ""
	for i in 2:
		var arm = arms._drawn[i]
		held += int(absf(arm.wrist.y - (DECK - 0.13)) < 0.05 and arm.normal.y < -0.9)
		reach += " %s" % [arm.wrist.snappedf(0.01)]
	_check(held == 2, "%s: both claws hold the underside%s" % [label, reach])
	_check(figure.hang == 1.0 and _above < DECK, "%s: the body hangs below, its head %.2f m under" % [label, DECK - _above])
	_check(_sway > 0.03, "%s: it swings with the pulls, up to %.1f degrees" % [label, rad_to_deg(_sway)])
	_snap("hanging", dump)
	# Out past the lip, then up its side; the surface held changes as the body clears the edge.
	await _move("lip", Vector3(0.0, under, LIP + out), 3.0, ["lip", 0.6], dump)
	_state["wall_n"] = Vector3.BACK
	await _move("lip", Vector3(0.0, TOP - 1.5, LIP + out), 2.5, ["lip", 0.15, 0.4, 0.75], dump)
	await _hold("side", 1.0)
	_snap("on_the_side", dump)
	# Movement changes the surface held as the body swings in under the lip, so the claws are told on the way.
	_state["wall_n"] = Vector3.DOWN
	await _move("back", Vector3(0.0, under, LIP + out), 2.5)
	await _move("back", Vector3(0.0, under, LIP - 0.7), 3.0, ["back", 0.2, 0.55], dump)
	await _hold("still_again", 1.0)
	# Back into the corner and down the wall.
	await _move("home", Vector3(0.0, under, out), 3.0)
	_state["wall_n"] = Vector3.BACK
	await _move("home", Vector3(0.0, 1.5, out), 3.0, ["down", 0.15], dump)

	var costs := ""
	for stage: String in _cost:
		costs += " %s %d us, %d rays;" % [stage, _cost[stage][0] / _ticks[stage], _cost[stage][1]]
	print("Arm solver per tick, mean and most rays:", costs)
	var report := ""
	var worst := 0.0
	for stage: String in _ticks:
		var share: float = float(_through.get(stage, 0)) / _ticks[stage]
		report += " %s %d/%d" % [stage, _through.get(stage, 0), _ticks[stage]]
		# Round the lip the swing may graze the edge for a few frames.
		worst = maxf(worst, share - (0.12 if stage in ["lip", "back"] else 0.02))
	_check(worst <= 0.0, "%s: ticks with an arm in the level:%s" % [label, report])
	_player.queue_free()
	for body: Node in level:
		body.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame


func _hold(stage: String, seconds: float) -> void:
	_stage = stage
	_state["vel"] = Vector3.ZERO
	for _i in roundi(seconds / STEP):
		await _tick()


# Moves at a steady speed with the climbing count stepping; `shots` is a label and shares of the way.
func _move(stage: String, to: Vector3, speed: float, shots: Array = [], dump := false) -> void:
	_stage = stage
	var from: Vector3 = _state["pos"]
	var ticks := maxi(1, roundi(from.distance_to(to) / speed / STEP))
	for k in ticks:
		_state["pos"] = from.lerp(to, float(k + 1) / ticks)
		_state["vel"] = (to - from) / (ticks * STEP)
		# The pulls surge and ease, as movement has them.
		var t := fposmod(_travelled / (Tuning.CLIMB_PULL_PERIOD * Tuning.CLIMB_SPEED), 1.0)
		_state["vel"] *= lerpf(1.6, 0.5, t)
		_travelled += from.distance_to(to) / ticks
		var count := int(_travelled / (Tuning.CLIMB_PULL_PERIOD * Tuning.CLIMB_SPEED))
		if count != _pulls:
			_pulls = count
		await _tick()
		for n in range(1, shots.size()):
			if k == int(ticks * float(shots[n])):
				_snap("%s_%d" % [shots[0], n], dump)
	_state["vel"] = Vector3.ZERO


func _tick() -> void:
	_state["arm"] = (_pulls & 4095) * 8
	_player.apply_net_state(_state)
	await get_tree().physics_frame
	await get_tree().process_frame
	var figure: Cyborg = _player.figure
	_ticks[_stage] = int(_ticks.get(_stage, 0)) + 1
	var space := get_world_3d().direct_space_state
	var arms: Node = _player._back_arms
	var start := Time.get_ticks_usec()
	arms._solver.step(arms._pose, 0.0)
	var cost: Array = _cost.get(_stage, [0, 0])
	_cost[_stage] = [cost[0] + Time.get_ticks_usec() - start, maxi(cost[1], arms._solver.rays)]
	var inside := false
	for i in 2:
		var arm = arms._drawn[i]
		var short: Vector3 = arm.wrist.move_toward(arm.elbow, 0.12)
		for link: Array in [[arm.shoulder, arm.elbow], [arm.elbow, short]]:
			var along: Vector3 = link[1] - link[0]
			if along.length() < 0.05:
				continue
			_capsule.radius = 0.035
			_capsule.height = along.length() + 0.07
			_query.shape = _capsule
			_query.collision_mask = Tuning.LEVEL_MASK
			_query.transform = Transform3D(Basis(Quaternion(Vector3.UP, along.normalized())), (link[0] + link[1]) * 0.5)
			inside = inside or not space.intersect_shape(_query, 1).is_empty()
	if inside:
		_through[_stage] = int(_through.get(_stage, 0)) + 1
		if "debug" in OS.get_cmdline_user_args() and _ticks[_stage] % 4 == 0:
			for i in 2:
				var a = arms._drawn[i]
				print(_stage, " ", _ticks[_stage], " feet ", figure.root.global_position.snappedf(0.01), " arm ", i, " s ", a.shoulder.snappedf(0.01), " e ", a.elbow.snappedf(0.01), " w ", a.wrist.snappedf(0.01), " n ", a.normal.snappedf(0.1))
	if _stage in ["under", "still"]:
		_above = maxf(_above, figure.parts[Rig.HEAD].origin.y + figure.root.global_position.y + 0.2)
		_sway = maxf(_sway, figure._sway.length())


func _snap(label: String, dump: bool) -> void:
	if not dump:
		return
	var figure: Cyborg = _player.figure
	var feet := figure.root.global_position
	_panels.append({"label": label, "meshes": PoseDump.meshes(figure), "boxes": _boxes, "focus": [feet.x, feet.y + 1.25, feet.z]})
