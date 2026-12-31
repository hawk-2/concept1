extends Node
## Local armour and hit confirmation. Positive angles pan clockwise toward the right.

const GunAudio := preload("res://audio/gun_audio.gd")
const Spatial := preload("res://audio/spatial.gd")
const PAN_STEPS := 16
const SOUND_PATH := "res://audio/feedback/"
const VARIANTS := 4
const VOICES := 4 # a tick is under 100 ms, a headshot under 450 ms
const HIT_DB := -10.0
const KILL_DB := -8.0
const HEAD_DB := -8.0
const CHAIN_MSEC := 500 # a longer pause starts the pitch over
const PITCH_STEP := 0.012
const PITCH_STEPS := 8

var _confirm: AudioStreamPlayer # the voice that confirmed last
var _voices: Array[AudioStreamPlayer] = []
var _kill: AudioStreamPlayer
var _damage: AudioStreamPlayer
var _ticks: Array[AudioStream] = []
var _hurt_pans: Array[AudioStreamWAV] = []
var _eliminated: AudioStream
var _stab_kill: AudioStream # a kill by the heavy stab, which has just landed
var _headshot: AudioStream
var _next_tick: int
var _next_voice: int
var _chain: int # hits in a row, for the slight rise in pitch
var _last_hit_msec := -CHAIN_MSEC * 2


func _ready() -> void:
	if DisplayServer.get_name() != "headless" and not OS.has_feature("dedicated_server"):
		_build_voices()


func hit() -> void:
	if _voices.is_empty():
		return
	var now := Time.get_ticks_msec()
	_chain = mini(_chain + 1, PITCH_STEPS) if now - _last_hit_msec <= CHAIN_MSEC else 0
	_last_hit_msec = now
	# Each hit takes its own voice, so an earlier tick rings out instead of being cut off.
	_confirm = _voices[_next_voice]
	_next_voice = (_next_voice + 1) % _voices.size()
	_confirm.stream = _ticks[_next_tick]
	_next_tick = (_next_tick + 1) % _ticks.size()
	_confirm.volume_db = HIT_DB
	_confirm.pitch_scale = 1.0 + _chain * PITCH_STEP
	_confirm.play()


# Shares the hit voices; four of them outlast its ring at rifle speed.
func headshot() -> void:
	if _voices.is_empty():
		return
	_last_hit_msec = Time.get_ticks_msec()
	_confirm = _voices[_next_voice]
	_next_voice = (_next_voice + 1) % _voices.size()
	_confirm.stream = _headshot
	_confirm.volume_db = HEAD_DB
	_confirm.pitch_scale = randf_range(0.97, 1.03)
	_confirm.play()


func eliminated() -> void:
	if _kill == null:
		return
	_last_hit_msec = -CHAIN_MSEC * 2
	_confirm = _kill
	# The heavy stab that landed in a body just now kills with its own sound, not the plate giving way.
	var stab := Time.get_ticks_msec() - GunAudio.heavy_landed_msec <= roundi(GunAudio.STAB_KILL_WINDOW * 1000.0)
	_kill.stream = _stab_kill if stab else _eliminated
	_kill.play()


func hurt(from_angle: float) -> void:
	if _damage == null:
		return
	var pan := sin(from_angle) * 0.79
	var index := roundi((pan * 0.5 + 0.5) * PAN_STEPS)
	_damage.stream = _hurt_pans[index]
	# The pan says left or right; a shot from the back is muffled as well.
	Spatial.ensure_buses()
	_damage.bus = Spatial.BEHIND if absf(wrapf(from_angle, -PI, PI)) > Spatial.REAR else Spatial.BUS
	_damage.volume_db = -15.0
	_damage.play()


func stop() -> void:
	_last_hit_msec = -CHAIN_MSEC * 2
	if _kill == null:
		return
	for voice: AudioStreamPlayer in _voices:
		voice.stop()
	_kill.stop()
	_damage.stop()


func _build_voices() -> void:
	for index in range(VARIANTS):
		_ticks.append(load(SOUND_PATH + "hit_%d.wav" % index))
	_eliminated = load(SOUND_PATH + "eliminated.wav")
	_stab_kill = load(SOUND_PATH + "knife_heavy_kill.wav")
	_headshot = load(SOUND_PATH + "headshot.wav")
	_make_hurt_pans(load(SOUND_PATH + "hurt.wav"))
	for index in range(VOICES):
		var voice := AudioStreamPlayer.new()
		voice.volume_db = HIT_DB
		voice.bus = &"Combat" # limited bus made by gun_audio.gd
		add_child(voice)
		_voices.append(voice)
	_confirm = _voices[0]
	_kill = AudioStreamPlayer.new()
	_kill.stream = _eliminated
	_kill.volume_db = KILL_DB
	_kill.bus = &"Combat"
	add_child(_kill)
	_damage = AudioStreamPlayer.new()
	_damage.bus = &"Combat"
	add_child(_damage)


func _make_hurt_pans(mono: AudioStreamWAV) -> void:
	var source := mono.data
	for step in range(PAN_STEPS + 1):
		var position := float(step) / PAN_STEPS
		var left := sqrt(1.0 - position)
		var right := sqrt(position)
		var pcm := PackedByteArray()
		pcm.resize(source.size() * 2)
		for offset in range(0, source.size(), 2):
			var sample := source.decode_s16(offset)
			pcm.encode_s16(offset * 2, roundi(sample * left))
			pcm.encode_s16(offset * 2 + 2, roundi(sample * right))
		var stream := AudioStreamWAV.new()
		stream.format = AudioStreamWAV.FORMAT_16_BITS
		stream.mix_rate = mono.mix_rate
		stream.stereo = true
		stream.data = pcm
		_hurt_pans.append(stream)
