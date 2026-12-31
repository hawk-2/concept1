extends Node
## Draws one cyborg and moves it from plain player state: where it stands, looks and flies.
## Everything is solved per drawn frame in world axes around the feet, so it is as smooth as the
## position it is given. Nothing here touches collision, aim or the network.
## The parent is a Node on purpose: a body that powers down outlives the hidden player.

const Rig = preload("res://player/body/body_rig.gd")
const Colors = preload("res://player/body/colors.gd")
const Tuning = preload("res://core/tuning.gd")
const Grips = preload("res://combat/rifle/grips.gd")
const WeaponGrips = preload("res://combat/weapons/body_grips.gd")
const ArmRig = preload("res://player/climber_arms/arm_rig.gd")
const ModelSet = preload("res://player/body/model_set.gd")

const KINDS: Array[String] = ["heavy", "climber"]
const RELOAD := Tuning.RELOAD_DURATION
const MAX_LEG := (Rig.THIGH + Rig.SHIN) * 0.998
const MAX_ARM := (Rig.UPPER_ARM + Rig.FOREARM) * 0.995
# Boots and barrel stop at the drawn wall, which stands a little proud of the collision box.
const WALL := Tuning.WALL_STANDOFF - 0.01
# Both hands as they close on the rifle, in the rifle's space.
const RIFLE_HOLD := Vector3(-0.075, -0.105, -0.50)
const RIFLE_AIM := Vector3(-0.115, 0.035, -0.44)
# The pistol is held out further in; the knife up in a guard, blade down. From the right shoulder.
const PISTOL_HOLD := Vector3(-0.14, -0.05, -0.45)
const PISTOL_AIM := Vector3(-0.17, 0.03, -0.46)
const KNIFE_HOLD := Vector3(0.13, -0.02, -0.38)
const KNIFE_TURN := Vector3(-0.50, -1.38, -2.49)
const RIFLE_UPRIGHT := Vector3(-0.12, -0.24, -0.30) # from the shoulder, turned with the chest: barrel up along a wall
const MAG_CENTER := Vector3(0.0, -0.119, -0.058)
const TILT_LIMIT := 0.62
const CEILING_Y := -0.9 # a wall normal this far down is a ceiling

# Player.Mode, by value: this file must not load the player.
enum Mode { GROUND, AIR, FLY, WALL, TRANSFER }
enum Jet { REST, HOVER, UP, DOWN, AHEAD, BACK, LEFT, RIGHT }
# Where the two boosters sit on the rail, in degrees clockwise from the top. Left is always below right.
const RAIL := {
	Jet.REST: Vector2(-105, 105), Jet.HOVER: Vector2(-105, 105), Jet.UP: Vector2(-128, 128), Jet.DOWN: Vector2(-38, 38),
	Jet.AHEAD: Vector2(-84, 84), Jet.BACK: Vector2(-112, 112), Jet.LEFT: Vector2(58, 122), Jet.RIGHT: Vector2(-122, -58),
}


## What the body is told each frame.
class Motion:
	var position: Vector3
	var yaw: float
	var pitch: float
	var velocity: Vector3
	var mode := Mode.GROUND
	var wall := Vector3.ZERO
	var boost := false
	var ads := false
	var reloading := false
	var crouched := false
	var weapon := Tuning.Weapon.RIFLE as int


var rig := 0
var slot := 0
var armour := 0 # 0 black, 1 white plates
var _opposite := false # nobody said: wear what this player did not pick
var parts: Array[Transform3D] = []
var alive := true
var jet_state := Jet.REST
var fire := Vector2.ZERO # flame per booster, 0 out, 1 burning
var rail := Vector2(-105, 105)
var planted: Array[bool] = [true, true]
var contacts: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var root := Node3D.new()

static var _cache := {}
var _outlined := false
var shadow_only := false # the local player's own: casts, never seen; set before adding
var _skin := MeshInstance3D.new()
var _gun := MeshInstance3D.new()
var _shell: MeshInstance3D
var _flames: MeshInstance3D
var _skin_look := ShaderMaterial.new()
var _gun_look := ShaderMaterial.new()
var _shell_look: ShaderMaterial
var _flame_look: ShaderMaterial
var _rows := PackedVector4Array()
var _jet_lights := PackedVector4Array([Vector4.ZERO, Vector4.ZERO])
var _arms: MeshInstance3D # the climber's back arms, once somebody hangs them on
var _arms_shell: MeshInstance3D
var _arms_look: ShaderMaterial
var _arms_shell_look: ShaderMaterial
var _arm_rows := PackedVector4Array()
var _arm_places: Array[Transform3D] = [] # in the chest's space
var _jet_shapes := PackedVector4Array([Vector4.ZERO, Vector4.ZERO])

var _fresh := true
var _time := 0.0
var _at: Vector3
var _mode := Mode.GROUND
var _aim_yaw: float
var _velocity: Vector3
var _slow: Vector3 # a lagging copy; the difference is the weight thrown about by a start or stop
var _tilt: Vector3 # lean of the spine, as a horizontal vector in radians
var _shift: Vector3 # hips beside the feet's middle
var _hip := 0.95
var _hip_yaw: float
var _chest_yaw: float
var hold := Vector2.ZERO # how far each back arm has gone over to its hold on the wall, set by back_arms.gd
var _on_wall := 0.0
var _wall_n := Vector3.BACK # the last wall held
var hang := 0.0 # 1: slung under a ceiling by the back arms
var _under_ceiling := false
var _sway := Vector3.ZERO # the pendulum below the claws, as a lean in radians
var _sway_speed := Vector3.ZERO
var _last_velocity := Vector3.ZERO
var _pulls := -1
var _hips_round := false # past the angle where one leg goes by the other
var _hips_skip := 0.0
var _whirl := 0.0 # 1: turning too fast to step, the boots hang free under the arms
var _aiming := 0.0
var _crouch := 0.0
var _squat := 0.0 # spring under the hips
var _squat_speed := 0.0
var _flinch: Vector3
var _kick := 0.0
var _fall := 0.0
var _phase := 0.0
var _stride_dir := Vector3.FORWARD
var _backing := false
var _running := 0.0
var _enter: Array[float] = [0.0, 0.0]
var _progress: Array[float] = [1.0, 1.0]
var _last_phase: Array[float] = [0.0, 0.0]
var _from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _spots: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _lift: Array[float] = [0.0, 0.0]
var _heel: Array[float] = [0.0, 0.0]
var _boot_yaw: Array[float] = [0.0, 0.0]
var _knee: Array[Vector3] = [Vector3.FORWARD, Vector3.FORWARD] # the way each knee points, seen from the hips
var _ankle: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _boot: Array[Basis] = [Basis.IDENTITY, Basis.IDENTITY]
var _reload_time := -1.0
var _held := Tuning.Weapon.RIFLE as int
var _next := Tuning.Weapon.RIFLE as int
var _drawing := 1.0 # 1: the weapon is out
var _shot_age := 10.0
# The knife's two cuts take turns, right to left and back; the heavy stab stands outside the chain.
const CUT_RESET := 0.8
const STAB := 2
# Slash, backhand, stab (art/first_person/knife_third_person.md), the blows
# brought down to the body's height. A key: when it is reached, the knife's place from the right shoulder along the aim, its turn. After the last the knife goes back on guard.
const CUTS := [
	[[0.065, Vector3(0.09, 0.10, -0.41), Vector3(-1.20, -0.98, -1.26)], [0.120, Vector3(-0.34, 0.32, -0.50), Vector3(-0.83, -0.88, -1.24)],
		[0.170, Vector3(-0.41, 0.06, -0.46), Vector3(-0.62, -1.26, -1.27)], [0.220, Vector3(-0.45, 0.02, -0.44), Vector3(-0.58, -1.35, -1.24)],
		[0.265, Vector3(-0.45, 0.02, -0.44), Vector3(-0.58, -1.35, -1.24)]],
	[[0.065, Vector3(-0.47, 0.03, -0.43), Vector3(-1.20, 0.98, 1.19)], [0.120, Vector3(-0.06, 0.32, -0.50), Vector3(-0.83, 0.88, 1.24)],
		[0.170, Vector3(0.06, 0.09, -0.45), Vector3(-0.67, 1.25, 1.32)], [0.220, Vector3(0.08, 0.04, -0.44), Vector3(-0.72, 1.30, 1.31)],
		[0.265, Vector3(0.08, 0.04, -0.44), Vector3(-0.72, 1.30, 1.31)]],
	# The wind up is raised high and back over the shoulder, to be read from across a street.
	[[0.232, Vector3(0.10, 0.46, -0.10), Vector3(-0.52, 0.26, 3.11)], [0.300, Vector3(-0.09, 0.32, -0.62), Vector3(-0.77, 0.63, 2.90)],
		[0.345, Vector3(-0.11, 0.20, -0.61), Vector3(-0.83, 0.56, 2.92)], [0.440, Vector3(-0.12, 0.18, -0.61), Vector3(-0.86, 0.57, 2.91)],
		[0.600, Vector3(-0.12, 0.18, -0.61), Vector3(-0.86, 0.57, 2.91)], [0.790, Vector3(0.00, 0.25, -0.41), Vector3(-0.67, 0.31, -3.06)]],
]
# When each is back on guard.
const CUT_DONE: Array[float] = [0.53, 0.53, 1.08]
var _cut := 0
var _since_cut := 10.0
var _trail := 0.0 # 1: the legs trail below a climber being hauled
var _under: Array[Vector3] = [Vector3.INF, Vector3.INF] # where each boot's wall was last read
var _depth: Array[float] = [0.0, 0.0]
var _ray := PhysicsRayQueryParameters3D.new()
var _slide_from := Vector2.ZERO
var _slide_to := Vector2(-105, 105)
var _slide_time := 1.0
var _slide_span := 1.0
var _jet_wait := 0.0
var _jet_next := Jet.REST
var _exhaust := Vector3.DOWN
var _roar := 0.0
var _dead_time := 0.0
var _dead_speed := 0.0
var _dead_floor := -INF
var _grip_r := _hand(Grips.TRIGGER_WRIST, 1.0)
var _grip_l := _hand(Grips.HIP_GRIP_WRIST, -1.0)
var _grip_mag := _hand(Grips.MAGAZINE_WRIST, -1.0)
var _grip_rack := _hand(Grips.HANDLE_WRIST, -1.0)


## A body for `kind` (0 heavy, 1 climber) with the lights of `player_slot` and `plates` for armour, or null
## where nothing is drawn. Without `plates` (the practice target) it wears what the local player did not pick.
static func create(parent: Node, kind: int, player_slot: int, outlined: bool, plates := -1) -> Node:
	if not can_draw():
		return null
	var body := (load("res://player/body/cyborg.gd") as GDScript).new() as Node
	body.name = "Cyborg"
	body.rig = kind
	body.slot = player_slot
	body._opposite = plates < 0
	body.armour = plates if plates >= 0 else 1 - Colors.armour_index(Settings.armour)
	body._outlined = outlined
	parent.add_child(body)
	return body


static func can_draw() -> bool:
	return DisplayServer.get_name() != "headless" and not OS.has_feature("dedicated_server")


## Keeps every mesh, map and shader loaded once somebody needed it.
static func fetch(file: String) -> Resource:
	var path := ModelSet.path(file)
	if not _cache.has(path):
		_cache[path] = load(path)
	return _cache[path]


func _ready() -> void:
	parts.resize(Rig.COUNT)
	parts.fill(Transform3D.IDENTITY)
	_rows.resize(Rig.COUNT * 3)
	root.name = "Figure"
	root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(root)
	_skin_look.shader = fetch("body.gdshader")
	_gun_look.shader = fetch("body.gdshader")
	_gun_look.set_shader_parameter(&"light_tex", fetch("res://combat/rifle/rifle_light.png"))
	_piece(_skin, "Skin", _skin_look, true)
	_piece(_gun, "Rifle", _gun_look, true)
	_gun.mesh = fetch("rifle.res")
	if _outlined:
		_shell = MeshInstance3D.new()
		_shell_look = ShaderMaterial.new()
		_shell_look.shader = fetch("outline.gdshader")
		_shell_look.render_priority = 1
		_piece(_shell, "Outline", _shell_look, false)
	_flames = MeshInstance3D.new()
	_flame_look = ShaderMaterial.new()
	_flame_look.shader = fetch("flame.gdshader")
	_flame_look.render_priority = 2
	_piece(_flames, "Flames", _flame_look, false)
	_flames.mesh = fetch("flames.res")
	_flames.hide()
	dress(rig, slot, armour)


func _piece(node: MeshInstance3D, label: String, look: ShaderMaterial, shadow: bool) -> void:
	node.name = label
	node.material_override = look
	# The parts are placed by the shader, so the engine is told the room they may take.
	node.custom_aabb = AABB(Vector3(-1.5, -0.7, -1.5), Vector3(3.0, 3.2, 3.0))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if shadow_only:
		if shadow:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			node.lod_bias = 0.1 # a silhouette needs no chamfers
		else:
			node.layers = 0 # flames: no picture and no shadow
	root.add_child(node)


func _build_arms() -> void:
	_arms = MeshInstance3D.new()
	_arms_look = ShaderMaterial.new()
	_arms_look.shader = fetch("body.gdshader")
	_arms_look.set_shader_parameter(&"spill", 0.0)
	Colors.paint(_arms_look, slot, armour)
	_piece(_arms, "BackArms", _arms_look, true)
	_arms.mesh = fetch("arms.res")
	_arms.custom_aabb = AABB(Vector3(-3.0, -2.0, -3.0), Vector3(6.0, 6.5, 6.0))
	if _outlined:
		_arms_shell = MeshInstance3D.new()
		_arms_shell_look = ShaderMaterial.new()
		_arms_shell_look.shader = fetch("outline.gdshader")
		_arms_shell_look.render_priority = 1
		_piece(_arms_shell, "BackArmsOutline", _arms_shell_look, false)
		_arms_shell.mesh = fetch("arms_shell.res")
		_arms_shell.custom_aabb = _arms.custom_aabb
	_arm_places.resize(Rig.ARM_PARTS.size() * 2)
	_arm_rows.resize(_arm_places.size() * 3)


## World places of the back arms' pieces in Rig.ARM_PARTS order, left then right.
func show_arms(places: Array[Transform3D]) -> void:
	if rig != 1:
		return
	if _arms == null:
		_build_arms()
	_arms.show()
	if _arms_shell != null:
		_arms_shell.visible = alive
	var trunk := Transform3D(parts[Rig.CHEST].basis, parts[Rig.CHEST].origin + root.global_position).affine_inverse()
	for i in places.size():
		_arm_places[i] = trunk * places[i]
	# A telescoped or thrown arm reaches far outside the usual box.
	var box := AABB(Vector3(-3.0, -2.0, -3.0), Vector3(6.0, 6.5, 6.0))
	for place in places:
		var from_root := place.origin - root.global_position
		if not box.has_point(from_root):
			box = box.expand(from_root).grow(1.0)
	_arms.custom_aabb = box
	if _arms_shell != null:
		_arms_shell.custom_aabb = _arms.custom_aabb
	_upload_arms(places, root.global_position)


func hide_arms() -> void:
	if _arms != null:
		_arms.hide()
	if _arms_shell != null:
		_arms_shell.hide()
	if rig == 1:
		fire = Vector2.ZERO
		_flames.hide()


## The small booster on top of a back arm, at a world place, blowing along `out`.
func burn_arm(i: int, at: Vector3, out: Vector3, burning: bool, delta: float) -> void:
	fire[i] = move_toward(fire[i], 1.0 if burning else 0.0, delta * (16.0 if burning else 9.0))
	var y := -out.normalized()
	var side := y.cross(Vector3.UP if absf(y.y) < 0.9 else Vector3.BACK).normalized()
	at -= root.global_position
	# The flame starts at the jetpack's nozzle depth below its part.
	parts[Rig.BOOSTER_L + i] = Transform3D(Basis(side, y, side.cross(y)), at + y * 0.150)
	var flicker := 1.0 + 0.10 * sin(_time * 71.0 + i * 2.1) + 0.06 * sin(_time * 113.0 + i)
	_jet_shapes[i] = Vector4(0.90 * fire[i] * flicker, 1.9 * fire[i], 1.5, 0.0)
	var tip := at - y * 0.07
	_jet_lights[i] = Vector4(tip.x, tip.y, tip.z, fire[i] * flicker * 1.1)
	if i == 1:
		_pack(parts, _rows, Vector3.ZERO)
		_upload_flames()


## All arm pieces at the chest: enough to draw them once.
func rest_arms() -> Array[Transform3D]:
	var places: Array[Transform3D] = []
	places.resize(Rig.ARM_PARTS.size() * 2)
	places.fill(Transform3D(Basis.IDENTITY, root.global_position + parts[Rig.CHEST].origin))
	return places


func _upload_arms(places: Array[Transform3D], origin: Vector3) -> void:
	_pack(places, _arm_rows, origin)
	_arms_look.set_shader_parameter(&"bones", _arm_rows)
	if _arms_shell != null and _arms_shell.visible:
		_arms_shell_look.set_shader_parameter(&"bones", _arm_rows)


func dress(kind: int, player_slot: int, plates := 0) -> void:
	rig = kind
	slot = player_slot
	armour = plates
	var label := KINDS[rig]
	_skin.mesh = fetch(label + ".res")
	_skin_look.set_shader_parameter(&"light_tex", fetch(label + "_light.png"))
	Colors.paint(_skin_look, slot, armour)
	Colors.paint(_gun_look, slot, armour)
	if _shell != null:
		_outline_held()
	if _arms != null:
		Colors.paint(_arms_look, slot, armour)
		if rig != 1:
			hide_arms()
	_flame_look.set_shader_parameter(&"outer_color", Colors.SETS[slot]["flame_color"])
	_flame_look.set_shader_parameter(&"inner_color", Colors.FLAME_CORES[slot])


func reset() -> void:
	_fresh = true
	alive = true
	_dead_time = 0.0
	_skin_look.set_shader_parameter(&"power", 1.0)
	_skin_look.set_shader_parameter(&"gone", 0.0)
	_gun_look.set_shader_parameter(&"power", 1.0)
	_gun_look.set_shader_parameter(&"gone", 0.0)
	if _arms != null:
		_arms_look.set_shader_parameter(&"power", 1.0)
		_arms_look.set_shader_parameter(&"gone", 0.0)
		hide_arms()
	if _shell != null:
		_shell.show()
	root.show()


## A shot or a knife blow as it is reported: at the hit, so a blade starts there.
## `kind` (Tuning.Weapon) tells the heavy stab apart.
func shoot(kind := -1) -> void:
	_kick = 1.0
	_shot_age = 0.0
	if _held != Tuning.Weapon.KNIFE:
		return
	if kind == Tuning.Weapon.KNIFE_HEAVY:
		# Somebody who saw it wind up lets the stab run on.
		if _cut == STAB and _since_cut < Tuning.KNIFE_HEAVY_HIT_DELAY + 0.2:
			_shot_age = _since_cut
			return
		_cut = STAB
		_shot_age = Tuning.KNIFE_HEAVY_HIT_DELAY
	else:
		_cut = 1 - _cut if _cut != STAB and _since_cut < CUT_RESET else 0
		_shot_age = Tuning.KNIFE_HIT_DELAY
	_since_cut = 0.0


## The heavy stab begins, its hit still to come.
func wind_up() -> void:
	if _held != Tuning.Weapon.KNIFE:
		return
	_cut = STAB
	_shot_age = 0.0
	_since_cut = 0.0


## `from` points the way the blow travels.
func hurt(from: Vector3) -> void:
	_flinch = (_flinch + from.slide(Vector3.UP).normalized() * 0.16).limit_length(0.24)
	_squat_speed -= 0.5


## The glow dies and the body falls. The outline goes at once: this one is no longer a target.
func power_down() -> void:
	if not alive or not root.visible or _fresh:
		root.hide()
		alive = false
		return
	alive = false
	_dead_time = 0.0
	_dead_speed = clampf(_velocity.y, -12.0, 2.0)
	_dead_floor = -INF
	if _shell != null:
		_shell.hide()
	if _arms_shell != null:
		_arms_shell.hide()
	var ray := PhysicsRayQueryParameters3D.create(_at + Vector3.UP * 0.5, _at + Vector3.DOWN * 40.0, Tuning.LEVEL_MASK)
	var hit := root.get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty():
		_dead_floor = (hit["position"] as Vector3).y


func _process(delta: float) -> void:
	if alive or not root.visible:
		return
	_dead_time += delta
	if _dead_time > 1.5:
		root.hide()
		return
	var motion := Motion.new()
	motion.yaw = _aim_yaw
	motion.pitch = -0.35
	motion.position = _at
	if _at.y > _dead_floor + 0.001:
		_dead_speed -= Tuning.GRAVITY * 0.7 * delta
		motion.position.y = maxf(_dead_floor, _at.y + _dead_speed * delta)
		motion.mode = Mode.AIR if motion.position.y > _dead_floor + 0.05 else Mode.GROUND
		motion.velocity.y = _dead_speed
	var glow := maxf(0.0, 1.0 - _dead_time / 0.38)
	if _dead_time > 0.06 and _dead_time < 0.24:
		glow *= 0.25 if fmod(_dead_time, 0.07) < 0.035 else 1.0
	_skin_look.set_shader_parameter(&"power", glow)
	_gun_look.set_shader_parameter(&"power", glow)
	var gone := smoothstep(1.05, 1.5, _dead_time)
	_skin_look.set_shader_parameter(&"gone", gone)
	_gun_look.set_shader_parameter(&"gone", gone)
	pose(motion, delta)
	if rig == 1 and _flames.visible:
		fire = Vector2.ZERO
		_jet_lights.fill(Vector4.ZERO)
		_upload_flames()
	if _arms != null and _arms.visible:
		# Dead arms hang from the falling back as they were.
		var held: Array[Transform3D] = []
		for place in _arm_places:
			held.append(parts[Rig.CHEST] * place)
		_upload_arms(held, Vector3.ZERO)
		_arms_look.set_shader_parameter(&"power", glow)
		_arms_look.set_shader_parameter(&"gone", gone)


func _weight(rate: float, delta: float) -> float:
	return 1.0 - exp(-rate * delta)


static func _hand(wrist: Transform3D, side: float) -> Transform3D:
	var b := wrist.basis.orthonormalized()
	return Transform3D(Basis(b.z * side, -b.y, b.x * side), wrist.origin)


# A limb from its joint: length along -Y, front at -Z.
static func _limb(along: Vector3, front: Vector3, at: Vector3) -> Transform3D:
	var y := -along.normalized()
	var z := -front.slide(y).normalized()
	return Transform3D(Basis(y.cross(z), y, z), at)


static func _lean(tilt: Vector3) -> Basis:
	var angle := tilt.length()
	return Basis(Vector3.UP.cross(tilt / angle).normalized(), angle) if angle > 0.0005 else Basis.IDENTITY


func pose(m: Motion, delta: float) -> void:
	if _opposite and armour == Colors.armour_index(Settings.armour):
		dress(rig, slot, 1 - armour)
	if not m.position.is_finite() or not m.velocity.is_finite():
		return
	if _fresh or m.position.distance_squared_to(_at) > 9.0:
		_start(m)
	delta = minf(delta, 0.1)
	_time += delta
	var moved := m.position - _at
	_at = m.position
	_aim_yaw = m.yaw
	_velocity = _velocity.lerp(m.velocity, _weight(16.0, delta))
	_slow = _slow.lerp(m.velocity, _weight(6.5, delta))
	var surge := m.velocity - _slow
	surge.y = 0.0
	surge = surge.limit_length(7.0)
	if m.mode != _mode:
		_change_mode(m)
	_fall = minf(m.velocity.y, 0.0)
	_springs(delta)

	var forward := Vector3(-sin(m.yaw), 0.0, -cos(m.yaw))
	var flat := Vector3(_velocity.x, 0.0, _velocity.z)
	var speed := flat.length()
	var tilt := surge * 0.030
	var hip := 0.93
	var shift := surge * -0.006
	var hip_turn := -0.28
	var chest_turn := -0.46
	var settle := 11.0
	var under := m.mode == Mode.WALL and m.wall.y < CEILING_Y
	var walled := m.mode == Mode.WALL and not under and m.wall.length_squared() > 0.5
	hang = move_toward(hang, 1.0 if under else 0.0, delta * 4.0)
	_swing_under(under, delta)
	if under != _under_ceiling:
		_under_ceiling = under
		_replant()
	_on_wall = move_toward(_on_wall, 1.0 if walled else 0.0, delta * 7.0)
	_aiming = lerpf(_aiming, 1.0 if m.ads and not m.reloading else 0.0, _weight(13.0, delta))
	_crouch = lerpf(_crouch, 1.0 if m.crouched else 0.0, _weight(12.0, delta))
	var wall_yaw := m.yaw
	if walled:
		_wall_n = Vector3(m.wall.x, 0.0, m.wall.z).normalized()
		wall_yaw = atan2(_wall_n.x, _wall_n.z)

	match m.mode:
		Mode.GROUND:
			var pace := clampf((speed - 0.8) / 4.7, 0.0, 1.0) if m.velocity.length_squared() > 0.36 else 0.0
			_running = lerpf(_running, pace, _weight(12.0, delta))
			tilt += flat * 0.030
			hip = lerpf(0.925, 0.900, _running)
			if speed > 0.6 and m.velocity.length_squared() > 0.36:
				# Hips turn into the run; past the side they turn round and the legs back up.
				var way := angle_difference(m.yaw, atan2(-flat.x, -flat.z))
				if absf(way) > 1.85:
					_backing = true
				elif absf(way) < 1.45:
					_backing = false
				if _backing:
					way = wrapf(way + PI, -PI, PI)
				hip_turn = clampf(way, -0.95, 0.95) * 0.92
				chest_turn = lerpf(chest_turn, -0.36, _running)
				var beat := sin(_phase * TAU) * _running
				hip_turn += beat * 0.13
				chest_turn -= beat * 0.07
				hip -= cos((_phase - 0.12) * TAU * 2.0) * 0.026 * _running
		Mode.AIR:
			hip = 0.95
			tilt += flat * 0.022
			settle = 9.0
		Mode.FLY:
			var push := clampf(_velocity.length() / Tuning.FLIGHT_SPEED, 0.0, 1.0)
			var rush := clampf(inverse_lerp(Tuning.FLIGHT_SPEED, Tuning.BOOST_SPEED, _velocity.length()), 0.0, 1.0)
			var ahead := flat.normalized() if speed > 0.4 else Vector3.ZERO
			tilt += ahead * (0.20 * push + 0.30 * rush) * clampf(speed / maxf(_velocity.length(), 0.1), 0.0, 1.0)
			hip = 0.96 + sin(_time * 2.3) * 0.010
			hip_turn = -0.12
			chest_turn = -0.40
			settle = 8.5
		Mode.WALL:
			if under:
				# Slung below the claws: stretched out, the hips left behind by every pull.
				hip = 0.95
				tilt += flat * 0.035 + _sway
				shift = surge * -0.006 - _sway * 0.30 - flat * 0.012
				hip_turn = -0.10
				chest_turn = -0.24
				settle = 10.0
			elif walled:
				# Hips out over the braced legs. The chest leans in to the wall it faces, and with the
				# back to it leans out, which leaves the arms their room.
				hip = 0.86
				shift = _wall_n * 0.03 + surge * -0.004
				tilt = _wall_n * (-0.06 - 0.24 * cos(_chest_yaw - wall_yaw)) + surge * 0.012 + flat * 0.010
				settle = 13.0
		Mode.TRANSFER:
			tilt += _velocity.slide(Vector3.UP).normalized() * 0.34
			hip = 0.98
			settle = 12.0
	if not alive:
		var fallen := smoothstep(0.04, 0.62, _dead_time)
		fallen *= fallen
		hip = lerpf(hip, 0.44, fallen)
		tilt += forward * 0.75 * fallen
		settle = 30.0
	hip = lerpf(hip, 0.31, _crouch)
	tilt += forward * 0.86 * _crouch
	tilt = tilt.limit_length(lerpf(TILT_LIMIT, 0.85, _crouch) if alive else 1.1)
	_tilt = _tilt.lerp(tilt, _weight(settle, delta))
	# The hips go against the lean, which keeps the head over the feet.
	_shift = _shift.lerp(shift - tilt * 0.20, _weight(settle, delta))
	_hip = lerpf(_hip, hip, _weight(16.0, delta))

	# Yaw of hips, chest and head. On a wall the chest goes all the way round with the aim, the hips stay
	# with the wall for the first third of the half circle and then come after.
	var hips_before := _hip_yaw
	if walled:
		var turn := angle_difference(wall_yaw, m.yaw)
		var chest_yaw := m.yaw - 0.30 * sin(turn) - 0.14 * (1.0 - cos(turn))
		_chest_yaw = lerp_angle(_chest_yaw, chest_yaw, _weight(22.0, delta))
		# However fast the aim turns, the chest is never far behind it.
		_chest_yaw = chest_yaw + clampf(angle_difference(chest_yaw, _chest_yaw), -0.8, 0.8)
		_hip_yaw = lerp_angle(_hip_yaw, wall_yaw + _hips_goal(angle_difference(wall_yaw, _chest_yaw), delta), _weight(13.0, delta))
	else:
		_hip_yaw = lerp_angle(_hip_yaw, m.yaw + hip_turn, _weight(10.0, delta))
		_chest_yaw = lerp_angle(_chest_yaw, m.yaw + chest_turn - 0.10 * _aiming, _weight(24.0, delta))
	# Quick turns never wind the spine past its stops.
	var wound := angle_difference(_chest_yaw, _hip_yaw)
	var stop := lerpf(1.25, 1.0, _on_wall)
	if absf(wound) > stop:
		_hip_yaw = _chest_yaw + clampf(wound, -stop, stop)
	var rate := absf(angle_difference(hips_before, _hip_yaw)) / maxf(delta, 0.0001)
	var whirl := smoothstep(4.5, 8.0, rate) if walled else 0.0
	_whirl = move_toward(_whirl, whirl, delta * (10.0 if whirl > _whirl else 4.5))

	_solve(m, moved, delta, forward, m.yaw, walled)
	_boosters(m, delta)
	_upload()


# Where the hips face for a chest turned this far from the wall: still at first, all the way round at 180.
# They never stop where one knee is just passing the other.
func _hips_goal(turn: float, delta: float) -> float:
	var goal := PI * pow(clampf((absf(turn) - 0.60) / (PI - 0.60), 0.0, 1.0), 1.25)
	if goal > 1.12:
		_hips_round = true
	elif goal < 0.92:
		_hips_round = false
	var skip := maxf(goal, 1.28) - goal if _hips_round else minf(goal, 0.74) - goal
	_hips_skip = move_toward(_hips_skip, skip, delta * 2.1)
	return (goal + _hips_skip) * signf(turn)


func _start(m: Motion) -> void:
	_fresh = false
	_at = m.position
	_mode = m.mode
	_velocity = m.velocity
	_slow = m.velocity
	_tilt = Vector3.ZERO
	_shift = Vector3.ZERO
	_hip = 0.93
	_hip_yaw = m.yaw - 0.28
	_chest_yaw = m.yaw - 0.46
	_on_wall = 0.0
	hang = 1.0 if m.mode == Mode.WALL and m.wall.y < CEILING_Y else 0.0
	_under_ceiling = hang > 0.0
	_sway = Vector3.ZERO
	_sway_speed = Vector3.ZERO
	_last_velocity = m.velocity
	_whirl = 0.0
	_squat = 0.0
	_squat_speed = 0.0
	_flinch = Vector3.ZERO
	_kick = 0.0
	_reload_time = -1.0
	_running = 0.0
	rail = Vector2(-105, 105)
	fire = Vector2.ZERO
	_flames.hide()
	_slide_to = rail
	_slide_time = 1.0
	_slide_span = 1.0
	jet_state = Jet.REST
	_jet_next = Jet.REST
	var turn := Basis(Vector3.UP, _hip_yaw)
	for i in 2:
		contacts[i] = _at + turn * _stand(i)
		planted[i] = true
		_progress[i] = 1.0
		_boot_yaw[i] = _hip_yaw
		_heel[i] = 0.0
		_boot[i] = turn
		_ankle[i] = contacts[i] - _at - turn * Rig.BALL


func _change_mode(m: Motion) -> void:
	var soft := _mode in [Mode.AIR, Mode.FLY, Mode.TRANSFER]
	if m.mode == Mode.GROUND and soft:
		_squat_speed -= clampf(-_fall * 0.62, 0.6, 7.5)
	elif m.mode == Mode.WALL:
		_squat_speed -= 1.6
	if m.mode == Mode.GROUND or m.mode == Mode.WALL:
		_replant()
	_mode = m.mode


# Both boots reach for the new surface from wherever they are.
func _replant() -> void:
	for i in 2:
		planted[i] = false
		_progress[i] = 0.0
		_enter[i] = 0.0
		_from[i] = _at + _ankle[i] + _boot[i] * Rig.BALL
		_lift[i] = 0.0
	_phase = 0.70
	for i in 2:
		_last_phase[i] = fposmod(_phase + (0.0 if i == 0 else 0.5), 1.0)


# A loose pendulum, driven by the pulls' starts and stops, rolling to the side of the claw that just planted.
func _swing_under(under: bool, delta: float) -> void:
	var push := (_velocity - _last_velocity) / maxf(delta, 0.001)
	_last_velocity = _velocity
	if not under:
		_sway = _sway.lerp(Vector3.ZERO, _weight(6.0, delta))
		_sway_speed = Vector3.ZERO
		_pulls = -1
		return
	push = Vector3(push.x, 0.0, push.z).limit_length(30.0)
	var holder := get_parent()
	var count: Variant = holder.get(&"pull_count") if holder != null else null
	if count is int:
		if _pulls >= 0 and count != _pulls:
			_sway_speed += Basis(Vector3.UP, _hip_yaw).x * (0.55 if count & 1 else -0.55)
		_pulls = count
	var left := delta
	while left > 0.0:
		var h := minf(left, 0.012)
		_sway_speed += (-38.0 * _sway - 4.0 * _sway_speed + push * 0.22) * h
		_sway = (_sway + _sway_speed * h).limit_length(0.24)
		left -= h


# Under a ceiling the legs hang loose and trail, one knee a little ahead of the other.
func _dangle(delta: float, hips: Basis) -> void:
	_running = 0.0
	var flat := Vector3(_velocity.x, 0.0, _velocity.z)
	var trail := (flat * -0.055 - _sway * 0.9).limit_length(0.36)
	for i in 2:
		planted[i] = false
		var goal := hips * (Vector3(-0.13, 0.16, 0.05) if i == 0 else Vector3(0.14, 0.22, 0.17)) + trail
		goal.y += trail.length() * 0.35
		_ankle[i] = _ankle[i].lerp(goal, _weight(9.0, delta))
		var boot := hips * Basis(Vector3.UP, 0.10 if i == 0 else -0.16) * Basis(Vector3.RIGHT, -0.62 if i == 0 else -0.80)
		_boot[i] = Basis(_boot[i].get_rotation_quaternion().slerp(boot.get_rotation_quaternion(), _weight(9.0, delta)))
		_boot_yaw[i] = _hip_yaw
		_heel[i] = 0.5
		_lift[i] = 0.0


func _springs(delta: float) -> void:
	var left := delta
	while left > 0.0:
		var h := minf(left, 0.012)
		_squat_speed += (-125.0 * _squat - 15.5 * _squat_speed) * h
		_squat = clampf(_squat + _squat_speed * h, -0.36, 0.05)
		left -= h
	_flinch *= exp(-9.0 * delta)
	_kick *= exp(-17.0 * delta)


# Resting place of a boot's ball around the feet, before the hips' turn. Left leads, right braces.
func _stand(i: int) -> Vector3:
	return Vector3(-0.165, 0.0, -0.30) if i == 0 else Vector3(0.195, 0.0, 0.055)


func _solve(m: Motion, moved: Vector3, delta: float, forward: Vector3, head_yaw: float, walled: bool) -> void:
	var tilt := _tilt + _flinch
	var hips := Basis(Vector3.UP, _hip_yaw)
	var sway := 0.0
	if m.mode == Mode.GROUND:
		sway = cos(_phase * TAU) * 0.045 * _running
	var pelvis := _lean(tilt * 0.40) * hips * Basis(Vector3.BACK, sway)
	var bend := clampf(m.pitch, -1.2, 1.2) * 0.34
	var side := Vector3(cos(m.yaw), 0.0, -sin(m.yaw))
	var chest := _lean(tilt - forward * _squat * 0.9) * Basis(side, (bend + _kick * 0.016) * (1.0 - 0.6 * _on_wall)) * Basis(Vector3.UP, _chest_yaw)
	var belly := Basis(pelvis.get_rotation_quaternion().slerp(chest.get_rotation_quaternion(), 0.5))
	var at := _shift + Vector3.UP * (_hip + _squat) + tilt * 0.04
	at += Vector3.UP * 0.015
	# Feet first: a leg that cannot reach pulls the hips down.
	if m.mode == Mode.GROUND:
		_walk(m, moved, delta)
	elif walled:
		_climb(m, moved, delta)
	elif _under_ceiling:
		_dangle(delta, hips)
	else:
		_hang(m, delta, hips)
	for i in 2:
		var hip := at + pelvis * _mirror(Rig.HIP[rig], i)
		var gap := _ankle[i] - hip
		var over := gap.length() - MAX_LEG
		if over > 0.0 and planted[i] and m.mode == Mode.GROUND:
			var flat := Vector2(gap.x, gap.z).length()
			at.y -= minf(-gap.y - sqrt(maxf(MAX_LEG * MAX_LEG - flat * flat, 0.0)), 0.10) if flat < MAX_LEG else 0.0
	parts[Rig.PELVIS] = Transform3D(pelvis, at)
	at += pelvis * Rig.ABDOMEN_AT
	parts[Rig.ABDOMEN] = Transform3D(belly, at)
	at += belly * Rig.CHEST_AT
	var trunk := Transform3D(chest, at)
	parts[Rig.CHEST] = trunk
	if rig == 1:
		for i in 2:
			var turn := ring(i)
			parts[Rig.CARRIAGE_L + i] = trunk * Transform3D(Basis(Vector3.UP, atan2(turn.x, turn.z)),
				Vector3.UP * (ArmRig.RING_HEIGHT + (ArmRig.RING_SPLIT if i == 0 else -ArmRig.RING_SPLIT)))
	var nod := clampf(m.pitch, -1.15, 1.15) - 0.05 * _aiming
	if not alive:
		nod = lerpf(nod, -0.95, smoothstep(0.1, 0.6, _dead_time))
	var look := _lean(tilt * 0.25) * Basis(Vector3.UP, head_yaw) * Basis(Vector3.RIGHT, nod) * Basis(Vector3.BACK, -0.10 * _aiming)
	parts[Rig.HEAD] = Transform3D(look, trunk * Rig.HEAD_AT)
	for i in 2:
		_leg(i, pelvis, hips, delta)
	_hold_rifle(m, delta, trunk, walled)


## A back arm's shoulder in the chest's space. It slides round the back as the chest turns on the wall.
func ring(i: int) -> Vector3:
	var side := -1.0 if i == 0 else 1.0
	var at := ArmRig.ring(_chest_yaw, _wall_n, side, hold[i])
	return at.lerp(ArmRig.ring(_chest_yaw, Vector3.DOWN, side, hold[i]), hang) if hang > 0.0 else at


func _mirror(at: Vector3, i: int) -> Vector3:
	return Vector3(-at.x, at.y, at.z) if i == 0 else at


# ---------------- legs ----------------
# Moves the two boots' contacts: held still in the world while planted.
func _gait(moved: float, delta: float, way: Vector3, moving: bool, stride: float, travel: float, front: float,
		lift: float, patience: float) -> void:
	if moving:
		_phase = fposmod(_phase + moved / (2.0 * stride), 1.0)
	var duty := travel / (2.0 * stride)
	for i in 2:
		var home := _at + _spots[i]
		var phase := fposmod(_phase + (0.0 if i == 0 else 0.5), 1.0)
		var goal := home
		if moving:
			goal += way * (front + (1.0 - phase) * 2.0 * stride)
			if planted[i]:
				var behind := (home - contacts[i]).dot(way)
				var stray := (home - contacts[i]).slide(way).length()
				if (phase >= duty and behind > -front * 0.5) or behind > travel - front or stray > 0.34:
					planted[i] = false
					_from[i] = contacts[i]
					_enter[i] = phase if phase < 0.93 else 0.0
					_progress[i] = 0.0
			elif phase < _last_phase[i] and _progress[i] > 0.25:
				planted[i] = true
				contacts[i] = home + way * front
				_lift[i] = 0.0
			if not planted[i]:
				var s := clampf((phase - _enter[i]) / maxf(1.0 - _enter[i], 0.05), 0.0, 1.0)
				_progress[i] = maxf(_progress[i], s) if phase >= _last_phase[i] else s
		else:
			if planted[i]:
				var off := contacts[i].distance_to(home)
				var turned := absf(angle_difference(_boot_yaw[i], _hip_yaw))
				if (off > patience or turned > lerpf(0.62, 0.36, _on_wall)) and planted[1 - i] and off + turned * 0.3 >= _stray(1 - i) - 0.001:
					planted[i] = false
					_from[i] = contacts[i]
					_progress[i] = 0.0
			else:
				_progress[i] = minf(1.0, _progress[i] + delta / 0.20)
				if _progress[i] >= 1.0:
					planted[i] = true
					contacts[i] = home
					_lift[i] = 0.0
		if not planted[i]:
			var s := _progress[i]
			contacts[i] = _from[i].lerp(goal, s * s * (3.0 - 2.0 * s))
			_lift[i] = sin(pow(s, 0.8) * PI) * lift * clampf(_from[i].distance_to(goal) * 3.0, 0.25, 1.0)
		_last_phase[i] = phase


func _stray(i: int) -> float:
	if not planted[i]:
		return INF
	return contacts[i].distance_to(_at + _spots[i]) + absf(angle_difference(_boot_yaw[i], _hip_yaw)) * 0.3


func _walk(m: Motion, moved: Vector3, delta: float) -> void:
	var flat := Vector3(m.velocity.x, 0.0, m.velocity.z)
	var moving := flat.length() > 0.6 and alive
	if moving:
		_stride_dir = Vector3(_velocity.x, 0.0, _velocity.z).normalized()
	var turn := Basis(Vector3.UP, _hip_yaw)
	for i in 2:
		_spots[i] = turn * (Vector3(-0.10 if i == 0 else 0.10, 0.0, -0.09) if moving else _stand(i))
	var stride := lerpf(0.46, 1.62, _running)
	var travel := lerpf(0.50, 0.84, sqrt(_running))
	moved.y = 0.0
	_gait(moved.length(), delta, _stride_dir, moving, stride, travel, travel * 0.42, lerpf(0.10, 0.24, _running), 0.13)
	var toward := _stride_dir.dot(-turn.z)
	for i in 2:
		var heel := 0.0
		if planted[i]:
			# The heel comes up as the hips pass over the ball of the foot.
			if moving:
				var behind := (_at + _spots[i] - contacts[i]).dot(-turn.z)
				heel = smoothstep(0.02, 0.52, behind) * 0.95
			_heel[i] = lerpf(_heel[i], heel, _weight(40.0, delta))
		else:
			var s := _progress[i]
			var kick := sin(minf(s * 1.6, 1.0) * PI) * 0.75 * _running * maxf(toward, 0.0)
			heel = kick + lerpf(0.30, -0.24 if toward > 0.3 else 0.12, smoothstep(0.1, 0.9, s)) * (0.4 + 0.6 * _running) * (1.0 - smoothstep(0.9, 1.0, s) * 0.8)
			_heel[i] = lerpf(_heel[i], heel, _weight(24.0, delta))
			_boot_yaw[i] = lerp_angle(_boot_yaw[i], _hip_yaw + (0.14 if i == 0 else -0.30) * (1.0 - _running), _weight(16.0, delta))
		var hip := parts[Rig.THIGH_L + i].origin
		var bone := Basis(Vector3.UP, _boot_yaw[i])
		var ball := contacts[i] - _at + Vector3.UP * _lift[i]
		var lift := _heel[i]
		var boot := bone * Basis(Vector3.RIGHT, -lift)
		var ankle := ball - boot * Rig.BALL
		if planted[i]:
			# Rise on the toes when the leg runs out.
			for _try in 4:
				if ankle.distance_to(hip) < MAX_LEG or lift > 1.15:
					break
				lift += 0.16
				boot = bone * Basis(Vector3.RIGHT, -lift)
				ankle = ball - boot * Rig.BALL
			_heel[i] = lift
		_boot[i] = boot
		_ankle[i] = ankle


# On a wall both soles are flat on it whichever way the hips face: toes up when facing it, along it when
# facing along, down with the back to it. The leg nearer the wall takes the higher place and the other goes under it, so they never cross.
func _climb(m: Motion, moved: Vector3, delta: float) -> void:
	var n := _wall_n
	var across := Vector3.UP.cross(n)
	var along := moved.slide(n)
	var speed := m.velocity.slide(n).length()
	var moving := speed > 0.6
	if moving:
		_stride_dir = _velocity.slide(n).normalized()
	_running = lerpf(_running, clampf(speed / Tuning.CLIMB_SPEED, 0.0, 1.0), _weight(12.0, delta))
	var hips := Basis(Vector3.UP, _hip_yaw)
	var facing := hips.x.dot(across) # 1 to the wall, -1 away from it
	var near := -hips.x.dot(n) # 1 with the wall at the right hand, -1 at the left
	var high := 0.12 * facing + 0.16 * near
	if moving:
		high *= near * near
	for i in 2:
		var out := -1.0 if i == 0 else 1.0
		_spots[i] = -n * WALL + across * out * 0.24 * facing + Vector3.UP * (0.34 + out * high)
	_trail = move_toward(_trail, 1.0 if speed > 1.5 and alive else 0.0, delta * 7.0)
	_gait(along.length(), delta, _stride_dir, moving, lerpf(0.42, 1.55, _running), lerpf(0.40, 0.62, _running), 0.30, 0.12, 0.22)
	for i in 2:
		var out := -1.0 if i == 0 else 1.0
		if not planted[i]:
			_boot_yaw[i] = lerp_angle(_boot_yaw[i], _hip_yaw, _weight(24.0, delta))
		var boot := _sole(i, n, across, _boot_yaw[i])
		var ankle := contacts[i] - _at + n * (_lift[i] + _wall_depth(i, contacts[i], n)) - boot * Rig.BALL
		if _trail > 0.0:
			# Hauled by the arms the legs do not run up the wall: the soles stay on it and drag below the hips.
			var slack := smoothstep(0.0, 1.0, _trail)
			var flat := _sole(i, n, across, _hip_yaw)
			var drag := across * out * 0.16 * facing + Vector3.UP * (0.42 + 0.09 * out * facing) - _stride_dir * 0.12
			var stand := contacts[i] - _at + n * _wall_depth(i, contacts[i], n) - flat * Rig.BALL
			boot = Basis(boot.get_rotation_quaternion().slerp(flat.get_rotation_quaternion(), slack))
			ankle = ankle.lerp(drag.slide(n) + n * stand.dot(n), slack)
		if _whirl > 0.0:
			# Too fast to step: the arms carry the body and the legs hang drawn up under it.
			var free := smoothstep(0.0, 1.0, _whirl)
			var loose := hips * Basis(Vector3.RIGHT, -0.75)
			boot = Basis(boot.get_rotation_quaternion().slerp(loose.get_rotation_quaternion(), free))
			ankle = ankle.lerp(-n * 0.22 + hips * Vector3(out * 0.13, 0.24 + out * 0.05, 0.05), free)
			if _whirl >= 1.0:
				contacts[i] = _at + _spots[i]
				_boot_yaw[i] = _hip_yaw
				_progress[i] = 1.0
				_lift[i] = 0.0
			planted[i] = planted[i] or _whirl >= 1.0
		_boot[i] = Basis(_boot[i].get_rotation_quaternion().slerp(boot.get_rotation_quaternion(), _weight(30.0, delta)))
		_ankle[i] = ankle


# How far the drawn wall under a boot stands before (+) or behind (-) where the boot was put.
func _wall_depth(i: int, at: Vector3, n: Vector3) -> float:
	if _under[i].distance_squared_to(at) < 0.01:
		return _depth[i]
	_under[i] = at
	_depth[i] = 0.0
	_ray.from = at + n * 0.4
	_ray.to = at - n * 0.6
	_ray.collision_mask = Tuning.LEVEL_MASK
	var hit := root.get_world_3d().direct_space_state.intersect_ray(_ray)
	if hit.is_empty():
		return 0.0
	var found: Vector3 = hit.position
	var collider: Object = hit.collider
	if collider.has_meta(&"climber_arm_skin"):
		var drawn: Dictionary = (collider.get_meta(&"climber_arm_skin") as TriangleMesh).intersect_segment(found + n * 0.3, found - n * 0.6)
		if not drawn.is_empty():
			found = drawn.position
	_depth[i] = clampf((found - at).dot(n) + 0.01, -0.3, 0.2)
	return _depth[i]


static func _sole(i: int, n: Vector3, across: Vector3, yaw: float) -> Basis:
	var right := Basis(Vector3.UP, yaw).x
	var toes := Vector3.UP * right.dot(across) + across * right.dot(n)
	var out := (across * right.dot(across) - Vector3.UP * right.dot(n)) * (-1.0 if i == 0 else 1.0)
	var ahead := (toes * 0.92 + out * 0.34 - n * 0.12).normalized()
	var top := n.slide(ahead).normalized()
	return Basis(ahead.cross(top), top, -ahead)


# Off the ground the boots follow the body, each at its own height.
func _hang(m: Motion, delta: float, hips: Basis) -> void:
	var left := Vector3(-0.13, 0.17, -0.10)
	var right := Vector3(0.14, 0.24, 0.20)
	var trail := Vector3.ZERO
	var toes := 0.45
	var rate := 11.0
	_running = 0.0
	if m.mode == Mode.FLY:
		var rush := clampf(_velocity.length() / Tuning.BOOST_SPEED, 0.0, 1.0)
		left = Vector3(-0.125, 0.155 + sin(_time * 2.3 + 0.6) * 0.012, 0.03)
		right = Vector3(0.135, 0.285 + sin(_time * 2.3 + 1.4) * 0.012, 0.20)
		trail = _velocity / Tuning.BOOST_SPEED * -0.42
		trail.y = clampf(trail.y, -0.05, 0.16) + rush * 0.07
		toes = 0.62
		rate = 8.0
	elif m.mode == Mode.TRANSFER:
		left = Vector3(-0.15, 0.36, 0.02)
		right = Vector3(0.16, 0.44, 0.24)
		trail = _velocity.normalized() * -0.22
		trail.y = maxf(trail.y, -0.10)
		toes = 0.55
	else:
		# Rising the legs draw up; falling they reach for the ground.
		var down := clampf(-_velocity.y / 9.0, 0.0, 1.0)
		left = Vector3(-0.14, 0.20, -0.16).lerp(Vector3(-0.17, 0.11, -0.17), down)
		right = Vector3(0.14, 0.30, 0.24).lerp(Vector3(0.19, 0.13, 0.12), down)
		trail = Vector3(_velocity.x, 0.0, _velocity.z) * -0.015
		toes = lerpf(0.60, 0.12, down)
	for i in 2:
		planted[i] = false
		var goal := hips * (left if i == 0 else right) + trail
		goal.y = maxf(goal.y, 0.10)
		_ankle[i] = _ankle[i].lerp(goal, _weight(rate, delta))
		var boot := hips * Basis(Vector3.UP, 0.10 if i == 0 else -0.16) * Basis(Vector3.RIGHT, -toes - (0.12 if i == 1 else 0.0))
		_boot[i] = Basis(_boot[i].get_rotation_quaternion().slerp(boot.get_rotation_quaternion(), _weight(rate, delta)))
		_boot_yaw[i] = _hip_yaw
		_heel[i] = toes
		_lift[i] = 0.0


func _leg(i: int, pelvis: Basis, hips: Basis, delta: float) -> void:
	var hip := parts[Rig.PELVIS].origin + pelvis * _mirror(Rig.HIP[rig], i)
	var gap := _ankle[i] - hip
	if gap.length() > MAX_LEG:
		gap = gap.normalized() * MAX_LEG
		_ankle[i] = hip + gap
	var out := -0.16 if i == 0 else 0.26
	var pole := hips * Vector3(out, 0.0, -1.0)
	if _on_wall > 0.0:
		# Knees out from the wall and apart. Facing along it, the leg next to the wall folds ahead and the
		# other passes outside and under it.
		var inner := maxf(0.0, -hips.x.dot(_wall_n) * signf(out))
		var bent := _wall_n * 0.41 + hips.x * signf(out) * 0.62 - hips.z * 0.9 * pow(inner, 3.0)
		bent += _wall_n * maxf(0.0, 0.50 - 0.45 * inner * inner - bent.dot(_wall_n))
		bent = bent.lerp(hips.x * signf(out) * 0.4 - hips.z, _whirl)
		pole = pole.normalized().lerp(bent, _on_wall)
		# A knee swings over to its new side, it does not flip.
		pole = hips * _knee[i].slerp((hips.transposed() * pole).normalized(), _weight(11.0, delta)).normalized()
	else:
		pole += _boot[i].z * -0.5 * absf(_boot[i].z.dot(hips.z))
	_knee[i] = (hips.transposed() * pole).normalized()
	var knee := Rig.joint(hip, _ankle[i], Rig.THIGH, Rig.SHIN, pole)
	parts[Rig.THIGH_L + i] = _limb(knee - hip, pole, hip)
	# A shin nearly in line with its thigh takes the knee's way for its front, gradually.
	var front := (knee - hip).normalized().lerp(pole.normalized(), smoothstep(MAX_LEG - 0.09, MAX_LEG - 0.005, gap.length()))
	parts[Rig.SHIN_L + i] = _limb(_ankle[i] - knee, front, knee)
	parts[Rig.FOOT_L + i] = Transform3D(_boot[i], _ankle[i])
	# The skirt plate rides on the thigh.
	var down := pelvis.transposed() * (knee - hip).normalized()
	var skirt := Basis.from_euler(Vector3(clampf(atan2(-down.z, maxf(-down.y, 0.15)) * 0.92, 0.0, 1.05), 0.0, clampf(down.x * 0.8, -0.5, 0.5)))
	parts[Rig.TASSET_L + i] = Transform3D(pelvis * skirt, parts[Rig.PELVIS].origin + pelvis * _mirror(Rig.TASSET[rig], i))


# ---------------- arms and rifle ----------------
# The weapon named by the player who wears this body; a change holsters one and draws the other.
func _swap(m: Motion, delta: float) -> void:
	var holder := get_parent()
	var named: Variant = holder.get(&"weapon") if holder != null else null
	var want: int = named if named is int else m.weapon
	if want != _next:
		_next = want
		# Already on the way out, only what comes up changes.
		_drawing = 1.0 - _drawing if _drawing < 0.5 else (0.5 if _next != _held else 1.0)
	if _drawing < 1.0:
		_drawing = minf(1.0, _drawing + delta / float(Tuning.WEAPONS[_next]["draw"]))
	if _held != _next and _drawing >= 0.5:
		_take(_next)


func _take(kind: int) -> void:
	_held = kind
	_shot_age = 10.0
	var label: String = Tuning.WEAPONS[kind]["name"]
	_gun.mesh = fetch("res://combat/weapons/%s_body.res" % label)
	_gun_look.set_shader_parameter(&"light_tex", fetch("res://combat/weapons/%s_body_light.png" % label))
	_outline_held()
	_grip_r = _hand(WeaponGrips.KNIFE_REVERSE_RIGHT if kind == Tuning.Weapon.KNIFE else WeaponGrips.RIGHT, 1.0)
	match kind:
		Tuning.Weapon.SNIPER:
			_grip_l = _hand(WeaponGrips.SNIPER_LEFT, -1.0)
		Tuning.Weapon.PISTOL:
			_grip_l = _hand(WeaponGrips.PISTOL_LEFT, -1.0)
		_:
			_grip_l = _hand(WeaponGrips.RIFLE_LEFT, -1.0)


# The body shell carries the rifle's hulls. Any other weapon swaps them for its own mesh in the same
# draw, welded so the pushed-out line does not split at hard edges. Built once per pair.
func _outline_held() -> void:
	if _shell == null:
		return
	var body := KINDS[rig] + "_shell.res"
	if _held == Tuning.Weapon.RIFLE:
		_shell.mesh = fetch(body)
		return
	var key := "%s+%d" % [ModelSet.path(body), _held]
	if not _cache.has(key):
		_cache[key] = _with_weapon(fetch(body), _gun.mesh)
	_shell.mesh = _cache[key]


static func _with_weapon(body: Mesh, held: Mesh) -> ArrayMesh:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var parts := PackedVector2Array()
	var indices := PackedInt32Array()
	for mesh: Mesh in [body, held]:
		var from := mesh.surface_get_arrays(0)
		var at: PackedVector3Array = from[Mesh.ARRAY_VERTEX]
		var part: PackedVector2Array = from[Mesh.ARRAY_TEX_UV2]
		var out: PackedVector3Array = from[Mesh.ARRAY_NORMAL]
		if mesh == held:
			var welded := {}
			for i in at.size():
				var spot := at[i].snappedf(0.001)
				welded[spot] = welded.get(spot, Vector3.ZERO) + out[i]
			for i in at.size():
				var sum: Vector3 = welded[at[i].snappedf(0.001)]
				if sum.length_squared() > 0.01:
					out[i] = sum.normalized()
		var base := points.size()
		var list: PackedInt32Array = from[Mesh.ARRAY_INDEX]
		for i in list.size():
			# the rifle stays behind
			if mesh == held or part[list[i]].x < Rig.WEAPON - 0.5:
				indices.append(base + list[i])
		points.append_array(at)
		normals.append_array(out)
		parts.append_array(part)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV2] = parts
	arrays[Mesh.ARRAY_INDEX] = indices
	var made := ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return made


func _hold_rifle(m: Motion, delta: float, trunk: Transform3D, walled: bool) -> void:
	_swap(m, delta)
	_shot_age += delta
	_since_cut += delta
	var knife := _held == Tuning.Weapon.KNIFE
	var shoulder_r := trunk * Rig.SHOULDER[rig]
	var shoulder_l := trunk * _mirror(Rig.SHOULDER[rig], 0)
	if m.reloading:
		# The same beats for every gun, over its own reload time.
		var pace := RELOAD / maxf(float(Tuning.WEAPONS[_held]["reload"]), 0.1)
		_reload_time = 0.0 if _reload_time < 0.0 else _reload_time + delta * pace
	else:
		_reload_time = -1.0
	var busy := _reload_time >= 0.0 and _reload_time < RELOAD and not knife
	# Under a ceiling the barrel stops short of the deck.
	var aim := Basis(Vector3.UP, m.yaw) * Basis(Vector3.RIGHT, minf(m.pitch, lerpf(1.6, 0.25, hang)))
	var steep := 0.0
	if _on_wall > 0.0 and walled:
		# The barrel cannot go into the wall: it slides up along it instead.
		var n := m.wall.normalized()
		var d := -aim.z
		var into := -d.dot(n)
		if into > -0.12:
			# Looking straight in there is nothing to aim at: the rifle stands before the chest.
			var left := n.cross(Vector3.UP)
			var free := (d + n * (into + 0.12) + (Vector3.UP + left * 0.1) * smoothstep(-0.12, 1.0, into)).normalized()
			d = d.slerp(free, smoothstep(0.0, 1.0, _on_wall)) if d.dot(free) > -0.95 else free
			steep = smoothstep(-0.1, 1.0, d.y) * smoothstep(-0.12, 0.1, into) * _on_wall
			aim = Basis.looking_at(d, Vector3.UP.lerp(n, smoothstep(0.55, 0.95, absf(d.y))))
	if not alive:
		aim = aim * Basis(Vector3.RIGHT, -0.7 * smoothstep(0.05, 0.6, _dead_time))
	var hold := RIFLE_HOLD.lerp(RIFLE_AIM, _aiming)
	if _held == Tuning.Weapon.PISTOL:
		hold = PISTOL_HOLD.lerp(PISTOL_AIM, _aiming)
	elif knife:
		hold = KNIFE_HOLD
	hold += Vector3(0.0, 0.004 * sin(_phase * TAU * 2.0) * _running, 0.035 * _kick)
	hold.y -= _velocity.y * 0.0016 * (1.0 - _aiming)
	hold += Vector3(0.10, 0.05, 0.10) * _on_wall
	var turn := Basis.from_euler(KNIFE_TURN) if knife else Basis(Vector3.RIGHT, 0.035 * _kick)
	var gun := Transform3D(aim * turn,
		shoulder_r + (aim * hold).lerp(Basis(Vector3.UP, _chest_yaw) * RIFLE_UPRIGHT, steep))
	if busy:
		gun *= _reload_rifle(_reload_time)
	# Holstering drops it to the hip; drawing brings it up.
	var stowed := sin(clampf(_drawing, 0.0, 1.0) * PI)
	if stowed > 0.001:
		gun = gun.interpolate_with(Transform3D(trunk.basis * Basis(Vector3.RIGHT, -1.3), shoulder_r + trunk.basis * Vector3(0.0, -0.44, 0.02)), stowed)
	if knife and _shot_age < CUT_DONE[_cut]:
		gun = _slash(gun, shoulder_r, aim)
	var support := _grip_l
	if busy:
		support = _reload_hand(_reload_time)
	# Bring the rifle in until both hands can hold it.
	for _pass in 2:
		var reach := gun * support.origin - shoulder_l
		var over := reach.length() - MAX_ARM if not knife else 0.0
		if over > 0.0:
			gun.origin -= reach.normalized() * over
	var pull := gun * _grip_r.origin - shoulder_r
	if pull.length() > MAX_ARM:
		gun.origin -= pull.normalized() * (pull.length() - MAX_ARM)
	# A weapon comes into the hands folded and runs out to its full length before the draw is over.
	var drawn := gun
	if _drawing < 1.0 and _drawing >= 0.5:
		var u := smoothstep(0.5, 0.95, _drawing)
		var size := Vector3(lerpf(0.55, 1.0, u), lerpf(0.55, 1.0, u), lerpf(0.22, 1.0, u))
		var pivot := Vector3(0.0, 0.0, _grip_r.origin.z)
		drawn = gun * Transform3D(Basis.from_scale(size), pivot - pivot * size)
	parts[Rig.WEAPON] = drawn
	parts[Rig.MAGAZINE] = drawn * _magazine(_reload_time) if busy else drawn

	var heading := Basis(Vector3.UP, _chest_yaw + 0.4 * (1.0 - _on_wall))
	var right := gun * _grip_r
	if _held == Tuning.Weapon.SNIPER and _shot_age > 0.22 and _shot_age < 0.92 and not busy:
		# The right hand leaves the grip, throws the bolt back and home, and returns.
		var t := (_shot_age - 0.22) / 0.7
		var bolt := _grip_r
		bolt.origin += Vector3(0.045, 0.075, 0.035 + 0.09 * _pulse(t - 0.25, 0.22, 0.5))
		right = right.interpolate_with(gun * bolt, smoothstep(0.0, 0.25, t) * (1.0 - smoothstep(0.75, 1.0, t)))
	# The knife's elbow hangs low, clear of the blade that leaves the fist to that side.
	_arm(1, shoulder_r, right, heading * (Vector3(-0.05, -1.0, 0.2) if knife else Vector3(0.80, -0.80, 0.35)), trunk.basis)
	var left := gun * support
	if knife or stowed > 0.001:
		# The free hand guards the chest.
		var guard := Transform3D(aim * _grip_l.basis, shoulder_l + aim * Vector3(0.12, -0.24, -0.27))
		left = guard if knife else left.interpolate_with(guard, stowed * 0.7)
	_arm(0, shoulder_l, left, heading * Vector3(-0.70, -0.85, 0.05), trunk.basis)
	# The hands on a gun are the Grip parts. HandR is the fist closed round the knife; the rest fold away.
	parts[Rig.GRIP_L] = parts[Rig.HAND_L]
	parts[Rig.HAND_L] = Transform3D(Basis.from_scale(Vector3.ZERO), left.origin)
	var none := Transform3D(Basis.from_scale(Vector3.ZERO), right.origin)
	parts[Rig.GRIP_R] = none if knife else parts[Rig.HAND_R]
	if not knife:
		parts[Rig.HAND_R] = none


# Key to key: drawn back, fast into the hit, carried past it, held, and home.
func _slash(ready: Transform3D, shoulder: Vector3, aim: Basis) -> Transform3D:
	var keys: Array = CUTS[_cut]
	var frame := Transform3D(aim, shoulder)
	var from := ready
	var since := 0.0
	for i in keys.size():
		var key: Array = keys[i]
		var until: float = key[0]
		var to := frame * Transform3D(Basis.from_euler(key[2]), key[1])
		if _shot_age < until:
			var s := clampf((_shot_age - since) / (until - since), 0.0, 1.0)
			match i:
				0: s = smoothstep(0.0, 1.0, s)
				1: s = s * s
				3: s = 1.0 - (1.0 - s) * (1.0 - s)
			return from.interpolate_with(to, s)
		from = to
		since = until
	return from.interpolate_with(ready, smoothstep(since, CUT_DONE[_cut], _shot_age))


func _arm(i: int, shoulder: Vector3, hand: Transform3D, pole: Vector3, chest: Basis) -> void:
	var elbow := Rig.joint(shoulder, hand.origin, Rig.UPPER_ARM, Rig.FOREARM, pole)
	var along := hand.origin - elbow
	parts[Rig.UPPER_L + i] = _limb(elbow - shoulder, along, shoulder)
	var bend := (shoulder - elbow).slide(along.normalized()).normalized()
	var roll := (-hand.basis.z).slide(along.normalized()).normalized()
	parts[Rig.FORE_L + i] = _limb(along, (bend + roll * 0.8) if bend.dot(roll) > -0.5 else bend, elbow)
	parts[Rig.HAND_L + i] = hand
	# The shoulder plate gives way to a raised arm.
	var up := chest.transposed() * (elbow - shoulder).normalized()
	var swing := Vector3(clampf(atan2(-up.z, maxf(-up.y, 0.05)) * 0.24, -0.35, 0.40), 0.0, clampf(up.x * 0.30, -0.25, 0.25))
	parts[Rig.PAULDRON_L + i] = Transform3D(chest * Basis.from_euler(swing), shoulder)


# The reload's beats follow the first-person rifle: magazine out, new one in, bolt, back on aim.
func _reload_rifle(time: float) -> Transform3D:
	var tip := smoothstep(0.02, 0.18, time) * (1.0 - smoothstep(1.10, 1.42, time))
	var slap := _pulse(time - 0.56, 0.045, 0.15)
	var rack := _pulse(time - 0.82, 0.055, 0.17)
	return Transform3D(Basis.from_euler(Vector3(0.20 * tip - 0.10 * slap + 0.09 * rack, 0.16 * tip, -0.44 * tip)),
		Vector3(0.0, 0.03 * tip + 0.035 * slap, 0.05 * tip + 0.03 * rack))


func _magazine(time: float) -> Transform3D:
	if time < 0.22:
		# The old one drops clear.
		var fall := maxf(0.0, time - 0.115)
		return Transform3D(Basis(Vector3.RIGHT, fall * 5.0), Vector3(0, -1.6 * fall - 9.0 * fall * fall, 0.0))
	var lift := smoothstep(0.22, 0.54, time)
	var seat := smoothstep(0.552, 0.60, time)
	var turn := Basis.from_euler(Vector3(-0.35, 0.13, -0.53).lerp(Vector3(-0.085, 0.025, -0.09), lift) * (1.0 - seat))
	var at := Vector3(-0.17, -0.30, 0.10).lerp(Vector3(-0.021, -0.098, 0.021), lift).lerp(Vector3.ZERO, seat)
	return Transform3D(turn, at + MAG_CENTER - turn * MAG_CENTER)


func _reload_hand(time: float) -> Transform3D:
	if time < 0.22:
		return _grip_l.interpolate_with(_magazine(0.22) * _grip_mag, smoothstep(0.02, 0.22, time))
	if time < 0.64:
		return _magazine(time) * _grip_mag
	var rack := _grip_rack
	rack.origin.z += 0.062 * _pulse(time - 0.817, 0.058, 0.134)
	if time < 1.03:
		var wrist := (_magazine(0.64) * _grip_mag).interpolate_with(rack, smoothstep(0.64, 0.82, time))
		wrist.origin.x -= 0.07 * sin(smoothstep(0.64, 0.82, time) * PI)
		return wrist
	var settle := smoothstep(1.03, 1.34, time)
	var grip := _grip_rack.interpolate_with(_grip_l, settle)
	grip.origin += Vector3(-0.07, -0.05, 0.0) * sin(settle * PI)
	return grip


func _pulse(time: float, peak: float, end: float) -> float:
	return smoothstep(0.0, peak, time) * (1.0 - smoothstep(peak, end, time))


# ---------------- boosters ----------------
# A point on the rail and the way out from it, for degrees clockwise from the top.
static func rail_point(degrees: float) -> Transform2D:
	var angle := deg_to_rad(degrees)
	var dir := Vector2(sin(angle), cos(angle))
	var half := Rig.RAIL_HALF - Vector2.ONE * Rig.RAIL_ROUND
	# Straight edges first, then the rounded corner.
	var far := minf(Rig.RAIL_HALF.x / maxf(absf(dir.x), 0.0001), Rig.RAIL_HALF.y / maxf(absf(dir.y), 0.0001))
	var at := dir * far
	if absf(at.x) > half.x and absf(at.y) > half.y:
		var corner := half * at.sign()
		var b := dir.dot(corner)
		at = dir * (b + sqrt(maxf(0.0, b * b - corner.length_squared() + Rig.RAIL_ROUND * Rig.RAIL_ROUND)))
	var out := (at.abs() - half).max(Vector2.ZERO).normalized() * at.sign()
	return Transform2D(out, Vector2(-out.y, out.x), at)


func _want_jet(m: Motion, chest: Basis) -> Jet:
	if m.mode != Mode.FLY or not alive:
		return Jet.REST
	if m.velocity.length() < 1.6:
		return Jet.HOVER
	# The input is not sent; the velocity follows it within a few ticks.
	var way := m.velocity.normalized()
	var across := way.dot(Vector3(cos(m.yaw), 0.0, -sin(m.yaw)))
	var ahead := way.dot(Vector3(-sin(m.yaw), 0.0, -cos(m.yaw)))
	# A state holds on a little past its border.
	if absf(across) > (0.55 if jet_state in [Jet.LEFT, Jet.RIGHT] else 0.72):
		return Jet.RIGHT if across > 0.0 else Jet.LEFT
	if absf(way.y) > (0.60 if jet_state in [Jet.UP, Jet.DOWN] else 0.74):
		return Jet.UP if way.y > 0.0 else Jet.DOWN
	return Jet.AHEAD if ahead > 0.0 else Jet.BACK


func _boosters(m: Motion, delta: float) -> void:
	if rig != 0:
		return
	var trunk := parts[Rig.CHEST]
	var want := _want_jet(m, trunk.basis)
	if want != _jet_next:
		_jet_next = want
		_jet_wait = 0.0
	_jet_wait += delta
	if want != jet_state and (_jet_wait > 0.035 or jet_state == Jet.REST or want == Jet.REST):
		jet_state = want
		var goal: Vector2 = RAIL[want]
		if goal != _slide_to:
			_slide_from = rail
			_slide_to = goal
			_slide_time = 0.0
			_slide_span = 0.09 + maxf(absf(goal.x - rail.x), absf(goal.y - rail.y)) / 1150.0
	_slide_time = minf(_slide_time + delta, _slide_span)
	var s := _slide_time / _slide_span
	rail = _slide_from.lerp(_slide_to, s * s * (3.0 - 2.0 * s)) if s < 1.0 else _slide_to
	var sliding := s < 1.0
	var flying := jet_state != Jet.REST
	_roar = lerpf(_roar, 1.0 if m.boost and flying else 0.0, _weight(14.0, delta))

	# Exhaust leaves against the push: away from the travel, and down against the weight.
	var way := m.velocity.normalized() if m.velocity.length() > 1.0 else Vector3.ZERO
	var out := Vector3.DOWN + trunk.basis.z * 0.18
	if flying and jet_state != Jet.HOVER:
		out = -way * (1.0 + 0.5 * _roar) + Vector3.DOWN * (0.55 if jet_state != Jet.DOWN else 0.0) * (1.0 - 0.65 * _roar)
	_exhaust = _exhaust.slerp(out.normalized(), _weight(20.0, delta)) if _exhaust.dot(out) > -0.9 else out.normalized()
	for i in 2:
		var k := -1.0 if i == 0 else 1.0
		var burning := flying and not sliding
		fire[i] = move_toward(fire[i], 1.0 if burning else 0.0, delta * (13.0 if burning else 40.0))
		var spot := rail_point(rail[i])
		var x := Vector3(spot.x.x, spot.x.y, 0.0) * k
		var carriage := trunk * Transform3D(Basis(x, Vector3.BACK.cross(x), Vector3.BACK), Rig.PACK + Vector3(spot.origin.x, spot.origin.y, 0.0))
		parts[Rig.CARRIAGE_L + i] = carriage
		var flare := _exhaust
		if jet_state == Jet.BACK:
			flare = (flare + trunk.basis.x * k * 0.45).normalized()
		var y := -flare
		var side := y.cross(Vector3.UP if absf(y.y) < 0.9 else trunk.basis.z).normalized()
		var nacelle := Transform3D(Basis(side, y, side.cross(y)), carriage * Vector3(Rig.BOOSTER_OUT * k, 0.0, 0.0))
		parts[Rig.BOOSTER_L + i] = nacelle
		var flicker := 1.0 + 0.10 * sin(_time * 71.0 + i * 2.1) + 0.06 * sin(_time * 113.0 + i)
		var heat := fire[i] * flicker
		_jet_shapes[i] = Vector4(lerpf(0.36, 0.98, _roar) * heat, lerpf(0.95, 1.75, _roar) * fire[i], lerpf(1.0, 1.42, _roar), 0.0)
		var tip := nacelle.origin + flare * (Rig.NOZZLE + 0.07)
		_jet_lights[i] = Vector4(tip.x, tip.y, tip.z, heat * lerpf(2.2, 5.0, _roar))


func _upload() -> void:
	root.global_position = _at
	_pack(parts, _rows, Vector3.ZERO)
	_skin_look.set_shader_parameter(&"bones", _rows)
	_gun_look.set_shader_parameter(&"bones", _rows)
	if _shell != null and _shell.visible:
		_shell_look.set_shader_parameter(&"bones", _rows)
	if rig == 0:
		_upload_flames()


func _upload_flames() -> void:
	var burning := fire.x + fire.y > 0.01
	if burning or _flames.visible:
		_skin_look.set_shader_parameter(&"jets", _jet_lights)
		_flame_look.set_shader_parameter(&"jets", _jet_shapes)
		_flame_look.set_shader_parameter(&"bones", _rows)
	_flames.visible = burning


static func _pack(places: Array[Transform3D], rows: PackedVector4Array, origin: Vector3) -> void:
	var row := 0
	for place in places:
		var b := place.basis
		var o := place.origin - origin
		rows[row] = Vector4(b.x.x, b.y.x, b.z.x, o.x)
		rows[row + 1] = Vector4(b.x.y, b.y.y, b.z.y, o.y)
		rows[row + 2] = Vector4(b.x.z, b.y.z, b.z.z, o.z)
		row += 3


func meshes() -> Array[MeshInstance3D]:
	var list: Array[MeshInstance3D] = [_skin, _gun, _flames]
	if _shell != null:
		list.append(_shell)
	if _arms != null:
		list.append(_arms)
		if _arms_shell != null:
			list.append(_arms_shell)
	return list
