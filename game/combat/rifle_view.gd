extends Node3D
## Camera-relative handling and world-space magazine debris. Gameplay lives in Carbine.

const Tuning = preload("res://core/tuning.gd")
const ShotEffects = preload("res://combat/shot_effects.gd")
const Hand = preload("res://combat/hands/rigid_hand.gd")
const Grips = preload("res://combat/rifle/grips.gd")
const Colors = preload("res://player/body/colors.gd")
const AlternateView = preload("res://combat/weapons/weapon_view.gd")
const KnifeMotion = AlternateView.KnifeMotion
const Assembly = preload("res://combat/weapons/assembly.gd")
const Weapon = Tuning.Weapon
const MODEL := preload("res://combat/rifle/rifle.glb")
const LOOK := preload("res://combat/rifle/view.gdshader")
const RIFLE_LIGHT := preload("res://combat/rifle/rifle_light.png")
# By body: jetpack, climber. Right arm, left arm.
const ARMS := [
	[preload("res://combat/hands/heavy_right.res"), preload("res://combat/hands/heavy_left.res")],
	[preload("res://combat/hands/climber_right.res"), preload("res://combat/hands/climber_left.res")],
]
const ARM_LIGHTS: Array[Texture2D] = [preload("res://combat/hands/heavy_light.png"), preload("res://combat/hands/climber_light.png")]
const SIGHT := preload("res://combat/rifle/sight.gdshader")
const FLASH := ShotEffects.FLASH_SHADER
const SCOPE := preload("res://combat/weapons/scope.gdshader")
const BLADE_TRAIL := preload("res://combat/weapons/blade_trail.gdshader")

const HIP := Vector3(0.135, -0.158, -0.294)
const HIP_TURN := Vector3(0.0, 0.035, 0.012)
const ADS := Vector3(0.0, -0.0935, -0.193)
const MUZZLE := Vector3(0.0, 0.012, -0.679)
const PORT := Vector3(0.03, 0.016, -0.035)
const BOLT_CYCLE := 0.071
# Camera space, right and left: where the upper arms hang from while the knife is out.
const SHOULDERS: Array[Vector3] = [Vector3(0.27, -0.46, 0.04), Vector3(-0.29, -0.46, 0.04)]
const GLOW_THRESHOLD := 0.25
# By Weapon, the guns: where the draw holds them up to be seen, and the turn (muzzle to the left, top toward the eye).
const PRESENT_AT: Array[Vector3] = [Vector3(-0.015, 0.062, -0.085), Vector3(0.0, 0.085, -0.16), Vector3(-0.012, 0.012, -0.03)]
const PRESENT_TURN := Vector3(0.06, 0.66, -0.20)
const SWAY_LIMIT := 0.05
const MAG_CENTER := Vector3(0.0, -0.119, -0.058)
const TRAIL_STEPS := 20
const TRAIL_FADE := 0.02 # seconds after the strike ends that the trail starts to die
const TRAIL_GONE := 0.05 # seconds after the follow-through that it is gone
const CORE_GLOW := 2.6 # view.gdshader's own, and what a strike adds to the blade's
const STRIKE_GLOW := 6.0
# Metres each blade segment runs out on the stab, root to tip.
const FLEX: Array[float] = [0.007, 0.017, 0.030]

# Arcs of the left hand between two holds, solved by art/first_person/fit_path.py to stay clear of the rifle:
# metres and radians added at half way.
const AIM_ARC: Array[Vector3] = [Vector3.ZERO, Vector3(0.16, -0.34, -0.09)]
const REACH_ARC: Array[Vector3] = [Vector3(0.025, -0.023, -0.008), Vector3(-0.27, 0.09, -0.75)]
const RACK_ARC: Array[Vector3] = [Vector3(-0.013, 0.012, -0.003), Vector3(0.29, -0.15, -0.10)]
const SETTLE_ARC: Array[Vector3] = [Vector3(-0.001, 0.0, 0.0), Vector3(0.43, 0.02, 0.08)]

const EJECT := 0.115
const SEAT := 0.60
const RACK := 0.875
const RETURN := 1.45
const RELOAD_CUES: Array[float] = [EJECT, SEAT, RACK]

# Seconds, degrees and metres. The first recoil of the wrist releases the magazine.
const RELOAD_BEATS: Array[float] = [0.0, 0.055, EJECT, 0.20, 0.43, 0.565, SEAT, 0.645, 0.75, RACK, 0.95, 1.08, 1.29, RETURN]
const RELOAD_ANGLES: Array[Vector3] = [
	Vector3.ZERO, Vector3(-3, -5, 11), Vector3(13, 18, -38), Vector3(8, 13, -26),
	Vector3(9, 9, -23), Vector3(13, 8, -26), Vector3(5, 5, -17), Vector3(12, 8, -24),
	Vector3(9, 7, -18), Vector3(15, -2, -11), Vector3(6, 5, -18), Vector3(9, 6, -15),
	Vector3(-2, -2, 5), Vector3.ZERO,
]
const RELOAD_OFFSETS: Array[Vector3] = [
	Vector3.ZERO, Vector3(0.035, -0.013, 0.012), Vector3(-0.075, 0.058, -0.042),
	Vector3(-0.028, 0.031, -0.028), Vector3(0.012, 0.017, -0.025),
	Vector3(0.016, 0.020, -0.016), Vector3(0.008, 0.058, -0.019),
	Vector3(0.015, 0.010, -0.022), Vector3(0.018, 0.026, -0.03),
	Vector3(0.028, 0.024, 0.013), Vector3(0.017, 0.035, -0.025), Vector3(0.010, 0.020, -0.022),
	Vector3(-0.009, -0.007, 0.005), Vector3.ZERO,
]

var body := -1 # whose arms these are, and in which colours
var slot := -1
var armour := 0
var active_weapon := -1
var _models: Array[AlternateView] = [] # indexed by Weapon
var _alternate: AlternateView
var assembled := 1.0 # 0 folded, 1 whole: how far the weapon in hand has put itself together
var _draw_cue := 0 # draw sounds played since the weapon in hand began to put itself together
var _drawing := false # the weapon asked for is in hand and still putting itself together
var _rifle_draw := -1.0 # u of the rifle's own draw while the hands bring it out, else -1
var _piece_rows := PackedVector4Array()
var _rifle_model: Node3D
var _rifle_sight: MeshInstance3D
var _scope_reticle: MeshInstance3D
var _blade_trail: MeshInstance3D
var _blade_look: ShaderMaterial
var _trails: Array[ArrayMesh] = [] # one per slash, built once
var _variant := 0
var _hit_at := 10.0 # age of the strike when the blade landed on something
var _knife_time: float
var _core_glow := 0.0
var _flexed := false
var _other_reload_cue: int
var _other_reload_time := 1.0
var _bolt_cue := 2 # sniper bolt sounds played since the last shot
var _grab_age := 1.0 # the weapon's jolt from a claw on the wall
var _grab_strength: float
var _pull_count: int
var _arm_phase: int
var _rifle_look := _look(RIFLE_LIGHT)
var _dropped_look := _look(RIFLE_LIGHT, 1.0)
var _arm_look := _look(ARM_LIGHTS[0])
var _magazine: Node3D
var _bolt: Node3D
var _handle: Node3D
var _flash: MeshInstance3D
var _flash_look: ShaderMaterial
var _flash_time: float
var _heat: float
var _shot_age: float
var _kick_side: float
var _sway: Vector2
var _last_look: Vector2
var _airborne: float
var _spawn_age: float
var _frustum_half := tan(deg_to_rad(40.0))
var _brace_age: float
var _brace_impact: float
var _previous_y: float
var _grounded: bool
var _has_pose: bool
var _was_reloading: bool
var _last_reload_time: float
var _reload_cue: int

var _right := Hand.new()
var _left := Hand.new()
var _right_grip := Grips.TRIGGER_WRIST.orthonormalized()
var _left_grip := Grips.HIP_GRIP_WRIST.orthonormalized()
var _sight_grip := Grips.HANDGUARD_WRIST.orthonormalized()
var _mag_grip := Grips.MAGAZINE_WRIST.orthonormalized()
var _rack_grip := Grips.HANDLE_WRIST.orthonormalized()
var _curls: Array[Vector3] # of the left hand this frame
var _curl_buffer: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]

var _dropped: Node3D
var _drop_pose: Transform3D
var _drop_velocity: Vector3
var _drop_age: float


func _ready() -> void:
	_models.resize(Tuning.WEAPONS.size())
	_piece_rows.resize(Assembly.PIECES * 3)
	var model := MODEL.instantiate() as Node3D
	_rifle_model = model
	add_child(model)
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = _rifle_look
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.extra_cull_margin = 0.5 # pieces start outside the mesh's own box
	_magazine = model.find_child("Magazine", true, false)
	_bolt = model.find_child("Bolt", true, false)
	_handle = model.find_child("Handle", true, false)
	_make_dropped_magazine()
	_rifle_sight = _quad(Vector2(0.041, 0.038), Vector3(0.0, 0.0935, -0.062), SIGHT)
	_flash = _quad(Vector2(0.34, 0.34), MUZZLE + Vector3(0, 0, -0.024), FLASH)
	_flash_look = _flash.mesh.surface_get_material(0) as ShaderMaterial
	_flash.extra_cull_margin = 0.2
	for kind: int in AlternateView.MODELS:
		var alt := AlternateView.new()
		alt.name = Tuning.WEAPONS[kind].name.capitalize()
		alt.setup(kind, _look(AlternateView.LIGHTS[kind]))
		alt.hide()
		add_child(alt)
		_models[kind] = alt
	_scope_reticle = _quad(Vector2(0.104, 0.104), Vector3(0.0, 0.105, 0.095), SCOPE)
	_blade_look = ShaderMaterial.new()
	_blade_look.shader = BLADE_TRAIL
	for variant in KnifeMotion.STRIKES.size():
		_trails.append(_trail_mesh(variant))
	_blade_trail = MeshInstance3D.new()
	_blade_trail.mesh = _trails[0]
	_blade_trail.material_override = _blade_look
	_blade_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_blade_trail)
	_blade_trail.hide()
	_scope_reticle.hide()
	_build_arms()
	reset()


# The path of the edge through one strike, in camera space: tip outside, mid blade inside.
func _trail_mesh(variant: int) -> ArrayMesh:
	var path := KnifeMotion.new()
	path.rest(0.0)
	var points := PackedVector3Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	for i in TRAIL_STEPS + 1:
		var share := float(i) / TRAIL_STEPS
		path.strike(variant, lerpf(KnifeMotion.WIND[variant], KnifeMotion.END[variant], share), 0.0)
		points.append(path.pose * KnifeMotion.TIP)
		points.append(path.pose * KnifeMotion.TIP.lerp(KnifeMotion.GRIP, 0.55))
		uv.append(Vector2(share, 0.0))
		uv.append(Vector2(share, 1.0))
		if i < TRAIL_STEPS:
			var a := i * 2
			indices.append_array(PackedInt32Array([a, a + 1, a + 2, a + 2, a + 1, a + 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _make_dropped_magazine() -> void:
	_dropped = Node3D.new()
	_dropped.name = "EjectedMagazine"
	_dropped.top_level = true
	_dropped.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_dropped)
	var old := (_magazine as MeshInstance3D).duplicate() as MeshInstance3D
	old.material_override = _dropped_look
	old.position = -MAG_CENTER
	_dropped.add_child(old)


func _build_arms() -> void:
	_right.name = "RightArm"
	_left.name = "LeftArm"
	for arm: Hand in [_right, _left]:
		add_child(arm)
		arm.assemble(arm == _right)
		arm.shown.material_override = _arm_look
	dress(0, 0)


# The held model is drawn close to the eye in depth, so walls do not cut it; what falls into the world is not.
static func _look(light: Texture2D, near_clip := 0.25) -> ShaderMaterial:
	var look := ShaderMaterial.new()
	look.shader = LOOK
	look.set_shader_parameter(&"light_tex", light)
	look.set_shader_parameter(&"near_clip", near_clip)
	return look


## The arms of this body, and arms and rifle in this player's colours.
func dress(new_body: int, new_slot: int, new_armour := 0) -> void:
	if body != new_body:
		body = new_body
		_right.shown.mesh = ARMS[body][0]
		_left.shown.mesh = ARMS[body][1]
		_arm_look.set_shader_parameter(&"light_tex", ARM_LIGHTS[body])
	if slot != new_slot or armour != new_armour:
		slot = new_slot
		armour = new_armour
		for look: ShaderMaterial in [_rifle_look, _dropped_look, _arm_look]:
			Colors.paint(look, slot, armour)
		for alternate: AlternateView in _models:
			if alternate != null:
				Colors.paint(alternate.look, slot, armour)


func _quad(size: Vector2, at: Vector3, shader: Shader) -> MeshInstance3D:
	var mesh := QuadMesh.new()
	mesh.size = size
	var material := ShaderMaterial.new()
	material.shader = shader
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	return instance


func reset(kind: int = Weapon.RIFLE) -> void:
	_equip(kind)
	_assemble(1.0)
	_flash_time = 0.0
	_heat = 0.0
	_rifle_look.set_shader_parameter(&"barrel_heat", 0.0)
	_shot_age = 2.0
	_variant = 0
	_hit_at = 10.0
	_light_blade(0.0, 0.0)
	_kick_side = 0.0
	_sway = Vector2.ZERO
	_airborne = 0.0
	_spawn_age = 0.0
	_brace_age = 1.0
	_brace_impact = 0.0
	_has_pose = false
	_reload_cue = 0
	_was_reloading = false
	_last_reload_time = 0.0
	_drop_age = 1.0
	_grab_age = 1.0
	_bolt_cue = 2
	_flash.hide()
	_scope_reticle.hide()
	_blade_trail.hide()
	_dropped.hide()
	_bolt.position.z = 0.0
	_restore_magazine()
	position = HIP + Vector3(0.055, -0.26, 0.10)
	rotation = HIP_TURN + Vector3(-0.43, 0.16, 0.28)
	_pose_arms(_left_grip, 0.0)
	_left.fingers(Grips.HIP_GRIP, Grips.HIP_GRIP)
	_right.fingers(Grips.TRIGGER, Grips.TRIGGER)


func _equip(kind: int) -> void:
	if active_weapon == kind:
		return
	if _alternate != null:
		_alternate.hide()
	if active_weapon >= 0:
		_assemble(1.0) # leave the old one whole
	active_weapon = kind
	_alternate = _models[kind]
	if _alternate != null:
		_alternate.show()
	_rifle_model.visible = kind == Weapon.RIFLE
	_rifle_sight.visible = kind == Weapon.RIFLE
	_right.shown.show()
	_left.shown.show()
	_scope_reticle.hide()
	_blade_trail.hide()
	_light_blade(0.0, 0.0)
	_flash_time = 0.0
	_flash.hide()
	_dropped.hide()
	_shot_age = 2.0
	_was_reloading = false
	_other_reload_time = 1.0
	_bolt_cue = 2
	_restore_magazine()


# Folds the old weapon as it drops away, then puts the new one together as it comes up.
# Each piece sounds as it locks, at the moments of Assembly.SOUNDS. The count starts over whenever the weapon
# asked for is newly the one in hand, so one asked back while still going away is not heard locking what it kept.
func _draw_audio(carbine) -> void:
	if not carbine.is_switching() or active_weapon != carbine.weapon:
		_drawing = false
		return
	var moments: Array = Assembly.SOUNDS[carbine.weapon]
	if not _drawing:
		_drawing = true
		_draw_cue = 0
		while _draw_cue < moments.size() and moments[_draw_cue][1] < assembled:
			_draw_cue += 1
	if carbine.audio == null:
		return
	while _draw_cue < moments.size() and assembled >= moments[_draw_cue][1]:
		carbine.audio.draw_step(_draw_cue, carbine.weapon)
		_draw_cue += 1


func _update_assembly(carbine, fresh: bool) -> void:
	if not carbine.is_switching():
		_assemble(1.0)
		return
	var progress: float = carbine.draw_progress()
	var stowing := 1.0 - smoothstep(0.0, carbine.HOLSTER_SHARE, progress)
	var u := Assembly.along(carbine.weapon, progress)
	if active_weapon != carbine.weapon:
		u = minf(assembled, stowing)
	elif not fresh:
		u = maxf(u, minf(assembled, stowing)) # asked back while it was still going away
	_assemble(u)


func _assemble(u: float) -> void:
	var whole := u >= 1.0
	var look: ShaderMaterial = _rifle_look if _alternate == null else _alternate.look
	_rifle_sight.visible = active_weapon == Weapon.RIFLE and whole
	if whole and assembled >= 1.0:
		return
	assembled = u
	look.set_shader_parameter(&"assembling", not whole)
	if not whole:
		Assembly.fill(active_weapon, u, _piece_rows)
		look.set_shader_parameter(&"pieces", _piece_rows)


func kick(kind := -1) -> void:
	# The heavy swing is the knife too.
	var heavy := kind == Weapon.KNIFE_HEAVY
	if heavy:
		kind = Weapon.KNIFE
	if kind >= 0:
		_equip(kind)
	if active_weapon == Weapon.KNIFE:
		# Forehand, then backhand; a pause or a stab starts the chain over.
		var chained := _shot_age < KnifeMotion.COMBO_RESET and _variant != KnifeMotion.HEAVY
		_variant = KnifeMotion.HEAVY if heavy else ((_variant + 1) % KnifeMotion.VARIANTS if chained else 0)
		_alternate.knife.begin()
		_hit_at = 10.0
		_shot_age = 0.0
		return
	_shot_age = 0.0
	_kick_side = randf_range(-1.0, 1.0)
	if active_weapon == Weapon.SNIPER:
		_bolt_cue = 0
	if active_weapon == Weapon.RIFLE:
		_heat = minf(_heat + 0.095, 1.0)
	_flash_time = _flash_duration()
	_flash.position = _muzzle() - Vector3.BACK * 0.024
	_flash.rotation.z = randf() * TAU
	_flash_look.set_shader_parameter(&"seed", randf())
	_flash_look.set_shader_parameter(&"shape", float(randi_range(0, ShotEffects.FLASH_SHAPES - 1)) / float(ShotEffects.FLASH_SHAPES - 1))
	_flash_look.set_shader_parameter(&"flash_age", 0.0)
	_flash.show()


## The blade met something: the weapon holds for a moment. Only the drawn pose, never the game.
func knife_landed() -> void:
	if active_weapon == Weapon.KNIFE:
		_hit_at = maxf(_shot_age, KnifeMotion.LAND[_variant]) # hold the pose of the contact


func muzzle_transform() -> Transform3D:
	return global_transform.translated_local(_muzzle())


func _muzzle() -> Vector3:
	return AlternateView.MUZZLE.get(active_weapon, MUZZLE)


func _flash_duration() -> float:
	if active_weapon == Weapon.SNIPER:
		return ShotEffects.FLASH_LIFE * 1.42
	if active_weapon == Weapon.PISTOL:
		return ShotEffects.FLASH_LIFE * 0.70
	return ShotEffects.FLASH_LIFE


func muzzle_position() -> Vector3:
	return muzzle_transform().origin


func muzzle_heat() -> float:
	return _heat if active_weapon == Weapon.RIFLE else 0.0


func port_transform() -> Transform3D:
	if active_weapon == Weapon.SNIPER:
		return global_transform.translated_local(AlternateView.PORT[active_weapon] + Vector3.BACK * (_alternate.moving.position.z * 0.68))
	if active_weapon == Weapon.PISTOL:
		return global_transform.translated_local(AlternateView.PORT[active_weapon])
	return global_transform.translated_local(PORT + Vector3.BACK * (_bolt.position.z * 0.35))


func port_velocity() -> Vector3:
	if active_weapon == Weapon.SNIPER:
		return global_basis * Vector3(randf_range(1.0, 1.45), randf_range(0.52, 0.75), randf_range(0.48, 0.72))
	if active_weapon == Weapon.PISTOL:
		return global_basis * Vector3(randf_range(2.0, 2.65), randf_range(0.78, 1.30), 0.30)
	return global_basis * Vector3(randf_range(1.65, 2.20), randf_range(0.65, 1.05), randf_range(0.18, 0.62))


func _update_firing(delta: float, blend: float) -> void:
	if _flash_time > 0.0:
		_flash_time -= delta
		_flash.visible = _flash_time > 0.0
		var scale_factor := 1.64 if active_weapon == Weapon.SNIPER else (0.59 if active_weapon == Weapon.PISTOL else 1.0)
		_flash.scale = Vector3.ONE * lerpf(1.0, 0.41, blend) * scale_factor
		_flash_look.set_shader_parameter(&"flash_age", 1.0 - _flash_time / _flash_duration())
	if _heat > 0.0:
		var glowing := _heat > GLOW_THRESHOLD
		_heat = maxf(0.0, _heat - delta * 0.26)
		if glowing:
			_rifle_look.set_shader_parameter(&"barrel_heat", smoothstep(GLOW_THRESHOLD, 0.94, _heat))
	var cycling := active_weapon == Weapon.RIFLE and _shot_age < BOLT_CYCLE
	_shot_age = minf(_shot_age + delta, 2.0)
	if cycling:
		_bolt.position.z = 0.047 * smoothstep(0.0, 0.013, _shot_age) * (1.0 - smoothstep(0.025, BOLT_CYCLE, _shot_age))
		_handle.position.z = _bolt.position.z * 0.65


# Called once per rendered frame for the local player.
func update(player, delta: float) -> void:
	# A stand-in player in the weapon previews has no armour to tell.
	dress(player.rig, player.color_slot(), player.armour_id() if player.has_method(&"armour_id") else 0)
	var carbine = player.carbine
	var fresh: bool = active_weapon != carbine.shown_weapon()
	_equip(carbine.shown_weapon())
	_update_assembly(carbine, fresh)
	_draw_audio(carbine)
	_rifle_draw = -1.0
	if active_weapon == Weapon.RIFLE and carbine.weapon == Weapon.RIFLE and carbine.is_switching():
		if carbine.draw_progress() >= carbine.HOLSTER_SHARE:
			_rifle_draw = Assembly.along(Weapon.RIFLE, carbine.draw_progress())
	var reloading: bool = carbine.is_reloading()
	var reload_progress: float = carbine.reload_progress()
	var aiming: bool = carbine.ads and not reloading
	carbine.ads_blend = lerpf(carbine.ads_blend, 1.0 if aiming else 0.0, _weight(Tuning.ADS_BLEND_RATE, delta))
	var blend: float = smoothstep(0.0, 1.0, carbine.ads_blend)
	var loose := 1.0 - blend

	_update_firing(delta, blend)
	_update_sway(player, delta)
	_update_grab(player, delta)
	if _alternate != null:
		_update_alternate(player, delta, blend, reloading, reload_progress)
		return
	var reload_time := reload_progress * Tuning.RELOAD_DURATION
	var recoil := _pulse(_shot_age, 0.016, 0.095) - 0.12 * _pulse(_shot_age - 0.064, 0.028, 0.061)
	_right.fingers(Grips.TRIGGER, Grips.TRIGGER, 0.0, 1.0 - smoothstep(0.026, 0.088, _shot_age))

	# A short punch of the lens: the middle of the screen stays on the aim.
	player.camera.fov += _pulse(_shot_age, 0.016, 0.085) * lerpf(0.5, 1.6, loose) * Settings.camera_motion
	_frustum_half = tan(deg_to_rad(player.camera.fov * 0.5))

	var local: Vector3 = player.global_basis.inverse() * player.velocity
	_update_brace(player.mode == player.Mode.GROUND, local.y, delta)
	_airborne = lerpf(_airborne, clampf(local.y / 14.0, -1.0, 1.0), _weight(9.0, delta))
	var bob: Vector2 = player.camera.bob
	var boost: float = player.camera.boost_amount
	var brace := (_pulse(_brace_age, 0.043, 0.22) - 0.23 * _pulse(_brace_age - 0.13, 0.05, 0.16)) * _brace_impact
	_spawn_age = minf(_spawn_age + delta, 1.0)
	var raise := (1.0 - smoothstep(0.015, 0.32, _spawn_age)) - 0.07 * _pulse(_spawn_age - 0.23, 0.09, 0.25)
	var reload := _rifle_reload(reload_time) if reloading else Transform3D.IDENTITY

	var at := HIP.lerp(ADS, blend)
	if reloading:
		at += Vector3(0.0, 0.018, -0.035) * smoothstep(0.02, 0.20, reload_time) * (1.0 - smoothstep(1.08, RETURN, reload_time))
	at += Vector3(bob.x * 0.011, bob.y * 0.013, 0.0) * loose
	at += Vector3(_sway.x * 0.35, -_airborne * 0.021 - boost * 0.017 - brace * 0.053, boost * 0.036) * loose
	at += Vector3(0.055, -0.26, 0.10) * raise * loose
	at.y += recoil * 0.014 * loose
	at.z += recoil * lerpf(0.030, 0.085, loose) + (boost * 0.018 + absf(brace) * 0.018) * blend
	var turned := HIP_TURN + Vector3(
		_sway.y * 0.9 + recoil * 0.17 - _airborne * 0.060 + boost * 0.075 - brace * 0.15,
		_sway.x * 0.9 + recoil * _kick_side * 0.045,
		-_sway.x * 0.8 + recoil * _kick_side * 0.10 - local.x * 0.003)
	turned += Vector3(-0.43, 0.16, 0.28) * raise
	turned += Vector3(0.03, -0.055, 0.11) * sin(blend * PI)
	var grab := _grab() * loose
	at += Vector3(0.0, -0.013, 0.008) * grab
	turned.x -= 0.035 * grab
	var clack := Assembly.jolt(assembled) if _rifle_draw < 0.0 else 0.0
	position = at + reload.origin + Vector3(0.0, -0.007, 0.012) * clack
	basis = Basis.IDENTITY if aiming else Basis.from_euler(turned * loose) * reload.basis
	if _rifle_draw < 0.0:
		_present()
		_apply_stow(carbine.stow_weight())
	else:
		_pose_rifle_draw(_rifle_draw)
	_update_magazine(player, reloading, reload_time, delta)
	var support := _reload_hand(reload_time, blend) if reloading else _hold(blend)
	if _rifle_draw >= 0.0:
		support = _draw_hand(support, _rifle_draw)
	_left.fingers(_curls, _curls)
	_pose_arms(support, boost + brace * 0.60 + recoil * 0.35)
	_has_pose = true


func _update_sway(player, delta: float) -> void:
	var look: Vector2 = player.view_look()
	if _has_pose:
		var turn := Vector2(wrapf(look.x - _last_look.x, -PI, PI), look.y - _last_look.y)
		_sway = (_sway - turn * 0.55).limit_length(SWAY_LIMIT)
	_last_look = look
	_sway *= exp(-11.0 * delta)


func _update_alternate(player, delta: float, blend: float, reloading: bool, progress: float) -> void:
	var alt := _alternate
	var stow: float = player.carbine.stow_weight()
	var is_knife := active_weapon == Weapon.KNIFE
	var age := _shot_age
	if is_knife:
		_knife_time = fmod(_knife_time + delta, 600.0)
		var drawing: bool = player.carbine.is_switching() and player.carbine.weapon == Weapon.KNIFE
		var draw_age: float = player.carbine.draw_progress() * Tuning.WEAPONS[Weapon.KNIFE].draw if drawing else 1.0
		if drawing:
			stow = 0.0 # the draw is its own motion
		if age > _hit_at:
			var hold := KnifeMotion.HOLD[_variant]
			var owed := hold * (1.0 - smoothstep(_hit_at + hold, _hit_at + hold + KnifeMotion.CATCH_UP, age))
			age = maxf(_hit_at, age - owed)
		alt.pose_knife(_variant, age, draw_age, _knife_time)
	else:
		alt.pose(_shot_age, blend, reloading, progress)
	if active_weapon == Weapon.SNIPER:
		player.camera.fov = lerpf(player.camera.fov, Tuning.SNIPER_ADS_FOV, smoothstep(0.0, 0.98, alt.scope_blend))
	_scope_reticle.visible = active_weapon == Weapon.SNIPER and alt.scope_blend >= AlternateView.SCOPED_BLEND and stow < 0.01 and not reloading
	alt.show_optics(_scope_reticle.visible)
	_right.shown.visible = not _scope_reticle.visible
	_left.shown.visible = not _scope_reticle.visible
	_blade_trail.visible = (is_knife and age > KnifeMotion.WIND[_variant] and age < KnifeMotion.END[_variant] + TRAIL_GONE
		and stow < 0.01)
	_frustum_half = tan(deg_to_rad(player.camera.fov * 0.5))
	var loose := 1.0 - blend
	var local: Vector3 = player.global_basis.inverse() * player.velocity
	_update_brace(player.mode == player.Mode.GROUND, local.y, delta)
	_airborne = lerpf(_airborne, clampf(local.y / 14.0, -1.0, 1.0), _weight(9.0, delta))
	var brace := _pulse(_brace_age, 0.043, 0.22) * _brace_impact
	var bob: Vector2 = player.camera.bob
	var boost: float = player.camera.boost_amount
	var hip: Vector3 = alt.knife.pose.origin if is_knife else AlternateView.HIP[active_weapon]
	position = hip.lerp(AlternateView.AIM.get(active_weapon, hip), blend) + alt.offset
	position += Vector3(bob.x * 0.012 + _sway.x * 0.30,
		bob.y * 0.013 - _airborne * 0.028 - brace * 0.055, boost * 0.032) * loose
	var hip_angle := HIP_TURN
	if is_knife:
		hip_angle = Vector3.ZERO
	elif active_weapon == Weapon.PISTOL:
		hip_angle = Vector3(0.032, 0.12, -0.10)
	basis = Basis.from_euler(alt.angle + (hip_angle + Vector3(_sway.y, _sway.x, -_sway.x) * 0.92) * loose)
	if is_knife:
		basis = basis * alt.knife.pose.basis
	var grab := _grab() * loose
	position += Vector3(0.0, -0.013, 0.008) * grab
	basis = Basis.from_euler(Vector3(-0.035 * grab, 0.0, 0.0)) * basis
	_spawn_age = minf(_spawn_age + delta, 1.0)
	position += Vector3(0.0, -0.006, 0.010) * Assembly.jolt(assembled)
	_present()
	_apply_stow(maxf(stow, (1.0 - smoothstep(0.02, 0.32, _spawn_age)) * loose))
	_alternate_reload_audio(player, reloading, progress)
	_bolt_audio(player)
	_right.fingers(alt.right_curl, alt.right_curl, 0.0, alt.recoil * 0.65)
	_left.fingers(alt.left_curl, alt.left_curl)
	_pose_arm(_right, alt.right_wrist, alt.right_elbow, boost + brace)
	_pose_arm(_left, alt.left_wrist, alt.left_elbow, boost + brace)
	if _blade_trail.visible:
		_update_trail(age, position - alt.knife.pose.origin)
	if is_knife:
		_light_blade(alt.knife.glow, alt.knife.flex)
		_swing_camera(player.camera, age)
	_has_pose = true


# The ribbon stays in camera space and moves with the bob of the hand.
func _update_trail(age: float, drift: Vector3) -> void:
	_blade_trail.mesh = _trails[_variant]
	_blade_trail.transform = transform.affine_inverse() * Transform3D(Basis.IDENTITY, drift)
	var over := KnifeMotion.END[_variant]
	_blade_look.set_shader_parameter(&"head", clampf(inverse_lerp(KnifeMotion.WIND[_variant], over, age), 0.0, 1.0))
	_blade_look.set_shader_parameter(&"fade", 1.0 - smoothstep(over - TRAIL_FADE, over + TRAIL_GONE, age))


# The lit core of the knife, and its segments running apart. Only the uniforms that change are written.
func _light_blade(glow: float, flex: float) -> void:
	var knife := _models[Weapon.KNIFE]
	if knife == null:
		return
	if not is_equal_approx(glow, _core_glow):
		_core_glow = glow
		knife.look.set_shader_parameter(&"glow_energy", CORE_GLOW + STRIKE_GLOW * glow)
	# A draw owns the pieces until the knife is whole.
	if flex <= 0.0 and not _flexed:
		return
	if active_weapon == Weapon.KNIFE and assembled < 1.0:
		_flexed = false
		return
	_flexed = flex > 0.0
	if _flexed:
		Assembly.fill(Weapon.KNIFE, 1.0, _piece_rows)
		for i in FLEX.size():
			_piece_rows[(i + 1) * 3 + 2].w -= FLEX[i] * flex
		knife.look.set_shader_parameter(&"pieces", _piece_rows)
	knife.look.set_shader_parameter(&"assembling", _flexed)


# A small roll and a push in with each strike, peaking as it lands, and a deeper dip behind the stab. The kick starts as
# the blade passes the crosshair, so the hit is where it was aimed.
func _swing_camera(camera: Camera3D, age: float) -> void:
	var heavy := _variant == KnifeMotion.HEAVY
	var land := KnifeMotion.LAND[_variant]
	var roll := _pulse(age - (land - 0.070), 0.070, 0.26)
	var push := _pulse(age - (land - 0.045), 0.045, 0.34 if heavy else 0.20)
	var after := _pulse(age - land, 0.07 if heavy else 0.035, 0.42 if heavy else 0.20)
	if roll <= 0.0 and push <= 0.0 and after <= 0.0:
		return
	var kick: Vector2 = KnifeMotion.KICK[_variant] * after
	var turn := Vector3(kick.y, kick.x, KnifeMotion.ROLL[_variant] * roll) * (PI / 180.0 * Settings.camera_motion)
	camera.basis = camera.basis * Basis.from_euler(turn)
	camera.fov -= KnifeMotion.PUSH[_variant] * push * Settings.camera_motion


# A gun being drawn is held up and turned side on, so the pieces are seen; it swings to the hip as the last one locks.
func _present() -> void:
	if assembled >= 1.0 or active_weapon == Weapon.KNIFE:
		return
	var shown := 1.0 - smoothstep(0.66, 1.0, assembled)
	position += PRESENT_AT[active_weapon] * shown
	basis = Basis.from_euler(PRESENT_TURN * shown) * basis


# The rifle's own draw (u of Assembly): the folded core is hauled up to a dead stop, every lock knocks it,
# and after the rack it is rolled into the shoulder and settles. Nothing is left of it at u = 1.
func _pose_rifle_draw(u: float) -> void:
	var home := clampf((u - 0.78) / 0.11, 0.0, 1.0)
	var shown := 1.0 - home * home
	var stock := _pulse(u - 0.22, 0.025, 0.09)
	var shroud := _pulse(u - 0.36, 0.025, 0.09)
	var sight := _pulse(u - 0.46, 0.02, 0.07)
	var seat := _pulse(u - 0.54, 0.025, 0.09)
	var slam := _pulse(u - 0.78, 0.02, 0.08)
	var thud := _pulse(u - 0.89, 0.035, 0.11)
	# Held further out and higher than the other guns, so the stock is seen to run out and lock.
	position += (PRESENT_AT[Weapon.RIFLE] + Vector3(-0.035, 0.012, -0.075)) * shown
	position.y += 0.014 * _pulse(u - 0.16, 0.03, 0.09) + 0.013 * seat - 0.005 * sight - 0.018 * thud
	position.z += 0.012 * stock - 0.012 * shroud - 0.008 * slam + 0.026 * thud
	basis = Basis.from_euler(PRESENT_TURN * shown
		+ Vector3(0.05 * stock - 0.04 * shroud + 0.03 * sight + 0.06 * seat + 0.07 * thud, 0.0, -0.08 * thud)) * basis
	var rise := clampf(u / 0.16, 0.0, 1.0)
	_apply_stow(1.0 - rise)


# The left hand runs the shroud forward, goes to the charging handle, racks it and takes its hold again.
func _draw_hand(hold: Transform3D, u: float) -> Transform3D:
	var rack := _rack_grip
	rack.origin.z += Assembly.piece(Weapon.RIFLE, 6, minf(u, 0.72)).origin.z
	if u < 0.46:
		hold.origin.z += Assembly.piece(Weapon.RIFLE, 3, u).origin.z
		return hold
	if u < 0.60:
		var reach := smoothstep(0.46, 0.60, u)
		_curls = _regrip(_curls, Grips.HANDLE, reach)
		return _swing(hold, rack, reach, RACK_ARC)
	if u < 0.72:
		_curls = Grips.HANDLE
		return rack
	if u >= 0.92:
		return hold
	var back := smoothstep(0.72, 0.92, u)
	_curls = _regrip(Grips.HANDLE, _curls, back, 1.0, 0.85)
	return _swing(rack, hold, back, SETTLE_ARC)


func _apply_stow(stow: float) -> void:
	if stow <= 0.0:
		return
	var heavy := active_weapon == Weapon.RIFLE or active_weapon == Weapon.SNIPER
	position += Vector3(0.084, -0.44 if heavy else -0.33, 0.10) * stow
	basis *= Basis.from_euler(Vector3(-0.52, 0.18, 0.39 if heavy else 0.63) * stow)


func _alternate_reload_audio(player, reloading: bool, progress: float) -> void:
	if reloading and progress < _other_reload_time:
		_other_reload_cue = 0
	if reloading and player.carbine.audio:
		const CUES: Array[float] = [0.13, 0.59, 0.78]
		var count := 3 if active_weapon == Weapon.PISTOL else 2
		while _other_reload_cue < count and progress >= CUES[_other_reload_cue]:
			player.carbine.audio.reload_step(_other_reload_cue, active_weapon)
			_other_reload_cue += 1
	_other_reload_time = progress if reloading else 1.0


# Pull and push of the sniper bolt after a shot; a switch drops what is left.
func _bolt_audio(player) -> void:
	var carbine = player.carbine
	if carbine.weapon != Weapon.SNIPER or carbine.is_switching():
		_bolt_cue = 2
		return
	const PHASES: Array[float] = [AlternateView.SNIPER_BOLT_PULL, AlternateView.SNIPER_BOLT_PUSH]
	while _bolt_cue < 2 and _shot_age >= float(Tuning.WEAPONS[Weapon.SNIPER].interval) * PHASES[_bolt_cue]:
		if carbine.audio:
			carbine.audio.reload_step(2 + _bolt_cue, Weapon.SNIPER)
		_bolt_cue += 1


# A claw planting on a pull, or the hand biting and settling on a transfer. Only the weapon moves.
func _update_grab(player, delta: float) -> void:
	_grab_age = minf(_grab_age + delta, 1.0)
	var phase: int = player.arm_phase
	if _has_pose:
		if phase != _arm_phase and (phase == player.ArmPhase.BITE or phase == player.ArmPhase.SETTLE):
			_grab_age = 0.0
			_grab_strength = 1.0
		elif player.pull_count != _pull_count:
			_grab_age = 0.0
			_grab_strength = 0.6
	_pull_count = player.pull_count
	_arm_phase = phase


# A short dip with a small rebound.
func _grab() -> float:
	var dip := _pulse(_grab_age, 0.045, 0.17) - 0.22 * _pulse(_grab_age - 0.14, 0.06, 0.15)
	return dip * _grab_strength * Settings.camera_motion


func _update_brace(grounded: bool, vertical: float, delta: float) -> void:
	_brace_age = minf(_brace_age + delta, 1.0)
	if _has_pose and grounded != _grounded:
		_brace_age = 0.0
		_brace_impact = clampf((-_previous_y - 1.8) / 12.0, 0.0, 1.0) if grounded else -clampf(vertical / 11.5, 0.0, 0.70)
	_grounded = grounded
	_previous_y = vertical


func _rifle_reload(time: float) -> Transform3D:
	for i in range(1, RELOAD_BEATS.size()):
		if time < RELOAD_BEATS[i]:
			var weight := smoothstep(RELOAD_BEATS[i - 1], RELOAD_BEATS[i], time)
			var turn := RELOAD_ANGLES[i - 1].lerp(RELOAD_ANGLES[i], weight) * (PI / 180.0)
			return Transform3D(Basis.from_euler(turn), RELOAD_OFFSETS[i - 1].lerp(RELOAD_OFFSETS[i], weight))
	return Transform3D.IDENTITY


func _update_magazine(player, reloading: bool, time: float, delta: float) -> void:
	if _dropped.visible:
		_update_dropped(_drop_age + delta)
	if reloading and (not _was_reloading or time < _last_reload_time - 0.00001):
		_reload_cue = 0
		_dropped.hide()
	if reloading:
		_magazine.visible = time < EJECT or time >= 0.22
		_magazine.transform = _fresh_magazine(time)
		if time < 0.22:
			_magazine.transform = Transform3D.IDENTITY
		var pull := smoothstep(0.817, RACK, time) * (1.0 - smoothstep(0.895, 0.951, time))
		_handle.position.z = 0.062 * pull
		while _reload_cue < RELOAD_CUES.size() and time + 0.00001 >= RELOAD_CUES[_reload_cue]:
			if _reload_cue == 0:
				_eject_magazine(player, time - EJECT)
			if player.carbine.audio:
				player.carbine.audio.reload_step(_reload_cue, Weapon.RIFLE)
			_reload_cue += 1
	elif _was_reloading:
		_restore_magazine()
		_dropped.hide()
	_was_reloading = reloading
	_last_reload_time = time


func _eject_magazine(player, elapsed: float) -> void:
	_drop_pose = Transform3D(global_basis, global_transform * MAG_CENTER)
	var travel: Vector3 = player.velocity
	_drop_velocity = travel + player.camera.global_basis * Vector3(-2.87, 0.36, -0.86)
	_update_dropped(maxf(0.0, elapsed))


func _update_dropped(age: float) -> void:
	_drop_age = age
	var fall := Vector3.DOWN * (6.1 * age * age)
	var spin := Basis(Vector3(0.54, 0.18, 0.82).normalized(), age * 15.0)
	_dropped.global_transform = Transform3D(_drop_pose.basis * spin,
		_drop_pose.origin + _drop_velocity * age + fall)
	_dropped.visible = age < 0.88


func _restore_magazine() -> void:
	_magazine.transform = Transform3D.IDENTITY
	_magazine.show()
	_handle.position.z = 0.0


func _fresh_magazine(time: float) -> Transform3D:
	var lift := smoothstep(0.22, 0.54, time)
	var seat := smoothstep(0.552, SEAT, time)
	var from := Vector3(-0.21, -0.39, 0.055)
	var guide := Vector3(-0.021, -0.098, 0.021)
	var tilt := Vector3(-0.35, 0.13, -0.53).lerp(Vector3(-0.085, 0.025, -0.09), lift) * (1.0 - seat)
	var turn := Basis.from_euler(tilt)
	var at := from.lerp(guide, lift).lerp(Vector3.ZERO, seat)
	return Transform3D(turn, at + MAG_CENTER - turn * MAG_CENTER)


# From one hold to another: the fingers open first and close last.
func _swing(from: Transform3D, to: Transform3D, weight: float, arc: Array[Vector3]) -> Transform3D:
	var bend := sin(weight * PI)
	var at := from.interpolate_with(to, weight)
	return Transform3D(at.basis * Basis.from_euler(arc[1] * bend), at.origin + arc[0] * bend)


func _regrip(from: Array[Vector3], to: Array[Vector3], weight: float, share := 1.0, close := 0.70) -> Array[Vector3]:
	var open := share * smoothstep(0.0, 0.30, weight) * (1.0 - smoothstep(close, 1.0, weight))
	for i in from.size():
		_curl_buffer[i] = from[i].lerp(to[i], weight).lerp(Hand.OPEN[i], open)
	return _curl_buffer


func _hold(aim: float) -> Transform3D:
	_curls = _regrip(Grips.HIP_GRIP, Grips.HANDGUARD, aim, 0.35)
	return _swing(_left_grip, _sight_grip, aim, AIM_ARC)


func _reload_hand(time: float, aim: float) -> Transform3D:
	var magazine := _fresh_magazine(time) * _mag_grip
	if time < 0.22:
		var hold := _hold(aim)
		var let_go := smoothstep(0.025, 0.22, time)
		_curls = _regrip(_curls, Grips.MAGAZINE, let_go)
		return _swing(hold, magazine, let_go, REACH_ARC)
	if time < 0.625:
		_curls = Grips.MAGAZINE
		return magazine
	var rack := _rack_grip
	rack.origin.z += _handle.position.z
	if time < 0.817:
		var reach := smoothstep(0.625, 0.817, time)
		_curls = _regrip(Grips.MAGAZINE, Grips.HANDLE, reach)
		return _swing(magazine, rack, reach, RACK_ARC)
	if time < 1.026:
		_curls = Grips.HANDLE
		return rack
	var settle := smoothstep(1.026, 1.35, time)
	_curls = _regrip(Grips.HANDLE, Grips.HIP_GRIP, settle, 1.0, 0.85)
	var grip := _swing(rack, _left_grip, settle, SETTLE_ARC)
	grip.origin.z -= 0.015 * _pulse(time - 1.17, 0.08, 0.18)
	return grip


func _pose_arms(support: Transform3D, brace: float) -> void:
	_pose_arm(_right, _right_grip, Vector3(0.62, -0.72, 0.30).normalized(), brace)
	_pose_arm(_left, support, Vector3(-0.45, -0.84, 0.30).normalized(), brace)


func _pose_arm(arm: Hand, wrist: Transform3D, elbow: Vector3, brace: float) -> void:
	# The knife arm bends at a real elbow. Under a gun the forearm just runs out of the view.
	if active_weapon == Weapon.KNIFE:
		var hung := SHOULDERS[0] + _alternate.knife.shoulder if arm == _right else SHOULDERS[1]
		var shoulder := transform.affine_inverse() * hung
		arm.pose(wrist, basis.transposed() * elbow, Hand.FOREARM_LENGTH, brace, shoulder)
		return
	# Keep the rear cuff inside the cropped sleeve at wide fields of view.
	var at := transform * wrist.origin
	var edge := at.y - _frustum_half * at.z
	var sleeve := (edge + 0.070) / (_frustum_half * elbow.z - elbow.y)
	arm.pose(wrist, basis.transposed() * elbow, maxf(Hand.FOREARM_LENGTH, sleeve), brace)


func _pulse(time: float, peak: float, end: float) -> float:
	return smoothstep(0.0, peak, time) * (1.0 - smoothstep(peak, end, time))


func _weight(rate: float, delta: float) -> float:
	return 1.0 - exp(-rate * delta)
