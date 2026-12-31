extends Node3D
## Draws the arm parts from climber_arms.glb at the solver's joints, and fades the owner's own
## arm while it is in the way. Everyone else always sees it solid.

const Solver = preload("res://player/climber_arms/arm_solver.gd")
const Rig = preload("res://player/climber_arms/arm_rig.gd")
const Fade = preload("res://player/climber_arms/arm_fade.gd")
const ModelSet = preload("res://player/body/model_set.gd")
const Colors = preload("res://player/body/colors.gd")
const Claw = preload("res://player/climber_arms/arm_claw.gd")
const Boom = preload("res://player/climber_arms/arm_boom.gd")
# The set chosen by ModelSet.PLATED.
const MODEL: PackedScene = preload("res://player/climber_arms/climber_arms_plated.glb") if ModelSet.PLATED else preload("res://player/climber_arms/climber_arms.glb")
const SOLID := preload("res://player/climber_arms/arm.gdshader")
const FADED := preload("res://player/climber_arms/arm_faded.gdshader")
const DEPTH := preload("res://player/climber_arms/arm_depth.gdshader")
const Z_CLIP := 0.25
# A reaching arm is not drawn nearer to the eye than this: its housings would block the view.
const NEAR_CUT := 0.3
# Booster flame and the light it throws, per set, as on the bodies.
const FLAMES := [Color(1.0, 0.42, 0.16), Color(0.35, 0.62, 1.0)]
# The booster nozzle on the knuckle, in body space around the shoulder.
const NOZZLE := Vector3(0.0, 0.225, 0.105)
const NOZZLE_AIM := Vector3(0.0, 0.78, 0.62)
# Parts that throw a shadow; the rest are too small to matter.
const SHADOWS := ["Upper", "Elbow", "Rod", "Knuckle"]
# A forearm run out past its own length nests three thick stages, stretched from the parts it already has.
const STRETCHED := 1.0 # metres past FORE_MAX over which the stages grow to full size
# A claw thrown out: the cable leaves the forearm housing this far past the elbow.
const MOUTH := 0.45
# The fade is judged this often; it keeps moving in between. Screen tests are the costly part.
const JUDGE_EVERY := 0.065

class Limb:
	var root: Node3D
	var parts := {} # name -> MeshInstance3D
	var toes: Array[MeshInstance3D] = [] # struts from the hub
	var pads: Array[MeshInstance3D] = [] # blades on the wall
	var jet: MeshInstance3D
	var solid := ShaderMaterial.new()
	var depth := ShaderMaterial.new()
	var faded := ShaderMaterial.new()
	var fade := Fade.new()
	# What is already on the meshes, so that nothing is written twice.
	var arm: Solver.Arm
	var material: ShaderMaterial
	var stale := false # out of view: only what throws a shadow has been placed
	var body: Array = []
	var claw: Array = []
	var clip := -1.0
	var cut := -1.0
	var alpha := -1.0
	var state := -1
	var wait := INF # seconds since the fade was judged
	var boom: Boom
	var lined := false # posed along a thrown claw's line

var claws: Array[Claw] = [Claw.new(), Claw.new()] # filled by the driver
var _limbs: Array[Limb] = []
var _marked: Array[ShaderMaterial] = [ShaderMaterial.new(), ShaderMaterial.new()] # their finish on an opponent
var _glow: CanvasLayer
var _fire := StandardMaterial3D.new()
var _shine := Gradient.new()
var _discs := PackedVector4Array()
var _edges: Array[Node] = []


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var model := MODEL.instantiate()
	var meshes := {}
	for label: String in Rig.PARTS:
		meshes[label] = (model.find_child(label, true, false) as MeshInstance3D).mesh
	model.free()
	var flame := CylinderMesh.new()
	flame.top_radius = 0.0
	flame.bottom_radius = 0.5
	flame.height = 1.0
	flame.radial_segments = 8
	flame.rings = 0
	var fire := _fire
	fire.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fire.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fire.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for i in 2:
		var limb := Limb.new()
		limb.solid.shader = SOLID
		limb.depth.shader = DEPTH
		limb.faded.shader = FADED
		# All depth before any colour, so nothing inside the arm shows through.
		limb.depth.render_priority = -1
		limb.depth.next_pass = limb.faded
		limb.root = Node3D.new()
		limb.root.name = "Arm" + Rig.SIDES[i]
		add_child(limb.root)
		for label: String in Rig.PARTS:
			if label == "Toe" or label == "Pad":
				continue
			limb.parts[label] = _piece(limb, label, meshes[label], label in SHADOWS)
		for j in 3:
			limb.toes.append(_piece(limb, "Toe%d" % j, meshes["Toe"], false))
			limb.pads.append(_piece(limb, "Pad%d" % j, meshes["Pad"], false))
		limb.jet = MeshInstance3D.new()
		limb.jet.name = "Jet"
		limb.jet.mesh = flame
		limb.jet.material_override = fire
		limb.jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		limb.root.add_child(limb.jet)
		# Beside the limb, not in it: the body takes the limb's own nodes out of the tree.
		limb.boom = Boom.new()
		limb.boom.name = "Boom" + Rig.SIDES[i]
		add_child(limb.boom)
		_limbs.append(limb)
		limb.root.hide()
	var marked := Shader.new()
	marked.code = SOLID.code.replace("shader_type spatial;", "shader_type spatial;\nstencil_mode write, compare_always, 1;")
	for material in _marked:
		material.shader = marked
	_build_glow()
	set_scheme(0)


## Lights: 0 red, 1 blue. Plates: 0 black, 1 white.
func set_scheme(index: int, armour := 0) -> void:
	var colours := Colors.of(index, armour)
	var flame: Color = FLAMES[index]
	_fire.albedo_color = Color(flame, 0.85)
	_shine.set_color(0, Color(flame, 0.55))
	_shine.set_color(1, Color(flame, 0.0))
	for limb in _limbs:
		for material: ShaderMaterial in [limb.solid, limb.faded]:
			for label: String in colours:
				material.set_shader_parameter(label, colours[label])
		limb.boom.paint(colours)
	for material in _marked:
		for label: String in colours:
			material.set_shader_parameter(label, colours[label])


# Booster light on the two sides of the owner's view. It stays in the outer ninth.
func _build_glow() -> void:
	var texture := GradientTexture2D.new()
	texture.gradient = _shine
	texture.width = 64
	texture.height = 4
	_glow = CanvasLayer.new()
	_glow.layer = 0
	add_child(_glow)
	for right in 2:
		var edge := TextureRect.new()
		edge.texture = texture
		edge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		edge.anchor_left = 0.91 if right else 0.0
		edge.anchor_right = 1.0 if right else 0.09
		edge.anchor_bottom = 1.0
		edge.flip_h = right == 1
		_glow.add_child(edge)
		_edges.append(edge)
	_glow.hide()


func clear() -> void:
	hide()
	_glow.hide()
	for limb in _limbs:
		limb.fade.reset()
		limb.wait = INF
		limb.state = -1
		limb.boom.stow()
		limb.boom.spark.hide()
	for claw in claws:
		claw.out = false
		claw.phase = &"idle"
		claw.broke_age = 10.0


func set_boom_shadow(mode: GeometryInstance3D.ShadowCastingSetting) -> void:
	for limb in _limbs:
		limb.boom.set_shadow(mode)


func boom(i: int) -> Boom:
	return _limbs[i].boom


## `poses` are the arms to draw, between two ticks in the game and the solver's own otherwise.
## `opponents` are the screen rectangles of opponents in sight; `delta` paces the fade.
func present(solver: Solver, screen: Solver.Screen, exhaust_axis: Vector3 = Vector3.ZERO,
		poses: Array[Solver.Arm] = [], opponents: Array[Rect2] = [], delta: float = 1.0) -> void:
	_glow.visible = screen.enabled and solver.flash > 0.0
	if _glow.visible:
		for edge: TextureRect in _edges:
			edge.modulate.a = solver.flash
	for i in 2:
		var arm := solver.arms[i] if poses.is_empty() else poses[i]
		var limb := _limbs[i]
		limb.arm = arm
		var claw := claws[i]
		limb.boom.flash(claw.tip, claw.broke_age)
		if claw.out:
			_present_line(limb, arm, claw, screen.enabled)
			continue
		if limb.lined:
			# Back to the arm as it was: everything is written afresh.
			limb.lined = false
			limb.body = []
			limb.claw = []
			limb.clip = -1.0
			limb.boom.stow()
			(limb.parts["Rod"] as MeshInstance3D).show()
		if not arm.visible:
			limb.root.hide()
			limb.fade.reset()
			limb.wait = INF
			continue
		var seen := not screen.enabled or _in_view(screen, arm)
		var alpha := 1.0
		if screen.enabled:
			# A grab that is still bouncing is part of the landing, not of the climb.
			var climbing := arm.state != Solver.State.FLYING and not arm.jolt
			limb.wait += delta
			if limb.wait >= JUDGE_EVERY or arm.state != limb.state:
				_discs.clear()
				if seen:
					screen_discs(screen, arm, _discs)
				# A reach or a landing grab is there to be seen: solid unless it really is in the way.
				alpha = limb.fade.update(_discs, screen, opponents, climbing, delta,
						arm.state == Solver.State.FLYING or arm.jolt)
				# The second arm is judged half a turn after the first.
				limb.wait = JUDGE_EVERY * 0.5 if limb.state < 0 and i == 1 else 0.0
				limb.state = arm.state
			else:
				alpha = limb.fade.wait(delta)
		var shown := not (screen.enabled and limb.fade.fills)
		limb.root.visible = shown
		if not shown:
			continue
		var flying := screen.enabled and arm.state == Solver.State.FLYING
		var clip := Z_CLIP if flying else 1.0
		var cut := NEAR_CUT if flying else 0.0
		if clip != limb.clip or cut != limb.cut:
			limb.clip = clip
			limb.cut = cut
			for drawn_with: ShaderMaterial in [limb.solid, limb.faded, limb.depth]:
				drawn_with.set_shader_parameter(&"z_clip", clip)
				drawn_with.set_shader_parameter(&"near_cut", cut)
		if alpha != limb.alpha:
			limb.alpha = alpha
			limb.faded.set_shader_parameter(&"alpha", alpha)
		var material := limb.solid if alpha > 0.99 else limb.depth
		if material != limb.material:
			limb.material = material
			for mesh: MeshInstance3D in limb.root.get_children():
				if mesh != limb.jet:
					mesh.material_override = material
		limb.stale = not seen
		_pose(limb, arm, seen)
		limb.jet.visible = arm.booster
		if arm.booster:
			var out := exhaust_axis if not exhaust_axis.is_zero_approx() and not screen.enabled \
				else arm.frame * NOZZLE_AIM.normalized()
			var from := arm.shoulder + arm.frame * NOZZLE
			_place(limb.jet, from + out * 0.17, out, arm.frame.x, Vector3(0.1, 0.34, 0.1))


# A thrown claw is always solid and drawn at its true depth. Housings and claw keep their size;
# only the cable between them changes length.
func _present_line(limb: Limb, arm: Solver.Arm, claw: Claw, own: bool) -> void:
	var cut := NEAR_CUT if own else 0.0
	if not limb.lined or cut != limb.cut:
		limb.lined = true
		limb.cut = cut
		limb.clip = 1.0
		for drawn_with: ShaderMaterial in [limb.solid, limb.faded, limb.depth]:
			drawn_with.set_shader_parameter(&"z_clip", 1.0)
			drawn_with.set_shader_parameter(&"near_cut", cut)
		limb.boom.set_near_cut(cut)
	limb.root.show()
	limb.stale = false
	limb.fade.reset()
	limb.wait = INF
	limb.state = -1
	if limb.material != limb.solid:
		limb.material = limb.solid
		for mesh: MeshInstance3D in limb.root.get_children():
			if mesh != limb.jet:
				mesh.material_override = limb.solid
	limb.jet.hide()
	(limb.parts["Rod"] as MeshInstance3D).hide()
	var side := arm.frame.x
	var up := (arm.elbow - arm.shoulder).normalized()
	var reach := arm.wrist - arm.elbow
	var length := reach.length()
	var fore := reach / maxf(length, 0.001)
	(limb.parts["Knuckle"] as MeshInstance3D).transform = Transform3D(arm.frame, arm.shoulder)
	_place(limb.parts["Upper"], arm.shoulder, up, side)
	_place(limb.parts["Elbow"], arm.elbow, fore, side)
	_place(limb.parts["Sleeve"], arm.elbow, fore, side)
	_place(limb.parts["Middle"], arm.elbow + fore * clampf((length - Rig.SECTION) * 0.5, 0.0, 0.2), fore, side)
	var strut := arm.shoulder - arm.mount
	_place(limb.parts["Carrier"], arm.mount, strut.normalized(), side, Vector3(1.0, strut.length(), 1.0))
	_place(limb.parts["Wrist"], arm.wrist, arm.normal, side)
	for j in 3:
		var offset := Solver.claw_offset(arm.normal, j, Solver.TIP_RADIUS, 0.0)
		var shut := Rig.prong(arm.wrist, arm.normal, offset, Claw.CLOSED_REACH, 0.1)
		var spread := Rig.prong(arm.wrist, arm.normal, offset, -1.0, 0.0)
		for part in 2:
			var mesh := limb.toes[j] if part == 0 else limb.pads[j]
			var from := shut[part].lerp(spread[part], claw.open)
			var span := shut[part + 1].lerp(spread[part + 1], claw.open) - from
			_place(mesh, from, span.normalized(), arm.normal.cross(span), Vector3(1.0, span.length(), 1.0))
	# The cable runs from inside the housing to the back of the claw's hub.
	var back := arm.wrist + arm.normal * 0.05
	if (back - arm.elbow).dot(fore) > MOUTH:
		limb.boom.draw(arm.elbow + fore * MOUTH, back, claw.sag)
	else:
		limb.boom.stow()


# Whether a ball round the whole arm reaches into the view.
func _in_view(screen: Solver.Screen, arm: Solver.Arm) -> bool:
	var middle := (arm.shoulder + arm.elbow + arm.wrist) / 3.0
	var radius := sqrt(maxf(middle.distance_squared_to(arm.wrist),
			maxf(middle.distance_squared_to(arm.shoulder), middle.distance_squared_to(arm.elbow)))) + 0.4
	var at := screen.view * middle
	var depth := -at.z
	var half := screen.tan_half
	return depth > -radius and absf(at.x) - depth * half.x < radius * sqrt(1.0 + half.x * half.x) \
		and absf(at.y) - depth * half.y < radius * sqrt(1.0 + half.y * half.y)


# Nothing about the fade is still moving.
func settled() -> bool:
	return _limbs[0].fade.settled() and _limbs[1].fade.settled()


## Where the arm's bulk shows: shafts, housings and foot.
static func screen_discs(screen: Solver.Screen, arm: Solver.Arm, out: PackedVector4Array) -> void:
	# A reaching arm is cut off close to the eye, as the shader draws it.
	var clip := NEAR_CUT if arm.state == Solver.State.FLYING else 0.0
	screen.discs(arm.shoulder, arm.elbow, Rig.UPPER_RADIUS, out, clip)
	screen.discs(arm.elbow, arm.wrist, Rig.FORE_RADIUS, out, clip)
	screen.discs(arm.elbow, arm.elbow, Rig.ELBOW_RADIUS, out, clip)
	screen.discs(arm.shoulder, arm.shoulder + arm.frame.y * 0.1, Rig.KNUCKLE_RADIUS, out, clip)
	screen.discs(arm.wrist, arm.wrist + arm.normal * 0.1, Rig.HUB_RADIUS, out, clip)
	for j in 3:
		var ends := Rig.prong(arm.wrist, arm.normal, Solver.claw_offset(arm.normal, j, Solver.TIP_RADIUS, arm.roll), arm.drops[j], arm.knees[j])
		screen.discs(ends[0], ends[1], Rig.PRONG_RADIUS, out, clip)
		screen.discs(ends[1], ends[2], Rig.PRONG_RADIUS, out, clip)


func alpha(i: int) -> float:
	return _limbs[i].fade.alpha


# Places the parts that have moved. Out of view only those that throw a shadow.
func _pose(limb: Limb, arm: Solver.Arm, all: bool) -> void:
	var body: Array = [arm.shoulder, arm.elbow, arm.wrist, arm.mount, arm.frame, all]
	if body != limb.body:
		limb.body = body
		var side := arm.frame.x
		var up := (arm.elbow - arm.shoulder).normalized()
		var reach := arm.wrist - arm.elbow
		var length := reach.length()
		var fore := reach / length
		(limb.parts["Knuckle"] as MeshInstance3D).transform = Transform3D(arm.frame, arm.shoulder)
		_place(limb.parts["Upper"], arm.shoulder, up, side)
		_place(limb.parts["Elbow"], arm.elbow, fore, side)
		var run := smoothstep(Rig.FORE_MAX, Rig.FORE_MAX + STRETCHED, length)
		var thick := 1.0 + 0.22 * run
		_place(limb.parts["Rod"], arm.elbow, fore, side, Vector3(thick, length, thick))
		if all:
			var strut := arm.shoulder - arm.mount
			_place(limb.parts["Carrier"], arm.mount, strut.normalized(), side, Vector3(1.0, strut.length(), 1.0))
			# Sleeve over the first third, middle over two: each a step narrower, the rod the last.
			var third := length / 3.0
			var outer := lerpf(1.0, third * 1.15 / Rig.SECTION, run)
			var inner := lerpf(1.0, third * 1.10 / Rig.SECTION, run)
			var wide := 1.0 + 0.40 * run
			var less := 1.0 + 0.30 * run
			# (the sleeve's mesh starts 0.08 out from the elbow, and stays there)
			_place(limb.parts["Sleeve"], arm.elbow + fore * 0.08 * (1.0 - outer), fore, side, Vector3(wide, outer, wide))
			_place(limb.parts["Middle"], arm.elbow + fore * lerpf(maxf(0.0, (length - Rig.SECTION) * 0.5), third, run), fore, side,
					Vector3(less, inner, less))
	if all:
		_pose_claw(limb, arm)


func _pose_claw(limb: Limb, arm: Solver.Arm) -> void:
	var claw: Array = [arm.wrist, arm.normal, arm.drops, arm.knees, arm.roll, arm.frame.x]
	if claw == limb.claw:
		return
	limb.claw = claw
	_place(limb.parts["Wrist"], arm.wrist, arm.normal, arm.frame.x)
	for j in 3:
		var offset := Solver.claw_offset(arm.normal, j, Solver.TIP_RADIUS, arm.roll)
		# Spread while reaching, laid flat on the wall when planted.
		var ends := Rig.prong(arm.wrist, arm.normal, offset, arm.drops[j], arm.knees[j])
		for part in 2:
			var mesh := limb.toes[j] if part == 0 else limb.pads[j]
			var span := ends[part + 1] - ends[part]
			# Width along the wall, thickness away from it.
			_place(mesh, ends[part], span.normalized(), arm.normal.cross(span), Vector3(1.0, span.length(), 1.0))


# Places whatever was left out while the arm was out of view, for those who ask where it is.
func _catch_up(limb: Limb) -> void:
	if limb.stale and limb.arm != null:
		limb.stale = false
		_pose(limb, limb.arm, true)


# Puts a part at `origin` with its length along `axis`; `hint` fixes the roll.
func _place(part: MeshInstance3D, origin: Vector3, axis: Vector3, hint: Vector3, size := Vector3.ONE) -> void:
	var right := hint.slide(axis)
	if right.length_squared() < 0.01:
		right = Vector3.UP.slide(axis) if absf(axis.y) < 0.9 else Vector3.BACK.slide(axis)
	right = right.normalized()
	part.transform = Transform3D(Basis(right, axis, right.cross(axis)).scaled_local(size), origin)


func drawn() -> Array[MeshInstance3D]:
	var list: Array[MeshInstance3D] = []
	for limb in _limbs:
		_catch_up(limb)
		if limb.root.visible:
			for child: MeshInstance3D in limb.root.get_children():
				if child.visible:
					list.append(child)
	return list


# Where each drawn claw ends, in world space.
func claw_tips(i: int) -> PackedVector3Array:
	var tips := PackedVector3Array()
	_catch_up(_limbs[i])
	if _limbs[i].root.visible:
		for toe in _limbs[i].pads:
			tips.append(toe.global_transform * Vector3(0.0, 1.0, 0.0))
	return tips


func _piece(limb: Limb, label: String, mesh: Mesh, shadow: bool) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = limb.root.name + label
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	limb.root.add_child(instance)
	return instance
