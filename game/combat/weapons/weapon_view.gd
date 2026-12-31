extends Node3D
## Moving parts and hand contacts for the sniper, pistol and knife.

const Tuning = preload("res://core/tuning.gd")
const Weapon = Tuning.Weapon
const Grips = preload("res://combat/rifle/grips.gd")
const BodyGrips = preload("res://combat/weapons/body_grips.gd")
const Hand = preload("res://combat/hands/rigid_hand.gd")
const KnifeMotion = preload("res://combat/weapons/knife_motion.gd")
const SCOPED_BLEND := 0.82
const SNIPER_BOLT_EJECT := 0.48
const SNIPER_BOLT_PULL := 0.39 # shares of the firing interval
const SNIPER_BOLT_PUSH := 0.54
const SCOPED_RECOIL_CUTOFF := 0.20
const TRIGGER_CURL: Array[Vector3] = Grips.TRIGGER
const PISTOL_SUPPORT: Array[Vector3] = [Vector3(0.45, 0.88, 0.55), Vector3(0.78, 0.91, 0.72),
	Vector3(0.95, 0.85, 0.62), Vector3(0.93, 1.03, 0.58), Vector3(0.10, 0.27, 0.22)]
# The free hand, low and loose, in camera space.
# Fingers round the handle, the thumb over the pommel.
const KNIFE_CURL: Array[Vector3] = [Vector3(0.519, 1.378, 0.972), Vector3(0.565, 1.619, 0.903), Vector3(0.711, 1.316, 0.887),
	Vector3(0.855, 1.106, 0.808), Vector3(0.450, 0.250, 0.250)]
const KNIFE_OFF_HAND := Vector3(-0.225, -0.255, -0.360)
# A closed fist: every finger rolled into the palm, the thumb laid across them.
const KNIFE_SUPPORT: Array[Vector3] = [Vector3(1.38, 1.72, 1.20), Vector3(1.42, 1.76, 1.22),
	Vector3(1.44, 1.76, 1.22), Vector3(1.46, 1.74, 1.20), Vector3(0.62, 0.78, 0.95)]

const MODELS := {
	Weapon.SNIPER: preload("res://combat/weapons/sniper.glb"),
	Weapon.PISTOL: preload("res://combat/weapons/pistol.glb"),
	Weapon.KNIFE: preload("res://combat/weapons/knife.glb"),
}
const LIGHTS := {
	Weapon.SNIPER: preload("res://combat/weapons/sniper_light.png"),
	Weapon.PISTOL: preload("res://combat/weapons/pistol_light.png"),
	Weapon.KNIFE: preload("res://combat/weapons/knife_light.png"),
}
const HIP := {
	Weapon.SNIPER: Vector3(0.162, -0.250, -0.392),
	Weapon.PISTOL: Vector3(0.112, -0.112, -0.480),
}
const AIM := {
	Weapon.SNIPER: Vector3(0.0, -0.105, -0.314),
	Weapon.PISTOL: Vector3(0.0, -0.060, -0.406),
}
const MUZZLE := {
	Weapon.SNIPER: Vector3(0.0, 0.013, -0.952),
	Weapon.PISTOL: Vector3(0.0, 0.030, -0.184),
}
const PORT := {
	Weapon.SNIPER: Vector3(0.061, 0.028, -0.021),
	Weapon.PISTOL: Vector3(0.025, 0.036, -0.014),
}
const MAG_CENTER := {
	Weapon.SNIPER: Vector3(0.0, -0.102, -0.066),
	Weapon.PISTOL: Vector3(0.0, -0.128, 0.141),
}

var kind: int
var look: ShaderMaterial
var magazine: MeshInstance3D
var moving: Node3D
var scope: Node3D
var right_wrist: Transform3D
var left_wrist: Transform3D
var right_curl: Array[Vector3]
var left_curl: Array[Vector3]
var offset := Vector3.ZERO
var angle := Vector3.ZERO
var recoil: float
var knife: KnifeMotion
var right_elbow := Vector3(0.61, -0.61, 0.51).normalized()
var left_elbow := Vector3(-0.42, -0.71, 0.57).normalized()
var _off_turn: Basis
var scope_blend: float
var _model: Node3D
var _left_hold: Transform3D
var _mag_hold: Transform3D
var _bolt_hold: Transform3D
var _right_hold: Transform3D
var _support_curl: Array[Vector3]


func setup(new_kind: int, material: ShaderMaterial) -> void:
	kind = new_kind
	look = material
	_model = (MODELS[kind] as PackedScene).instantiate() as Node3D
	add_child(_model)
	for mesh: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = look
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	magazine = _model.find_child("Magazine", true, false) as MeshInstance3D
	moving = _model.find_child("Bolt" if kind == Weapon.SNIPER else "Slide", true, false) as Node3D
	scope = _model.find_child("Scope", true, false) as Node3D
	_right_hold = Grips.TRIGGER_WRIST.orthonormalized()
	match kind:
		Weapon.SNIPER:
			_left_hold = BodyGrips.SNIPER_LEFT.orthonormalized()
			_support_curl = Grips.HANDGUARD
			_mag_hold = Grips.MAGAZINE_WRIST.orthonormalized()
			_mag_hold.origin += Vector3(-0.022, 0.020, -0.018)
			_bolt_hold = Transform3D(Hand.oriented(Vector3(-0.23, -0.85, -0.41), Vector3(0.92, -0.29, 0.06)),
				Vector3(0.132, 0.048, 0.100))
		Weapon.PISTOL:
			_left_hold = BodyGrips.PISTOL_LEFT.orthonormalized()
			_support_curl = PISTOL_SUPPORT
			_mag_hold = Grips.MAGAZINE_WRIST.orthonormalized()
			_mag_hold.origin = Vector3(-0.035, -0.158, 0.175)
		Weapon.KNIFE:
			knife = KnifeMotion.new()
			knife.rest(0.0)
			_right_hold = BodyGrips.KNIFE_REVERSE_RIGHT
			_off_turn = Hand.oriented(Vector3(0.30, 0.34, -0.89), Vector3(-0.82, 0.50, -0.09))
			_support_curl = KNIFE_SUPPORT
	pose(2.0, 0.0, false, 0.0)


func pose(age: float, blend: float, reloading: bool, reload: float) -> void:
	angle = Vector3.ZERO
	offset = Vector3.ZERO
	right_wrist = _right_hold
	left_wrist = _left_hold
	right_curl = KNIFE_CURL if kind == Weapon.KNIFE else TRIGGER_CURL
	left_curl = _support_curl
	scope_blend = 0.0
	recoil = 0.0
	match kind:
		Weapon.SNIPER:
			_sniper_action(age, blend, reloading)
		Weapon.PISTOL:
			_pistol_action(age, blend)
	if magazine != null:
		if reloading:
			_reload(reload)
		else:
			magazine.transform = Transform3D.IDENTITY
			magazine.show()


func _sniper_action(age: float, blend: float, reloading: bool) -> void:
	var phase := age / float(Tuning.WEAPONS[kind].interval)
	var grip := smoothstep(0.15, 0.34, phase) * (1.0 - smoothstep(0.72, 0.92, phase))
	var lift := smoothstep(0.30, 0.40, phase) * (1.0 - smoothstep(0.63, 0.73, phase))
	var pull := smoothstep(SNIPER_BOLT_PULL, SNIPER_BOLT_EJECT, phase) * (1.0 - smoothstep(SNIPER_BOLT_PUSH, 0.66, phase))
	var pivot := Vector3(0.0, 0.013, 0.067)
	var bolt_turn := Basis(Vector3.BACK, lift * 0.96)
	moving.transform = Transform3D(bolt_turn, pivot - bolt_turn * pivot + Vector3.BACK * (0.105 * pull))
	right_wrist = _right_hold.interpolate_with(moving.transform * _bolt_hold, grip)
	if grip > 0.58:
		right_curl = Grips.HANDLE
	var cycle := smoothstep(0.15, 0.32, phase) * (1.0 - smoothstep(0.70, 0.91, phase))
	var kick := _beat(age, 0.024, 0.23)
	recoil = kick
	offset = Vector3(-0.055 * cycle, -0.004 * cycle, kick * 0.097 - 0.047 * cycle) # up, so the bolt is in view
	angle = Vector3(kick * 0.23 + cycle * 0.09, cycle * 0.26, -cycle * 0.41)
	scope_blend = blend * (1.0 - cycle) * (1.0 - kick * SCOPED_RECOIL_CUTOFF)
	scope.visible = scope_blend < SCOPED_BLEND or reloading


func _pistol_action(age: float, blend: float) -> void:
	var kick := _beat(age, 0.017, 0.115)
	var cycle := _beat(age, 0.011, 0.070)
	moving.position.z = 0.045 * cycle
	recoil = kick
	offset = Vector3(0.0, 0.01 * kick, (0.042 - blend * 0.014) * kick)
	angle = Vector3(kick * 0.26, 0.0, kick * -0.045)


## The knife has its own poses: `draw_age` under DRAW_END shows the draw, else the strike `age` seconds old.
func pose_knife(variant: int, age: float, draw_age: float, time: float) -> void:
	if draw_age < KnifeMotion.DRAW_END:
		knife.draw(draw_age)
	elif age < KnifeMotion.DONE[variant]:
		knife.strike(variant, age, time)
	else:
		knife.rest(time)
	var reach: Vector3 = KnifeMotion.COUNTER[variant] * knife.effort
	var free := KNIFE_OFF_HAND.lerp(KnifeMotion.OFF_GUARD, knife.guard)
	right_wrist = _right_hold
	right_curl = KNIFE_CURL
	left_curl = _support_curl
	right_elbow = knife.elbow
	# The free hand stays by the body while the knife moves, and comes up to guard for the stab.
	left_wrist = knife.pose.affine_inverse() * Transform3D(_off_turn, free + reach)


func _reload(time: float) -> void:
	var heavy := kind == Weapon.SNIPER
	var lean := _beat(time, 0.19, 0.91) + 0.20 * _beat(time - 0.52, 0.09, 0.18)
	offset += Vector3(-0.047, 0.128 if heavy else 0.058, -0.063) * lean # the sniper rests lower
	angle += Vector3(0.26 if heavy else 0.38, 0.23, -0.53 if heavy else -0.72) * lean
	var lifted := smoothstep(0.28, 0.54, time)
	var seated := smoothstep(0.54, 0.62, time)
	var drop := smoothstep(0.090, 0.25, time)
	var arrive := Vector3(-0.117, -0.23, 0.066).lerp(Vector3(-0.015, -0.063, 0.038), lifted) * (1.0 - seated)
	var travel := Vector3(-0.026, -0.30, 0.075) * drop if time < 0.28 else arrive
	var turn := Basis.from_euler(Vector3(-0.38, 0.21, -0.33) * (drop if time < 0.28 else 1.0 - seated))
	var center: Vector3 = MAG_CENTER[kind]
	magazine.transform = Transform3D(turn, center - turn * center + travel)
	magazine.visible = time < 0.22 or time >= 0.32
	var grasp := smoothstep(0.04, 0.14, time) * (1.0 - smoothstep(0.62, 0.80, time))
	left_wrist = _left_hold.interpolate_with(magazine.transform * _mag_hold, grasp)
	if grasp > 0.55:
		left_curl = Grips.MAGAZINE
	if not heavy:
		var rack := _beat(time - 0.68, 0.09, 0.20)
		moving.position.z = 0.041 * rack
		var over := _left_hold
		over.origin += Vector3(-0.008, 0.112, -0.076 + moving.position.z)
		left_wrist = left_wrist.interpolate_with(over, smoothstep(0.63, 0.73, time) * (1.0 - smoothstep(0.80, 0.98, time)))


func show_optics(focused: bool) -> void:
	_model.visible = not focused


static func _beat(time: float, peak: float, end: float) -> float:
	return smoothstep(0.0, peak, time) * (1.0 - smoothstep(peak, end, time))
