extends Node3D

const ARENA := preload("res://arena/arena.tscn")
const PLAYER := preload("res://player/player.tscn")
const HUD := preload("res://ui/visor/visor_hud.tscn")
const Maps = preload("res://arena/maps/maps.gd")
const PAUSE := preload("res://ui/pause_menu.tscn")
const Player = preload("res://player/player.gd")
const Arena = preload("res://arena/arena.gd")
const DuelHud = preload("res://ui/duel_hud.gd")
const PauseMenu = preload("res://ui/pause_menu.gd")
const PracticeTarget = preload("res://game/practice_target.gd")
const PlaytestBot = preload("res://game/playtest_bot.gd")
const FightBot = preload("res://film/fight_bot.gd")
const BoostWind = preload("res://ui/boost_wind.gd")
const MenuStyle = preload("res://ui/menu_style.gd")
const Tuning = preload("res://core/tuning.gd")
const ShotEffects = preload("res://combat/shot_effects.gd")
const GunAudio = preload("res://audio/gun_audio.gd")
const HitAudio = preload("res://audio/feedback/hit_audio.gd")
const MoveAudio = preload("res://audio/feedback/move_audio.gd")
const HitEffects = preload("res://combat/hit_effects.gd")
const HIT_FEEDBACK := preload("res://ui/hit_feedback/hit_feedback.tscn")
const HitFeedback = preload("res://ui/hit_feedback/hit_feedback.gd")
const WarmUp = preload("res://game/warm_up.gd")
const Duel = preload("res://match/duel.gd")
const BODY_MIDDLE := 1.1 # metres above the feet, where damage numbers hang

var practising: bool # Practice from the menu: this player picks the rig
var _rig_asked: bool
var _slot: int
var _use_bot: bool
var _bot_practice: bool
var _bot: PlaytestBot
var _fight: FightBot # plays this client as a practice opponent
var _players: Dictionary[int, Player] = {}
var _local: Player
var _phase: String = "waiting"
var _match_id := -1
var _opponent_left: bool
var _arena: Arena
var _hud: DuelHud
var _marks: HitFeedback
var _warmed: bool
var _wind: BoostWind
var _effects: ShotEffects
var _audio: GunAudio
var _hit_audio: HitAudio
var _hit_fx: HitEffects
var _movement: Dictionary[int, MoveAudio] = {}
var _arm_seen: Dictionary[int, Vector2i] = {} # per player: the arm phase and pull count last heard
var _surface := 0 # what claws strike on this map: 0 brick, 1 concrete, 2 steel
var _claws_wired: Dictionary[int, Node] = {} # per player: the arm node whose plants are already heard
var _pause: PauseMenu
var _target: PracticeTarget
var _invite: HBoxContainer
var _invite_edit: LineEdit
# The shot and the elimination arrive in either order; whichever comes second finishes the picture.
var _last_hit := {"at": Vector3.ZERO, "way": Vector3.ZERO, "head": false, "ms": -10000, "killed": false}
var _killed_ms := -10000
const RifleView = preload("res://combat/rifle_view.gd")
const KILL_WINDOW_MS := 250


func configure(slot: int, use_bot: bool, bot_practice: bool) -> void:
	_slot = slot
	_use_bot = use_bot
	_bot_practice = bot_practice


func set_fight_bot(skill: float) -> void:
	_fight = FightBot.new(int(Time.get_ticks_usec()) & 0xffff, skill)
	_bot = null


func _ready() -> void:
	process_priority = 1
	# The view is drawn between ticks, so ticks must land where real time puts them.
	Engine.physics_jitter_fix = 0.0
	_arena = ARENA.instantiate() as Arena
	# The server names the environment.
	var map := Maps.id(str(Net.match_state.get("map", "")))
	_surface = Maps.surface(map)
	_arena.set("layout", Maps.layout(map))
	add_child(_arena)
	if DisplayServer.get_name() != "headless" and not OS.has_feature("dedicated_server"):
		Maps.dress(_arena, map)
	_effects = ShotEffects.new()
	add_child(_effects)
	_audio = GunAudio.new()
	add_child(_audio)
	if _audio.has_method(&"set_environment"):
		_audio.call(&"set_environment", StringName(map))
	_hit_audio = HitAudio.new()
	add_child(_hit_audio)
	_hit_fx = HitEffects.new()
	add_child(_hit_fx)
	_hud = HUD.instantiate() as DuelHud
	add_child(_hud)
	# After the visor's own children, so the marks sit above its glass, unbent and unblurred.
	_marks = HIT_FEEDBACK.instantiate() as HitFeedback
	_hud.add_child(_marks)
	var air := CanvasLayer.new()
	air.layer = _hud.layer - 1
	add_child(air)
	_wind = BoostWind.new()
	air.add_child(_wind)
	var overlay := CanvasLayer.new()
	overlay.layer = _hud.layer + 1
	add_child(overlay)
	_pause = PAUSE.instantiate() as PauseMenu
	overlay.add_child(_pause)
	_make_invite(overlay)

	_pause.visibility_changed.connect(_update_input)
	_pause.leave_pressed.connect(Net.leave)
	if _pause.has_signal(&"film_pressed"):
		_pause.connect(&"film_pressed", func() -> void:
			if get_parent().has_method(&"_film"):
				get_parent().call(&"_film"))
	_hud.leave_pressed.connect(Net.leave)
	_hud.rematch_pressed.connect(Net.vote_rematch)
	Net.match_state_changed.connect(_on_match_state)
	Net.spawned.connect(_on_spawn)
	Net.remote_state.connect(_on_remote_state)
	Net.shot_fired.connect(_on_shot)
	Net.health_changed.connect(_on_health)
	Net.hit_confirmed.connect(_on_hit)
	Net.claw_hit.connect(_on_claw_hit)
	Net.damaged.connect(_on_damage)
	Net.eliminated.connect(_on_elimination)
	Net.ammo_synced.connect(_on_ammo)
	Net.left.connect(_on_leave)
	Settings.rig_changed.connect(_on_rig_changed)
	if _use_bot and _fight == null:
		_bot = PlaytestBot.new()
		_bot.configure(_slot, _bot_practice, get_tree())
	_on_match_state(Net.match_state)


func _physics_process(delta: float) -> void:
	if _bot != null:
		_bot.tick(delta, Net.match_state)
	if not is_instance_valid(_local) or not _local.alive:
		return
	var command := _local.sample_command()
	if _bot != null and _local.input_enabled:
		_bot.drive(command, _local, _players.get(1 - _slot), _target)
	if _fight != null and _local.input_enabled and is_instance_valid(_players.get(1 - _slot)):
		_fight.drive(command, _local, _players.get(1 - _slot), delta)
	_local.step(command, delta)
	Net.send_state(_local.get_net_state())


func _process(delta: float) -> void:
	if is_instance_valid(_local):
		var hud_state := _local.get_hud_state()
		hud_state["mag"] = _local.carbine.magazine_size()
		_hud.call(&"set_primary", Settings.primary)
		_hud.call(&"set_weapon", _local.weapon)
		_hud.call(&"set_scoped", _local.weapon == Tuning.Weapon.SNIPER and _local.carbine.ads)
		_hud.set_player_state(hud_state)
		_update_wind(delta)
		_update_crosshair()
	if _phase == "playing":
		for slot: int in _movement:
			_hear_arms(slot)
			_movement[slot].update(_players[slot], delta)


# The crosshair gap is the true spread, as a share of half the screen height.
func _update_crosshair() -> void:
	var half := tan(deg_to_rad(_local.camera.fov) * 0.5)
	_hud.call(&"set_spread", tan(_local.carbine.spread(_local)) / half)


# Air streams out of the point the player boosts toward. Flying backward it streams into the point behind.
func _update_wind(delta: float) -> void:
	var travel := _local.velocity
	var speed := travel.length()
	var strength := 0.0
	if _local.alive and _local.rig == Player.Rig.JETPACK and _local.jetpack.boosting:
		strength = clampf(inverse_lerp(Tuning.FLIGHT_SPEED, Tuning.BOOST_SPEED, speed), 0.0, 1.0)
	var focus := Vector2.INF # keeps the last one while the wind fades
	var flow := 1.0
	if speed > 0.5:
		var camera := _local.camera
		var local := camera.global_basis.inverse() * travel / speed
		if local.z > 0.0:
			flow = -1.0
			local = -local
		var depth := maxf(-local.z, 0.05)
		var half := tan(deg_to_rad(camera.fov) * 0.5)
		var view := get_viewport().get_visible_rect().size
		focus = Vector2(0.5 + local.x / (depth * half * 2.0) * view.y / view.x, 0.5 - local.y / (depth * half * 2.0))
	_wind.set_wind(strength, focus, delta, flow)


func _unhandled_key_input(event: InputEvent) -> void:
	if not _picks_rig() or _pause.is_paused() or not event is InputEventKey:
		return
	if not event.pressed or event.echo:
		return
	var key: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
	if key in [KEY_F1, KEY_F2]:
		var rig := Player.Rig.JETPACK if key == KEY_F1 else Player.Rig.CLIMBER
		if rig == Settings.rig:
			Net.request_rig(rig)
		else:
			Settings.rig = rig
			if not _use_bot:
				Settings.save()
		get_viewport().set_input_as_handled()


func _picks_rig() -> bool:
	return practising or _target != null


func _on_rig_changed() -> void:
	if _picks_rig():
		Net.request_rig(Settings.rig)


func _on_match_state(state: Dictionary) -> void:
	var previous := _phase
	_phase = state.phase
	var match_id := int(state.match_id)
	if match_id != _match_id or (previous != _phase and _phase in ["countdown", "waiting"]):
		_reset_feedback()
	_match_id = match_id
	if previous != _phase:
		_opponent_left = _phase == "waiting"
	var hud_state := state.duplicate()
	hud_state["opponent_left"] = _opponent_left
	_hud.set_match_state(hud_state, _slot)
	var other := 1 - _slot
	if not state.present[other] and _players.has(other):
		_movement[other].reset()
		_movement.erase(other)
		_marks.forget(other)
		_players[other].set_alive(false)
		_players[other].queue_free()
		_players.erase(other)
	if state.practice and _target == null:
		_target = PracticeTarget.new()
		add_child(_target)
		_target.global_transform = _arena.get_target_transform()
		_hud.show_banner("1 Jetpack   2 Climber", 3.0)
	MenuStyle.lock(_pause.rig_row, not _picks_rig())
	if previous != _phase:
		if _phase == "countdown":
			_pause.set_paused(false)
			var rig: int = state.rigs[_slot]
			_hud.show_banner("Jetpack" if rig == Player.Rig.JETPACK else "Climber", maxf(0.2, state.time_left))
		elif _phase == "ended":
			if _fight != null:
				Net.vote_rematch()
			_reset_movement()
			_pause.set_paused(false)
	_update_input()


func _on_spawn(slot: int, xform: Transform3D, rig: int, life_id: int) -> void:
	var player: Player = _players.get(slot)
	if player == null:
		player = PLAYER.instantiate() as Player
		player.is_local = slot == _slot
		add_child(player)
		_players[slot] = player
		var move := MoveAudio.new()
		move.name = &"MoveAudio"
		move.is_local = player.is_local
		player.add_child(move)
		_movement[slot] = move
		if player.is_local:
			_local = player
			player.carbine.effects = _effects
			player.carbine.audio = _audio
			player.carbine.shot.connect(Net.send_fire)
			player.reload_started.connect(func() -> void: Net.send_reload(player.carbine.weapon))
	player.respawn(xform, rig, Net.spawn_primary(slot))
	_movement[slot].reset()
	if slot == _slot:
		_hit_audio.stop()
		_marks.clear()
		_hud.set_health(150)
		_update_input()
		if _bot != null:
			_bot.on_spawn(player, life_id)
		if _fight != null:
			_fight.reset(rig)
		if not _warmed:
			_warm_up()
		# The local server deals by slot: practice asks for the chosen rig, and the bot gets the other.
		if practising and (not _rig_asked or rig != Settings.rig):
			_rig_asked = true
			Net.request_rig(Settings.rig)


# Once per match, in the spawn frame and before control, so nothing compiles in the middle of a fight.
func _warm_up() -> void:
	if not WarmUp.enabled or DisplayServer.get_name() == "headless":
		return
	_warmed = true
	var warm := WarmUp.new()
	add_child(warm)
	warm.run(_arena, _effects, _hit_fx, _marks, _local, _target, _wind)


func _on_remote_state(slot: int, state: Dictionary) -> void:
	if _players.has(slot):
		_players[slot].apply_net_state(state)
		if _phase == "playing":
			_movement[slot].observe_remote_transfer(_players[slot])
		if _bot != null:
			_bot.on_remote(state.pos)


func _on_shot(slot: int, origin: Vector3, end: Vector3, hit: bool, _head: bool, _weapon := 0, fatal := false) -> void:
	if hit:
		var now := Time.get_ticks_msec()
		var killed := fatal or now - _killed_ms < KILL_WINDOW_MS
		_killed_ms = -10000
		_hit_fx.hit(end, origin.direction_to(end), _head, killed)
		_last_hit = {"at": end, "way": origin.direction_to(end), "head": _head, "ms": now, "killed": killed}
	# The local rifle already showed its own shots. A late second line from the old eye position looks like a ricochet.
	if slot != 1 - _slot:
		return
	var direction := origin.direction_to(end)
	_audio.fire_remote(origin, _weapon)
	# Start at the opponent's rifle, not between their eyes.
	var muzzle := Transform3D(Basis.looking_at(direction), origin + direction * 0.6 + Vector3.DOWN * 0.15)
	var shooter: Player = _players.get(slot)
	if is_instance_valid(shooter) and shooter.figure != null and is_instance_valid(shooter.figure.get(&"_gun")):
		muzzle = (shooter.figure.get(&"_gun") as Node3D).global_transform.translated_local(RifleView.MUZZLE)
	_effects.fire_muzzle(muzzle)
	if origin.distance_to(end) > 1.0:
		_effects.bullet(muzzle.origin, end)
	if hit:
		return
	var ray := PhysicsRayQueryParameters3D.create(end - direction * 0.2, end + direction * 0.2, Tuning.LEVEL_MASK)
	var wall := get_world_3d().direct_space_state.intersect_ray(ray)
	if not wall.is_empty():
		_effects.impact(wall["position"], wall["normal"])
		if origin.distance_to(wall["position"]) < 1.2:
			_effects.surface_blast(wall["position"], wall["normal"])
		_audio.impact(wall["position"])


func _on_health(slot: int, hp: int) -> void:
	# Full health only comes with a new life.
	if hp >= Duel.MAX_HEALTH:
		_marks.forget(slot)
	if slot == _slot:
		_hud.set_health(hp)
		if _fight != null:
			_fight.on_health(hp)
	elif slot == 2 and _target != null:
		_target.set_health(hp)


## A claw or its arm was struck: the shooter sees it in its own colour, and no health is lost.
func _on_claw_hit(_victim: int, shooter: int, amount: int, _total: int, _broken: bool, at: Vector3) -> void:
	if shooter != _slot:
		return
	_marks.hit(at, amount, false, -1, false, true)
	_hit_audio.hit()

func _on_hit(victim: int, killed: bool, head: bool) -> void:
	var body: Node3D = _target if victim == Duel.TARGET_SLOT else _players.get(victim)
	var at := Vector3.INF
	if is_instance_valid(body):
		at = body.global_position + Vector3.UP * BODY_MIDDLE
	var weapon: int = _local.carbine.weapon if is_instance_valid(_local) else Duel.Weapon.RIFLE
	_marks.hit(at, Duel.damage_of(head, weapon), killed, victim, head)
	var headshot := head and _hit_audio.has_method(&"headshot")
	if headshot:
		_hit_audio.call(&"headshot")
	if killed:
		_hit_audio.eliminated()
		if victim == 2 and is_instance_valid(_target):
			_hit_fx.elimination(_target.global_position + Vector3.UP)
	elif not headshot:
		_hit_audio.hit()
	if _bot != null:
		_bot.on_hit(victim)


func _on_damage(from: Vector3, amount: int, head: bool) -> void:
	if is_instance_valid(_local):
		var offset := from - _local.camera.global_position
		var heading := _local.global_basis.inverse() * offset
		var angle := atan2(heading.x, -heading.z)
		# The server sends elimination before the fatal damage event.
		_hit_audio.hurt(angle)
		if _local.alive:
			_marks.hurt(angle, amount)
			_local.carbine.flinch(head)
	if _bot != null:
		_bot.on_damage()


func _on_elimination(victim: int, _killer: int) -> void:
	if _players.has(victim):
		var recent := Time.get_ticks_msec() - int(_last_hit.ms) < KILL_WINDOW_MS
		if recent and _last_hit.head:
			if not _last_hit.killed:
				_hit_fx.hit(_last_hit.at, _last_hit.way, true, true)
		else:
			_hit_fx.elimination(_players[victim].global_position + Vector3.UP)
			if not recent:
				_killed_ms = Time.get_ticks_msec()
		_players[victim].set_alive(false)
		if _movement.has(victim):
			_movement[victim].update(_players[victim], 0.001)
	if victim == _slot:
		_hit_audio.stop()
		_marks.clear()
		_hud.show_banner("Eliminated", 1.5)
	if _bot != null:
		_bot.on_elimination()
	_update_input()


func _reset_feedback() -> void:
	_hit_audio.stop()
	_hit_fx.clear()
	_marks.clear()
	_marks.forget()
	_reset_movement()


func _reset_movement() -> void:
	for move: MoveAudio in _movement.values():
		move.reset()


func _on_leave(_reason: String) -> void:
	_reset_feedback()


func _on_ammo(ammo: int, weapon := 0) -> void:
	if is_instance_valid(_local):
		_local.carbine.set_weapon_ammo(weapon, ammo)
		_hud.call(&"set_weapon_ammo", weapon, ammo)


func _update_input() -> void:
	var active := (_phase == "playing" and is_instance_valid(_local)
		and _local.alive and not _pause.is_paused())
	if is_instance_valid(_local):
		_local.input_enabled = active
	if not _use_bot:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if active else Input.MOUSE_MODE_VISIBLE
	_invite.visible = not _invite_edit.text.is_empty() and (_phase == "waiting" or _pause.is_paused())


func show_session_status(status: String) -> void:
	if status != "Connected" and (_phase == "waiting" or "disconnected" in status.to_lower()):
		_hud.show_banner(status, 4.0)


func set_invite(url: String) -> void:
	_invite_edit.text = url
	_update_input()


func _make_invite(overlay: CanvasLayer) -> void:
	_invite = HBoxContainer.new()
	overlay.add_child(_invite)
	_invite.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_invite.offset_left = -260
	_invite.offset_right = 260
	_invite.offset_top = -68
	_invite.offset_bottom = -24
	_invite_edit = LineEdit.new()
	_invite_edit.editable = false
	_invite_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_invite.add_child(_invite_edit)
	var copy := Button.new()
	copy.text = "Copy"
	copy.pressed.connect(func() -> void: DisplayServer.clipboard_set(_invite_edit.text))
	_invite.add_child(copy)


# The climber's arms publish their timing; every change is a sound.
func _hear_arms(slot: int) -> void:
	var player := _players[slot]
	# Where the arms are drawn they say exactly where and when a claw lands.
	var arms := player.get_node_or_null(^"ClimberArms")
	if arms != null and arms.has_signal(&"claw_planted") and _claws_wired.get(slot) != arms:
		_claws_wired[slot] = arms
		arms.connect(&"claw_planted", func(point: Vector3, _normal: Vector3, speed: float) -> void:
			if _movement.has(slot):
				_movement[slot].claw_strike(point, speed, _surface))
	var now := Vector2i(player.arm_phase, player.pull_count)
	var before: Vector2i = _arm_seen.get(slot, now)
	_arm_seen[slot] = now
	if now == before or not player.alive:
		return
	var move := _movement[slot]
	var speed := player.velocity.length()
	if now.y != before.y and not is_instance_valid(_claws_wired.get(slot)):
		var hold := player.global_position + Vector3.UP * 1.4 - player.wall_n * Tuning.WALL_STANDOFF
		move.claw_strike(hold, maxf(speed, Tuning.CLIMB_SPEED * 0.5), _surface)
	if now.x == before.x:
		return
	var reach := player.global_position.distance_to(player.arm_target)
	match now.x:
		Player.ArmPhase.REACH:
			move.arm_reach(Tuning.TRANSFER_ARM_TIME * clampf(reach / Tuning.TRANSFER_REACH, 0.2, 1.0))
		Player.ArmPhase.BITE:
			if not is_instance_valid(_claws_wired.get(slot)):
				move.claw_strike(player.arm_target, Tuning.TRANSFER_SPEED, _surface)
		Player.ArmPhase.PULL:
			move.transfer_pull(reach / Tuning.TRANSFER_SPEED + 0.1)
		Player.ArmPhase.SETTLE:
			move.transfer_settle(maxf(speed, Tuning.TRANSFER_SPEED * 0.6))
		Player.ArmPhase.NONE:
			if before.x == Player.ArmPhase.REACH:
				move.arm_snap_back()
