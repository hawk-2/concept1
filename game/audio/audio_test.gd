extends Node
## Every sound the rigs play loads, loops where it should, never clips and has a sane length. MoveAudio's calls
## do nothing before it has voices, and the right thing once it has. Runs headless:
## godot --headless --path game res://audio/audio_test.tscn

const MoveAudio := preload("res://audio/feedback/move_audio.gd")
const HitAudio := preload("res://audio/feedback/hit_audio.gd")
const Player := preload("res://player/player.gd")
const RigBody := preload("res://audio/rig_body.gd")
const GunAudio := preload("res://audio/gun_audio.gd")
const Assembly := preload("res://combat/weapons/assembly.gd")
const Tuning := preload("res://core/tuning.gd")
const Place := preload("res://audio/place.gd")
const SOUND := "res://audio/"
const GUN := "res://audio/gun/"
const STEP := 1.0 / 60.0
const SHOT_LENGTH := Vector2(0.03, 1.3) # seconds
const LOOP_LENGTH := Vector2(0.5, 4.0)
const GUN_LENGTH := Vector2(0.03, 2.1)
const CEILING := 0.9 # of full scale: nothing may come nearer than about -1 dBFS
const REQUIRED := ["feedback/ignite", "feedback/hover", "feedback/boost", "feedback/leap", "feedback/headshot",
	"jetpack/cutout", "jetpack/shift", "jetpack/sputter", "jetpack/recharge", "jetpack/thud", "jetpack/cough",
	"climber/claw_brick_0", "climber/claw_brick_1", "climber/claw_brick_2",
	"climber/claw_concrete_0", "climber/claw_concrete_1", "climber/claw_concrete_2",
	"climber/claw_steel_0", "climber/claw_steel_1", "climber/claw_steel_2",
	"climber/servo_0", "climber/servo_1", "climber/servo_2", "climber/reach", "climber/snap_back",
	"climber/transfer_hit", "climber/pull_loop", "climber/settle", "climber/release", "climber/corner",
	"climber/mantle",
	"climber/hang_load_0", "climber/hang_load_1", "climber/hang_load_2", "climber/hang_creak", "climber/hang_drop",
	"gun/knife_idle"]

var _checks := 0
var _failures := 0


# MoveAudio that writes down every one-shot and loop it starts.
class Spy extends "res://audio/feedback/move_audio.gd":
	const BURN := 100
	const AFTERBURNER := 101
	const PULL := 102
	const BRAKE := 103
	const HUM := 104
	var shots: Array[Vector3] = [] # kind, gain in dB, pitch; a loop's gain is its voice's volume

	func _start(stream: AudioStream, kind: Cue, gain: float, pitch: float, at: Vector3) -> void:
		shots.append(Vector3(kind, gain, pitch))
		super._start(stream, kind, gain, pitch, at)

	func _fade(voice: Node, gain: float, play: bool, volume: float, delta: float, attack := ATTACK, release := RELEASE) -> float:
		if play and gain <= 0.0:
			var loop := BURN
			if voice == _afterburner:
				loop = AFTERBURNER
			elif voice == _pull:
				loop = PULL
			elif voice == _brake:
				loop = BRAKE
			elif voice == _hum:
				loop = HUM
			shots.append(Vector3(loop, volume, 0.0))
		return super._fade(voice, gain, play, volume, delta, attack, release)

	func count(kind: int) -> int:
		var total := 0
		for shot in shots:
			if int(shot.x) == kind:
				total += 1
		return total

	func last(kind: int) -> Vector3:
		for index in range(shots.size() - 1, -1, -1):
			if int(shots[index].x) == kind:
				return shots[index]
		return Vector3.INF


# GunAudio that writes down every voice it plays.
class GunSpy extends "res://audio/gun_audio.gd":
	var played: Array[Node] = []

	func _play(voice: Node) -> void:
		played.append(voice)
		super._play(voice)


# What jetpack.gd publishes for the sound (CUES.md): whether the engine is braking before a new direction,
# and how many presses could not start it in the air for lack of fuel.
class TestJetpack extends "res://player/jetpack.gd":
	pass


func _ready() -> void:
	_check_tables()
	_check_files()
	_check_headshot()
	_check_without_voices()
	_check_jetpack()
	_check_climber()
	_check_remote()
	_check_gun_files()
	_check_weights()
	_check_guns()
	_check_stab_kill()
	_check_hanging()
	_check_knife()
	_check_environments()
	print("%s audio_test: %d checks, %d failed" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	await get_tree().create_timer(2.2).timeout # let the voices finish, or they count as leaked
	get_tree().quit(0 if _failures == 0 else 1)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FAIL ", what)


func _check_tables() -> void:
	var cues: int = MoveAudio.Cue.size()
	_check(cues == MoveAudio.CUE_FILES.size() and cues == MoveAudio.LOCAL_GAINS.size()
		and cues == MoveAudio.REMOTE_GAINS.size() and cues == MoveAudio.RANGES.size(),
		"a file, two gains and a range for every cue")
	for index in range(cues):
		_check(MoveAudio.LOCAL_GAINS[index] < MoveAudio.REMOTE_GAINS[index], "cue %d: the own player is quieter" % index)


func _check_files() -> void:
	var files := MoveAudio.sound_files()
	for file in REQUIRED:
		if file != "feedback/headshot": # hit_audio.gd plays that one
			_check(files.has(file), file + " is played by MoveAudio")
	files.append("feedback/headshot")
	for file in files:
		var stream := load(SOUND + file + ".wav") as AudioStreamWAV
		_check(stream != null, file + " loads")
		if stream == null:
			continue
		_check(stream.format == AudioStreamWAV.FORMAT_16_BITS and not stream.stereo, file + " is 16-bit mono")
		var samples := _samples(stream)
		var seconds := float(samples.size()) / stream.mix_rate
		var looping: bool = file in MoveAudio.LOOP_FILES
		var bounds := LOOP_LENGTH if looping else SHOT_LENGTH
		_check(seconds >= bounds.x and seconds <= bounds.y, "%s lasts %.3f s" % [file, seconds])
		var peak := 0
		var total := 0.0
		for value in samples:
			peak = maxi(peak, absi(value))
			total += value
		_check(peak > 1000, file + " is not silent")
		_check(peak < CEILING * 32768.0, "%s clips at %.1f dBFS" % [file, linear_to_db(peak / 32768.0)])
		_check(absf(total / samples.size()) < 600.0, file + " has a DC offset")
		if looping:
			var loop := MoveAudio.loop_stream(file)
			_check(loop.loop_mode == AudioStreamWAV.LOOP_FORWARD and loop.loop_begin == 0
				and loop.loop_end == samples.size(), file + " loops over its whole length")
			var step := 0.0
			for index in range(1, samples.size()):
				step += absf(samples[index] - samples[index - 1])
			step /= samples.size() - 1
			_check(absf(samples[0] - samples[-1]) <= 8.0 * step, file + " has a seamless loop point")


# 16-bit samples of a mono stream, two a word.
func _samples(stream: AudioStreamWAV) -> PackedInt32Array:
	var bytes := stream.data
	var words := bytes.slice(0, bytes.size() & ~3).to_int32_array()
	var samples := PackedInt32Array()
	samples.resize(bytes.size() / 2)
	for index in range(words.size()):
		var word := words[index]
		samples[index * 2] = word << 48 >> 48
		samples[index * 2 + 1] = word >> 16
	if bytes.size() % 4 == 2:
		samples[-1] = bytes.decode_s16(bytes.size() - 2)
	return samples


func _check_headshot() -> void:
	var head := _samples(load(SOUND + "feedback/headshot.wav"))
	var body := _samples(load(SOUND + "feedback/hit_0.wav"))
	var total := 0.0
	var late := 0.0
	for index in range(head.size()):
		var value := float(head[index]) / 32768.0
		total += value * value
		if index >= 4800: # the first 100 ms is the crack
			late += value * value
	_check(late / total > 0.03, "the headshot rings after its crack")
	_check(body.size() <= head.size() / 3, "a headshot is far longer than a body hit")


func _tick(audio: MoveAudio, player: Player, seconds: float) -> void:
	for _index in range(maxi(1, roundi(seconds / STEP))):
		player.global_position += player.velocity * STEP
		audio.update(player, STEP)


func _discard(spy: Node, player: Player) -> void:
	if spy != null:
		remove_child(spy)
		spy.free()
	RigBody.discard(player)


func _call_everything(audio: MoveAudio, player: Player) -> void:
	audio.claw_strike(Vector3.ONE, 12.0, 2)
	audio.arm_reach(0.12)
	audio.arm_snap_back()
	audio.transfer_pull(0.3)
	audio.transfer_settle(18.0)
	audio.booster_shift()
	audio.observe_remote_transfer(player)
	audio.update(player, STEP)
	audio.update(null, STEP)
	audio.reset()


func _check_without_voices() -> void:
	var player := RigBody.make(self, true, Player.Rig.CLIMBER)
	var spy := Spy.new()
	_call_everything(spy, player)
	_check(spy.shots.is_empty(), "nothing plays before the voices exist")
	add_child(spy) # headless: _ready builds no voices
	_call_everything(spy, player)
	_check(spy.shots.is_empty(), "nothing plays on a headless machine")
	_discard(spy, null)


func _check_jetpack() -> void:
	var spy := Spy.new()
	add_child(spy)
	spy._build_voices()
	var player := RigBody.make(self, true, Player.Rig.JETPACK, TestJetpack)
	_tick(spy, player, 0.2)
	_check(spy.shots.is_empty(), "a falling jetpack is silent")
	player.mode = Player.Mode.FLY
	_tick(spy, player, STEP)
	_check(spy.count(MoveAudio.Cue.START) == 1 and spy.count(Spy.BURN) == 1, "the burner starts with the flight")
	var idle: float = spy._burn.pitch_scale
	player.jetpack.boosting = true
	player.velocity = Vector3(14, 10, 0)
	_tick(spy, player, STEP)
	_check(spy.count(MoveAudio.Cue.IGNITE) == 1 and spy.count(Spy.AFTERBURNER) == 1, "boosting ignites the afterburner")
	_tick(spy, player, 0.6)
	_check(spy._burn.pitch_scale > idle + 0.05 and spy._afterburner.pitch_scale > 1.0, "the loops follow thrust and speed")
	player.jetpack.boosting = false
	player.jetpack.fuel = 0.0
	_tick(spy, player, STEP)
	_check(spy.count(MoveAudio.Cue.SPUTTER) == 1, "an empty tank sputters")
	player.jetpack.fuel = 1.0
	_tick(spy, player, STEP)
	_check(spy.count(MoveAudio.Cue.RECHARGE) == 1, "a full tank ticks")
	# A new direction brakes first: the retro-thrust strains, over a burner that gives it room.
	var jetpack := player.jetpack as TestJetpack
	var burner: float = spy._burn.volume_db
	jetpack._braking = true
	_tick(spy, player, STEP)
	_check(spy.count(Spy.BRAKE) == 1 and spy._brake_gain > 0.0 and spy._brake_gain < 1.0, "a brake starts the retro-thrust")
	_tick(spy, player, 0.2)
	_check(spy._brake.playing and spy._brake_gain == 1.0 and spy._burn.volume_db < burner - 3.0, "the burner gives the retro-thrust room")
	_check(spy._brake.pitch_scale > 1.0, "the strain rises while the brake holds")
	jetpack._braking = false
	_tick(spy, player, STEP)
	_check(spy._brake.playing and spy._brake_gain < 1.0, "the retro-thrust fades once the brake is over")
	_tick(spy, player, 0.2)
	_check(not spy._brake.playing and is_zero_approx(spy._brake_gain), "and is gone")
	jetpack.refused += 1
	_tick(spy, player, STEP)
	_check(spy.count(MoveAudio.Cue.COUGH) == 1, "a start refused for lack of fuel coughs")
	_tick(spy, player, 0.1)
	_check(spy.count(MoveAudio.Cue.COUGH) == 1, "once per refused press")
	spy.booster_shift()
	_check(spy.count(MoveAudio.Cue.SHIFT) == 1, "a booster shift plays")
	player.velocity = Vector3(0, -12, 0)
	_tick(spy, player, STEP)
	player.mode = Player.Mode.GROUND
	player.velocity = Vector3.ZERO
	_tick(spy, player, STEP)
	_check(spy.count(MoveAudio.Cue.CUTOUT) == 1 and spy.count(MoveAudio.Cue.THUD) == 1, "landing cuts the engine and thuds")
	var thud := spy.last(MoveAudio.Cue.THUD)
	_check(thud.y > -6.0 and thud.z < 1.05, "a fast fall lands heavy and low")
	_discard(spy, player)
	# Nobody else's brake is heard: jetpack.gd runs for the own player only.
	var far := Spy.new()
	far.is_local = false
	add_child(far)
	far._build_voices()
	var other := RigBody.make(self, false, Player.Rig.JETPACK, TestJetpack)
	other.mode = Player.Mode.FLY
	(other.jetpack as TestJetpack)._braking = true
	_tick(far, other, 0.2)
	_check(far.count(Spy.BURN) == 1 and far.count(Spy.BRAKE) == 0 and not far._brake.playing, "a remote body's brake is silent")
	_discard(far, other)


func _check_climber() -> void:
	var cue := MoveAudio.Cue
	var spy := Spy.new()
	add_child(spy)
	spy._build_voices()
	var player := RigBody.make(self, true, Player.Rig.CLIMBER)
	_tick(spy, player, STEP)
	player.mode = Player.Mode.WALL
	player.wall_n = Vector3(0, 0, 1)
	player.velocity = Vector3(0, 6, 0)
	_tick(spy, player, STEP)
	_check(spy.count(cue.CATCH) == 1, "the claws catch a wall")
	_tick(spy, player, 2.7)
	_check(spy.count(cue.CLAW) >= 5 and spy.count(cue.SERVO) >= 5, "climbing strikes and swings the arms")
	_check(spy.count(cue.SCRAPE) >= 5, "climbing scrapes")
	player.wall_n = Vector3(1, 0, 0)
	_tick(spy, player, STEP)
	_check(spy.count(cue.CORNER) == 1, "a new face is a corner")
	player.wall_n = Vector3(0, 0, 1)
	player.velocity = Vector3(0, 2, -3)
	_tick(spy, player, STEP)
	_check(spy.count(cue.MANTLE) == 1, "moving into the wall is a mantle")
	player.velocity = Vector3.ZERO
	spy.arm_reach(0.12)
	_check(spy.count(cue.REACH) == 1, "a reach zips")
	_tick(spy, player, 0.14)
	_check(spy.count(cue.TRANSFER_HIT) == 1, "the claws land at the end of a reach")
	player.mode = Player.Mode.TRANSFER
	player.wall_n = Vector3.ZERO
	player.velocity = Vector3(0, 0, -18)
	_tick(spy, player, STEP)
	_check(spy.count(cue.LEAP) == 1 and spy.count(cue.RELEASE) == 1, "a transfer lets go and kicks off")
	spy.transfer_pull(0.3)
	_tick(spy, player, 0.13)
	_check(spy.count(Spy.PULL) == 1 and spy._pull.pitch_scale > 1.0, "the pull strains and rises")
	_tick(spy, player, 0.4)
	_check(not spy._pull.playing, "the groan stops when the pull is over")
	player.mode = Player.Mode.WALL
	player.wall_n = Vector3(0, 0, -1)
	player.velocity = Vector3.ZERO
	_tick(spy, player, 2 * STEP)
	_check(spy.count(cue.TRANSFER_HIT) == 1 and spy.count(cue.SETTLE) == 1, "arrival: no second impact, and one settle")
	spy.arm_reach(0.12)
	spy.arm_snap_back()
	_tick(spy, player, 0.2)
	_check(spy.count(cue.SNAP_BACK) == 1 and spy.count(cue.TRANSFER_HIT) == 1, "a snap-back cancels the reach")
	spy.arm_reach(0.12)
	player.mode = Player.Mode.TRANSFER
	player.wall_n = Vector3.ZERO
	player.velocity = Vector3(0, 0, -18)
	_tick(spy, player, STEP)
	player.mode = Player.Mode.AIR
	player.velocity = Vector3(0, -3, 0)
	_tick(spy, player, 0.2)
	_check(spy.count(cue.SNAP_BACK) == 2 and spy.count(cue.TRANSFER_HIT) == 1, "a transfer that finds nothing snaps back")
	player.mode = Player.Mode.WALL
	player.wall_n = Vector3(0, 0, 1)
	player.velocity = Vector3(0, 6, 0)
	_tick(spy, player, STEP)
	var claws := spy.count(cue.CLAW)
	var servos := spy.count(cue.SERVO)
	spy.claw_strike(Vector3(2, 3, 4), 12.0, 2)
	_tick(spy, player, 0.1)
	_check(spy.count(cue.CLAW) == claws + 1 and spy.count(cue.SERVO) == servos + 1, "a reported strike swings the next arm")
	var fast := spy.last(cue.CLAW)
	spy.claw_strike(Vector3.ZERO, 1.0, 0)
	var slow := spy.last(cue.CLAW)
	_check(slow.y < fast.y - 6.0 and slow.z < fast.z, "a slow strike is quieter and lower")
	var settles := spy.count(cue.SETTLE)
	spy.transfer_settle(18.0)
	_check(spy.count(cue.SETTLE) == settles + 1, "a reported arrival settles")
	_discard(spy, player)


func _check_remote() -> void:
	var cue := MoveAudio.Cue
	var spy := Spy.new()
	spy.is_local = false
	add_child(spy)
	spy._build_voices()
	var player := RigBody.make(self, false, Player.Rig.CLIMBER)
	_tick(spy, player, STEP)
	player.mode = Player.Mode.WALL
	player.wall_n = Vector3(0, 0, 1)
	player.velocity = Vector3(0, 6, 0)
	_tick(spy, player, STEP)
	_check(spy.count(cue.CATCH) == 1, "a remote climber is heard catching the wall")
	_tick(spy, player, 2.7)
	_check(spy.count(cue.CLAW) >= 5, "a remote climber is heard climbing")
	spy.observe_remote_transfer(player)
	player.mode = Player.Mode.TRANSFER
	player.wall_n = Vector3.ZERO
	player.velocity = Vector3(0, 0, -18)
	spy.observe_remote_transfer(player)
	_check(spy.count(cue.LEAP) == 1, "a remote transfer starts from the snapshots")
	player.mode = Player.Mode.WALL
	player.wall_n = Vector3(0, 0, 1)
	spy.observe_remote_transfer(player)
	player.mode = Player.Mode.TRANSFER
	player.wall_n = Vector3.ZERO
	player.velocity = Vector3(18, 0, 0)
	spy.observe_remote_transfer(player)
	_check(spy.count(cue.DASH) == 1, "a remote dash is told from a leap")
	var point := Vector3(5, 6, 7)
	spy.global_position = Vector3.ZERO
	spy.claw_strike(point, 12.0, 1)
	var voice := spy._shots[(spy._shot + MoveAudio.VOICES - 1) % MoveAudio.VOICES] as AudioStreamPlayer3D
	_check(voice != null and voice.top_level and voice.global_position == point, "a remote claw sounds where it struck")
	_check(spy._burn is AudioStreamPlayer3D and spy._burn.top_level, "a remote burner is placed in the world")
	_discard(spy, player)


func _check_gun_files() -> void:
	var lists: Array = [GunAudio.SNIPER_SHOTS, GunAudio.SNIPER_REMOTE, GunAudio.PISTOL_SHOTS, GunAudio.PISTOL_REMOTE,
		GunAudio.SLASHES, GunAudio.KNIFE_ARMOUR, GunAudio.KNIFE_WALL, GunAudio.SNIPER_RELOAD, GunAudio.PISTOL_RELOAD,
		GunAudio.SWITCHES, GunAudio.CASINGS, GunAudio.KNIFE_HEAVY_WINDUP, GunAudio.KNIFE_HEAVY_THRUST,
		GunAudio.KNIFE_HEAVY_ARMOUR, GunAudio.KNIFE_HEAVY_WALL, GunAudio.KNIFE_HEAVY_REMOTE, GunAudio.KNIFE_CHARGE,
		GunAudio.KNIFE_DISCHARGE, GunAudio.KNIFE_HEAVY_DISCHARGE, [GunAudio.KNIFE_HEAVY_CHARGE]]
	for pieces: Array in GunAudio.DRAWS:
		lists.append(pieces)
	lists.append([load("res://audio/feedback/knife_heavy_kill.wav")])
	for list: Array in lists:
		for stream: AudioStreamWAV in list:
			var file := stream.resource_path.get_file()
			_check(stream.format == AudioStreamWAV.FORMAT_16_BITS and not stream.stereo, file + " is 16-bit mono")
			var samples := _samples(stream)
			var seconds := float(samples.size()) / stream.mix_rate
			_check(seconds >= GUN_LENGTH.x and seconds <= GUN_LENGTH.y, "%s lasts %.3f s" % [file, seconds])
			var peak := 0
			for value in samples:
				peak = maxi(peak, absi(value))
			_check(peak > 1000 and peak < CEILING * 32768.0, "%s peaks at %.1f dBFS" % [file, linear_to_db(peak / 32768.0)])
			_check(absi(samples[-1]) < 100, file + " ends in silence")


# A sound's rises from sample to sample over its travel: low for a heavy, low-pitched sound, high for a hiss or a click.
func _roughness(stream: AudioStreamWAV) -> float:
	var samples := _samples(stream)
	var step := 0.0
	var travel := 0.0
	for index in range(1, samples.size()):
		step += absf(samples[index] - samples[index - 1])
		travel += absf(samples[index])
	return step / maxf(travel, 1.0)


func _zero_crossings(stream: AudioStreamWAV, from: float, to: float) -> int:
	var samples := _samples(stream)
	var crossings := 0
	for index in range(roundi(from * stream.mix_rate) + 1, mini(samples.size(), roundi(to * stream.mix_rate))):
		if (samples[index] >= 0) != (samples[index - 1] >= 0):
			crossings += 1
	return crossings


# The draws feel as they are meant to: the sniper's pieces heavier than the rifle's, the pistol's quicker,
# the knife's hum rising with each segment; and the heavy stab lower and heavier than the slash.
func _check_weights() -> void:
	for pair: Array in [["knife_heavy_armour_1", "knife_armour_1"], ["knife_heavy_armour_2", "knife_armour_2"],
		["knife_heavy_wall_1", "knife_wall_1"], ["knife_heavy_wall_2", "knife_wall_2"],
		["knife_heavy_windup_1", "knife_1"], ["knife_heavy_windup_2", "knife_2"],
		["knife_heavy_thrust_1", "knife_1"], ["knife_heavy_thrust_2", "knife_3"],
		["sniper_lock", "rifle_lock"], ["sniper_magazine_seat", "rifle_magazine_seat"],
		["sniper_barrel_lock", "rifle_barrel_lock"], ["sniper_unfold", "rifle_unfold"]]:
		var heavy := load(GUN + pair[0] + ".wav") as AudioStreamWAV
		var light := load(GUN + pair[1] + ".wav") as AudioStreamWAV
		_check(_roughness(heavy) < _roughness(light) * 0.85, "%s is lower and heavier than %s" % pair)
	for pair: Array in [["pistol_unfold", "rifle_unfold"], ["pistol_slide_snap", "rifle_stock_lock"],
		["pistol_lock", "rifle_lock"]]:
		var quick := (load(GUN + pair[0] + ".wav") as AudioStream).get_length()
		var slow := (load(GUN + pair[1] + ".wav") as AudioStream).get_length()
		_check(quick < slow, "%s is quicker than %s" % pair)
	var rising := _zero_crossings(load(GUN + "knife_unfold.wav") as AudioStreamWAV, 0.03, 0.06)
	for segment in range(1, 4):
		var hum := _zero_crossings(load(GUN + "knife_segment_%d.wav" % segment) as AudioStreamWAV, 0.03, 0.06)
		_check(hum > rising * 1.25, "the knife's hum rises into segment %d" % segment)
		rising = hum
	var unfold := (load(GUN + "sniper_unfold.wav") as AudioStream).get_length()
	var first := (load(GUN + "pistol_unfold.wav") as AudioStream).get_length()
	_check(first < 0.164 and unfold < 0.234, "every unfold is over before the next piece can lock")
	for weapon in range(4):
		var moments: Array = Assembly.SOUNDS[weapon]
		var holster := (GunAudio.SWITCHES[weapon] as AudioStream).get_length()
		_check(holster < Assembly.seconds(weapon, moments[0][1]), "weapon %d is holstered before its first piece moves" % weapon)
	var pieces: Array = GunAudio.DRAWS[GunAudio.KNIFE]
	for segment in range(1, 4):
		var gap := Assembly.seconds(GunAudio.KNIFE, Assembly.SOUNDS[GunAudio.KNIFE][segment + 1][1]) \
			- Assembly.seconds(GunAudio.KNIFE, Assembly.SOUNDS[GunAudio.KNIFE][segment][1])
		_check((pieces[segment] as AudioStream).get_length() >= gap, "the knife's hum outlasts segment %d" % segment)


func _call_guns(guns: GunSpy) -> void:
	for weapon in range(-1, 5):
		guns.fire_local(weapon)
		guns.fire_remote(Vector3.ONE, weapon)
		guns.switch_weapon(weapon)
		for index in range(-1, 5):
			guns.reload_step(index, weapon)
			guns.draw_step(index, weapon)
	guns.impact(Vector3.ONE)
	guns.knife_hit(Vector3.ONE, true)
	guns.casing(Vector3.ONE)


func _check_guns() -> void:
	var guns := GunSpy.new()
	_call_guns(guns)
	_check(guns.played.is_empty(), "no weapon sounds before _ready")
	add_child(guns)
	_call_guns(guns)
	_check(not guns.played.is_empty(), "every weapon call is safe without a screen")
	guns._process(1.0) # flush the tail, the casing and the stab's thrust
	guns.played.clear()
	guns.fire_local()
	guns.fire_remote(Vector3.ONE)
	guns.reload_step(2)
	_check(guns.played == [guns._shot, guns._remote, guns._reload] and guns._reload.stream == GunAudio.RELOAD[2],
		"the rifle is the default")
	guns.played.clear()
	guns._process(0.2)
	_check(guns.played == [guns._tail], "the rifle's tail follows its shot")
	for weapon in [GunAudio.SNIPER, GunAudio.PISTOL, GunAudio.KNIFE]:
		guns.played.clear()
		guns.fire_local(weapon)
		guns.fire_remote(Vector3(1, 2, 3), weapon)
		guns._process(0.2)
		var expected: Array = [guns._shots[weapon], guns._remotes[weapon]]
		if weapon == GunAudio.KNIFE:
			expected = [guns._shots[weapon], guns._charge, guns._remotes[weapon], guns._far_charge]
		_check(guns.played == expected and guns._remotes[weapon].position == Vector3(1, 2, 3),
			"weapon %d has its own shots and no rifle tail" % weapon)
	for weapon in range(4):
		guns.switch_weapon(weapon)
		_check(guns._switch.stream == GunAudio.SWITCHES[weapon], "weapon %d is drawn with its own sound" % weapon)
		for index in range((GunAudio.DRAWS[weapon] as Array).size()):
			guns.draw_step(index, weapon)
			_check((guns.played[-1] as AudioStreamPlayer).stream == GunAudio.DRAWS[weapon][index],
				"weapon %d piece %d sounds as it locks" % [weapon, index])
	guns.reload_step(3, GunAudio.SNIPER)
	_check(guns._reload.stream == GunAudio.SNIPER_RELOAD[3], "the sniper's bolt closes")
	guns.reload_step(2, GunAudio.PISTOL)
	_check(guns._reload.stream == GunAudio.PISTOL_RELOAD[2], "the pistol's slide")
	guns.played.clear()
	guns.reload_step(0, GunAudio.KNIFE)
	_check(guns.played.is_empty(), "a knife has no reload")
	guns.knife_hit(Vector3.ONE, true)
	guns.knife_hit(Vector3.ONE, false)
	_check(guns.played == [guns._stabs[0], guns._discharges[0], guns._stabs[1], guns._discharges[0]],
		"armour and wall sound different, and each takes the discharge")
	guns.played.clear()
	guns.casing(Vector3.ONE)
	guns._process(0.1)
	_check(guns.played.is_empty(), "the casing falls first")
	guns._process(0.4)
	guns._process(0.4)
	_check(guns.played == [guns._casing], "then it lands, once")
	_check_stab(guns)
	guns.played.clear()
	guns.draw_step(-1, GunAudio.RIFLE)
	guns.draw_step(5, GunAudio.RIFLE)
	guns.draw_step(0, GunAudio.KNIFE_HEAVY)
	guns.draw_step(0, -1)
	_check(guns.played.is_empty(), "no piece for a weapon or an index that has none")
	for index in range(5):
		guns.draw_step(index, GunAudio.RIFLE)
	_check(guns.played.size() == 5 and guns.played[0] == guns.played[4] and guns.played[0] != guns.played[1]
		and guns.played[2] != guns.played[3], "the pieces of a draw take their voices in turn")
	remove_child(guns)
	guns.free()


# The heavy stab: wound up on the press, driven home just before it lands, and it lands with its own weight.
func _check_stab(guns: GunSpy) -> void:
	guns.played.clear()
	guns.fire_local(GunAudio.KNIFE_HEAVY)
	guns._process(Tuning.KNIFE_HEAVY_HIT_DELAY - GunAudio.STAB_THRUST_LEAD - 0.01)
	_check(guns.played == [guns._windup, guns._charge], "the stab winds up on the press, and nothing else")
	guns._process(0.02)
	_check(guns.played == [guns._windup, guns._charge, guns._thrust], "the blade is driven home just before it lands")
	guns.fire_remote(Vector3(1, 2, 3), GunAudio.KNIFE_HEAVY)
	_check(guns.played[-2] == guns._remotes[GunAudio.KNIFE_HEAVY] and guns._remotes[GunAudio.KNIFE_HEAVY].position == Vector3(1, 2, 3),
		"an opponent's stab is heard from where they are")
	guns.played.clear()
	guns.knife_hit(Vector3.ONE, true)
	_check(guns.played == [guns._heavy_stabs[0], guns._discharges[1]] and Time.get_ticks_msec() - GunAudio.heavy_landed_msec < 1000,
		"the stab lands in armour with its own weight, and says so for the kill")
	guns.played.clear()
	guns.knife_hit(Vector3.ONE, false)
	_check(guns.played == [guns._stabs[1], guns._discharges[0]], "one stab lands heavy once")
	guns.fire_local(GunAudio.KNIFE_HEAVY)
	guns._process(0.5)
	guns.played.clear()
	guns.knife_hit(Vector3.ONE, true)
	_check(guns.played == [guns._stabs[0], guns._discharges[0]], "a blade that lands late is the light knife again")
	guns.fire_local(GunAudio.KNIFE_HEAVY)
	guns.fire_local(GunAudio.KNIFE)
	guns.played.clear()
	guns.knife_hit(Vector3.ONE, true)
	_check(guns.played == [guns._stabs[0], guns._discharges[0]], "a slash owes the stab nothing")


# A kill just after a heavy stab lands is the stab's own sound; any other kill is the plate giving way.
func _check_stab_kill() -> void:
	var hits := HitAudio.new()
	add_child(hits)
	hits._build_voices()
	GunAudio.heavy_landed_msec = Time.get_ticks_msec()
	hits.eliminated()
	_check(hits._kill.stream == hits._stab_kill, "a kill right after a heavy stab is the stab's")
	GunAudio.heavy_landed_msec = Time.get_ticks_msec() - roundi(GunAudio.STAB_KILL_WINDOW * 1000.0) - 1
	hits.eliminated()
	_check(hits._kill.stream == hits._eliminated, "a later kill is the plate giving way")
	hits.stop()
	remove_child(hits)
	hits.free()


func _check_hanging() -> void:
	var cue := MoveAudio.Cue
	var spy := Spy.new()
	add_child(spy)
	spy._build_voices()
	var player := RigBody.make(self, true, Player.Rig.CLIMBER)
	_tick(spy, player, STEP)
	player.mode = Player.Mode.WALL
	player.wall_n = Vector3.DOWN
	_tick(spy, player, STEP)
	_check(spy.count(cue.LOAD) == 1 and spy.count(cue.CATCH) == 1, "catching a deck puts the weight on the claws")
	_tick(spy, player, MoveAudio.HANG_CREAK + 0.1)
	_check(spy.count(cue.CREAK) == 1 and spy.count(cue.LOAD) == 1, "a body hanging still creaks, and loads once")
	spy.claw_strike(Vector3.ONE, 10.0, 1)
	var overhead := spy.last(cue.CLAW)
	_check(spy.count(cue.LOAD) == 2 and overhead.z < 0.92, "a strike overhead is lower and loads the frame")
	player.velocity = Vector3(0, 3, 0)
	_tick(spy, player, STEP)
	_check(spy.count(cue.MANTLE) == 0, "a deck is not mantled")
	player.mode = Player.Mode.AIR
	player.wall_n = Vector3.ZERO
	player.velocity = Vector3(0, -2, 0)
	_tick(spy, player, STEP)
	_check(spy.count(cue.HANG_DROP) == 1 and spy.count(cue.RELEASE) == 0, "dropping is the heavy release")
	player.mode = Player.Mode.WALL
	player.wall_n = Vector3(0, 0, 1)
	player.velocity = Vector3.ZERO
	_tick(spy, player, STEP)
	spy.claw_strike(Vector3.ONE, 10.0, 1)
	_check(spy.count(cue.LOAD) == 2 and spy.last(cue.CLAW).z > 0.92, "a strike on a wall carries no load")
	player.wall_n = Vector3.DOWN
	_tick(spy, player, STEP)
	_check(spy.count(cue.LOAD) == 3 and spy.count(cue.CORNER) == 1, "climbing round under a deck loads the claws")
	_discard(spy, player)


func _check_knife() -> void:
	var spy := Spy.new()
	add_child(spy)
	spy._build_voices()
	var player := RigBody.make(self, true, Player.Rig.CLIMBER)
	_tick(spy, player, 0.2)
	_check(spy.count(Spy.HUM) == 0 and spy._hum == null, "no hum without the knife")
	player.carbine.weapon = Tuning.Weapon.KNIFE
	player.carbine._draw_remaining = 0.2
	_tick(spy, player, STEP)
	_check(spy._hum == null, "no hum while the knife is still being drawn")
	player.carbine._draw_remaining = 0.0
	_tick(spy, player, 0.3)
	_check(spy.count(Spy.HUM) == 1 and spy._hum.playing and spy._hum.volume_db <= MoveAudio.HUM_DB, "the knife in hand hums faintly")
	player.carbine.weapon = Tuning.Weapon.PISTOL
	_tick(spy, player, 0.2)
	_check(not spy._hum.playing, "the hum leaves with the knife")
	player.carbine.weapon = Tuning.Weapon.KNIFE
	_tick(spy, player, 0.2)
	player.alive = false
	_tick(spy, player, 0.2)
	_check(not spy._hum.playing, "a dead hand holds no knife")
	_discard(spy, player)
	var far := Spy.new()
	far.is_local = false
	add_child(far)
	far._build_voices()
	var other := RigBody.make(self, false, Player.Rig.CLIMBER)
	other.carbine.weapon = Tuning.Weapon.KNIFE
	_tick(far, other, 0.3)
	_check(far._hum == null, "nobody else's knife hums")
	_discard(far, other)


func _check_environments() -> void:
	var cue := MoveAudio.Cue
	var guns := GunSpy.new()
	guns.set_environment(&"grid") # before _ready, as a caller may
	add_child(guns)
	_check(Place.current == &"grid" and guns._bed.playing, "an environment asked for early is applied")
	var spy := Spy.new()
	add_child(spy)
	spy._build_voices()
	for map_id: StringName in Place.SOUNDS:
		var sounds: Dictionary = Place.SOUNDS[map_id]
		for kind: StringName in sounds:
			var stream := sounds[kind] as AudioStreamWAV
			var samples := _samples(stream)
			var peak := 0
			for value in samples:
				peak = maxi(peak, absi(value))
			_check(peak > 1000 and peak < CEILING * 32768.0 and not stream.stereo, "%s %s level" % [map_id, kind])
			if kind == &"bed":
				var step := 0.0
				for index in range(1, samples.size()):
					step += absf(samples[index] - samples[index - 1])
				_check(absf(samples[0] - samples[-1]) <= 8.0 * step / (samples.size() - 1), "%s bed has a seamless loop point" % map_id)
			else:
				_check(absi(samples[-1]) < 100, "%s %s ends in silence" % [map_id, kind])
		guns.set_environment(map_id)
		var bed := guns._bed.stream as AudioStreamWAV
		_check(guns._bed.playing and bed.loop_mode == AudioStreamWAV.LOOP_FORWARD and bed.loop_end > 0, "%s has its bed" % map_id)
		for weapon in [GunAudio.RIFLE, GunAudio.SNIPER, GunAudio.PISTOL]:
			guns.played.clear()
			guns.fire_local(weapon)
			guns._process(0.2)
			_check(guns.played[-1] == guns._tail and guns._tail.stream == sounds[&"tail"], "%s answers weapon %d" % [map_id, weapon])
			guns.played.clear()
			guns.fire_remote(Vector3.ONE, weapon)
			_check(guns.played[-1] == guns._echo and guns._echo.stream == sounds[&"slap"], "%s echoes a far shot" % map_id)
		var slaps := spy.count(cue.SLAP)
		spy.claw_strike(Vector3.ONE, 10.0, 1)
		_check(spy.count(cue.SLAP) == slaps + 1, "%s answers a claw" % map_id)
	guns.set_environment(&"ruin")
	_check(Place.current == &"" and not guns._bed.playing and guns._tail.stream == GunAudio.TAIL and guns._echo.stream == null,
		"another map is as before")
	var count := spy.count(cue.SLAP)
	spy.claw_strike(Vector3.ONE, 10.0, 1)
	_check(spy.count(cue.SLAP) == count, "and its claws get nothing back")
	guns.set_environment(&"concrete")
	remove_child(guns)
	guns.free()
	_discard(spy, null)
