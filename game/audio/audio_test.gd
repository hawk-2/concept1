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
const Spatial := preload("res://audio/spatial.gd")
const UiAudio := preload("res://audio/ui_audio.gd")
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
	_check_engine()
	_check_climber()
	_check_remote()
	_check_gun_files()
	_check_weights()
	_check_guns()
	_check_stab_kill()
	_check_hanging()
	_check_knife()
	_check_environments()
	_check_direction()
	_check_remote_positions()
	_check_remote_hands()
	_check_claw_reach()
	_check_life()
	_check_loud()
	_check_techniques()
	_check_table()
	await _check_menus()
	await _check_occlusion()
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


# The engine is silent unless it thrusts, and its level and pitch rise with the body's speed.
func _check_engine() -> void:
	for local: bool in [true, false]:
		var who := "own" if local else "remote"
		var spy := Spy.new()
		spy.is_local = local
		add_child(spy)
		spy._build_voices()
		var player := RigBody.make(self, local, Player.Rig.JETPACK, TestJetpack)
		for off: Array in [[Player.Mode.GROUND, Vector3.ZERO], [Player.Mode.GROUND, Vector3(5, 0, 0)],
				[Player.Mode.AIR, Vector3(0, -12, 0)]]:
			player.mode = off[0]
			player.velocity = off[1]
			player.jetpack.fuel = 0.5 # refuelling
			_tick(spy, player, 0.3)
			_check(spy.count(Spy.BURN) == 0 and not spy._burn.playing and not spy._afterburner.playing
				and not spy._brake.playing, "%s engine is silent when off (mode %d, %s)" % [who, off[0], off[1]])
		player.mode = Player.Mode.FLY
		var levels: Array[float] = []
		var pitches: Array[float] = []
		for speed: Vector3 in [Vector3(0, 0.3, 0), Vector3(Tuning.FLIGHT_SPEED, 0, 0),
				Vector3(Tuning.FLIGHT_SPEED, -Tuning.FLIGHT_DESCEND_SPEED, 0)]:
			player.velocity = speed
			_tick(spy, player, 1.5)
			levels.append(spy._burn.volume_db)
			pitches.append(spy._burn.pitch_scale)
		_check(spy._burn.playing and spy.count(Spy.BURN) == 1, "%s engine runs while it thrusts" % who)
		_check(levels[1] > levels[0] + 4.0 and levels[2] > levels[1] + 2.0,
			"%s engine grows louder with speed: %s" % [who, levels])
		_check(pitches[1] > pitches[0] + 0.25 and pitches[2] > pitches[1] + 0.1,
			"%s engine rises in pitch with speed: %s" % [who, pitches])
		# One frame at another speed barely moves it.
		player.velocity = Vector3.ZERO
		_tick(spy, player, STEP)
		_check(spy._burn.pitch_scale > pitches[2] - 0.08, "%s engine does not flutter" % who)
		player.mode = Player.Mode.AIR
		_tick(spy, player, 0.05)
		_check(spy._burn.playing and spy._burn_gain < 1.0 and spy._burn_gain > 0.0, "%s engine fades out" % who)
		_tick(spy, player, 0.15)
		_check(not spy._burn.playing and is_zero_approx(spy._burn_gain), "%s engine is gone within 0.2 s" % who)
		player.mode = Player.Mode.FLY
		_tick(spy, player, STEP)
		_check(spy._burn_gain > 0.0 and spy._burn_gain < 0.5, "%s engine fades in" % who)
		_discard(spy, player)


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
	_check(spy._streams[MoveAudio.Cue.START] == spy._streams[MoveAudio.Cue.IGNITE], "the engine starts with the ignite cue")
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
	player.velocity = Vector3(Tuning.WALL_DASH_SPEED, 0, 0)
	spy.observe_remote_transfer(player)
	_check(spy.count(cue.DASH) == 1, "a remote dash is told from a leap")
	var point := Vector3(5, 6, 7)
	spy.global_position = Vector3.ZERO
	spy.claw_strike(point, 12.0, 1)
	var voice := spy._shots[(spy._shot + MoveAudio.VOICES - 1) % MoveAudio.VOICES] as AudioStreamPlayer3D
	_check(voice != null and voice.top_level and voice.global_position == point, "a remote claw sounds where it struck")
	_check(spy._burn is AudioStreamPlayer3D and spy._burn.top_level, "a remote burner is placed in the world")
	_discard(spy, player)


# What the long reach publishes, as move_audio.gd reads it.
class FakeClaws extends RefCounted:
	var phases: Array = [0, 0]
	var tip := Vector3(10, 4, -20)

	func claw_phase(side: int) -> Variant:
		return phases[side]

	func claw_tip(_side: int) -> Vector3:
		return tip


class ClawSpy extends Spy:
	var claws := FakeClaws.new()

	func _claw_source(_player: Player) -> Object:
		return claws


func _camera() -> Camera3D:
	var camera := Camera3D.new()
	add_child(camera)
	camera.current = true
	return camera


func _check_direction() -> void:
	var facing := Basis.IDENTITY # looking down -Z
	for pair: Array in [[Vector3(0, 0, -10), Spatial.BUS], [Vector3(10, 0, 0), Spatial.BUS], [Vector3(0, 0, 10), Spatial.BEHIND],
			[Vector3(0, -8, -6), Spatial.BELOW], [Vector3(0, 8, -6), Spatial.ABOVE], [Vector3(0, -1.6, 0), Spatial.BUS]]:
		_check(Spatial.direction_bus(facing, pair[0]) == pair[1], "a source at %s is heard on %s" % pair)
	Spatial.ensure_buses()
	for bus: StringName in [Spatial.BEHIND, Spatial.BELOW, Spatial.ABOVE, Spatial.BLOCKED]:
		var index := AudioServer.get_bus_index(bus)
		_check(index > 0 and AudioServer.get_bus_effect_count(index) > 0 and AudioServer.get_bus_send(index) == Spatial.BUS,
			"%s is a filter into the combat bus" % bus)


# A voice from away: 3D, full pan, where the source is.
func _placed(voice: Node, at: Vector3, what: String) -> void:
	var far := voice as AudioStreamPlayer3D
	_check(far != null and far.global_position.distance_to(at) < 0.01, what + " plays in 3D at its source")
	if far != null:
		_check(is_equal_approx(far.panning_strength, Spatial.PANNING) and far.attenuation_model
			== AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE, what + " pans fully and thins with distance")


# Close is clearly louder, and it can still be heard `far` metres off.
func _attenuates(voice: AudioStreamPlayer3D, far: float, what: String) -> void:
	var near_db := Spatial.heard_db(voice.volume_db, voice.unit_size, voice.max_distance, voice.max_db, 4.0)
	var far_db := Spatial.heard_db(voice.volume_db, voice.unit_size, voice.max_distance, voice.max_db, far)
	_check(far_db > -45.0 and near_db > far_db + 8.0, "%s: %.1f dB at 4 m, %.1f dB at %.0f m" % [what, near_db, far_db, far])


func _check_remote_positions() -> void:
	var camera := _camera()
	var spy := Spy.new()
	spy.is_local = false
	add_child(spy)
	spy._build_voices()
	var at := Vector3(12, 3, -30)
	for kind in range(MoveAudio.Cue.size()):
		spy._start(spy._steps[0], kind, 0.0, 1.0, at)
		var voice := spy._shots[(spy._shot + MoveAudio.VOICES - 1) % MoveAudio.VOICES] as AudioStreamPlayer3D
		var name: String = MoveAudio.Cue.keys()[kind]
		_placed(voice, at, name)
		_check(voice.max_distance == MoveAudio.RANGES[kind] and voice.volume_db == MoveAudio.REMOTE_GAINS[kind],
			name + " carries its own range and level")
		_attenuates(voice, voice.max_distance * 0.55, name)
	# Without a place of its own a cue comes from the body.
	spy.global_position = Vector3(-7, 2, 9)
	spy._cue(MoveAudio.Cue.DASH)
	var last := spy._shots[(spy._shot + MoveAudio.VOICES - 1) % MoveAudio.VOICES] as AudioStreamPlayer3D
	_placed(last, spy.global_position, "a cue with no point")
	_check(last.bus == Spatial.BEHIND, "and from behind it is filtered")
	for loop: Node in [spy._burn, spy._pull, spy._brake, spy._afterburner]:
		_check(loop is AudioStreamPlayer3D, "every loop of somebody else is 3D")
	_attenuates(spy._burn, 70.0, "the opponent's engine")
	_discard(spy, null)

	var guns := GunSpy.new()
	add_child(guns)
	for weapon in range(5):
		guns.fire_remote(at, weapon)
		_placed(guns._remotes[weapon], at, "the shot of weapon %d" % weapon)
		if weapon < GunAudio.KNIFE:
			_attenuates(guns._remotes[weapon], 100.0, "the shot of weapon %d" % weapon)
	guns.fire_remote(at, GunAudio.RIFLE)
	guns.impact(at)
	_placed(guns.played[-1], at, "an impact")
	_attenuates(guns.played[-1], 30.0, "an impact")
	guns.fire_remote(at, GunAudio.KNIFE)
	guns.impact(at)
	_check(guns.played[-1] == guns._stabs[1], "their blade on a wall sounds as a blade")
	guns.knife_hit(at, true)
	_placed(guns.played[-1], at, "a blade landing")
	guns.fire_remote(at, GunAudio.SNIPER)
	guns.played.clear()
	guns._process(0.5)
	guns._process(0.4)
	_check(guns.played.count(guns._far_bolt) == 2, "their sniper's bolt is worked after the shot")
	_placed(guns._far_bolt, at, "their bolt")
	remove_child(guns)
	guns.free()
	remove_child(camera)
	camera.free()


func _check_remote_hands() -> void:
	var cue := MoveAudio.Cue
	var spy := Spy.new()
	spy.is_local = false
	add_child(spy)
	spy._build_voices()
	var player := RigBody.make(self, false, Player.Rig.JETPACK)
	player.global_position = Vector3(8, 0, -6)
	player.mode = Player.Mode.GROUND
	_tick(spy, player, STEP)
	_check(spy.count(cue.SWITCH) == 0 and spy.count(cue.DRAW) == 0, "the weapon they come with is not drawn")
	player.weapon = Tuning.Weapon.PISTOL
	_tick(spy, player, 1.0)
	_check(spy.count(cue.SWITCH) == 1 and spy.count(cue.DRAW) == 3, "their change of weapon is heard, piece by piece")
	player._remote_flags = Player.FLAG_RELOAD
	_tick(spy, player, 1.2)
	_check(spy.count(cue.RELOAD) == 3, "their pistol reload is heard")
	player._remote_flags = 0
	_tick(spy, player, STEP)
	player.weapon = Tuning.Weapon.RIFLE
	_tick(spy, player, STEP)
	player._remote_flags = Player.FLAG_RELOAD
	_tick(spy, player, 0.4)
	var heard := spy.count(cue.RELOAD)
	player._remote_flags = 0
	_tick(spy, player, 2.0)
	_check(spy.count(cue.RELOAD) == heard, "a reload they drop falls silent")
	player.set_alive(false)
	_tick(spy, player, 0.1)
	_check(spy._death != null and spy._death.playing, "their fall is heard")
	_placed(spy._death, player.global_position + Vector3.UP * 0.35, "their fall")
	_discard(spy, player)
	var own := Spy.new()
	add_child(own)
	own._build_voices()
	var self_body := RigBody.make(self, true, Player.Rig.JETPACK)
	_tick(own, self_body, STEP)
	self_body.weapon = Tuning.Weapon.SNIPER
	_tick(own, self_body, 1.0)
	_check(own.count(cue.SWITCH) == 0 and own.count(cue.DRAW) == 0, "your own hands are left to gun_audio.gd")
	_check(own._shots.all(func(v: Node) -> bool: return v is AudioStreamPlayer), "your own sounds stay centred")
	_discard(own, self_body)


func _check_claw_reach() -> void:
	var cue := MoveAudio.Cue
	for local: bool in [false, true]:
		var spy := ClawSpy.new()
		spy.is_local = local
		add_child(spy)
		spy._build_voices()
		var player := RigBody.make(self, local, Player.Rig.CLIMBER)
		_tick(spy, player, STEP)
		_check(spy._cables[0] == null, "no cable before a reach")
		spy.claws.phases = [1, 0]
		_tick(spy, player, 0.1)
		_check(spy.count(cue.CLAW_FIRE) == 1 and spy._cables[0].playing, "the claw fires and pays out")
		if not local:
			_placed(spy._cables[0], spy.claws.tip, "the paying cable")
		spy.claws.phases = ["latched", 0]
		_tick(spy, player, 0.1)
		_check(spy.count(cue.CLAW_LATCH) == 1 and not spy._cables[0].playing, "it latches and the drum stops")
		if not local:
			_placed(spy._shots[(spy._shot + MoveAudio.VOICES - 1) % MoveAudio.VOICES], spy.claws.tip, "the latch")
		spy.claws.phases = [3, 0]
		_tick(spy, player, 0.1)
		_check(spy._reels[0].playing, "it reels in")
		spy.claws.phases = [5, 1]
		_tick(spy, player, 0.1)
		_check(spy.count(cue.CABLE_BREAK) == 1 and not spy._reels[0].playing and spy._cables[1].playing, "a shot cable breaks")
		spy.claws.phases = [0, 4]
		_tick(spy, player, 0.1)
		_check(spy.count(cue.CLAW_MISS) == 1 and spy._reels[1].playing, "a miss winds back")
		spy.claws.phases = [0, 0]
		_tick(spy, player, 0.1)
		_check(not spy._reels[1].playing and not spy._cables[1].playing, "idle claws are silent")
		_discard(spy, player)
	var plain := Spy.new()
	var body := RigBody.make(self, false, Player.Rig.CLIMBER)
	if not body.wall_climber.has_method(&"claw_phase") and not body.has_method(&"claw_phase"):
		_check(plain._claw_source(body) == null, "without the long reach nothing is asked")
	plain.free()
	RigBody.discard(body)


# Your own death and return are flat, the opponent's placed; a spawn's reset() does not lose the return.
func _check_life() -> void:
	for local: bool in [true, false]:
		var spy := Spy.new()
		spy.is_local = local
		add_child(spy)
		spy._build_voices()
		var player := RigBody.make(self, local, Player.Rig.JETPACK)
		_tick(spy, player, 0.1)
		_check(spy._respawn == null and spy._death == null, "a first spawn has neither")
		player.set_alive(false)
		_tick(spy, player, 0.1)
		_check(spy._death.playing and spy._death is AudioStreamPlayer == local, "the death is heard, flat only when yours")
		spy.reset()
		player.set_alive(true)
		_tick(spy, player, 0.1)
		_check(spy._respawn != null and spy._respawn.playing and spy._respawn is AudioStreamPlayer == local,
			"the return is heard after the spawn's reset")
		spy._respawn.stop()
		spy.reset()
		_tick(spy, player, 0.1)
		_check(not spy._respawn.playing, "a reset without a death is silent")
		_discard(spy, player)


# The opponent cuts through: their step at 15 m is louder than your own, near and far differ, and yours steps back.
func _check_loud() -> void:
	var cue := MoveAudio.Cue
	for kind: int in [cue.STEP, cue.THUD, cue.DASH, cue.CLAW, cue.CLAW_FIRE, cue.CLAW_LATCH]:
		var levels: Array[float] = []
		for d: float in [5.0, 15.0, 30.0]:
			levels.append(Spatial.heard_db(MoveAudio.REMOTE_GAINS[kind], MoveAudio.REMOTE_NEAR, MoveAudio.RANGES[kind], 0.0, d))
		# A voice in the middle plays 3 dB under a flat one.
		_check(levels[1] - 3.0 > MoveAudio.LOCAL_GAINS[kind], "%s of theirs at 15 m is over yours: %s" % [cue.keys()[kind], levels])
		_check(levels[0] > levels[1] + 7.0 and levels[1] > levels[2] + 7.0, "%s thins clearly with distance" % cue.keys()[kind])
	# A voice from away in the middle plays 3 dB under a flat one of the same gain.
	_check(Spatial.heard_db(MoveAudio.REMOTE_GAINS[cue.STEP], MoveAudio.REMOTE_NEAR, MoveAudio.RANGES[cue.STEP], 0.0, 30.0) - 3.0
		> MoveAudio.LOCAL_GAINS[cue.STEP], "their step at 30 m is over yours")
	var cruise := 0.71 # of the top speed
	_check(Spatial.heard_db(MoveAudio.BURN_REMOTE_DB + lerpf(MoveAudio.BURN_REMOTE_SLOW_DB, MoveAudio.BURN_FAST_DB, cruise),
		MoveAudio.REMOTE_NEAR, MoveAudio.ENGINE_RANGE, 0.0, 50.0) - 3.0 > MoveAudio.BURN_DB
		+ lerpf(MoveAudio.BURN_SLOW_DB, MoveAudio.BURN_FAST_DB, cruise), "their engine at 50 m is over yours")
	_check(MoveAudio.RANGES[cue.STEP] >= 35.0 and MoveAudio.ENGINE_RANGE >= 60.0 and MoveAudio.RANGES[cue.CLAW] >= 60.0
		and MoveAudio.RANGES[cue.CLAW_FIRE] >= 60.0 and MoveAudio.PULL_RANGE >= 60.0, "ranges that match play")
	var camera := _camera()
	var own := Spy.new()
	add_child(own)
	own._build_voices()
	var player := RigBody.make(self, true, Player.Rig.JETPACK)
	player.mode = Player.Mode.FLY
	Spatial.opponent_until_msec = 0
	_tick(own, player, 1.0)
	var alone: float = own._burn.volume_db
	var far := Spy.new()
	far.is_local = false
	add_child(far)
	far._build_voices()
	far.global_position = Vector3(0, 0, -20)
	far._cue(cue.DASH)
	_check(Spatial.ducking(), "an opponent's cue in range is noticed")
	_tick(own, player, 0.3)
	_check(own._burn.volume_db < alone - 4.0, "your engine steps back under it")
	Spatial.opponent_until_msec = 0
	_tick(own, player, 0.3)
	_check(is_equal_approx(own._burn.volume_db, alone), "and returns")
	far.global_position = Vector3(0, 0, -500)
	far._cue(cue.DASH)
	_check(not Spatial.ducking(), "one out of range ducks nothing")
	_discard(far, null)
	_discard(own, player)
	remove_child(camera)
	camera.free()


class Coasting extends "res://player/jetpack.gd":
	var coasting: bool


# Every signal the movement library really has is heard, and the states behind them.
func _check_techniques() -> void:
	var cue := MoveAudio.Cue
	var spy := Spy.new()
	add_child(spy)
	spy._build_voices()
	var player := RigBody.make(self, true, Player.Rig.JETPACK, Coasting)
	var guns := GunSpy.new()
	add_child(guns)
	player.carbine.audio = guns
	_tick(spy, player, 0.1)
	var pack := player.jetpack
	var climber := player.wall_climber
	for entry: Array in [[pack, "steam_kicked", [1.0], cue.KICK], [pack, "late_burned", [0.5], cue.KICK], [pack, "skidded", [12.0], cue.SKID],
			[pack, "slammed", [8.0], cue.KICK], [pack, "shot_pushed", [2.0], cue.KICK], [pack, "piton_struck", [Vector3.ONE, Vector3.UP], cue.PITON],
			[pack, "piton_left", [false], cue.RELEASE], [climber, "plant_jumped", [9.0], cue.LEAP], [climber, "winch_released", [1.0], cue.CABLE_LET],
			[climber, "cable_caught", [14.0], cue.CABLE_CATCH], [climber, "vaulted", [], cue.DASH], [climber, "corner_whipped", [], cue.DASH]]:
		var before := spy.count(entry[3])
		entry[0].callv("emit_signal", [entry[1]] + entry[2])
		_check(spy.count(entry[3]) == before + 1, "%s is heard" % entry[1])
	_check(player.has_signal(&"claw_guarded"), "the body announces a struck arm")
	player.claw_guarded.emit(Vector3(1, 2, -3), true, 10, 10, false)
	_check(guns.played == [guns._clang], "a shot on an arm clangs")
	_placed(guns._clang, Vector3(1, 2, -3), "the clang")
	player.mode = Player.Mode.FLY
	_tick(spy, player, 0.5)
	var full: float = spy._burn.pitch_scale
	pack.fuel = 0.0
	_tick(spy, player, 0.1)
	_check(spy._burn.pitch_scale > full * 1.3, "the engine's note climbs as the tank empties")
	(pack as Coasting).coasting = true
	_tick(spy, player, 0.3)
	_check(spy.count(cue.COAST) == 1 and not spy._burn.playing, "coasting clacks once and the engine is silent")
	player.mode = Player.Mode.GROUND
	player.velocity = Vector3(12, 0, 0)
	pack.skidding = true
	var scrapes := spy.count(cue.SKID)
	var steps := spy.count(cue.STEP)
	_tick(spy, player, 1.3)
	_check(spy.count(cue.SKID) >= scrapes + 2 and spy.count(cue.STEP) == steps, "a long skid scrapes on, without footsteps")
	climber._winch = Tuning.WINCH_FULL * 0.3
	player.rig = Player.Rig.CLIMBER
	_tick(spy, player, 0.1)
	var low: float = spy._winch.pitch_scale
	climber._winch = Tuning.WINCH_FULL
	_tick(spy, player, 0.1)
	_check(spy._winch.playing and spy._winch.pitch_scale > low + 0.3, "the winch groans higher as it winds")
	climber._winch = 0.0
	_tick(spy, player, 0.1)
	_check(not spy._winch.playing, "and stops once let go")
	_discard(spy, player)
	remove_child(guns)
	guns.free()
	var far := Spy.new()
	far.is_local = false
	add_child(far)
	far._build_voices()
	var other := RigBody.make(self, false, Player.Rig.JETPACK)
	other.mode = Player.Mode.GROUND
	other.velocity = Vector3(12, 0, 0)
	_tick(far, other, 0.3)
	_check(far.count(cue.SKID) >= 1 and far.count(cue.STEP) == 0, "their skid is told by their speed")
	_discard(far, other)


# CUES.md gives bots the ranges: every cue's row is the number in the code.
func _check_table() -> void:
	var text := FileAccess.get_file_as_string("res://audio/CUES.md").replace("\r", "")
	for index in range(MoveAudio.Cue.size()):
		var row := "| %s | %d |" % [MoveAudio.Cue.keys()[index], int(MoveAudio.RANGES[index])]
		_check(row in text, "CUES.md says " + row)
	for row: String in ["| ENGINE (ENGINE_RANGE) | %d |" % int(MoveAudio.ENGINE_RANGE), "| PULL (PULL_RANGE) | %d |" % int(MoveAudio.PULL_RANGE),
			"| CABLE, REEL (CABLE_RANGE) | %d |" % int(MoveAudio.CABLE_RANGE)]:
		_check(row in text, "CUES.md says " + row)


func _check_menus() -> void:
	var menus := UiAudio.attach(get_tree())
	await get_tree().process_frame
	await get_tree().process_frame
	_check(menus.is_inside_tree() and menus._voices.is_empty(), "no menu voices on a headless machine")
	menus._build_voices()
	var confirm := Button.new()
	confirm.text = "Rematch"
	var back := Button.new()
	back.text = "Leave"
	add_child(confirm)
	add_child(back)
	confirm.pressed.emit()
	_check(menus._voices[&"confirm"].playing and not menus._voices[&"back"].playing, "a button confirms")
	back.pressed.emit()
	_check(menus._voices[&"back"].playing, "a way out sounds as one")
	back.mouse_entered.emit()
	_check(menus._voices[&"move"].playing, "moving onto a button ticks")
	for cue: StringName in UiAudio.LEVELS:
		var samples := _samples(menus._voices[cue].stream)
		_check(samples.size() < 48000 * 0.15 and absi(samples[-1]) < 100, "%s is short and ends in silence" % cue)
	get_tree().node_added.disconnect(menus._watch)
	for node: Node in [menus, confirm, back]:
		node.queue_free()


# A building between the listener and the source muffles it.
func _check_occlusion() -> void:
	var camera := _camera()
	var wall := StaticBody3D.new()
	wall.collision_layer = Tuning.LEVEL_MASK
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(10, 10, 1)
	shape.shape = box
	wall.add_child(shape)
	add_child(wall)
	wall.position = Vector3(0, 0, -10)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(Spatial.bus_for(camera, Vector3(0, 0, -30)) == Spatial.BLOCKED, "a wall between muffles")
	_check(Spatial.bus_for(camera, Vector3(0, 0, -9.5)) == Spatial.BUS, "a claw on the near face does not")
	remove_child(wall)
	wall.free()
	remove_child(camera)
	camera.free()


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
	guns.set_environment(&"neon") # before _ready, as a caller may
	add_child(guns)
	_check(Place.current == &"neon" and guns._bed.playing, "an environment asked for early is applied")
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
