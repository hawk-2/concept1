extends Node3D
## Predicted weapon handling. RifleView shows the selected weapon and its mechanisms.

signal shot(origin: Vector3, dir: Vector3, weapon: int)

const Tuning = preload("res://core/tuning.gd")
const PlayerCommand = preload("res://player/player_command.gd")
const RifleView = preload("res://combat/rifle_view.gd")
const ShotEffects = preload("res://combat/shot_effects.gd")
const ClawHits = preload("res://combat/claw_hits.gd")
const Weapon = Tuning.Weapon
const HOLSTER_SHARE := 0.34
const RAISE_SHARE := 0.30
const BOLT_EJECT_PHASE := RifleView.AlternateView.SNIPER_BOLT_EJECT
const SCOPED_BLEND := RifleView.AlternateView.SCOPED_BLEND

var weapon: int = Weapon.RIFLE
var ammo: int:
	get:
		return _ammo[weapon]
	set(value):
		_ammo[weapon] = clampi(value, 0, magazine_size())
var ads: bool
var ads_blend: float # 0 at the hip, 1 on the sights
var effects: Node3D # bullets and impacts, given by the match
var audio: Node # gun sounds, given by the match
var view: RifleView
var _primary: int = Weapon.RIFLE
# Indexed by Weapon, sized in reset().
var _ammo: Array[int] = []
var _cooldowns: Array[float] = []
var _reload_remaining: float
var _draw_remaining: float
var _holstering: int = Weapon.RIFLE
var _holster_from: float
var _trigger_down: bool
var _knife_remaining: float
var _knife_kind: int = Weapon.KNIFE # which of the knife's two attacks is on its way
var _alt_down: bool
var _stab_aim: Vector3 # aim of the heavy swing, sent at the press
var _bolt_remaining: float
var _bolt_eject: bool
var _spray: int # shots in the current burst
var _since_shot: float
var _flinch: Vector2 # aim offset from being hit, already applied
var _flinch_from: Vector2
var _flinch_to: Vector2
var _flinch_age := 10.0
var _unshown: Array[Vector3] = [] # end and direction of shots waiting for the drawn muzzle


func _ready() -> void:
	view = RifleView.new()
	add_child(view)
	reset()


## A primary given here is in the hands at once, with no draw.
func reset(primary := -1) -> void:
	if primary == Weapon.RIFLE or primary == Weapon.SNIPER:
		_primary = primary
	weapon = _primary
	_ammo.resize(Tuning.WEAPONS.size())
	_cooldowns.resize(Tuning.WEAPONS.size())
	for kind: int in Tuning.WEAPONS:
		_ammo[kind] = Tuning.WEAPONS[kind].magazine
		_cooldowns[kind] = 0.0
	ads = false
	ads_blend = 0.0
	_reload_remaining = 0.0
	_draw_remaining = 0.0
	_holstering = weapon
	_holster_from = 0.0
	_trigger_down = false
	_knife_remaining = 0.0
	_alt_down = false
	_bolt_remaining = 0.0
	_bolt_eject = false
	_spray = 0
	_since_shot = 1.0
	_flinch = Vector2.ZERO
	_flinch_age = 10.0
	_unshown.clear()
	view.reset(weapon)


func set_ammo(n: int) -> void:
	set_weapon_ammo(weapon, n)


func set_weapon_ammo(kind: int, n: int) -> void:
	if not Tuning.WEAPONS.has(kind):
		return
	var capacity: int = Tuning.WEAPONS[kind].magazine
	_ammo[kind] = clampi(n, 0, capacity)
	if kind == weapon and _ammo[kind] == capacity:
		_reload_remaining = 0.0


func weapon_ammo(kind: int) -> int:
	return _ammo[kind] if Tuning.WEAPONS.has(kind) else 0


func magazine_size() -> int:
	return Tuning.WEAPONS[weapon].magazine


func is_reloading() -> bool:
	return _reload_remaining > 0.0


# 0 when a reload starts, 1 when it is done.
func reload_progress() -> float:
	return 1.0 - _reload_remaining / float(Tuning.WEAPONS[weapon].reload) if is_reloading() else 1.0


func is_switching() -> bool:
	return _draw_remaining > 0.0


func draw_progress() -> float:
	return 1.0 - _draw_remaining / float(Tuning.WEAPONS[weapon].draw)


func shown_weapon() -> int:
	return _holstering if draw_progress() < HOLSTER_SHARE else weapon


func stow_weight() -> float:
	var progress := draw_progress()
	if progress < HOLSTER_SHARE:
		return lerpf(_holster_from, 1.0, smoothstep(0.0, HOLSTER_SHARE, progress))
	# Up fast, so the weapon is in view while it puts itself together.
	var down := 1.0 - clampf((progress - HOLSTER_SHARE) / RAISE_SHARE, 0.0, 1.0)
	return down * down


func is_scoped() -> bool:
	return weapon == Weapon.SNIPER and ads and ads_blend >= SCOPED_BLEND


func is_recovering() -> bool:
	return _since_shot > Tuning.RECOIL_HOLD


## A hit on this player. Repeats restart it from where it is, so it never piles up.
func flinch(head: bool) -> void:
	var size := Tuning.FLINCH_HEAD if head else Tuning.FLINCH_BODY
	size *= Tuning.FLINCH_ADS if ads else 1.0
	if _flinch_age < Tuning.FLINCH_MEMORY:
		size *= Tuning.FLINCH_REPEAT
	var side := 1.0 if randf() < 0.5 else -1.0
	_flinch_from = _flinch
	_flinch_to = Vector2(side * 0.45, 0.89) * size
	_flinch_age = 0.0


func _step_flinch(player, delta: float) -> void:
	_flinch_age += delta
	var goal := _flinch_from.lerp(_flinch_to, minf(_flinch_age / Tuning.FLINCH_RISE, 1.0))
	goal *= 1.0 - smoothstep(Tuning.FLINCH_RISE, Tuning.FLINCH_TIME, _flinch_age)
	if goal == _flinch:
		return
	player.yaw = wrapf(player.yaw + goal.x - _flinch.x, -PI, PI)
	player.pitch = clampf(player.pitch + goal.y - _flinch.y, -Tuning.PITCH_LIMIT, Tuning.PITCH_LIMIT)
	_flinch = goal
	player._apply_look()


## Half angle of the cone the next shot falls in. The crosshair opens to match.
func spread(player) -> float:
	if weapon == Weapon.KNIFE:
		return 0.0
	if weapon == Weapon.SNIPER:
		return 0.0 if is_scoped() else Tuning.SNIPER_HIP_SPREAD
	if ads:
		return 0.0
	var moving := clampf((player as CharacterBody3D).velocity.length() / Tuning.GROUND_SPEED, 0.0, 1.0)
	var sustained := clampf((_spray - 2) / 6.0, 0.0, 1.0) if _since_shot <= Tuning.RECOIL_RESET else 0.0
	return lerpf(Tuning.SPREAD_BASE, Tuning.SPREAD_MAX, maxf(moving, sustained))


func _scatter(aim: Vector3, angle: float) -> Vector3:
	if angle <= 0.0:
		return aim
	var side := aim.cross(Vector3.UP if absf(aim.y) < 0.99 else Vector3.RIGHT).normalized()
	return aim.rotated(side.rotated(aim, randf() * TAU), angle * sqrt(randf()))


func step(player, cmd: PlayerCommand, delta: float) -> void:
	var pressed := cmd.fire and not _trigger_down
	_trigger_down = cmd.fire
	# The aim button is the knife's heavy swing.
	var alt_pressed := cmd.ads and not _alt_down
	_alt_down = cmd.ads
	var requested := _requested_weapon(cmd)
	if requested != weapon:
		_switch_to(requested)
	else:
		_draw_remaining = maxf(0.0, _draw_remaining - delta)
		if _draw_remaining < 0.000001:
			_draw_remaining = 0.0
	ads = cmd.ads and not is_switching() and weapon != Weapon.KNIFE
	_step_flinch(player, delta)
	_since_shot += delta
	if _since_shot > Tuning.RECOIL_RESET:
		_spray = 0
	for kind in _cooldowns.size():
		if _cooldowns[kind] > 0.0:
			_cooldowns[kind] -= delta
		else:
			_cooldowns[kind] = 0.0
	if is_switching():
		return
	if _knife_remaining > 0.0:
		_knife_remaining -= delta
		if _knife_remaining <= 0.000001:
			_knife_remaining = 0.0
			if _knife_kind == Weapon.KNIFE_HEAVY:
				# Already sent; what is seen and heard here waits for the blade, and so does its hold in a wall.
				player.jetpack.blade_landed(player, player.get_shot_origin(), _stab_aim)
				_show_shot(player.get_shot_origin(), _stab_aim, player.get_rid(), _knife_kind)
			else:
				_resolve_shot(player, _knife_kind)
	if _bolt_remaining > 0.0:
		_bolt_remaining -= delta
		if _bolt_remaining <= 0.000001:
			_bolt_remaining = 0.0
			_bolt_eject = true
	var spec: Dictionary = Tuning.WEAPONS[weapon]
	if is_reloading():
		_reload_remaining -= delta
		if _reload_remaining <= 0.000001:
			ammo = spec.magazine
			_reload_remaining = 0.0
	# The bolt closes before the sniper can remove its empty magazine.
	var can_reload := weapon != Weapon.SNIPER or _cooldowns[weapon] <= 0.000001
	if can_reload and (cmd.reload_pressed or ammo == 0) and ammo < int(spec.magazine) and not is_reloading():
		_reload_remaining = spec.reload
		player.reload_started.emit()

	var trigger := cmd.fire if spec.auto else pressed
	if weapon == Weapon.KNIFE:
		if (pressed or alt_pressed) and _cooldowns[weapon] <= 0.000001:
			_swing_knife(player, Weapon.KNIFE_HEAVY if alt_pressed else Weapon.KNIFE)
	elif trigger and not is_reloading() and _cooldowns[weapon] <= 0.000001:
		if ammo > 0:
			# Preserve sub-tick timing during automatic fire.
			_cooldowns[weapon] += float(spec.interval)
			ammo -= 1
			_fire(player)
	elif not cmd.fire or is_reloading():
		_cooldowns[weapon] = maxf(_cooldowns[weapon], 0.0)


# Either attack holds off both until its own interval has passed.
func _swing_knife(player, kind: int) -> void:
	_knife_kind = kind
	_cooldowns[Weapon.KNIFE] = Tuning.WEAPONS[kind].interval
	_knife_remaining = Tuning.KNIFE_HEAVY_HIT_DELAY if kind == Weapon.KNIFE_HEAVY else Tuning.KNIFE_HIT_DELAY
	view.kick(kind)
	if audio:
		audio.fire_local(kind) # the slash, or the stab's wind-up and thrust
	if kind == Weapon.KNIFE_HEAVY:
		# The server times the wind up itself and needs the aim of the press.
		_stab_aim = player.get_aim_direction()
		_send(player, player.get_shot_origin(), _stab_aim, kind)


func _requested_weapon(cmd: PlayerCommand) -> int:
	_primary = Weapon.SNIPER if cmd.primary == Weapon.SNIPER else Weapon.RIFLE
	match cmd.weapon:
		0: return _primary
		1: return Weapon.PISTOL
		2: return Weapon.KNIFE
	return _primary if weapon == Weapon.RIFLE or weapon == Weapon.SNIPER else weapon


func _switch_to(target: int) -> void:
	_holster_from = stow_weight()
	_holstering = shown_weapon()
	weapon = target
	_draw_remaining = Tuning.WEAPONS[weapon].draw
	_reload_remaining = 0.0
	_knife_remaining = 0.0
	_bolt_remaining = 0.0
	_bolt_eject = false
	_spray = 0
	_unshown.clear()
	if audio:
		audio.switch_weapon(weapon)


func _fire(player) -> void:
	_resolve_shot(player)
	player.jetpack.take_kick(player, weapon, player.get_aim_direction())
	view.kick(weapon)
	player.camera.kick()
	if audio:
		audio.fire_local(weapon)
	var recoil := _recoil(_spray)
	if weapon == Weapon.SNIPER:
		_bolt_remaining = float(Tuning.WEAPONS[weapon].interval) * BOLT_EJECT_PHASE
		recoil *= 3.6
	elif weapon == Weapon.PISTOL:
		recoil *= 1.35
	player.add_recoil(recoil * (Tuning.RECOIL_ADS if ads else 1.0))
	_spray += 1
	_since_shot = 0.0


func _resolve_shot(player, kind := weapon) -> void:
	# The camera sways with the body, so shoot from where the crosshair was.
	var origin: Vector3 = player.get_shot_origin()
	# Scattered once here; the server and the tracer both get this direction.
	var direction := _scatter(player.get_aim_direction(), spread(player))
	_send(player, origin, direction, kind)
	_show_shot(origin, direction, player.get_rid(), kind)


func _send(player, origin: Vector3, direction: Vector3, kind: int) -> void:
	player.fire_requested.emit(origin, direction)
	shot.emit(origin, direction, kind)


# The same pattern every time, so it can be learned: up first, then a slow weave.
func _recoil(shot: int) -> Vector2:
	var climb := lerpf(Tuning.RECOIL_CLIMB, Tuning.RECOIL_CLIMB_LATE, clampf((shot - 3) / 7.0, 0.0, 1.0))
	var weave := sin(shot * 0.62) * Tuning.RECOIL_WEAVE * clampf(shot / 6.0, 0.0, 1.0)
	return Vector2(weave, climb)


func _show_shot(origin: Vector3, direction: Vector3, shooter: RID, kind: int) -> void:
	if effects == null and audio == null:
		return
	var end := origin + direction * float(Tuning.WEAPONS[kind].range)
	var ray := PhysicsRayQueryParameters3D.create(origin, end, Tuning.SHOT_MASK, [shooter])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	# An opponent's claw is no physics body: a shot it stops draws no mark on the wall behind.
	var claw := _claw_struck(origin, end if hit.is_empty() else hit["position"])
	if kind == Weapon.KNIFE or kind == Weapon.KNIFE_HEAVY:
		if claw.is_finite():
			view.knife_landed()
			if effects != null:
				effects.melee_impact(claw, -direction)
			if audio:
				audio.knife_hit(claw, true)
		elif not hit.is_empty():
			view.knife_landed()
			if effects != null:
				effects.melee_impact(hit["position"], hit["normal"])
			if audio:
				# Anything that is not the level is an opponent.
				var level: bool = (hit["collider"] as CollisionObject3D).collision_layer & Tuning.LEVEL_MASK
				audio.knife_hit(hit["position"], not level)
		return
	if claw.is_finite():
		end = claw
	elif not hit.is_empty():
		end = hit["position"]
		if (hit["collider"] as CollisionObject3D).collision_layer & Tuning.LEVEL_MASK:
			if effects != null:
				effects.impact(end, hit["normal"])
				if origin.distance_squared_to(end) <= ShotEffects.CLOSE_BLAST_RANGE * ShotEffects.CLOSE_BLAST_RANGE:
					effects.surface_blast(end, hit["normal"])
			if audio:
				audio.impact(end)
	if effects == null:
		return
	_unshown.append(end)
	_unshown.append(direction)


# Where the line meets a claw some other climber has out, or INF.
func _claw_struck(origin: Vector3, end: Vector3) -> Vector3:
	for other in get_tree().get_nodes_in_group(&"fighters"):
		if other == owner or other.is_local or not other.alive or other.rig != other.Rig.CLIMBER:
			continue
		var sides := int(other.claw_out(0)) | int(other.claw_out(1)) << 1
		if sides == 0 or other.claw_phase(0) == &"broken" or other.claw_phase(1) == &"broken":
			continue
		var at := ClawHits.entry(other.global_position, other.yaw, other.crouched, sides,
			other.claw_tip(0 if sides & 1 else 1), origin, end)
		if at.is_finite():
			return at
	return Vector3.INF


## Called once the camera and rifle are posed, so the tracer starts at the muzzle on screen.
func show_muzzle() -> void:
	if _bolt_eject:
		if audio and view.active_weapon == Weapon.SNIPER:
			# The shell lands at the feet, a little out from the port.
			var at := view.port_transform().origin + view.global_basis.x * 0.4
			if owner is Node3D:
				at.y = (owner as Node3D).global_position.y
			audio.casing(at)
		if effects != null and view.active_weapon == Weapon.SNIPER:
			effects.casing(view.port_transform(), view.port_velocity() + _velocity(), 1.36)
		_bolt_eject = false
	if _unshown.is_empty():
		return
	var muzzle := view.muzzle_transform()
	var flash_scale := 1.45 if weapon == Weapon.SNIPER else (0.61 if weapon == Weapon.PISTOL else 1.0)
	var tracer_scale := 2.2 if weapon == Weapon.SNIPER else (0.63 if weapon == Weapon.PISTOL else 1.0)
	for i in range(0, _unshown.size(), 2):
		# Against a wall the muzzle pokes through it, and the tracer would point backwards.
		var ahead := (_unshown[i] - muzzle.origin).dot(_unshown[i + 1])
		if ahead > 0.5:
			effects.bullet(muzzle.origin, _unshown[i], tracer_scale)
		if ahead > 0.05:
			effects.fire_muzzle(muzzle, view.muzzle_heat(), false, flash_scale)
		if weapon != Weapon.SNIPER:
			effects.casing(view.port_transform(), view.port_velocity() + _velocity(), 0.67 if weapon == Weapon.PISTOL else 1.0)
	_unshown.clear()


func _velocity() -> Vector3:
	return (owner as CharacterBody3D).velocity if owner is CharacterBody3D else Vector3.ZERO
