extends Node
## Weapon sounds for one match. The local weapon plays flat, everything else has a place in the world.
## Weapons are Tuning.Weapon numbers; the rifle is the default everywhere.

const SHOTS: Array[AudioStream] = [preload("res://audio/gun/shot_1.wav"), preload("res://audio/gun/shot_2.wav"),
	preload("res://audio/gun/shot_3.wav"), preload("res://audio/gun/shot_4.wav")]
const REMOTE_SHOTS: Array[AudioStream] = [preload("res://audio/gun/remote_1.wav"), preload("res://audio/gun/remote_2.wav"),
	preload("res://audio/gun/remote_3.wav")]
const TAIL := preload("res://audio/gun/shot_tail.wav")
const RELOAD: Array[AudioStream] = [preload("res://audio/gun/reload_out.wav"), preload("res://audio/gun/reload_in.wav"),
	preload("res://audio/gun/reload_bolt.wav")]
const IMPACTS: Array[AudioStream] = [preload("res://audio/gun/impact_1.wav"), preload("res://audio/gun/impact_2.wav"),
	preload("res://audio/gun/impact_3.wav")]
const SNIPER_SHOTS: Array[AudioStream] = [preload("res://audio/gun/sniper_1.wav"),
	preload("res://audio/gun/sniper_2.wav")]
const SNIPER_REMOTE: Array[AudioStream] = [preload("res://audio/gun/sniper_remote_1.wav"),
	preload("res://audio/gun/sniper_remote_2.wav")]
const PISTOL_SHOTS: Array[AudioStream] = [preload("res://audio/gun/pistol_1.wav"),
	preload("res://audio/gun/pistol_2.wav"),
	preload("res://audio/gun/pistol_3.wav")]
const PISTOL_REMOTE: Array[AudioStream] = [preload("res://audio/gun/pistol_remote_1.wav"),
	preload("res://audio/gun/pistol_remote_2.wav"),
	preload("res://audio/gun/pistol_remote_3.wav")]
const SLASHES: Array[AudioStream] = [preload("res://audio/gun/knife_1.wav"),
	preload("res://audio/gun/knife_2.wav"),
	preload("res://audio/gun/knife_3.wav")]
const KNIFE_ARMOUR: Array[AudioStream] = [preload("res://audio/gun/knife_armour_1.wav"),
	preload("res://audio/gun/knife_armour_2.wav")]
const KNIFE_WALL: Array[AudioStream] = [preload("res://audio/gun/knife_wall_1.wav"),
	preload("res://audio/gun/knife_wall_2.wav")]
const SNIPER_RELOAD: Array[AudioStream] = [preload("res://audio/gun/sniper_mag_out.wav"),
	preload("res://audio/gun/sniper_mag_in.wav"),
	preload("res://audio/gun/sniper_bolt_pull.wav"),
	preload("res://audio/gun/sniper_bolt_push.wav")]
const PISTOL_RELOAD: Array[AudioStream] = [preload("res://audio/gun/pistol_mag_out.wav"),
	preload("res://audio/gun/pistol_mag_in.wav"),
	preload("res://audio/gun/pistol_slide.wav")]
const SWITCHES: Array[AudioStream] = [preload("res://audio/gun/switch_rifle.wav"),
	preload("res://audio/gun/switch_sniper.wav"),
	preload("res://audio/gun/switch_pistol.wav"),
	preload("res://audio/gun/switch_knife.wav")]
const CASINGS: Array[AudioStream] = [preload("res://audio/gun/casing_1.wav"),
	preload("res://audio/gun/casing_2.wav")]
# The pieces of a draw, by weapon and in the order of the moments in game/combat/weapons/assembly.gd (SOUNDS).
const DRAWS: Array = [
	[preload("res://audio/gun/rifle_unfold.wav"), preload("res://audio/gun/rifle_stock_lock.wav"),
		preload("res://audio/gun/rifle_barrel_lock.wav"), preload("res://audio/gun/rifle_magazine_seat.wav"),
		preload("res://audio/gun/rifle_lock.wav")],
	[preload("res://audio/gun/sniper_unfold.wav"), preload("res://audio/gun/sniper_magazine_seat.wav"),
		preload("res://audio/gun/sniper_barrel_lock.wav"), preload("res://audio/gun/sniper_scope_lock.wav"),
		preload("res://audio/gun/sniper_bipod_lock.wav"), preload("res://audio/gun/sniper_lock.wav")],
	[preload("res://audio/gun/pistol_unfold.wav"), preload("res://audio/gun/pistol_slide_snap.wav"),
		preload("res://audio/gun/pistol_lock.wav")],
	[preload("res://audio/gun/knife_unfold.wav"), preload("res://audio/gun/knife_segment_1.wav"),
		preload("res://audio/gun/knife_segment_2.wav"), preload("res://audio/gun/knife_segment_3.wav"),
		preload("res://audio/gun/knife_lock.wav")]]
const KNIFE_HEAVY_WINDUP: Array[AudioStream] = [preload("res://audio/gun/knife_heavy_windup_1.wav"),
	preload("res://audio/gun/knife_heavy_windup_2.wav")]
const KNIFE_HEAVY_THRUST: Array[AudioStream] = [preload("res://audio/gun/knife_heavy_thrust_1.wav"),
	preload("res://audio/gun/knife_heavy_thrust_2.wav")]
const KNIFE_HEAVY_ARMOUR: Array[AudioStream] = [preload("res://audio/gun/knife_heavy_armour_1.wav"),
	preload("res://audio/gun/knife_heavy_armour_2.wav")]
const KNIFE_HEAVY_WALL: Array[AudioStream] = [preload("res://audio/gun/knife_heavy_wall_1.wav"),
	preload("res://audio/gun/knife_heavy_wall_2.wav")]
const KNIFE_HEAVY_REMOTE: Array[AudioStream] = [preload("res://audio/gun/knife_heavy_remote_1.wav"),
	preload("res://audio/gun/knife_heavy_remote_2.wav")]
const KNIFE_CHARGE: Array[AudioStream] = [preload("res://audio/gun/knife_charge_1.wav"),
	preload("res://audio/gun/knife_charge_2.wav")]
const KNIFE_HEAVY_CHARGE := preload("res://audio/gun/knife_heavy_charge.wav")
const KNIFE_DISCHARGE: Array[AudioStream] = [preload("res://audio/gun/knife_discharge_1.wav"),
	preload("res://audio/gun/knife_discharge_2.wav")]
const KNIFE_HEAVY_DISCHARGE: Array[AudioStream] = [preload("res://audio/gun/knife_heavy_discharge_1.wav"),
	preload("res://audio/gun/knife_heavy_discharge_2.wav")]
const Place := preload("res://audio/place.gd")
const Spatial := preload("res://audio/spatial.gd")
const CLAW_GUARD := preload("res://audio/claw/guard.wav")
const Tuning = preload("res://core/tuning.gd")
enum { RIFLE, SNIPER, PISTOL, KNIFE, KNIFE_HEAVY } # the order of Tuning.Weapon
const CASING_FALL := 0.4 # seconds from the bolt to the ground
const BUS := &"Combat" # shared with hit_audio.gd
const TAIL_PITCH: Array[float] = [1.0, 0.76, 1.25] # by gun: the sniper rolls lower, the pistol snaps back
const BOLT_AFTER: Array[float] = [0.42, 0.74] # seconds after somebody else's sniper shot: pull, push
const TAIL_DELAY := 0.13 # longer than the time between shots, so only the last one rings out
const TAIL_DB: Array[float] = [-15.0, -11.0, -18.0] # by gun; the sniper and pistol ring only in an environment
const BED_DB := -38.0
const BED_DUCK_DB := 6.0 # off the ambience while somebody else is heard moving
const WALL_DISCHARGE_DB := -6.0 # a wall takes less of the charge than armour
const DRAW_VOICES := 4 # in turn, so a lock does not cut off the one before it
const STAB_THRUST_LEAD := 0.07 # the fist is hammered home over the end of the wind-up
const STAB_SLACK := 0.1 # a blade that lands this late is still the stab's
const STAB_KILL_WINDOW := 0.6 # seconds after a heavy stab lands in a body in which a kill is the stab's

# When the last heavy stab landed in a body, in msec. hit_audio.gd reads it: the kill that follows is the stab's.
static var heavy_landed_msec := -100000

var _shot: AudioStreamPlayer
var _tail: AudioStreamPlayer
var _reload: AudioStreamPlayer
var _remote: AudioStreamPlayer3D
var _shots: Array[AudioStreamPlayer] = [] # own shot, one per weapon
var _remotes: Array[AudioStreamPlayer3D] = [] # anyone else's, one per weapon
var _switch: AudioStreamPlayer
var _draws: Array[AudioStreamPlayer] = [] # the pieces of the draw, in turn
var _draw: int
var _windup: AudioStreamPlayer
var _thrust: AudioStreamPlayer
var _stabs: Array[AudioStreamPlayer3D] = [] # knife on armour, knife on a wall
var _heavy_stabs: Array[AudioStreamPlayer3D] = [] # the heavy stab on armour, on a wall
var _stab_left: float # seconds in which a blade that lands is still the heavy stab's
var _thrust_time: float
var _casing: AudioStreamPlayer3D
var _casing_time: float
var _impacts: Array[AudioStreamPlayer3D] = []
var _next_impact: int
var _tail_time: float
var _place := &"" # the environment asked for
var _bed: AudioStreamPlayer
var _echo: AudioStreamPlayer3D # an environment's slap after somebody else's shot
var _charge: AudioStreamPlayer
var _far_charge: AudioStreamPlayer3D
var _charges: Array[AudioStream] = [] # the slash's, the stab's
var _discharges: Array[AudioStreamPlayer3D] = [] # the slash's, the stab's
var _far_bolt: AudioStreamPlayer3D
var _clang: AudioStreamPlayer3D # a shot on a claw or an arm
var _bolt_times: Array[float] = [] # seconds until the opponent's bolt is pulled and pushed
var _far_weapon := RIFLE # of the last shot or swing heard from somebody else


func _ready() -> void:
	Spatial.ensure_buses()
	_shot = _player(_mix(SHOTS, 1.04, 0.8), -9.0, 5)
	_tail = _player(TAIL, -15.0, 2)
	_reload = _player(null, -11.0, 3)
	_remote = _player_3d(_mix(REMOTE_SHOTS, 1.05, 1.0), -5.0, 16.0, 260.0)
	_remote.max_db = -3.0 # a close opponent must not clip the mix
	_remote.max_polyphony = 6
	for _index in range(4):
		_impacts.append(_player_3d(_mix(IMPACTS, 1.12, 2.0), -9.0, 6.0, 90.0))
		_impacts[-1].max_db = -6.0
	_shots = [_shot, _player(_mix(SNIPER_SHOTS, 1.02, 0.6), -6.0, 3), _player(_mix(PISTOL_SHOTS, 1.04, 0.8), -12.0, 5),
		_player(_mix(SLASHES, 1.08, 1.5), -15.0, 2)]
	_remotes = [_remote, _player_3d(_mix(SNIPER_REMOTE, 1.03, 0.8), -2.0, 26.0, 360.0),
		_player_3d(_mix(PISTOL_REMOTE, 1.05, 1.0), -7.0, 13.0, 200.0), _player_3d(_mix(SLASHES, 1.08, 1.5), -8.0, 5.0, 28.0),
		_player_3d(_mix(KNIFE_HEAVY_REMOTE, 1.03, 1.0), -4.0, 8.0, 40.0)]
	for index in [SNIPER, PISTOL, KNIFE, KNIFE_HEAVY]:
		_remotes[index].max_db = -3.0
		_remotes[index].max_polyphony = 4
	_far_bolt = _player_3d(null, -8.0, 7.0, 45.0)
	_clang = _player_3d(CLAW_GUARD, -4.0, 9.0, 90.0)
	_clang.max_polyphony = 3
	_switch = _player(null, -14.0, 1)
	for _index in range(DRAW_VOICES):
		_draws.append(_player(null, -14.0, 1))
	for sounds: Array[AudioStream] in [KNIFE_ARMOUR, KNIFE_WALL]:
		_stabs.append(_player_3d(_mix(sounds, 1.06, 1.0), -9.0, 5.0, 40.0))
		_stabs[-1].max_db = -5.0
		_stabs[-1].max_polyphony = 3
	_windup = _player(_mix(KNIFE_HEAVY_WINDUP, 1.03, 0.8), -11.0, 2)
	_thrust = _player(_mix(KNIFE_HEAVY_THRUST, 1.03, 0.8), -10.0, 2)
	for sounds: Array[AudioStream] in [KNIFE_HEAVY_ARMOUR, KNIFE_HEAVY_WALL]:
		_heavy_stabs.append(_player_3d(_mix(sounds, 1.04, 1.0), -7.0, 5.0, 40.0))
		_heavy_stabs[-1].max_db = -4.0
		_heavy_stabs[-1].max_polyphony = 3
	_casing = _player_3d(_mix(CASINGS, 1.05, 1.5), -14.0, 3.0, 25.0)
	_casing.max_polyphony = 3
	_charges = [_mix(KNIFE_CHARGE, 1.05, 0.8), KNIFE_HEAVY_CHARGE]
	_charge = _player(null, -17.0, 1)
	_far_charge = _player_3d(null, -12.0, 5.0, 28.0)
	for sounds: Array[AudioStream] in [KNIFE_DISCHARGE, KNIFE_HEAVY_DISCHARGE]:
		_discharges.append(_player_3d(_mix(sounds, 1.05, 1.0), -8.0, 5.0, 45.0))
		_discharges[-1].max_polyphony = 2
	_discharges[1].volume_db = -6.0
	_echo = _player_3d(null, -12.0, 16.0, 200.0)
	_echo.max_polyphony = 4
	_bed = _player(null, BED_DB, 1)
	_bed.bus = &"Master" # outside the combat limiter, which would duck it
	_apply_place()


## The match is in `map_id`: "concrete" or "neon". Any other name has no ambience and no reflections.
func set_environment(map_id: StringName) -> void:
	_place = map_id if Place.SOUNDS.has(map_id) else &""
	if _bed != null:
		_apply_place()


func _apply_place() -> void:
	Place.current = _place
	_bed.stop()
	_echo.stop()
	_tail.stop()
	_tail_time = 0.0
	if _place.is_empty():
		_tail.stream = TAIL
		_tail.volume_db = TAIL_DB[RIFLE]
		_bed.stream = null
		_echo.stream = null
		return
	var sounds: Dictionary = Place.SOUNDS[_place]
	_tail.stream = sounds[&"tail"]
	_echo.stream = sounds[&"slap"]
	var loop := (sounds[&"bed"] as AudioStreamWAV).duplicate() as AudioStreamWAV
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_end = roundi(loop.get_length() * loop.mix_rate)
	_bed.stream = loop
	_play(_bed)


func _process(delta: float) -> void:
	if _bed != null:
		_bed.volume_db = move_toward(_bed.volume_db, BED_DB - (BED_DUCK_DB if Spatial.ducking() else 0.0), delta * 40.0)
	if _tail_time > 0.0:
		_tail_time -= delta
		if _tail_time <= 0.0:
			_play(_tail)
	if _casing_time > 0.0:
		_casing_time -= delta
		if _casing_time <= 0.0:
			_play_at(_casing, _casing.global_position)
	if not _bolt_times.is_empty():
		for index in range(_bolt_times.size()):
			_bolt_times[index] -= delta
		if _bolt_times[0] <= 0.0:
			_far_bolt.stream = SNIPER_RELOAD[4 - _bolt_times.size()]
			_bolt_times.remove_at(0)
			_play_at(_far_bolt, _far_bolt.global_position)
	if _thrust_time > 0.0:
		_thrust_time -= delta
		if _thrust_time <= 0.0:
			_play(_thrust)
	if _stab_left > 0.0:
		_stab_left -= delta


# Every call does nothing before _ready, and for a weapon or step that has no sound.
func fire_local(weapon := RIFLE) -> void:
	if weapon == KNIFE_HEAVY:
		_stab()
		return
	if weapon < 0 or weapon >= _shots.size():
		return
	if weapon == KNIFE:
		_stab_left = 0.0 # a slash is not a stab
	_play(_shots[weapon])
	if weapon == KNIFE:
		_charge_up(0)
	elif weapon == RIFLE or not Place.current.is_empty():
		# The sniper and pistol have their open-air tails in the file; an environment adds its own.
		_tail.volume_db = TAIL_DB[weapon]
		_tail.pitch_scale = TAIL_PITCH[weapon]
		_tail_time = TAIL_DELAY


func fire_remote(at: Vector3, weapon := RIFLE) -> void:
	if weapon < 0 or weapon >= _remotes.size():
		return
	_far_weapon = weapon
	_bolt_times.clear() # a new shot: whatever bolt was coming is not
	_play_at(_remotes[weapon], at)
	if weapon == KNIFE or weapon == KNIFE_HEAVY:
		_far_charge.stream = _charges[0 if weapon == KNIFE else 1]
		_play_at(_far_charge, at)
		return
	if weapon == SNIPER:
		_far_bolt.global_position = at
		_bolt_times.assign(BOLT_AFTER)
	if _echo.stream != null:
		_play_at(_echo, at)


func impact(at: Vector3) -> void:
	if _impacts.is_empty():
		return
	# The match reports the opponent's blade on a wall as an impact too: it bites like a blade.
	if _far_weapon == KNIFE or _far_weapon == KNIFE_HEAVY:
		var blade: AudioStreamPlayer3D = (_stabs if _far_weapon == KNIFE else _heavy_stabs)[1]
		_far_weapon = RIFLE
		_play_at(blade, at)
		return
	var player := _impacts[_next_impact]
	_next_impact = (_next_impact + 1) % _impacts.size()
	_play_at(player, at)


# Rifle: 0 magazine out, 1 magazine in, 2 bolt. Sniper: 0 and 1 the same, 2 bolt pull, 3 bolt push.
# Pistol: 0 magazine out, 1 magazine in, 2 slide. The knife has none.
func reload_step(index: int, weapon := RIFLE) -> void:
	var steps: Array[AudioStream] = []
	match weapon:
		RIFLE:
			steps = RELOAD
		SNIPER:
			steps = SNIPER_RELOAD
		PISTOL:
			steps = PISTOL_RELOAD
	if _reload == null or index < 0 or index >= steps.size():
		return
	_reload.stream = steps[index]
	_play(_reload)


## The old weapon is put away and `weapon` drawn. Also drops whatever the last one was still doing.
func switch_weapon(weapon: int) -> void:
	if _switch == null or weapon < 0 or weapon >= SWITCHES.size():
		return
	_reload.stop()
	_charge.stop()
	_switch.stream = SWITCHES[weapon]
	_play(_switch)


## Piece `index` of the draw of `weapon` locks now. The pieces come in the order of Assembly.SOUNDS, from
## rifle_view.gd, and each is over before the next: the knife's three segments are 1, 2 and 3.
func draw_step(index: int, weapon := RIFLE) -> void:
	if _draws.is_empty() or weapon < 0 or weapon >= DRAWS.size():
		return
	var pieces: Array = DRAWS[weapon]
	if index < 0 or index >= pieces.size():
		return
	var voice := _draws[_draw]
	_draw = (_draw + 1) % _draws.size()
	voice.stream = pieces[index]
	_play(voice)


## A shot rings off a claw or an arm at `at`. It takes the place of the blade sound rung there just before.
func claw_clang(at: Vector3) -> void:
	if _clang == null:
		return
	for voice: AudioStreamPlayer3D in [_stabs[0], _heavy_stabs[0], _discharges[0], _discharges[1]]:
		voice.stop()
	_play_at(_clang, at)


## The blade meets armour or a wall at `at`. The heavy stab lands with its own weight.
func knife_hit(at: Vector3, armour: bool) -> void:
	var stab := _stab_left > 0.0
	_stab_left = 0.0
	var voices: Array[AudioStreamPlayer3D] = _heavy_stabs if stab else _stabs
	if voices.is_empty():
		return
	var player := voices[0 if armour else 1]
	_play_at(player, at)
	var spark := _discharges[1 if stab else 0]
	spark.volume_db = (-6.0 if stab else -8.0) + (0.0 if armour else WALL_DISCHARGE_DB)
	_play_at(spark, at)
	if stab and armour:
		heavy_landed_msec = Time.get_ticks_msec()


# The heavy stab: wound up from the press, and KNIFE_HEAVY_HIT_DELAY later the blade lands.
func _stab() -> void:
	if _windup == null:
		return
	_play(_windup)
	_charge_up(1)
	_thrust_time = float(Tuning.KNIFE_HEAVY_HIT_DELAY) - STAB_THRUST_LEAD
	_stab_left = float(Tuning.KNIFE_HEAVY_HIT_DELAY) + STAB_SLACK


# The blade charges from the press until it lands: 0 the slash, 1 the stab.
func _charge_up(kind: int) -> void:
	_charge.stream = _charges[kind]
	_play(_charge)


## Call at the sniper's bolt pull with the place the shell will land; it is heard after its fall.
func casing(at: Vector3) -> void:
	if _casing == null:
		return
	_casing.global_position = at
	_casing_time = CASING_FALL


func _play(voice: Node) -> void:
	voice.play()


func _play_at(voice: AudioStreamPlayer3D, at: Vector3) -> void:
	Spatial.aim(voice, at)
	_play(voice)


func _mix(sounds: Array[AudioStream], pitch: float, volume_db: float) -> AudioStreamRandomizer:
	var mix := AudioStreamRandomizer.new()
	mix.random_pitch = pitch
	mix.random_volume_offset_db = volume_db
	for sound in sounds:
		mix.add_stream(-1, sound)
	return mix


func _player(stream: AudioStream, volume_db: float, voices: int) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume_db
	player.max_polyphony = voices
	player.bus = BUS
	add_child(player)
	return player


func _player_3d(stream: AudioStream, volume_db: float, near: float, far: float) -> AudioStreamPlayer3D:
	var player := Spatial.voice(stream, volume_db, near, far)
	add_child(player)
	return player
