extends "res://player/climber_arms/arm_driver.gd"
## The climber's back arms on the body. The owner sees their own view of them; for an opponent the same
## arms hang from the body's sockets and are drawn as one mesh with the body's finish and outline.
## Load this at run time only: it brings the arm meshes with it.

const BodyRig = preload("res://player/body/body_rig.gd")
const Colors = preload("res://player/body/colors.gd")
const ArmRig = preload("res://player/climber_arms/arm_rig.gd")
const OwnShadow = preload("res://player/body/own_shadow.gd")

const FORE_LEAST := ArmRig.FORE_MIN + 0.002
const SWING := 0.36 # seconds an arm takes over the head to the body's other side
const UP_RATE := 12.0 # per second, for the elbows to go up over a fast spin
const ELBOW_ROOM := 0.14 # from the elbow's middle to the wall
const CHEST_HALF := 0.34 # the chest and an upper arm, from the middle outwards
const SWELL_RATE := 0.3

var _slot := -1
var _armour := -1
var _merged := false
var _claws: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO] # where each claw last was
var _facings: Array[Vector3] = [Vector3.UP, Vector3.UP]
var _ride: Array[float] = [1.0, 1.0] # 1: the arm rides folded on the back, 0: its claw belongs to the world
var _inside: Array[bool] = [false, false] # passes the body on the wall's side
var _over: Array[float] = [0.0, 0.0] # the same, on its way
var _up: Array[float] = [0.0, 0.0] # elbows held up over a fast spin
var _swell: Array[float] = [0.0, 0.0] # how far the upper arm would be into the chest
var _reach := 0.0 # 1: in a dash or a jump off the wall the free arms reach out ahead
var _places: Array[Transform3D] = []
var _pieces: Array[MeshInstance3D] = [] # in the same order
# The local player's shadow hangs a second, unseen set, so the arms in the eyes' view are left alone.
var _ghost: View
var _ghost_pieces: Array[MeshInstance3D] = []
var _ghost_arms: Array[Solver.Arm] = [Solver.Arm.new(), Solver.Arm.new()]
var _open := Solver.Screen.new() # no screen to keep the ghost arms inside
var _nobody: Array[Rect2] = []


static func attach(player: CharacterBody3D) -> Node:
	var driver := (load("res://player/body/back_arms.gd") as GDScript).new() as Node
	driver.name = "ClimberArms"
	driver._player = player
	player.add_child(driver)
	OwnShadow.attach(player, driver)
	return driver


func _ready() -> void:
	super()
	_collect(_view, _pieces)
	_places.resize(_pieces.size())


func _collect(view: View, into: Array[MeshInstance3D]) -> void:
	for limb in view._limbs:
		for label: String in BodyRig.ARM_PARTS:
			into.append(limb.root.get_node(String(limb.root.name) + label))


# An opponent's arms wait for the body they hang from: the player calls hang() after posing it.
func _process(delta: float) -> void:
	var player = _player
	if _slot != player.color_slot() or _armour != player.armour_id():
		_slot = player.color_slot()
		_armour = player.armour_id()
		_view.set_scheme(_slot, _armour)
		if _ghost != null:
			_ghost.set_scheme(_slot, _armour)
	_view.set_boom_shadow(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if player.is_local
		else GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	if _merged == player.is_local:
		_merged = not player.is_local
		# The merged mesh is drawn instead; outside the tree the view's own pieces only hold their places.
		for limb in _view._limbs:
			if _merged:
				_view.remove_child(limb.root)
			elif limb.root.get_parent() == null:
				_view.add_child(limb.root)
	if player.is_local:
		super(delta)


func hang(delta: float) -> void:
	var figure = _player.figure
	if not _merged or not _view.visible or _tick < 0:
		figure.hide_arms()
		return
	_hang_on(figure, _view, _drawn, _pieces, _render_screen, _opponents, delta)


## The same for the local player's shadow body.
func hang_shadow(figure: Node, delta: float) -> void:
	if _player.rig != _player.Rig.CLIMBER or not _view.visible or _tick < 0:
		figure.hide_arms()
		if _ghost != null:
			_ghost.clear()
		return
	if _ghost == null:
		# One arm shadow, not two: the view's own pieces stop casting.
		for limb in _view._limbs:
			for piece: GeometryInstance3D in limb.root.find_children("*", "GeometryInstance3D", true, false):
				piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ghost = View.new()
		add_child(_ghost)
		_ghost.set_scheme(_player.color_slot(), _player.armour_id())
		_ghost.set_boom_shadow(GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
		_collect(_ghost, _ghost_pieces)
		for limb in _ghost._limbs:
			_ghost.remove_child(limb.root)
	_ghost.show()
	for i in 2:
		var claw := _view.claws[i]
		var copy := _ghost.claws[i]
		copy.out = claw.out
		copy.phase = claw.phase
		copy.tip = claw.tip
		copy.surface = claw.surface
	_hang_on(figure, _ghost, _ghost_arms, _ghost_pieces, _open, _nobody, delta)


func _hang_on(figure: Node, view: View, arms: Array[Solver.Arm], pieces: Array[MeshInstance3D], screen: Solver.Screen, seen: Array[Rect2], delta: float) -> void:
	var weight := 1.0
	if Engine.get_physics_frames() - _tick <= 1 and _player.global_position == _to_feet:
		weight = Engine.get_physics_interpolation_fraction()
	var chest: Transform3D = figure.parts[BodyRig.CHEST]
	chest.origin += figure.root.global_position
	_reach = move_toward(_reach, 1.0 if _pose.transfer else 0.0, delta * 6.0)
	for i in 2:
		var arm := arms[i]
		var claw := view.claws[i]
		if claw.out:
			if view == _view:
				claw.blend(Engine.get_physics_interpolation_fraction())
			claw.pose(arm, _claw_root(i), chest.basis, i, delta)
			var carriage: Transform3D = figure.parts[BodyRig.CARRIAGE_L + i]
			arm.mount = figure.root.global_position + carriage * Vector3(0.0, 0.0, BodyRig.RING)
			# The claw now belongs to the world; it folds back once it is home.
			_claws[i] = arm.wrist
			_facings[i] = arm.normal
			_ride[i] = 0.0
			figure.hold[i] = 1.0
			continue
		Solver.blend_pose(arm, _from[i], _to[i], weight, _from_eye, _to_eye, Transform3D.IDENTITY)
		# The solver drops an arm it finds no room for; on the body it folds away instead.
		var holds := arm.visible and (arm.driven or _pose.attached and arm.state != Solver.State.FOLDED)
		if holds and arm.driven:
			_ride[i] = 0.0
			figure.hold[i] = 1.0
		if holds:
			_claws[i] = arm.wrist
			_facings[i] = arm.normal
		arm.wrist = _claws[i]
		arm.normal = _facings[i]
		arm.visible = true
		arm.booster = _pose.dash
		_hang_arm(arm, chest, figure, i, delta)
		_ride[i] = move_toward(_ride[i], 0.0 if holds else 1.0, delta * 9.0)
		# The body draws the carriers, so both take the new value with the next pose.
		figure.hold[i] = 1.0 - smoothstep(0.0, 1.0, _ride[i])
	var exhaust := -_pose.velocity.normalized() if _pose.velocity.length_squared() > 0.1 else Vector3.DOWN
	view.present(_solver, screen, exhaust, arms, seen, delta)
	for i in pieces.size():
		# A hidden piece (the rod of a thrown arm) is folded to nothing in the one mesh.
		_places[i] = pieces[i].transform if pieces[i].visible else Transform3D(Basis.from_scale(Vector3.ZERO), pieces[i].position)
	figure.show_arms(_places)
	for i in 2:
		figure.burn_arm(i, arms[i].shoulder + arms[i].frame * View.NOZZLE, exhaust, arms[i].booster, delta)


# The solver works from a stiff body. Hung from the real one, the carrier slides round the back as the chest
# turns and the forearm takes up the difference, so the claw stays where it holds the wall.
func _hang_arm(arm: Solver.Arm, chest: Transform3D, figure: Node, i: int, delta: float) -> void:
	var side := -1.0 if i == 0 else 1.0
	var ride: float = 1.0 - figure.hold[i]
	var shoulder := chest * (figure.ring(i) as Vector3)
	# A claw that is let go comes after the body; the forearm never streams out to it.
	var wrist := arm.wrist
	if _pose != null and not arm.driven and (not _pose.attached or _pose.velocity.length_squared() > 1.0):
		wrist = shoulder + (wrist - shoulder).limit_length(Solver.CLIMB_CAP if _pose.attached else Solver.RUN_REACH)
	var normal := arm.normal
	var elbow := shoulder
	if ride < 1.0:
		elbow = _round_trunk(chest, shoulder, _elbow(shoulder, wrist, chest.origin, figure, i, delta), wrist, i, delta)
		if figure.hang > 0.0 or normal.y < Solver.CEILING_Y:
			elbow = _under_deck(chest, shoulder, elbow, wrist, normal, side, figure.hang)
	if ride > 0.0:
		# At rest the arm trails at the side behind the back, claw down. In a dash it reaches out and ahead.
		var free := smoothstep(0.0, 1.0, _reach)
		var way := chest.basis * Vector3(side * 0.72, -0.50, 0.48).slerp(Vector3(side * 0.97, -0.14, 0.02), free).normalized()
		var folded := shoulder + way * ArmRig.UPPER
		elbow = shoulder + (elbow - shoulder).lerp(way * ArmRig.UPPER, ride).normalized() * ArmRig.UPPER
		wrist = wrist.lerp(folded + chest.basis * Vector3(side * 0.06, -0.47, 0.02).lerp(Vector3(side * 0.10, 0.06, -0.62), free), ride)
		normal = normal.lerp(chest.basis * Vector3(0.0, 0.94, 0.34).slerp(Vector3(0.0, 0.10, 0.99), free), ride).normalized()
	# Between two poses, or off a wall it was squeezed against, an arm may come out nearly straight:
	# it bends again, the forearm drawing in.
	if _pose != null and not arm.driven and _pose.velocity.length_squared() > 1.0 and (shoulder - elbow).angle_to(wrist - elbow) > ArmRig.BENT_MAX + 0.07:
		var gap := (wrist - shoulder).length()
		elbow = BodyRig.joint(shoulder, wrist, ArmRig.UPPER, maxf(ArmRig.fore(gap), FORE_LEAST), elbow - shoulder)
	arm.wrist = wrist
	arm.normal = normal
	arm.elbow = elbow
	var carrier: Transform3D = figure.parts[BodyRig.CARRIAGE_L + i]
	arm.mount = figure.root.global_position + carrier * Vector3(0.0, 0.0, BodyRig.RING)
	arm.shoulder = shoulder
	arm.frame = chest.basis


# Hanging, the elbows stand out to the sides of the chest, a little low and behind, and never in the deck.
func _under_deck(chest: Transform3D, shoulder: Vector3, elbow: Vector3, wrist: Vector3, normal: Vector3, side: float, weight: float) -> Vector3:
	var pole := chest.basis.x * side + Vector3.DOWN * 0.35 + chest.basis.z * 0.3
	var hung := BodyRig.joint(shoulder, wrist, ArmRig.UPPER, maxf(ArmRig.fore(shoulder.distance_to(wrist)), FORE_LEAST), pole)
	var way := (elbow - shoulder).normalized().slerp((hung - shoulder).normalized(), weight)
	if normal.y < Solver.CEILING_Y:
		var rise := wrist.y + ArmRig.CLAW_DEPTH - ELBOW_ROOM - shoulder.y
		if way.y * ArmRig.UPPER > rise:
			var y := clampf(rise / ArmRig.UPPER, -0.95, 0.95)
			var flat := Vector3(way.x, 0.0, way.z).normalized() * sqrt(1.0 - y * y)
			way = Vector3(flat.x, y, flat.z)
	return shoulder + way * ArmRig.UPPER


# An upper arm that would cut through the side of the chest goes out round it: the forearm slides out and
# the elbow takes the room that gives. It grows with the depth, so nothing jumps.
func _round_trunk(chest: Transform3D, shoulder: Vector3, elbow: Vector3, wrist: Vector3, i: int, delta: float) -> Vector3:
	var inverse := chest.affine_inverse()
	var from := inverse * shoulder
	var to := inverse * elbow
	var side := signf(from.x)
	var deep := 0.0
	for t: float in [0.45, 0.65, 0.85]:
		var p := from.lerp(to, t)
		var near := (1.0 - smoothstep(0.22, 0.42, absf(p.z))) * (1.0 - smoothstep(0.38, 0.55, p.y)) * smoothstep(-0.4, -0.2, p.y)
		deep = maxf(deep, (CHEST_HALF - p.x * side) * near)
	deep *= smoothstep(0.02, 0.10, absf(from.x))
	# Eased, so the elbow swells out and back without a jump.
	_swell[i] = move_toward(_swell[i], maxf(deep, 0.0), delta * SWELL_RATE)
	if _swell[i] <= 0.0:
		return elbow
	var fore := minf(elbow.distance_to(wrist) + _swell[i] * 2.6, ArmRig.FORE_MAX - 0.01)
	var way := elbow - shoulder
	return BodyRig.joint(shoulder, wrist, ArmRig.UPPER, fore, way)


# The elbow stands out at the side of the body, level with the shoulder or lower. While the body faces along the
# wall towards a claw, that claw's arm has to pass the body: on the side away from the wall at first, on the
# wall's side later. It changes over once, in one swing above the head, so it rests at the side at every angle.
func _elbow(shoulder: Vector3, wrist: Vector3, axis: Vector3, figure: Node, i: int, delta: float) -> Vector3:
	var wall: Vector3 = figure._wall_n
	var out := Vector3.UP.cross(wall) * (-1.0 if i == 0 else 1.0)
	var ahead := -Basis(Vector3.UP, figure._chest_yaw).z
	var past := smoothstep(0.15, 0.80, ahead.dot(out))
	var away := ahead.dot(wall)
	if away > -0.15:
		_inside[i] = true
	elif away < -0.28:
		_inside[i] = false
	var goal := 1.0 if _inside[i] else 0.0
	_over[i] = move_toward(_over[i], lerpf(goal, 0.5, figure._whirl), delta / SWING if past > 0.0 else 1.0)
	var gap := wrist - shoulder
	# Reaching far the forearm telescopes: the clearest way out, as the arm was posed.
	if gap.length() > Solver.REACH:
		var aside := (out * 0.9 + Vector3.DOWN * 0.3).slide(gap.normalized()).normalized()
		return shoulder + (gap.normalized() + aside).normalized() * ArmRig.UPPER
	# Always under the line to the claw, so a short arm folds downwards.
	var level := minf(clampf(gap.y * 0.35, -0.30, 0.05), gap.y / maxf(gap.dot(out), 0.35) - 0.30)
	var way := (out + wall * 0.12 + Vector3.UP * level).normalized()
	if past > 0.0:
		var outer := Vector3(out.x * 0.75, -0.55, out.z * 0.75) + wall * 0.25
		# Behind the back and close to the wall, as low as the upper arm's length leaves it.
		var inner := axis - ahead * 0.34 - shoulder
		inner -= wall * (inner.dot(wall) + (shoulder - wrist).dot(wall) + ArmRig.CLAW_DEPTH - ELBOW_ROOM)
		inner.y = 0.0
		inner.y = -sqrt(maxf(ArmRig.UPPER * ArmRig.UPPER - inner.length_squared(), 0.04))
		var top := (Vector3.UP + wall * 0.2).normalized()
		# Up over the head and down again behind the back.
		var behind := (Vector3.UP * 0.4 - ahead).normalized()
		var t := _over[i]
		var a := outer.normalized().slerp(top, t)
		var b := top.slerp(behind, t)
		var c := behind.slerp(inner.normalized(), t)
		way = way.slerp(a.slerp(b, t).slerp(b.slerp(c, t), t), past)
	# In a spin too fast for that the elbows stay up and the body turns under them.
	_up[i] = move_toward(_up[i], 1.0 if figure._whirl > 0.05 else 0.0, delta * UP_RATE)
	if _up[i] > 0.0:
		way = way.slerp((Vector3.UP * 1.3 + out * 0.8 + wall * 0.4).normalized(), smoothstep(0.0, 1.0, _up[i]))
	# Bent, with the forearm as short as that allows: the elbow swings out towards that way.
	var fore := maxf(ArmRig.fore(gap.length()), FORE_LEAST)
	var elbow := BodyRig.joint(shoulder, wrist, ArmRig.UPPER, fore, way)
	# Never into the wall.
	var room := (elbow - wrist).dot(wall) + ArmRig.CLAW_DEPTH
	if room < ELBOW_ROOM:
		var lift := clampf((shoulder - wrist).dot(wall) + ArmRig.CLAW_DEPTH - ELBOW_ROOM, -ArmRig.UPPER * 0.9, ArmRig.UPPER * 0.9)
		var r := sqrt(ArmRig.UPPER * ArmRig.UPPER - lift * lift)
		var flat := (elbow - shoulder).slide(wall).normalized()
		var to := gap.slide(wall)
		# Flat on the wall the arm folds further down instead, until the forearm has its length.
		var keep := fore if _pose != null and _pose.velocity.length_squared() > 1.0 else FORE_LEAST
		var least := acos(clampf((r * r + to.length_squared() - keep * keep) / maxf(2.0 * r * to.length(), 0.001), -1.0, 1.0))
		var open := to.signed_angle_to(flat, wall)
		if absf(open) < least:
			flat = to.normalized().rotated(wall, least * signf(open))
		elbow = shoulder - wall * lift + flat * r
	# Nor longer than it can: for a moment of the swing the elbow is drawn in towards the claw.
	return wrist + (elbow - wrist).limit_length(ArmRig.FORE_MAX - 0.01)


func reset() -> void:
	# A thrown arm cannot stay on a falling body: its claw would hang far off.
	var thrown := _view.claws[0].out or _view.claws[1].out
	super()
	if _ghost != null:
		_ghost.clear()
	if _player.figure != null and (_player.alive or thrown):
		_player.figure.hide_arms()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(_view):
		for limb in _view._limbs:
			if is_instance_valid(limb.root) and limb.root.get_parent() == null:
				limb.root.free()
		if is_instance_valid(_ghost):
			for limb in _ghost._limbs:
				if is_instance_valid(limb.root):
					limb.root.free()
