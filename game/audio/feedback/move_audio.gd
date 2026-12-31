extends Node3D
## One instance per player. Read the same motion state that drives the visible rig, and take the rigs'
## calls for what the state cannot show: a claw landing, an arm reaching, a booster sliding.

const Player = preload("res://player/player.gd")
const Tuning = preload("res://core/tuning.gd")
const Place = preload("res://audio/place.gd")
const Spatial = preload("res://audio/spatial.gd")
const GunAudio = preload("res://audio/gun_audio.gd")
const Assembly = preload("res://combat/weapons/assembly.gd")
const SOUND := "res://audio/"
const STEP_SPACING := PI / 1.9
const SCRAPE_SPACING := 1.55
const STRIKE_STRIDE := 2.6 # metres of climbing between the claw strikes that nobody reports
const MIN_STEP_SPEED := 0.85
const MIN_CLIMB_SPEED := 0.8
const ATTACK := 0.08
const RELEASE := 0.12
const VOICES := 12 # one-shot voices in turn, so a claw does not cut off a servo
const SERVO_DELAY := 0.07 # the other arm swings just after a claw plants
const REACH_SECONDS := 0.12 # the length of reach.wav, played at pitch 1
const CORNER_TURN := 0.35 # radians between two faces for the body to be turning a corner
const SETTLE_GAP := 0.15 # settles closer together than this are one arrival
const EMPTY_FUEL := 0.05
const FULL_BOOST := 1.8 # seconds of boost that empty the tank
const BURN_DB := -40.0 # the own engine at a middling speed; the loop files are normalized to their peaks
const BURN_REMOTE_DB := -11.0 # somebody else's, before distance thins it
const BURN_REMOTE_SLOW_DB := -5.0 # hovering they are still heard
const OWN_DUCK_DB := 5.0 # off your own engine while somebody else is heard moving
const REMOTE_NEAR := 10.0 # unit_size of every cue from away: its level is its gain at this distance
const BURN_SLOW_DB := -9.0 # added hanging still
const BURN_FAST_DB := 3.0 # added at top speed
const BURN_SLOW_PITCH := 0.75
const BURN_FAST_PITCH := 1.3
const BURN_ATTACK := 0.08
const BURN_RELEASE := 0.15
const BRAKE_SAG := 0.07 # share of its pitch the engine loses under a brake
# Level flight together with a full dive: the most speed the jetpack makes by itself.
const TOP_SPEED_SQUARED := Tuning.FLIGHT_SPEED * Tuning.FLIGHT_SPEED + Tuning.FLIGHT_DESCEND_SPEED * Tuning.FLIGHT_DESCEND_SPEED
const AFTERBURNER_DB := -36.0
const AFTERBURNER_REMOTE_DB := -7.0
const PULL_DB := -41.0
const PULL_REMOTE_DB := -7.0
const BRAKE_DB := -35.0 # the retro-thrust over the burner, which gives it room; only the own player's brake is published
const BRAKE_RISE := 0.3 # seconds of brake over which the strain rises to its pitch
const HANG_NORMAL_Y := -0.7 # a held face pointing this far down is a deck or ceiling overhead
const HANG_CREAK := 2.4 # seconds of hanging without a strike between creaks
const HANG_PITCH := 0.88 # the claws sound lower overhead
const HUM_DB := -34.0 # the powered knife at rest: barely there
const RELOAD_AT: Array[float] = [0.12, 0.56, 0.875] # shares of a reload at which its steps are heard from away
const AIM_EVERY := 0.1 # seconds between fresh looks at where a running loop is heard from
const CABLE_DB := -31.0
const CABLE_REMOTE_DB := -3.0
const DEATH_DB := -5.0
const CLAW_PHASES: Array[String] = ["idle", "flying", "latched", "reeling", "retracting", "broken"]

enum Cue { STEP, JUMP, LAND, THUD, CATCH, SCRAPE, DASH, LEAP, START, IGNITE, CUTOUT, SHIFT, SPUTTER, RECHARGE,
	RELEASE, CORNER, MANTLE, REACH, SNAP_BACK, TRANSFER_HIT, SETTLE, SERVO, CLAW, COUGH,
	SLAP, LOAD, CREAK, HANG_DROP, RELOAD, SWITCH, DRAW, CLAW_FIRE, CLAW_LATCH, CABLE_BREAK, CLAW_MISS,
	COAST, SKID, KICK, CABLE_LET, SPARK, PITON, CABLE_CATCH }
enum Surface { BRICK, CONCRETE, STEEL }

# One file per Cue, under res://audio, without the ending; empty where a set of variations stands in.
const CUE_FILES := ["", "feedback/jump", "feedback/land", "jetpack/thud", "feedback/catch", "feedback/scrape",
	"feedback/dash", "feedback/leap", "feedback/ignite", "feedback/ignite", "jetpack/cutout", "jetpack/shift",
	"jetpack/sputter", "jetpack/recharge", "climber/release", "climber/corner", "climber/mantle",
	"climber/reach", "climber/snap_back", "climber/transfer_hit", "climber/settle", "", "", "jetpack/cough",
	"", "", "climber/hang_creak", "climber/hang_drop", "", "", "",
	"claw/fire", "claw/latch", "claw/break", "claw/miss",
	"jetpack/coast", "jetpack/skid", "jetpack/brake_kick", "claw/release", "claw/spark",
	"jetpack/piton", "claw/cable_catch"]
const STEP_FILES := ["feedback/step_0", "feedback/step_1", "feedback/step_2"]
const SERVO_FILES := ["climber/servo_0", "climber/servo_1", "climber/servo_2"]
const CLAW_FILES := ["climber/claw_brick_0", "climber/claw_brick_1", "climber/claw_brick_2",
	"climber/claw_concrete_0", "climber/claw_concrete_1", "climber/claw_concrete_2",
	"climber/claw_steel_0", "climber/claw_steel_1", "climber/claw_steel_2"]
const HANG_FILES := ["climber/hang_load_0", "climber/hang_load_1", "climber/hang_load_2"]
const LOOP_FILES := ["feedback/hover", "feedback/boost", "climber/pull_loop", "jetpack/brake_loop", "gun/knife_idle",
	"claw/cable_loop", "claw/reel_loop", "claw/winch_loop"]
const DEATH_FILE := "feedback/death" # somebody else going down
const OWN_DEATH_FILE := "feedback/own_death"
const RESPAWN_FILE := "feedback/respawn"
const OWN_DEATH_DB := -14.0
const RESPAWN_DB := -18.0
const RESPAWN_REMOTE_DB := -6.0
# Your own movement lies well under the opponent's: their step at 30 m and their engine at 50 m are louder than yours.
const LOCAL_GAINS := [-34.0, -34.0, -32.0, -29.0, -34.0, -38.0, -33.0, -33.0, -35.0, -33.0, -33.0, -33.0, -34.0,
	-38.0, -37.0, -33.0, -34.0, -38.0, -31.0, -28.0, -36.0, -36.0, -30.0, -32.0,
	-39.0, -31.0, -39.0, -31.0, -39.0, -39.0, -39.0, -31.0, -30.0, -30.0, -34.0,
	-33.0, -32.0, -30.0, -33.0, -37.0, -32.0, -31.0]
const REMOTE_GAINS := [-4.0, -4.0, -8.0, -7.0, -5.0, -11.0, -6.0, -7.0, -7.0, -7.0, -9.0, -7.0, -7.0,
	-12.0, -9.0, -10.0, -7.0, -5.0, -6.0, -6.0, -6.0, -8.0, -5.0, -8.0,
	-4.0, -5.0, -4.0, -5.0, -6.0, -8.0, -8.0, -7.0, -7.0, -6.0, -6.0,
	-7.0, -6.0, -5.0, -7.0, -8.0, -6.0, -6.0]
# How far each cue from away is heard, in metres. CUES.md carries the same table, and bots hear by it.
const RANGES := [55.0, 55.0, 65.0, 80.0, 70.0, 60.0, 90.0, 90.0, 100.0, 100.0, 90.0, 70.0, 70.0, 30.0, 65.0, 65.0,
	65.0, 80.0, 80.0, 100.0, 70.0, 60.0, 90.0, 60.0,
	70.0, 80.0, 60.0, 70.0, 45.0, 35.0, 35.0, 100.0, 100.0, 110.0, 80.0,
	70.0, 80.0, 90.0, 80.0, 70.0, 80.0, 80.0]
const ENGINE_RANGE := 110.0
const PULL_RANGE := 80.0
const CABLE_RANGE := 90.0
const WINCH_DB := -33.0 # the own winch, from nothing wound to full
const SKID_EVERY := 0.55 # seconds between the scrapes of a skid that goes on
const SKID_SPEED := Tuning.GROUND_SPEED * 1.7 # somebody else this fast on their feet is sliding

@export var is_local := true

var _shots: Array[Node] = [] # one-shot voices in turn
var _shot: int
var _streams: Array[AudioStream] = [] # one per Cue; unused for STEP, SERVO and CLAW
var _steps: Array[AudioStream] = []
var _servos: Array[AudioStream] = []
var _claws: Array[AudioStream] = [] # surface * 3 + variation
var _loads: Array[AudioStream] = [] # the body's weight coming onto claws overhead
var _hang_time: float # seconds hung since the last strike or creak
var _hum: Node # the knife's, made when it is first in hand
var _hum_gain: float
var _knife_held: bool # the own player's, drawn and ready
var _burn: Node
var _afterburner: Node
var _pull: Node
var _brake: Node
var _enabled: bool
var _cables: Array = [null, null] # a claw's paying-out loop by side, made at its first reach
var _reels: Array = [null, null]
var _claw_was: Array[String] = ["idle", "idle"]
var _death: Node # the body's collapse, made at the first one
var _respawn: Node
var _down: bool # died, and not yet seen alive again; reset() leaves it, since a spawn resets
var _due: Array[Dictionary] = [] # the opponent's reload steps and draw pieces still to come
var _last_weapon := -1
var _last_reload: bool
var _aim_left: float
var _duck: float # 0 to 1, how far your own engine has stepped back
var _hooked: Array[Object] = [] # jetpack, climber and body whose signals are connected
var _coasting: bool
var _lightness := 1.0 # what missing fuel does to the own engine's note
var _skid_left: float # until the next scrape of a skid
var _winch: Node # made at the first winding
var _tracking: bool
var _alive := true
var _clock: float # seconds of updates since the voices were built
var _last_mode: int
var _last_rig: int
var _last_wall: Vector3
var _last_position: Vector3
var _last_flying: bool
var _last_boost: bool
var _last_fuel := 1.0
var _boost_time: float
var _thrust: float # the flying body's speed as a share of the top speed; eased
var _fall_speed: float
var _landing_cooldown: float
var _bob_side: int
var _step_distance: float
var _scrape_distance: float
var _step_index: int
var _burn_gain: float
var _afterburner_gain: float
var _shift_duck: float # 1 right after a shift, fading while the boosters come back
var _remote_mode := -1
var _remote_wall := Vector3.ZERO
var _wall_travel: float # metres climbed since the last claw strike
var _surface := Surface.CONCRETE # the last surface struck, for the strikes that nobody reports
var _claw: int
var _servo: int
var _servo_left: float # seconds until the other arm swings
var _servo_speed: float
var _reach_left: float # seconds until the claws of a reach land
var _reach_pending: bool
var _hit_sounded: bool # the claws of the transfer in progress have struck
var _pull_left: float
var _pull_duration: float
var _pull_time: float
var _pull_gain: float
var _brake_gain: float
var _braking: bool # the jetpack sheds its speed before thrusting a new way; the own player's only
var _brake_time: float # seconds of the brake so far
var _refused := -1 # the jetpack's count of refused starts, as last read; -1 until first read after a reset
var _settle_pending: bool
var _settle_at := -10.0
var _glide_speed: float
var _mantling: bool
var _snap_at := -10.0


func _ready() -> void:
	if DisplayServer.get_name() != "headless" and not OS.has_feature("dedicated_server"):
		_build_voices()


func reset() -> void:
	_tracking = false
	_alive = true
	_remote_mode = -1
	_remote_wall = Vector3.ZERO
	_landing_cooldown = 0.0
	_fall_speed = 0.0
	_bob_side = 0
	_step_distance = 0.0
	_scrape_distance = 0.0
	_last_fuel = 1.0
	_refused = -1
	_thrust = 0.0
	_last_weapon = -1
	_last_reload = false
	_due.clear()
	_claw_was = ["idle", "idle"]
	_cancel()
	if not _enabled:
		return
	for voice: Node in _shots:
		voice.stop()
	for voice: Node in [_burn, _afterburner, _pull, _brake]:
		voice.stop()
	_burn_gain = 0.0
	_afterburner_gain = 0.0
	_pull_gain = 0.0
	_brake_gain = 0.0
	_braking = false
	_knife_held = false
	_hum_gain = 0.0
	for voice: Variant in _cables + _reels:
		if voice != null:
			voice.stop()
	# The collapse is left to ring: a match can be reset while it sounds.
	if _winch != null:
		_winch.stop()
	_skid_left = 0.0
	if _respawn != null:
		_respawn.stop()
	if _hum != null:
		_hum.stop()


func update(player: Player, delta: float) -> void:
	if not _enabled or delta <= 0.0:
		return
	global_position = player.global_position + Vector3.UP * 0.35
	_clock += delta
	_countdown(delta)
	if not player.alive:
		if _tracking and _last_flying:
			_cue(Cue.CUTOUT, 0.6)
		if _tracking:
			_down = true
			_collapse()
		_tracking = false
		_alive = false
		_cancel()
		_due.clear()
		_last_weapon = -1
		_claw_reach(player, true)
		if _winch != null:
			_winch.stop()
		_braking = false
		_knife_held = false
		_drive_loops(false, false, delta)
		return
	_alive = true
	_hook(player)
	if _down:
		_down = false
		_rise()
	_wind_winch(player)

	var flying := player.rig == Player.Rig.JETPACK and player.mode == Player.Mode.FLY
	# A coasting jetpack flies with its engine cut: silent, after the clack of the cut.
	var coasting: bool = flying and _published(player.jetpack, &"coasting", false) == true
	if coasting and not _coasting:
		coast_cut()
	_coasting = coasting
	flying = flying and not coasting
	var boosting := flying and _is_boosting(player)
	var travel := player.global_position - _last_position
	if not _tracking or player.rig != _last_rig or travel.length_squared() > 12.25:
		_tracking = true
		_fall_speed = 0.0
		_landing_cooldown = 0.0
		_bob_side = 0
		_step_distance = 0.0
		_scrape_distance = 0.0
		_last_fuel = player.jetpack.fuel
		_cancel()
	else:
		_landing_cooldown = maxf(0.0, _landing_cooldown - delta)
		_observe(player, travel, flying, boosting, delta)
	_last_mode = player.mode
	_last_rig = player.rig
	_last_wall = player.wall_n
	_last_position = player.global_position
	_last_flying = flying
	_last_boost = boosting
	_last_fuel = player.jetpack.fuel
	_fall_speed = maxf(0.0, -player.velocity.y) if player.mode != Player.Mode.GROUND else 0.0
	_boost_time = _boost_time + delta if boosting else 0.0

	# The engine works as hard as the body moves; eased, so that it does not flutter.
	var thrust := 0.0
	if flying:
		thrust = minf(player.velocity.length() / sqrt(TOP_SPEED_SQUARED), 1.0)
	var rate := 6.0 if thrust > _thrust else 4.0
	_thrust = lerpf(_thrust, thrust, 1.0 - exp(-rate * delta))
	# The brake is jetpack.gd's own: it is not read from the motion, which glides apart from it.
	_braking = flying and player.is_local and _published(player.jetpack, &"braking", false) == true
	_knife_held = is_local and player.carbine.weapon == Tuning.Weapon.KNIFE and not player.carbine.is_switching()
	_lightness = player.jetpack.lightness() if is_local and player.jetpack.has_method(&"lightness") else 1.0
	_drive_loops(flying, boosting, delta)
	_claw_reach(player, false)
	if not is_local:
		_hear_hands(player, delta)


# Somebody else's weapon: the match only voices their shots, so the reload and the draw are read off the body.
func _hear_hands(player: Player, delta: float) -> void:
	var weapon: int = player.weapon
	var reloading := (int(player.get_net_state()["flags"]) & Player.FLAG_RELOAD) != 0
	if _last_weapon >= 0 and weapon != _last_weapon and weapon >= 0 and weapon < GunAudio.SWITCHES.size():
		_due.clear()
		_start(GunAudio.SWITCHES[weapon], Cue.SWITCH, 0.0, 1.0, Vector3.INF)
		var moments: Array = Assembly.SOUNDS[weapon]
		for index in range(moments.size()):
			_due.append({"left": Assembly.seconds(weapon, moments[index][1]), "kind": Cue.DRAW,
				"stream": GunAudio.DRAWS[weapon][index]})
	if reloading and not _last_reload and weapon != Tuning.Weapon.KNIFE:
		var steps: Array = [GunAudio.RELOAD, GunAudio.SNIPER_RELOAD, GunAudio.PISTOL_RELOAD][weapon]
		var seconds := float(Tuning.WEAPONS[weapon].reload)
		for index in range(3 if weapon != Tuning.Weapon.SNIPER else 2):
			var share := RELOAD_AT[index] if weapon != Tuning.Weapon.SNIPER else RELOAD_AT[index * 2] - 0.06
			_due.append({"left": seconds * share, "kind": Cue.RELOAD, "stream": steps[index]})
	elif _last_reload and not reloading:
		_due = _due.filter(func(entry: Dictionary) -> bool: return entry.kind != Cue.RELOAD)
	_last_weapon = weapon
	_last_reload = reloading
	for entry: Dictionary in _due.duplicate():
		entry.left -= delta
		if entry.left <= 0.0:
			_due.erase(entry)
			_start(entry.stream, entry.kind, 0.0, 1.0, Vector3.INF)


## The movement techniques. The jetpack, the climber and the body announce them (see _hook); these play them.
func coast_cut() -> void:
	_technique(Cue.COAST)


func skid(speed: float = Tuning.FLIGHT_SPEED) -> void:
	_skid_left = SKID_EVERY
	_technique(Cue.SKID, clampf(speed / Tuning.FLIGHT_SPEED, 0.3, 1.0))


func brake_kick(pressure := 1.0) -> void:
	_technique(Cue.KICK, clampf(pressure, 0.3, 1.0))


func cable_release(load := 1.0) -> void:
	_technique(Cue.CABLE_LET, clampf(load, 0.3, 1.0))


func guard_spark(at: Vector3 = Vector3.INF) -> void:
	_technique(Cue.SPARK, 1.0, at)


func _technique(kind: Cue, strength := 1.0, at := Vector3.INF) -> void:
	if _enabled and _alive:
		_cue(kind, strength, at)


# Signals of the movement library, which fire on the own machine only.
func _hook(player: Player) -> void:
	for source: Variant in [player.jetpack, player.wall_climber, player]:
		if source == null or source in _hooked:
			continue
		_hooked.append(source)
		var calls := {
			&"steam_kicked": brake_kick,
			&"late_burned": brake_kick,
			&"skidded": skid,
			&"slammed": func(_gained: float) -> void: _technique(Cue.KICK),
			&"shot_pushed": func(_speed: float) -> void: _technique(Cue.KICK, 0.2),
			&"piton_struck": func(point: Vector3, _normal: Vector3) -> void: _technique(Cue.PITON, 1.0, point),
			&"piton_left": func(kicked: bool) -> void: _technique(Cue.KICK if kicked else Cue.RELEASE, 0.7),
			&"plant_jumped": func(_speed: float) -> void: _technique(Cue.LEAP),
			&"winch_released": cable_release,
			&"cable_caught": func(_speed: float) -> void: _technique(Cue.CABLE_CATCH),
			&"vaulted": func() -> void: _technique(Cue.DASH),
			&"corner_whipped": func() -> void: _technique(Cue.DASH),
			&"claw_guarded": _arm_struck.bind(player),
		}
		for name: StringName in calls:
			if source.has_signal(name):
				source.connect(name, calls[name])


# A shot on a claw or an arm. player.gd has just rung it with the knife's sound, unless the own blade did it.
func _arm_struck(at: Vector3, mine: bool, _amount: int, _total: int, _broken: bool, player: Player) -> void:
	var guns: Node = player.carbine.audio
	if guns == null or not guns.has_method(&"claw_clang"):
		return
	if mine or player.weapon != Tuning.Weapon.KNIFE:
		guns.claw_clang(at)


# The winch groans for as long as it is wound, higher the further.
func _wind_winch(player: Player) -> void:
	var load := 0.0
	if is_local and player.rig == Player.Rig.CLIMBER and player.wall_climber.has_method(&"winch_load"):
		load = player.wall_climber.winch_load()
	if load <= 0.01:
		if _winch != null and _winch.playing:
			_winch.stop()
		return
	if _winch == null:
		_winch = _voice(loop_stream(LOOP_FILES[7]), 4.0, 10.0)
	_winch.volume_db = WINCH_DB + lerpf(-8.0, 2.0, load)
	_winch.pitch_scale = lerpf(0.7, 1.45, load)
	if not _winch.playing:
		_winch.play()


# Feet sliding on after a fast landing: the jetpack says so for the own body; another's speed does.
func _sliding(player: Player) -> bool:
	if player.rig != Player.Rig.JETPACK or player.mode != Player.Mode.GROUND:
		return false
	if player.is_local:
		return _published(player.jetpack, &"skidding", false) == true
	return Vector2(player.velocity.x, player.velocity.z).length() > SKID_SPEED


func _collapse() -> void:
	if _death == null:
		_death = _voice(load(SOUND + (OWN_DEATH_FILE if is_local else DEATH_FILE) + ".wav"), REMOTE_NEAR, 100.0)
	_death.volume_db = OWN_DEATH_DB if is_local else DEATH_DB
	_aim(_death, global_position)
	_death.play()


# A new life after a death: the frame locks up again.
func _rise() -> void:
	if _respawn == null:
		_respawn = _voice(load(SOUND + RESPAWN_FILE + ".wav"), 8.0, 60.0)
	_respawn.volume_db = RESPAWN_DB if is_local else RESPAWN_REMOTE_DB
	_aim(_respawn, global_position)
	_respawn.play()


# What publishes the long reach: claw_phase(side) and claw_tip(side), on the climber or the body.
func _claw_source(player: Player) -> Object:
	for source: Variant in [player.wall_climber, player]:
		if source != null and source.has_method(&"claw_phase") and source.has_method(&"claw_tip"):
			return source
	return null


func _claw_reach(player: Player, over: bool) -> void:
	var source := _claw_source(player)
	if source == null:
		return
	var out := not over and player.rig == Player.Rig.CLIMBER
	for side in range(2):
		var phase := "idle"
		if out:
			var value: Variant = source.call(&"claw_phase", side)
			phase = CLAW_PHASES[clampi(value, 0, CLAW_PHASES.size() - 1)] if value is int else str(value).to_lower()
		var was := _claw_was[side]
		_claw_was[side] = phase
		var tip: Vector3 = source.call(&"claw_tip", side) if phase != "idle" else global_position
		if phase != was:
			match phase:
				"flying":
					_cue(Cue.CLAW_FIRE)
				"latched":
					_cue(Cue.CLAW_LATCH, 1.0, tip)
				"retracting":
					if was == "flying":
						_cue(Cue.CLAW_MISS, 1.0, tip)
				"broken":
					_cue(Cue.CABLE_BREAK, 1.0, tip)
		_cable(_cables, side, 5, phase == "flying", tip)
		_cable(_reels, side, 6, phase == "reeling" or phase == "retracting", tip)


func _cable(voices: Array, side: int, file: int, on: bool, tip: Vector3) -> void:
	var voice: Node = voices[side]
	if not on:
		if voice != null and voice.playing:
			voice.stop()
		return
	if voice == null:
		voice = _voice(loop_stream(LOOP_FILES[file]), REMOTE_NEAR, CABLE_RANGE)
		voices[side] = voice
	voice.volume_db = CABLE_DB if is_local else CABLE_REMOTE_DB
	if not is_local:
		_heard(tip, CABLE_RANGE)
		voice.global_position = tip
		if not voice.playing:
			_aim(voice, tip)
	if not voice.playing:
		voice.play()


func _aim(voice: Node, at: Vector3) -> void:
	if voice is AudioStreamPlayer3D:
		Spatial.aim(voice, at)


func _is_boosting(player: Player) -> bool:
	if player.is_local:
		return player.jetpack.boosting
	return (int(player.get_net_state()["flags"]) & Player.FLAG_BOOST) != 0


func _observe(player: Player, travel: Vector3, flying: bool, boosting: bool, delta: float) -> void:
	var mode := player.mode
	if flying:
		if boosting and not _last_boost:
			# Another's kick shows only as the boost flag: it is heard as the kick.
			if is_local:
				_cue(Cue.IGNITE)
			else:
				_start(_streams[Cue.KICK], Cue.IGNITE, 0.0, 1.0, Vector3.INF)
		elif _last_mode != Player.Mode.FLY:
			_cue(Cue.START)
	elif _last_flying:
		_cue(Cue.CUTOUT, 1.0 if _last_boost else 0.7)
	_fuel(player, boosting)

	if mode == Player.Mode.GROUND:
		if _sliding(player):
			_skid_left -= delta
			if _skid_left <= 0.0:
				skid(Vector2(player.velocity.x, player.velocity.z).length())
		elif _last_mode == Player.Mode.GROUND:
			_skid_left = 0.0
			_steps_on_ground(player, travel)
		elif _fall_speed >= 3.0 and _landing_cooldown <= 0.0:
			_land(player)
	else:
		_step_distance = 0.0
		_bob_side = 0
	if not flying and mode == Player.Mode.AIR and _last_mode == Player.Mode.GROUND and player.velocity.y > 1.0:
		_cue(Cue.JUMP)
	if player.rig == Player.Rig.CLIMBER:
		_observe_climber(player, delta)


func _land(player: Player) -> void:
	if player.rig == Player.Rig.JETPACK:
		# The hydraulics take the fall: the faster it was, the lower and heavier.
		var weight := clampf(inverse_lerp(3.0, 16.0, _fall_speed), 0.0, 1.0)
		_start(_streams[Cue.THUD], Cue.THUD, lerpf(-14.0, 0.0, weight), lerpf(1.18, 0.92, weight), Vector3.INF)
	else:
		_cue(Cue.LAND, clampf(inverse_lerp(3.0, 13.0, _fall_speed), 0.0, 1.0))
	_landing_cooldown = 0.1


# The tank only exists on the player's own machine; for the others, a long boost that stops ran it dry.
func _fuel(player: Player, boosting: bool) -> void:
	if player.rig != Player.Rig.JETPACK:
		return
	var dry := player.jetpack.fuel < EMPTY_FUEL if player.is_local else _boost_time >= FULL_BOOST
	if _last_boost and not boosting and dry:
		_cue(Cue.SPUTTER)
	if player.is_local and player.jetpack.fuel >= 1.0 and _last_fuel < 1.0:
		_cue(Cue.RECHARGE)
	if not player.is_local:
		return
	# A press that cannot start the engine in the air for lack of fuel is counted by jetpack.gd.
	# The count may start over with a life, so a first read only takes it in.
	var refused := int(_published(player.jetpack, &"refused", 0))
	if _refused >= 0 and refused > _refused:
		_cue(Cue.COUGH)
	_refused = refused


# What jetpack.gd publishes, or `fallback` on a jetpack that does not have it yet.
func _published(jetpack: Node, what: StringName, fallback: Variant) -> Variant:
	var value: Variant = jetpack.get(what)
	return fallback if value == null else value


func _steps_on_ground(player: Player, travel: Vector3) -> void:
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	if speed < MIN_STEP_SPEED:
		_bob_side = 0
		_step_distance = 0.0
		return
	if player.is_local:
		# Each zero crossing of the side sway is a trough of the vertical bob.
		var bob := player.camera.bob.x
		var side := int(signf(bob))
		if side == 0:
			return
		if _bob_side != 0 and side != _bob_side:
			_step()
		_bob_side = side
	else:
		_step_distance += Vector2(travel.x, travel.z).length()
		if _step_distance >= STEP_SPACING:
			_step_distance = fmod(_step_distance, STEP_SPACING)
			_step()


func _step() -> void:
	var stream := _steps[_step_index]
	_step_index = (_step_index + 1) % _steps.size()
	_start(stream, Cue.STEP, 0.0, 1.0, Vector3.INF)


# The claws: catch a wall, scrape along it, turn corners, climb onto a roof, and let go.
func _observe_climber(player: Player, delta: float) -> void:
	var mode := player.mode
	if mode == Player.Mode.WALL:
		_on_wall(player, delta)
		return
	var mantling := _mantling
	_mantling = false
	if _last_mode == Player.Mode.WALL:
		_cue(Cue.HANG_DROP if _hanging(_last_wall) and mode == Player.Mode.AIR else Cue.RELEASE)
		if mode == Player.Mode.GROUND and not mantling:
			_settle(0.5 * Tuning.TRANSFER_SPEED) # stepped off the top of a wall
	if mode == Player.Mode.TRANSFER:
		# The ordered snapshots report a remote transfer; per-frame, the own player's.
		if is_local and _last_mode != Player.Mode.TRANSFER:
			_transfer_started(player, _last_wall if _last_mode == Player.Mode.WALL else Vector3.ZERO)
	elif _last_mode == Player.Mode.TRANSFER:
		_transfer_ended()


func _hanging(wall: Vector3) -> bool:
	return wall.y < HANG_NORMAL_Y


func _on_wall(player: Player, delta: float) -> void:
	var wall := player.wall_n
	var hung := _hanging(wall)
	# The weight comes onto the claws: caught, reached or climbed round from a wall.
	if hung and not (_last_mode == Player.Mode.WALL and _hanging(_last_wall)):
		_hang_time = 0.0
		_start(_loads[_claw], Cue.LOAD, 0.0, 1.0, Vector3.INF)
	elif hung:
		_hang_time += delta
		if _hang_time >= HANG_CREAK:
			_hang_time = 0.0
			_cue(Cue.CREAK)
	var speed := player.velocity.length()
	if _last_mode != Player.Mode.WALL or _last_wall.is_zero_approx():
		_wall_travel = 0.0
		_mantling = false
		_glide_speed = 0.0
		_pull_left = 0.0
		if _last_mode == Player.Mode.TRANSFER:
			_arrived()
		else:
			_scrape_distance = 0.0
			_cue(Cue.CATCH)
		return
	if _settle_pending:
		_glide_speed = maxf(_glide_speed, speed)
		if speed < 0.6:
			_settle_pending = false
			_settle(_glide_speed)
	if wall.is_zero_approx():
		return
	if not _last_wall.is_zero_approx() and wall.angle_to(_last_wall) > CORNER_TURN:
		_cue(Cue.CORNER)
		_wall_travel = 0.0
	if player.velocity.dot(-wall) > 1.0 and not _mantling and not hung:
		_mantling = true # the body moves into the wall: it is climbing onto the roof
		_cue(Cue.MANTLE)
	var slide := player.velocity.slide(wall.normalized()).length()
	_scrape_distance += slide * delta if slide > 0.65 else 0.0
	if _scrape_distance >= SCRAPE_SPACING:
		_scrape_distance = fmod(_scrape_distance, SCRAPE_SPACING)
		_cue(Cue.SCRAPE, clampf(slide / Tuning.CLIMB_SPEED, 0.0, 1.0))
	if slide > MIN_CLIMB_SPEED:
		_wall_travel += slide * delta
		if _wall_travel >= STRIKE_STRIDE:
			_strike(player.global_position + Vector3.UP * 0.9 - wall * Tuning.WALL_STANDOFF, slide,
				clampf(slide / Tuning.CLIMB_SPEED, 0.0, 1.0), _surface)


# After a transfer: the claws' impact if nothing has reported it, then the body settling into its hold.
func _arrived() -> void:
	if _reach_pending:
		_reach_hit(Vector3.INF)
	if _hit_sounded:
		_settle_pending = true
	else:
		_scrape_distance = 0.0
		_settle_pending = false
		_cue(Cue.CATCH)
	_hit_sounded = false


# The arms may already be reaching for this transfer: their calls keep their own state.
func _transfer_started(player: Player, wall: Vector3) -> void:
	_cue(Cue.DASH if _is_dash(player.velocity, wall, 1.0) else Cue.LEAP)


func _transfer_ended() -> void:
	if _reach_pending:
		_snap_back() # the arms found nothing
	_pull_left = 0.0
	_hit_sounded = false


func observe_remote_transfer(player: Player) -> void:
	if not _enabled or is_local or not player.alive or player.rig != Player.Rig.CLIMBER:
		return
	# Read the ordered snapshots before a later packet can replace the mode.
	var mode := player.mode
	var wall := _remote_wall if _remote_mode == Player.Mode.WALL else Vector3.ZERO
	global_position = player.global_position + Vector3.UP * 0.35
	if mode == Player.Mode.TRANSFER and _remote_mode >= 0 and _remote_mode != Player.Mode.TRANSFER:
		_transfer_started(player, wall)
	elif mode == Player.Mode.AIR and not wall.is_zero_approx():
		# A transfer can start and finish between snapshots. Ordinary drops lack
		# the dash's tangent speed or the leap's outward impulse.
		if _is_dash(player.velocity, wall, 2.2):
			_cue(Cue.DASH)
		elif player.velocity.dot(wall.normalized()) >= Tuning.WALL_LAUNCH_SPEED * 0.78:
			_cue(Cue.LEAP)
	_remote_mode = mode
	_remote_wall = player.wall_n


func _is_dash(velocity: Vector3, wall: Vector3, vertical_limit: float) -> bool:
	if wall.is_zero_approx() or absf(velocity.y) >= vertical_limit:
		return false
	var normal := wall.normalized()
	var outward := velocity.dot(normal)
	return velocity.slide(normal).length() > Tuning.WALL_DASH_SPEED * 0.86 \
		and outward >= -0.15 and outward <= Tuning.WALL_DASH_OUTWARD_SPEED * 1.25


## A claw struck the wall at `point`, moving at `speed` m/s: 0 brick, 1 concrete, 2 steel.
## A slow strike is quieter and lower. Without voices, as on a server, this does nothing.
func claw_strike(point: Vector3, speed: float, surface: int) -> void:
	if not _enabled or not _alive:
		return
	var strength := clampf(speed / Tuning.CLIMB_SPEED, 0.0, 1.0)
	if _reach_pending or (_last_mode == Player.Mode.TRANSFER and speed >= Tuning.TRANSFER_SPEED * 0.6):
		# The claws of a reach found the wall: the whole arm lands with them.
		_reach_hit(point)
		strength = 1.0
	_strike(point, speed, strength, surface)


## The arms shoot out for `duration` seconds. Their impact follows at its end unless a strike reports it.
func arm_reach(duration: float) -> void:
	if not _enabled or not _alive:
		return
	_reach_pending = duration > 0.0
	_reach_left = duration
	# The zip is 0.12 s long; a longer or shorter reach plays it lower or higher.
	_start(_streams[Cue.REACH], Cue.REACH, 0.0, clampf(REACH_SECONDS / maxf(duration, 0.02), 0.7, 1.6), Vector3.INF)
	if duration <= 0.0:
		_reach_hit(Vector3.INF)


## The arms found nothing and whip back.
func arm_snap_back() -> void:
	if not _enabled or not _alive:
		return
	_snap_back()


## The motors haul the body in for `duration` seconds: a groan that rises until then.
func transfer_pull(duration: float) -> void:
	if not _enabled or not _alive:
		return
	_pull_duration = maxf(duration, 0.05)
	_pull_left = _pull_duration
	_pull_time = 0.0


## The body came to rest on its new hold, arriving at `speed` m/s.
func transfer_settle(speed: float) -> void:
	if not _enabled or not _alive:
		return
	_pull_left = 0.0
	_settle_pending = false
	_settle(speed)


## The boosters cut out, slide along the track, lock and fire again.
func booster_shift() -> void:
	if not _enabled or not _alive:
		return
	_shift_duck = 1.0
	_cue(Cue.SHIFT)


func _strike(at: Vector3, speed: float, strength: float, surface: int) -> void:
	_surface = clampi(surface, Surface.BRICK, Surface.STEEL)
	_wall_travel = 0.0
	_servo_left = SERVO_DELAY
	_servo_speed = speed
	_claw = (_claw + 1) % 3
	var hung := _last_mode == Player.Mode.WALL and _hanging(_last_wall)
	var pitch := lerpf(0.88, 1.0, strength) * randf_range(0.97, 1.03)
	_start(_claws[_surface * 3 + _claw], Cue.CLAW, lerpf(-14.0, 0.0, strength), pitch * (HANG_PITCH if hung else 1.0), at)
	if hung:
		_hang_time = 0.0
		_start(_loads[_claw], Cue.LOAD, lerpf(-10.0, 0.0, strength), pitch, at)
	if not Place.current.is_empty():
		_start(Place.SOUNDS[Place.current][&"slap"], Cue.SLAP, lerpf(-12.0, 0.0, strength), 1.0, at)


# The settle is armed by the arrival itself, in _arrived: the claws hit while the body is still on its way.
func _reach_hit(at: Vector3) -> void:
	_reach_pending = false
	_hit_sounded = true
	_cue(Cue.TRANSFER_HIT, 1.0, at)


func _snap_back() -> void:
	_reach_pending = false
	_pull_left = 0.0
	if _clock - _snap_at >= 0.2:
		_snap_at = _clock
		_cue(Cue.SNAP_BACK)


func _settle(speed: float) -> void:
	if _clock - _settle_at < SETTLE_GAP:
		return
	_settle_at = _clock
	var strength := clampf(speed / Tuning.TRANSFER_SPEED, 0.3, 1.0)
	_start(_streams[Cue.SETTLE], Cue.SETTLE, lerpf(-10.0, 0.0, strength), lerpf(1.1, 0.95, strength), Vector3.INF)


# What waits its turn: the arm after a strike, the claws after a reach, and the burner after a shift.
func _countdown(delta: float) -> void:
	_shift_duck = move_toward(_shift_duck, 0.0, delta / 0.35)
	if _servo_left > 0.0:
		_servo_left -= delta
		if _servo_left <= 0.0:
			var strength := clampf(_servo_speed / Tuning.CLIMB_SPEED, 0.0, 1.0)
			_servo = (_servo + 1) % _servos.size()
			_start(_servos[_servo], Cue.SERVO, lerpf(-14.0, 0.0, strength), lerpf(0.85, 1.0, strength), Vector3.INF)
	if _reach_pending:
		_reach_left -= delta
		if _reach_left <= 0.0:
			_reach_hit(Vector3.INF)


func _cancel() -> void:
	_servo_left = 0.0
	_reach_pending = false
	_reach_left = 0.0
	_hit_sounded = false
	_pull_left = 0.0
	_settle_pending = false
	_wall_travel = 0.0
	_glide_speed = 0.0
	_mantling = false
	_shift_duck = 0.0
	_hang_time = 0.0


func _cue(kind: Cue, strength := 1.0, at := Vector3.INF, quiet := -9.0) -> void:
	strength = clampf(strength, 0.0, 1.0)
	_start(_streams[kind], kind, lerpf(quiet, 0.0, strength), lerpf(1.12, 1.0, strength), at)


func _start(stream: AudioStream, kind: Cue, gain: float, pitch: float, at: Vector3) -> void:
	var voice: Node = _shots[_shot]
	_shot = (_shot + 1) % _shots.size()
	voice.stream = stream
	voice.volume_db = (LOCAL_GAINS[kind] if is_local else REMOTE_GAINS[kind]) + gain
	voice.pitch_scale = pitch
	if not is_local:
		voice.unit_size = REMOTE_NEAR
		voice.max_distance = RANGES[kind]
		_heard(global_position if not at.is_finite() else at, RANGES[kind])
		_aim(voice, global_position if not at.is_finite() else at)
	voice.play()


func _drive_loops(flying: bool, boosting: bool, delta: float) -> void:
	# The engine sounds only while it thrusts, and follows the speed; a shift briefly starves it, and so does a brake.
	var burn := BURN_DB if is_local else BURN_REMOTE_DB
	_duck = move_toward(_duck, 1.0 if is_local and Spatial.ducking() else 0.0, delta / 0.12)
	if not is_local and flying:
		_heard(global_position, ENGINE_RANGE * 0.6)
	_burn_gain = _fade(_burn, _burn_gain, flying, burn + _burn_level(_thrust) - OWN_DUCK_DB * _duck - 10.0 * _shift_duck
		- 4.0 * _brake_gain, delta, BURN_ATTACK, BURN_RELEASE)
	_tune(_burn, lerpf(BURN_SLOW_PITCH, BURN_FAST_PITCH, _thrust) * (1.0 - BRAKE_SAG * _brake_gain) * _lightness)
	var after := AFTERBURNER_DB if is_local else AFTERBURNER_REMOTE_DB
	_afterburner_gain = _fade(_afterburner, _afterburner_gain, boosting, after + lerpf(-4.0, 2.0, _thrust), delta)
	_tune(_afterburner, lerpf(1.0, 1.1, _thrust))
	# The pull rises over its whole run, then lets go.
	var pulling := _pull_left > 0.0
	if pulling:
		_pull_left -= delta
		_pull_time += delta
	_pull_gain = _fade(_pull, _pull_gain, pulling, PULL_DB if is_local else PULL_REMOTE_DB, delta, 0.04, 0.07)
	_tune(_pull, lerpf(0.82, 1.32, clampf(_pull_time / _pull_duration, 0.0, 1.0)))
	# The retro-thrust strains for as long as the brake holds, rising a little as it goes.
	_brake_time = _brake_time + delta if _braking else 0.0
	_brake_gain = _fade(_brake, _brake_gain, _braking, BRAKE_DB, delta, 0.04, 0.08)
	_tune(_brake, lerpf(0.94, 1.1, clampf(_brake_time / BRAKE_RISE, 0.0, 1.0)))
	# The knife hums only in the own hand.
	if _knife_held and _hum == null:
		_hum = _voice(loop_stream(LOOP_FILES[4]), 4.0, 10.0)
	if _hum != null:
		_hum_gain = _fade(_hum, _hum_gain, _knife_held, HUM_DB, delta, 0.15, 0.05)
	if not is_local:
		# The positional loops are world nodes; they follow the body while they play.
		_aim_left -= delta
		for voice: Node in [_burn, _afterburner, _pull]:
			if not voice.playing:
				continue
			if _aim_left <= 0.0:
				_aim(voice, global_position)
			else:
				voice.global_position = global_position
		if _aim_left <= 0.0:
			_aim_left = AIM_EVERY


# What speed adds to the engine's level.
func _burn_level(speed: float) -> float:
	return lerpf(BURN_SLOW_DB if is_local else BURN_REMOTE_SLOW_DB, BURN_FAST_DB, speed)


# Somebody else is heard moving, if the listener is within `far` of it.
func _heard(at: Vector3, far: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or camera.global_position.distance_to(at) < far:
		Spatial.opponent_heard()


func _fade(voice: Node, gain: float, play: bool, volume: float, delta: float, attack := ATTACK, release := RELEASE) -> float:
	gain = move_toward(gain, float(play), delta / (attack if play else release))
	if gain > 0.0:
		voice.volume_db = volume + linear_to_db(gain)
		if not voice.playing:
			voice.play()
			if not is_local:
				_aim(voice, global_position)
	elif voice.playing:
		voice.stop()
	return gain


func _tune(voice: Node, pitch: float) -> void:
	if voice.playing and absf(voice.pitch_scale - pitch) > 0.003:
		voice.pitch_scale = pitch


func _build_voices() -> void:
	for file in CUE_FILES:
		_streams.append(null if file.is_empty() else load(SOUND + file + ".wav"))
	for file in STEP_FILES:
		_steps.append(load(SOUND + file + ".wav"))
	for file in SERVO_FILES:
		_servos.append(load(SOUND + file + ".wav"))
	for file in CLAW_FILES:
		_claws.append(load(SOUND + file + ".wav"))
	for file in HANG_FILES:
		_loads.append(load(SOUND + file + ".wav"))
	for _index in range(VOICES):
		_shots.append(_voice(null, 8.0, 20.0))
	_burn = _voice(loop_stream(LOOP_FILES[0]), REMOTE_NEAR, ENGINE_RANGE)
	_afterburner = _voice(loop_stream(LOOP_FILES[1]), 12.0, 45.0)
	_pull = _voice(loop_stream(LOOP_FILES[2]), REMOTE_NEAR, PULL_RANGE)
	_brake = _voice(loop_stream(LOOP_FILES[3]), 8.0, 35.0)
	_enabled = true


func _voice(stream: AudioStream, near: float, far: float) -> Node:
	if is_local:
		var flat := AudioStreamPlayer.new()
		flat.stream = stream
		add_child(flat)
		return flat
	# Positional voices are world nodes: a claw stays where it struck while the body moves on.
	var spatial := Spatial.voice(stream, 0.0, near, far)
	spatial.top_level = true
	add_child(spatial)
	return spatial


## A loop file under res://audio, set to repeat its whole length without a gap.
static func loop_stream(file: String) -> AudioStreamWAV:
	var loop := (load(SOUND + file + ".wav") as AudioStreamWAV).duplicate() as AudioStreamWAV
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_end = roundi(loop.get_length() * loop.mix_rate)
	return loop


## Every file the voices load, under res://audio and without the ending.
static func sound_files() -> PackedStringArray:
	var files := PackedStringArray()
	for file in CUE_FILES:
		if not file.is_empty():
			files.append(file)
	files.append_array([DEATH_FILE, OWN_DEATH_FILE, RESPAWN_FILE])
	for file in STEP_FILES + SERVO_FILES + CLAW_FILES + HANG_FILES + LOOP_FILES:
		files.append(file)
	return files
