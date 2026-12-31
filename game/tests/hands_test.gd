extends Node3D

const Player = preload("res://player/player.gd")
const Command = preload("res://player/player_command.gd")
const RifleView = preload("res://combat/rifle_view.gd")
const Tuning = preload("res://core/tuning.gd")
const ShotEffects = preload("res://combat/shot_effects.gd")
const Carbine = preload("res://combat/carbine.gd")
const Weapon = Tuning.Weapon
const Assembly = preload("res://combat/weapons/assembly.gd")
const Colors = preload("res://player/body/colors.gd")
const SeeThrough = preload("res://tests/see_through.gd")
const STEP := 1.0 / 120.0
const WRIST_PIXELS := 30.0

## Stands in for gun_audio.gd and writes down every call.
class ReloadAudio extends Node:
	var cues: Array[int] = [] # reload steps
	var calls: Array[String] = []

	func reload_step(cue: int, weapon := 0) -> void:
		cues.append(cue)
		calls.append("step %d %d" % [cue, weapon])

	func draw_step(index: int, weapon: int) -> void:
		calls.append("draw %d %d" % [index, weapon])

	func fire_local(weapon := 0) -> void:
		calls.append("fire %d" % weapon)

	func switch_weapon(weapon: int) -> void:
		calls.append("switch %d" % weapon)

	func knife_hit(_at: Vector3, armour: bool) -> void:
		calls.append("knife %s" % ("armour" if armour else "wall"))

	func casing(_at: Vector3) -> void:
		calls.append("casing")

	func impact(_at: Vector3) -> void:
		calls.append("impact")

@onready var _player: Player = $Player
@onready var _view: RifleView = _player.carbine.view
var _audio := ReloadAudio.new()
var _time: float
var _failures: int
var _shots: Array[int] = []
var _direction: Vector3


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_player.set_process(false)
	add_child(_audio)
	_player.carbine.audio = _audio
	_player.respawn(Transform3D.IDENTITY, Player.Rig.JETPACK)
	var lowered := _view.position.y
	_advance(0.45)
	_expect(_view.position.y > lowered + 0.20, "Spawn raises the rifle")
	_expect(_visible_stock_pad_corners() == 0, "The rear stock pad is outside the hip view")
	_test_geometry()
	_test_dress()
	_advance_spawn()
	_test_reload()
	_test_interrupt()
	_test_respawn()
	_test_ads()
	_test_wall()
	_test_firing()
	_player.carbine.audio = null
	_player.carbine.shot.connect(_record_shot)
	_test_switching()
	_test_sniper()
	await _test_knife()
	await _test_audio()
	_test_draws()
	_test_see_through()
	_test_grab()
	print("Hands checks finished with %d failure(s)." % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _test_geometry() -> void:
	for kind in 2:
		var triangles := 0
		_view.dress(kind, 0)
		var meshes := _view.find_children("*", "MeshInstance3D", true, false).filter(func(part: MeshInstance3D) -> bool:
			return part.is_visible_in_tree() and part.mesh is ArrayMesh)
		for part: MeshInstance3D in meshes:
			triangles += part.mesh.surface_get_array_index_len(0) / 3
			var look := part.material_override as ShaderMaterial
			_expect(look.shader == RifleView.LOOK and look.get_shader_parameter(&"near_clip") == 0.25, "%s uses the shared look and depth scale" % part.name)
		# Each arm mesh carries its upper arm, folded away under a gun.
		_expect(meshes.size() == 6 and triangles <= 27000, "Body %d: rifle and both arms in %d draws, %d triangles" % [kind, meshes.size(), triangles])
	for arm: RifleView.Hand in [_view._left, _view._right]:
		_expect(arm.skeleton.get_bone_count() == 18, "%s has a palm, a forearm, an upper arm and five digits of three" % arm.name)


# The view follows the body and slot of its player by the first frame that is drawn.
func _test_dress() -> void:
	for kind in 2:
		for slot in 2:
			_player.slot = slot
			_player.respawn(Transform3D.IDENTITY, kind)
			_tick(STEP)
			var good: bool = _view._right.shown.mesh == RifleView.ARMS[kind][0] and _view._left.shown.mesh == RifleView.ARMS[kind][1]
			good = good and _view._arm_look.get_shader_parameter(&"light_tex") == RifleView.ARM_LIGHTS[kind]
			for look: ShaderMaterial in [_view._rifle_look, _view._arm_look, _view._dropped_look]:
				for label: String in ["armor_color", "glow_color", "paint_gloss"]:
					good = good and look.get_shader_parameter(label) == Colors.SETS[slot][label]
			_expect(good, "Body %d in slot %d: its own arms, everything in its colours" % [kind, slot])
	_player.rig = Player.Rig.JETPACK
	_tick(STEP)
	_expect(_view._right.shown.mesh == RifleView.ARMS[0][0], "A rig change without a respawn changes the arms too")
	_expect(_view._dropped_look.get_shader_parameter(&"near_clip") == 1.0, "The dropped magazine keeps its true depth")
	_player.slot = -1
	var kept: String = Settings.armour
	for pick: String in ["white", "black"]:
		Settings.armour = pick
		_tick(STEP)
		var plates: Color = Colors.FINISHES[Colors.armour_index(pick)]["armor_color"]
		_expect(_view._arm_look.get_shader_parameter(&"armor_color") == plates
			and _view._rifle_look.get_shader_parameter(&"armor_color") == plates, "The first-person arms follow the %s pick" % pick)
	Settings.armour = kept
	_player.respawn(Transform3D.IDENTITY, Player.Rig.JETPACK)


func _test_reload() -> void:
	_start_reload()
	_advance(0.083)
	var stock_hidden := _visible_stock_pad_corners() < 4
	_expect(_view._magazine.visible and _audio.cues.is_empty(), "Flick starts with old magazine seated")
	_advance(0.133)
	stock_hidden = stock_hidden and _visible_stock_pad_corners() < 4
	var ejected := _view._dropped.global_transform
	_expect(_view._dropped.visible and not _view._magazine.visible and _audio.cues == [0],
		"Old magazine ejects before the fresh magazine appears")
	_advance(0.20)
	_expect(not ejected.is_equal_approx(_view._dropped.global_transform) and _view._dropped.top_level,
		"Old magazine spins and travels in world space")
	_advance(0.50)
	stock_hidden = stock_hidden and _visible_stock_pad_corners() < 4
	var below := _view._magazine.position.y
	_expect(_view._magazine.visible and below < -0.09 and _audio.cues == [0],
		"Left hand presents the fresh magazine below the well")
	_advance(0.61)
	_expect(_view._magazine.transform.is_equal_approx(Transform3D.IDENTITY)
		and _audio.cues == [0, 1] and _view._handle.position.z < 0.001,
		"Fresh magazine seats before the rack")
	_advance(0.89)
	stock_hidden = stock_hidden and _visible_stock_pad_corners() < 4
	_expect(_view._handle.position.z > 0.045 and _audio.cues == [0, 1, 2],
		"Left hand pulls the charging handle after the slam")
	_expect(stock_hidden, "Reload keeps the rear face of the stock out of view")
	_advance(1.45)
	_expect(_view._left.wrist.is_equal_approx(_view._left_grip), "Support hand settles by 1.45 s")
	_advance(Tuning.RELOAD_DURATION + STEP)
	_expect(_player.carbine.ammo == Tuning.MAGAZINE_SIZE and not _player.carbine.is_reloading(),
		"Part-full reload completes on the normal Carbine timer")
	_expect_restored("Completed reload")


func _advance_spawn() -> void:
	for _i in 60:
		_tick(STEP)


func _test_interrupt() -> void:
	_start_reload()
	_advance(0.40)
	_player.set_ammo(Tuning.MAGAZINE_SIZE)
	_start_reload()
	_expect_restored("Replacement reload started between view updates")
	_advance(0.40)
	_player.set_ammo(Tuning.MAGAZINE_SIZE)
	_tick(STEP)
	_expect_restored("Interrupted reload")
	_expect(_audio.cues == [0], "Interrupted reload drops pending sound cues")


func _test_respawn() -> void:
	_start_reload()
	_advance(0.89)
	_player.respawn(Transform3D(Basis(Vector3.UP, 1.2), Vector3(3, 0, 7)), Player.Rig.CLIMBER)
	_expect_restored("Respawn during rack")
	_expect(_view._spawn_age == 0.0 and _view._shot_age >= 1.0 and _view.muzzle_heat() == 0.0,
		"Respawn resets recoil, raise and heat state")


func _test_ads() -> void:
	_player.carbine.ads = true
	var steady := true
	for tick in range(100):
		_player.yaw += 0.05
		_player.pitch = 0.2 * sin(tick * 0.25)
		_player.velocity = Vector3(3, 8.5, -1)
		_player.camera.bob = Vector2.ONE
		_player.camera.boost_amount = 1.0
		if tick % 12 == 0:
			_view.kick()
		_tick(STEP)
		steady = steady and _view.basis.is_equal_approx(Basis.IDENTITY)
	_expect(steady and _player.carbine.ads_blend > 0.99,
		"Rifle basis stays identity while aiming and firing through a boost")


func _test_wall() -> void:
	_player.carbine.ads = false
	_player.mode = Player.Mode.WALL
	_player.wall_n = Vector3.BACK
	for _frame in range(90):
		_tick(STEP)
	_expect(_view._left.wrist.is_equal_approx(_view._left_grip) and _view._right.wrist.is_equal_approx(_view._right_grip),
		"Both hands hold the rifle while climbing")
	_expect(_visible_stock_pad_corners() == 0, "The rear stock pad is outside the wall view")
	_player.mode = Player.Mode.TRANSFER
	_tick(STEP)
	_expect(_view._left.wrist.is_equal_approx(_view._left_grip) and _view._right.wrist.is_equal_approx(_view._right_grip),
		"Both hands hold the rifle through a wall launch")
	_player.mode = Player.Mode.WALL
	_player.carbine.ads = true
	for _frame in range(90):
		_tick(STEP)
	_expect(_view._left.wrist.is_equal_approx(_view._sight_grip),
		"Aiming on the wall moves the support hand to the handguard")


func _test_firing() -> void:
	_player.respawn(Transform3D.IDENTITY, Player.Rig.CLIMBER)
	_view.kick()
	_tick(0.016)
	_expect(_view._flash.visible and _view._bolt.position.z >= 0.04 and _view._handle.position.z > 0.025,
		"Flash, open bolt and charging handle read on the first firing frame")
	_expect(_view._rifle_look.get_shader_parameter(&"barrel_heat") == 0.0, "A cold barrel does not glow on the first shot")
	_tick(0.06)
	_expect(not _view._flash.visible and is_zero_approx(_view._bolt.position.z), "Flash and bolt finish within one firing interval")
	for _shot in Tuning.MAGAZINE_SIZE:
		_view.kick()
		_tick(Tuning.FIRE_INTERVAL)
	var hot: float = _view._rifle_look.get_shader_parameter(&"barrel_heat")
	_expect(hot > 0.85, "A sustained burst drives visible barrel emission")
	_tick(1.0)
	var cooling: float = _view._rifle_look.get_shader_parameter(&"barrel_heat")
	_expect(cooling > 0.0 and cooling < hot, "Barrel emission fades as the rifle cools")
	_tick(3.0)
	_expect(_view.muzzle_heat() == 0.0 and _view._rifle_look.get_shader_parameter(&"barrel_heat") == 0.0,
		"Barrel returns to its cold material")


func _test_switching() -> void:
	_player.respawn(Transform3D.IDENTITY, Player.Rig.CLIMBER)
	var carbine := _player.carbine
	carbine.set_ammo(9)
	carbine.set_weapon_ammo(Weapon.PISTOL, 7)
	var reload := Command.new()
	reload.reload_pressed = true
	_weapon_tick(reload)
	_expect(carbine.is_reloading(), "Rifle reload starts before a switch")
	var pistol := Command.new()
	pistol.weapon = 1
	pistol.fire = true
	_weapon_tick(pistol)
	_expect(carbine.weapon == Weapon.PISTOL and carbine.shown_weapon() == Weapon.RIFLE
		and carbine.is_switching() and not carbine.is_reloading() and carbine.ammo == 7,
		"Switch accepts the input immediately, holsters the rifle and cancels its reload")
	var draw: float = Tuning.WEAPONS[Weapon.PISTOL].draw
	for _i in roundi(draw / STEP) - 1:
		_weapon_tick(pistol)
	_expect(carbine.is_switching() and _shots.is_empty(), "Pistol cannot fire during the full draw interval")
	_weapon_tick(pistol)
	_expect(not carbine.is_switching() and carbine.shown_weapon() == Weapon.PISTOL and _shots.is_empty(),
		"A held semi-automatic trigger does not queue a shot through the draw")
	_weapon_tick(Command.new())
	_weapon_tick(pistol)
	for _i in 40:
		_weapon_tick(pistol)
	_expect(_shots == [Weapon.PISTOL] and carbine.ammo == 6, "A held pistol trigger fires one round at most")
	_weapon_tick(Command.new())
	_weapon_tick(pistol)
	_expect(_shots == [Weapon.PISTOL, Weapon.PISTOL] and carbine.ammo == 5, "A second press fires the pistol again")
	_select_weapon(0)
	_expect(carbine.ammo == 9 and carbine.weapon_ammo(Weapon.PISTOL) == 5,
		"Returning to the rifle restores its own ammo with the cancelled reload")
	carbine.set_weapon_ammo(Weapon.PISTOL, 3)
	_expect(carbine.ammo == 9 and carbine.weapon_ammo(Weapon.PISTOL) == 3,
		"Weapon-specific server correction preserves the gun in hand")


func _test_sniper() -> void:
	var carbine := _player.carbine
	_select_weapon(0, Weapon.SNIPER)
	_expect(carbine.weapon == Weapon.SNIPER and carbine.magazine_size() == Tuning.WEAPONS[Weapon.SNIPER].magazine,
		"The sniper replaces the rifle in the primary slot")
	_weapon_tick(Command.new())
	_expect(carbine.weapon == Weapon.RIFLE, "A changed primary takes over without pressing its slot again")
	_select_weapon(-1, Weapon.SNIPER)
	var fire := Command.new()
	fire.primary = Weapon.SNIPER
	fire.fire = true
	var before := _player.get_aim_direction()
	_weapon_tick(fire)
	_expect(_shots.back() == Weapon.SNIPER and not _direction.is_equal_approx(before)
		and before.angle_to(_direction) <= Tuning.SNIPER_HIP_SPREAD, "Hip sniper shot uses its configured spread cone")
	var aim := Command.new()
	aim.primary = Weapon.SNIPER
	aim.ads = true
	for _i in ceili(float(Tuning.WEAPONS[Weapon.SNIPER].interval) / STEP) + 2:
		_weapon_tick(aim)
	_expect(carbine.is_scoped() and _view._scope_reticle.visible and absf(_player.camera.fov - Tuning.SNIPER_ADS_FOV) < 0.15,
		"Scoping reaches the configured FOV with a visible fine reticle")
	before = _player.get_aim_direction()
	aim.fire = true
	_weapon_tick(aim)
	_expect(_direction.is_equal_approx(before) and _shots.back() == Weapon.SNIPER,
		"Scoped sniper sends the exact camera aim")
	var phase: float = Tuning.WEAPONS[Weapon.SNIPER].interval * Carbine.BOLT_EJECT_PHASE
	for _i in ceili(phase / STEP):
		_weapon_tick(aim)
	_expect(_view._alternate.moving.position.z > 0.08 and not _view._scope_reticle.visible,
		"The sniper comes off the scope for a visible bolt pull")


func _test_knife() -> void:
	_select_weapon(2, Weapon.SNIPER)
	var effects := ShotEffects.new()
	add_child(effects)
	var carbine := _player.carbine
	carbine.effects = effects
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 2.0, 0.1)
	var shape := CollisionShape3D.new()
	shape.shape = box
	wall.add_child(shape)
	add_child(wall)
	var fire := Command.new()
	fire.fire = true
	var range_limit: float = Tuning.WEAPONS[Weapon.KNIFE].range
	var count := _shots.size()
	var direction := _player.get_aim_direction()
	wall.global_transform = Transform3D(Basis.looking_at(direction), _player.get_shot_origin() + direction * (range_limit + 0.22))
	await get_tree().physics_frame
	await get_tree().physics_frame
	_weapon_tick(fire)
	var first := _view._variant
	for _i in floori(Tuning.KNIFE_HIT_DELAY / STEP):
		_weapon_tick(fire)
	_expect(_shots.size() == count, "Knife winds up before emitting a hit request")
	_weapon_tick(fire)
	_expect(_shots.size() == count + 1 and _shots.back() == Weapon.KNIFE and effects.live_count() == 0,
		"Knife releases at the configured delay and misses beyond its range")
	for _i in ceili(float(Tuning.WEAPONS[Weapon.KNIFE].interval) / STEP):
		_weapon_tick(Command.new())
	wall.global_position -= direction * 0.44
	await get_tree().physics_frame
	await get_tree().physics_frame
	_weapon_tick(fire)
	for _i in ceili(Tuning.KNIFE_HIT_DELAY / STEP):
		_weapon_tick(fire)
	_expect(_shots.size() == count + 2 and _view._variant == (first + 1) % RifleView.KnifeMotion.VARIANTS and effects._sparks.count > 0
		and effects._holes.count == 0 and carbine.ammo == 0, "The second stroke is the next of the chain and sparks on a wall within range without ammo")
	carbine.effects = null
	wall.queue_free()
	effects.queue_free()
	_test_heavy_timing()
	_test_knife_motion()
	_test_knife_attacks()


# The heavy swing: sent at the press, seen at its delay, and nothing else starts for its whole interval.
func _test_heavy_timing() -> void:
	var interval: float = Tuning.WEAPONS[Weapon.KNIFE_HEAVY].interval
	_run_weapon(Weapon.RIFLE, interval)
	var count := _shots.size()
	var heavy := Command.new()
	heavy.ads = true
	_weapon_tick(heavy)
	_expect(_shots.size() == count + 1 and _shots.back() == Weapon.KNIFE_HEAVY and not _player.carbine.ads
		and _view._variant == RifleView.KnifeMotion.HEAVY, "The aim button sends the heavy swing at the press, without aiming")
	var light := Command.new()
	light.fire = true
	var held := true
	for i in floori(interval / STEP) - 1:
		# Fresh presses of both all the way through.
		var command := light if i % 2 == 0 else Command.new()
		_weapon_tick(command)
		held = held and _view._variant == RifleView.KnifeMotion.HEAVY
	_expect(held and _shots.size() == count + 1, "A heavy swing blocks the light slash for %.2f s" % interval)
	_weapon_tick(Command.new())
	_weapon_tick(Command.new())
	_weapon_tick(light)
	_expect(_view._variant == 0, "The light chain starts over after it")
	_run_weapon(Weapon.RIFLE, interval)
	_weapon_tick(heavy)
	_weapon_tick(heavy)
	_run_weapon(Weapon.RIFLE, interval)
	_weapon_tick(heavy)
	_expect(_shots.size() == count + 4, "One press, one swing")
	_run_weapon(Weapon.RIFLE, interval)


# The drawn blade: on the crosshair when the server looks, three strokes in turn, a hold on a hit.
func _test_knife_motion() -> void:
	_run_weapon(Weapon.RIFLE, 2.0)
	var motion := RifleView.KnifeMotion
	_view.kick(Weapon.KNIFE)
	_tick(1.0)
	var grip: Vector3 = _view.transform * motion.GRIP
	var point: Vector3 = _view.transform * motion.TIP
	var little: Vector3 = _view._right.skeleton.get_bone_global_pose(RifleView.Hand.DIGITS + 9).origin
	var index: Vector3 = _view._right.skeleton.get_bone_global_pose(RifleView.Hand.DIGITS).origin
	_expect(point.y < grip.y - 0.13 and point.z < grip.z and (_view.transform * little).y < (_view.transform * index).y,
		"Reverse grip at rest: the blade leaves the little finger's side and hangs down")
	# Turned clockwise, seen from above, from the old guard that pointed forward.
	var was := Vector3(-0.40, -0.86, -0.31).normalized()
	var now := (point - grip).normalized()
	var turned := rad_to_deg(was.angle_to(now))
	_expect(absf(turned - 80.0) < 10.0 and point.x > grip.x + 0.22, "The knife points out to the side, %.0f degrees from the forward guard" % turned)
	var fist := true
	for finger in 4:
		for joint in 3:
			var bone := RifleView.Hand.DIGITS + finger * 3 + joint
			fist = fist and _view._left.skeleton.get_bone_pose_rotation(bone).get_angle() > 1.1
	_expect(fist, "The free hand is a closed fist")
	_tick(1.0)
	var order: Array[int] = []
	for stroke in 4:
		_view.kick(Weapon.KNIFE)
		order.append(_view._variant)
		var age := 0.0
		while age < Tuning.KNIFE_HIT_DELAY - 0.00001:
			var delta := minf(STEP, Tuning.KNIFE_HIT_DELAY - age)
			_tick(delta)
			age += delta
		var tip: Vector3 = _view.transform * motion.TIP
		var off := Vector2(tip.x, tip.y).length()
		_expect(off < 0.03 and tip.z < -0.45, "Stroke %d has its tip %.1f cm from the view centre at the hit" % [stroke, off * 100.0])
		_expect(_view._blade_trail.visible, "Stroke %d trails during the strike" % stroke)
		_tick(float(Tuning.WEAPONS[Weapon.KNIFE].interval) - age)
		_expect(not _view._blade_trail.visible, "Stroke %d's trail has faded by the next attack" % stroke)
	_expect(order == [0, 1, 0, 1], "Strokes alternate slash and backhand")
	_view.kick(Weapon.KNIFE_HEAVY)
	var waited := 0.0
	while waited < Tuning.KNIFE_HEAVY_HIT_DELAY - 0.00001:
		var delta := minf(STEP, Tuning.KNIFE_HEAVY_HIT_DELAY - waited)
		_tick(delta)
		waited += delta
	var stab: Vector3 = _view.transform * motion.TIP
	_expect(Vector2(stab.x, stab.y).length() < 0.03 and stab.z < -0.6 and (_view.transform * motion.GRIP).y > stab.y + 0.1,
		"The stab comes down through the view centre at its hit delay")
	_tick(1.5)
	_view.kick(Weapon.KNIFE)
	_tick(motion.COMBO_RESET + 0.05)
	_view.kick(Weapon.KNIFE)
	_expect(_view._variant == 0, "A pause starts the chain over")
	_tick(0.02)
	_expect(not _view._blade_trail.visible, "No trail during the wind up")
	_tick(motion.HIT - 0.02)
	_view.knife_landed()
	var held := _view.position
	_tick(STEP)
	_expect(_view.position.distance_to(held) < 0.012, "A landed blade holds for a moment")
	_tick(1.0)


# Each attack against Tuning's clock: moving at once, landing on its delay, seen, and back on guard in time.
func _test_knife_attacks() -> void:
	var motion := RifleView.KnifeMotion
	var names: Array[String] = ["Slash", "Backhand", "Stab"]
	for variant in 3:
		var heavy := variant == motion.HEAVY
		var kind: int = Weapon.KNIFE_HEAVY if heavy else Weapon.KNIFE
		var delay: float = Tuning.KNIFE_HEAVY_HIT_DELAY if heavy else Tuning.KNIFE_HIT_DELAY
		var interval: float = Tuning.WEAPONS[kind].interval
		for landed: bool in [false, true]:
			_knife_frames(2.0)
			if variant == 1:
				_view.kick(Weapon.KNIFE)
				_knife_frames(interval)
			var idle := _view.transform
			_view.kick(kind)
			var age := 0.0
			var best := INF
			var best_at := 0.0
			var near_eye := -INF
			while age < interval - STEP - 0.00001:
				_knife_frames(STEP)
				age += STEP
				var tip: Vector3 = _view.transform * motion.TIP
				var off := Vector2(tip.x, tip.y).length()
				if age < delay + 0.1 and off < best:
					best = off
					best_at = age
				for arm: RifleView.Hand in [_view._right, _view._left]:
					for bone: int in [RifleView.Hand.PALM, RifleView.Hand.FOREARM, RifleView.Hand.UPPER]:
						near_eye = maxf(near_eye, (_view.transform * arm.skeleton.get_bone_global_pose(bone).origin).z)
				if age <= STEP + 0.00001:
					var moved := (_view.transform * motion.GRIP).distance_to(idle * motion.GRIP)
					_expect(moved > 0.01, "%s moves %.1f cm on its first frame" % [names[variant], moved * 100.0])
				if absf(age - delay) < STEP * 0.5:
					_expect(_in_view(motion.TIP) and _in_view(motion.TIP.lerp(motion.GRIP, 0.5)) and _in_view(motion.GRIP),
						"%s shows blade and fist at the hit frame" % names[variant])
					_expect(float(_view._alternate.look.get_shader_parameter(&"glow_energy")) > RifleView.CORE_GLOW + 3.0,
						"%s lights the blade's core at the hit" % names[variant])
					_expect((_view._alternate.look.get_shader_parameter(&"assembling") == true) == heavy,
						"%s %s the blade segments" % [names[variant], "runs out" if heavy else "leaves shut"])
					if landed:
						_view.knife_landed()
			if not landed:
				_expect(absf(best_at - delay) < STEP * 1.5 and best < 0.03,
					"%s crosses the crosshair at %.3f s for a delay of %.2f" % [names[variant], best_at, delay])
				_expect(near_eye < -0.1, "%s keeps both arms %.0f cm or more from the eye" % [names[variant], -near_eye * 100.0])
			_expect(_view.position.distance_to(idle.origin) < 0.01 and _view.basis.x.distance_to(idle.basis.x) < 0.05
				and float(_view._alternate.look.get_shader_parameter(&"glow_energy")) == RifleView.CORE_GLOW
				and _view._alternate.look.get_shader_parameter(&"assembling") != true,
				"%s is back on guard before %.2f s%s" % [names[variant], interval, ", with its hit-stop" if landed else ""])
	_expect(motion.HOLD[motion.HEAVY] > motion.HOLD[0], "The stab's hit-stop is the longer one")
	# A strike taken up mid-way leaves from where the knife is.
	_knife_frames(2.0)
	_view.kick(Weapon.KNIFE)
	_knife_frames(0.25)
	var before := _view.transform
	_view.kick(Weapon.KNIFE)
	_knife_frames(0.0)
	_expect(_view._variant == 1 and _view.position.distance_to(before.origin) < 0.002 and _view.basis.x.distance_to(before.basis.x) < 0.02,
		"The backhand takes over from the slash without a jump")
	_knife_frames(2.0)


func _knife_frames(time: float) -> void:
	var left := time
	while true:
		var delta := minf(STEP, left)
		_player.camera.update(_player, delta)
		_tick(delta)
		left -= delta
		if left <= 0.00001:
			return


# A point of the knife inside the picture, at 16:9.
func _in_view(point: Vector3) -> bool:
	var at: Vector3 = _view.transform * point
	var vertical := tan(deg_to_rad(_player.camera.fov * 0.5))
	return at.z < -0.1 and absf(at.y) < -at.z * vertical and absf(at.x) < -at.z * vertical * 16.0 / 9.0


func _test_audio() -> void:
	_player.respawn(Transform3D.IDENTITY, Player.Rig.CLIMBER)
	var carbine := _player.carbine
	_select_weapon(0)
	carbine.audio = _audio
	var kinds: Array[int] = [Weapon.RIFLE, Weapon.SNIPER, Weapon.PISTOL]
	for kind in kinds:
		var slot_asked := 1 if kind == Weapon.PISTOL else 0
		var primary: int = Weapon.SNIPER if kind == Weapon.SNIPER else Weapon.RIFLE
		if carbine.weapon != kind:
			_audio.calls.clear()
			var draw := Command.new()
			draw.weapon = slot_asked
			draw.primary = primary
			_weapon_tick(draw)
			_expect(_audio.calls == ["switch %d" % kind], "Weapon %d sounds its switch as the draw starts" % kind)
			_select_weapon(slot_asked, primary)
		_audio.calls.clear()
		var fire := Command.new()
		fire.primary = primary
		fire.fire = true
		_weapon_tick(fire)
		_expect(_audio.calls == ["impact", "fire %d" % kind], "Weapon %d sounds its own shot and the hit" % kind)
		_run_weapon(primary, float(Tuning.WEAPONS[kind].interval))
		if kind == Weapon.SNIPER:
			_expect(_audio.calls == ["impact", "fire 1", "step 2 1", "casing", "step 3 1"], "The bolt is pulled, drops its casing and is pushed home")
		_audio.calls.clear()
		var reload := Command.new()
		reload.primary = primary
		reload.reload_pressed = true
		_weapon_tick(reload)
		_run_weapon(primary, float(Tuning.WEAPONS[kind].reload) + 0.1)
		var steps: Array[String] = []
		for step in (2 if kind == Weapon.SNIPER else 3):
			steps.append("step %d %d" % [step, kind])
		_expect(_audio.calls == steps, "Weapon %d sounds each reload step once" % kind)
	_audio.calls.clear()
	_select_weapon(2)
	var wall := StaticBody3D.new()
	wall.collision_mask = 0
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 2.0, 0.1)
	var shape := CollisionShape3D.new()
	shape.shape = box
	wall.add_child(shape)
	add_child(wall)
	var aim := _player.get_aim_direction()
	wall.global_transform = Transform3D(Basis.looking_at(aim), _player.get_shot_origin() + aim * 1.5)
	for layer: int in [Tuning.LEVEL_MASK, Tuning.PLAYER_LAYER]:
		wall.collision_layer = layer
		await get_tree().physics_frame
		await get_tree().physics_frame
		_audio.calls.clear()
		var stab := Command.new()
		stab.fire = true
		_weapon_tick(stab)
		_expect(_audio.calls == ["fire 3"], "The slash sounds on the press")
		_run_weapon(Weapon.RIFLE, float(Tuning.WEAPONS[Weapon.KNIFE].interval))
		var struck := "knife wall" if layer == Tuning.LEVEL_MASK else "knife armour"
		_expect(_audio.calls == ["fire 3", struck], "The blade sounds as %s" % struck)
	wall.queue_free()
	carbine.audio = null


func _test_grab() -> void:
	_player.respawn(Transform3D.IDENTITY, Player.Rig.CLIMBER)
	_run_weapon(Weapon.RIFLE, 1.0)
	var rest := _view.position.y
	var aim := _player.get_aim_direction()
	_player.pull_count += 1
	_run_weapon(Weapon.RIFLE, 0.045)
	var plant := rest - _view.position.y
	_expect(plant > 0.003 and plant < 0.02 and _player.get_aim_direction() == aim, "A claw plant dips the weapon a little and leaves the aim")
	_run_weapon(Weapon.RIFLE, 0.5)
	_expect(absf(_view.position.y - rest) < 0.001, "The weapon settles after the plant")
	_player.arm_phase = Player.ArmPhase.BITE
	_run_weapon(Weapon.RIFLE, 0.045)
	_expect(rest - _view.position.y > plant * 1.3, "A transfer bite hits harder than a pull")
	_run_weapon(Weapon.RIFLE, 0.5)
	var motion: float = Settings.camera_motion
	Settings.camera_motion = 0.0
	_player.arm_phase = Player.ArmPhase.SETTLE
	_run_weapon(Weapon.RIFLE, 0.045)
	_expect(absf(_view.position.y - rest) < 0.001, "Camera motion off removes the jolt")
	Settings.camera_motion = motion
	_player.arm_phase = Player.ArmPhase.NONE


func _run_weapon(primary: int, time: float) -> void:
	var idle := Command.new()
	idle.primary = primary
	for _i in ceili(time / STEP):
		_weapon_tick(idle)
		_player.carbine.show_muzzle()


# Every draw puts the weapon together inside its draw time and ends exactly as the weapon is held.
func _test_draws() -> void:
	_player.respawn(Transform3D.IDENTITY, Player.Rig.JETPACK)
	_player.velocity = Vector3.ZERO
	_player.mode = Player.Mode.GROUND
	_player.camera.bob = Vector2.ZERO
	_player.camera.boost_amount = 0.0
	_player.carbine.audio = null
	for kind: int in Assembly.TABLE:
		var label: String = Tuning.WEAPONS[kind].name
		var draw: float = Tuning.WEAPONS[kind].draw
		var slot_asked := 1 if kind == Weapon.PISTOL else (2 if kind == Weapon.KNIFE else 0)
		var primary: int = Weapon.SNIPER if kind == Weapon.SNIPER else Weapon.RIFLE
		var other := 1 if slot_asked != 1 else 2
		_select_weapon(slot_asked, primary)
		_run_weapon(primary, 1.5)
		_select_weapon(slot_asked, primary)
		var idle := _view.transform
		var right := _view._right.wrist
		var left := _view._left.wrist
		_check_pieces(kind, label)
		_select_weapon(other, primary)
		var command := Command.new()
		command.primary = primary
		command.weapon = slot_asked
		var moved := false
		var whole_at := -1.0
		var ticks := 0
		while ticks == 0 or _player.carbine.is_switching():
			_weapon_tick(command)
			ticks += 1
			if _view.active_weapon != kind:
				continue
			if _view.assembled < 1.0:
				var look: ShaderMaterial = _view._rifle_look if kind == Weapon.RIFLE else _view._alternate.look
				moved = moved or look.get_shader_parameter(&"assembling") == true
				whole_at = -1.0
			elif whole_at < 0.0:
				whole_at = ticks * STEP
		_expect(moved and whole_at > 0.0 and whole_at < draw, "The %s is whole %.2f s into its %.2f s draw" % [label, whole_at, draw])
		var after: ShaderMaterial = _view._rifle_look if kind == Weapon.RIFLE else _view._alternate.look
		_expect(after.get_shader_parameter(&"assembling") == false, "The drawn %s is left to the plain shader" % label)
		# The knife still sways at rest, a few millimetres.
		var slack := 0.008 if kind == Weapon.KNIFE else 0.0005
		_expect(_view.transform.origin.distance_to(idle.origin) < slack and _view.transform.basis.x.distance_to(idle.basis.x) < slack * 6.0
			and _view._right.wrist.origin.distance_to(right.origin) < slack and _view._left.wrist.origin.distance_to(left.origin) < slack * 2.0,
			"The %s draw ends in its idle pose" % label)
		var late := 0.0
		for entry: Array in Assembly.SOUNDS[kind]:
			late = maxf(late, Assembly.seconds(kind, entry[1]))
		_expect(late < draw, "The %s sound moments fall inside the draw" % label)
	var rows := PackedVector4Array()
	rows.resize(Assembly.PIECES * 3)
	var from := Time.get_ticks_usec()
	for i in 1000:
		Assembly.fill(Weapon.SNIPER, 0.5, rows)
	print("Posing the pieces costs %.1f us a frame, only during a draw" % ((Time.get_ticks_usec() - from) / 1000.0))


# No wall shows through a hole in a weapon or a hand held at rest.
func _test_see_through() -> void:
	var eye := SeeThrough.new()
	for kind: int in Assembly.TABLE:
		var label: String = Tuning.WEAPONS[kind].name
		var slot_asked := 1 if kind == Weapon.PISTOL else (2 if kind == Weapon.KNIFE else 0)
		var primary: int = Weapon.SNIPER if kind == Weapon.SNIPER else Weapon.RIFLE
		_select_weapon(slot_asked, primary)
		_run_weapon(primary, 1.5)
		eye.draw(_view, _player.camera)
		# Openings such as the sight window are meant; round the wrists nothing may show.
		var shown := 0
		for hole: Array in eye.holes():
			for arm: RifleView.Hand in [_view._left, _view._right]:
				var at := _player.camera.global_transform.affine_inverse() * (_view.global_transform * arm.wrist.origin)
				var pixel := Vector2(640, 360) + Vector2(at.x, -at.y) * 360.0 / (-at.z * tan(deg_to_rad(_player.camera.fov * 0.5)))
				if Vector2((hole[1] as Rect2i).get_center()).distance_to(pixel) < WRIST_PIXELS:
					print(label, " hole ", hole)
					shown += 1
		if "--pictures" in OS.get_cmdline_user_args():
			eye.picture().save_png("res://../shots/see_through_%s.png" % label.to_lower())
		_expect(shown == 0, "Nothing shows through the wrists with the %s at rest (%d holes)" % [label, shown])


# The meshes name the pieces the table moves, and every piece is home by the end.
func _check_pieces(kind: int, label: String) -> void:
	var root: Node3D = _view._rifle_model if kind == Weapon.RIFLE else _view._alternate
	var named := {}
	for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for colour: Color in part.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]:
			named[roundi((1.0 - colour.a) * 32.0)] = true
	named.erase(0)
	var table: Array = Assembly.TABLE[kind].keys()
	var found := named.keys()
	table.sort()
	found.sort()
	_expect(found == table, "The %s meshes name pieces %s" % [label, found])
	var home := true
	for index: int in Assembly.PIECES:
		home = home and Assembly.piece(kind, index, 1.0).is_equal_approx(Transform3D.IDENTITY)
		var near := Assembly.piece(kind, index, 0.999)
		home = home and near.origin.length() < 0.002 and near.basis.x.distance_to(Vector3.RIGHT) < 0.02
	_expect(home, "Every %s piece comes to rest in its place" % label)


func _select_weapon(requested: int, primary := Weapon.RIFLE) -> void:
	var command := Command.new()
	command.weapon = requested
	command.primary = primary
	_weapon_tick(command)
	var carbine := _player.carbine
	for _i in ceili(float(Tuning.WEAPONS[carbine.weapon].draw) / STEP) + 2:
		_weapon_tick(command)


func _weapon_tick(command: Command) -> void:
	_player.carbine.step(_player, command, STEP)
	_player.camera.update(_player, STEP)
	_view.update(_player, STEP)


func _record_shot(_origin: Vector3, direction: Vector3, kind: int) -> void:
	_shots.append(kind)
	_direction = direction


func _visible_stock_pad_corners() -> int:
	var count := 0
	var vertical := tan(deg_to_rad(_player.camera.fov * 0.5))
	for x: float in [-0.018, 0.018]:
		for yz: Vector2 in [Vector2(0.024, 0.296), Vector2(-0.078, 0.301)]:
			var corner := _view.transform * Vector3(x, yz.x, yz.y)
			var depth := -corner.z
			if depth >= _player.camera.near and absf(corner.y) < depth * vertical and absf(corner.x) < depth * vertical * 16.0 / 9.0:
				count += 1
	return count


func _start_reload() -> void:
	_time = 0.0
	_player.set_ammo(9)
	_player.carbine.ads = false
	_audio.cues.clear()
	var command := Command.new()
	command.reload_pressed = true
	_player.carbine.step(_player, command, STEP)
	_tick(0.0)


func _advance(target: float) -> void:
	while _time + 0.00001 < target:
		var delta := minf(STEP, target - _time)
		_player.carbine.step(_player, Command.new(), delta)
		_tick(delta)
		_time += delta


func _tick(delta: float) -> void:
	_view.update(_player, delta)


func _expect_restored(event: String) -> void:
	_expect(_view._magazine.visible and not _view._dropped.visible
		and _view._magazine.transform.is_equal_approx(Transform3D.IDENTITY) and is_zero_approx(_view._handle.position.z)
		and _view._left.wrist.is_equal_approx(_view._left_grip), event + " restores both grips, magazine and handle")


func _expect(pass_check: bool, description: String) -> void:
	if pass_check:
		print("PASS ", description)
	else:
		push_error("FAIL " + description)
		_failures += 1
