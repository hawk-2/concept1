extends Node3D

const Tuning = preload("res://core/tuning.gd")
const HitAudio = preload("res://audio/feedback/hit_audio.gd")
const MoveAudio = preload("res://audio/feedback/move_audio.gd")
const HitEffects = preload("res://combat/hit_effects.gd")
const Player = preload("res://player/player.gd")
const PLAYER_SCENE := preload("res://player/player.tscn")
const MATCH_SCENE := preload("res://game/match_scene.tscn")
const MatchScene = preload("res://game/match_scene.gd")
const STEP := 1.0 / 60.0

class MoveProbe extends MoveAudio:
	var events: Array[int] = []

	# Every one-shot goes through here, including the ones that bypass _cue.
	func _start(stream: AudioStream, kind: Cue, gain: float, pitch: float, at: Vector3) -> void:
		events.append(kind)
		super._start(stream, kind, gain, pitch, at)


@onready var _effects: HitEffects = $HitEffects
var _failures: int


func _ready() -> void:
	if "--capture-feedback" in OS.get_cmdline_user_args():
		await _preview()
		get_tree().quit(int(_failures > 0))
		return
	await _test_hits()
	await _test_movement(true)
	await _test_movement(false)
	_test_effects()
	await _test_match_wiring()
	print("%s Feedback checks finished with %d failure(s)." % ["FAIL" if _failures else "PASS", _failures])
	get_tree().quit(int(_failures > 0))


func _test_hits() -> void:
	var source: AudioStreamWAV = load(HitAudio.SOUND_PATH + "hurt.wav")
	_expect(source.format == AudioStreamWAV.FORMAT_16_BITS and not source.stereo, "Hurt source imports as mono PCM")
	var hit := HitAudio.new()
	add_child(hit)
	if DisplayServer.get_name() == "headless":
		hit.hit()
		hit.eliminated()
		hit.hurt(0.0)
		_expect(hit.get_child_count() == 0 and hit._ticks.is_empty(), "Headless confirmations load no audio")
		hit._build_voices()
	for index in range(6):
		hit.hit()
		_expect(hit._confirm.stream == hit._ticks[index % 4], "Every confirmed hit advances one variant")
		_expect(hit._confirm.stream.get_length() < 0.1, "Tick finishes before the next rifle shot")
		await get_tree().create_timer(0.1).timeout
	hit.eliminated()
	_expect(hit._confirm.stream == hit._eliminated and hit._eliminated.get_length() > 0.1,
		"Kill confirmation uses a separate, heavier sample")
	hit.hurt(PI * 0.5)
	var right := _stereo_energy(hit._damage.stream)
	hit.hurt(-PI * 0.5)
	var left := _stereo_energy(hit._damage.stream)
	hit.hurt(0.0)
	var center := _stereo_energy(hit._damage.stream)
	_expect(right.y > right.x * 3.0 and left.x > left.y * 3.0 and is_equal_approx(center.x, center.y),
		"Hurt routes into the clockwise channel and centers forward")
	_expect(hit.get_child_count() == HitAudio.VOICES + 2 and hit._damage.max_polyphony == 1,
		"Confirmations and damage remain bounded to a fixed set of voices")
	hit.stop()
	hit.hit()
	var first := hit._confirm
	hit.hit()
	_expect(hit._confirm != first and first.playing and hit._confirm.pitch_scale > first.pitch_scale
		and first.pitch_scale == 1.0, "A second hit keeps the first ringing and rises slightly")
	await get_tree().create_timer(0.6).timeout
	hit.hit()
	_expect(hit._confirm.pitch_scale == 1.0, "A pause starts the pitch over")
	hit.stop()
	await get_tree().create_timer(0.15).timeout
	hit.queue_free()
	await get_tree().process_frame


func _stereo_energy(stream: AudioStreamWAV) -> Vector2:
	var energy := Vector2.ZERO
	_expect(stream.format == AudioStreamWAV.FORMAT_16_BITS and stream.stereo, "Hurt pan uses 16-bit stereo PCM")
	var data := stream.data
	for offset in range(0, data.size(), 4):
		energy.x += float(data.decode_s16(offset)) ** 2.0
		energy.y += float(data.decode_s16(offset + 2)) ** 2.0
	return energy


func _test_movement(local: bool) -> void:
	var player := PLAYER_SCENE.instantiate() as Player
	player.is_local = local
	add_child(player)
	player.set_process(false)
	player.set_physics_process(false)
	var move := MoveProbe.new()
	move.is_local = local
	add_child(move)
	if DisplayServer.get_name() == "headless":
		move.update(player, STEP)
		_expect(move.get_child_count() == 0 and move._streams.is_empty(), "Headless movement loads no audio")
		move._build_voices()
	_expect(move.get_child_count() == move._shots.size() + 4, "Movement has its one-shot voices and four loop voices")
	if local:
		_expect(move._shots[0] is AudioStreamPlayer, "Local movement plays flat")
	else:
		_expect(move._shots[0] is AudioStreamPlayer3D and move._afterburner.max_distance == 45.0,
			"Remote movement is positional with a 45 m boost range")

	_state(player, move, Player.Mode.AIR, Vector3.ZERO)
	_state(player, move, Player.Mode.GROUND, Vector3.ZERO)
	_expect(move.events.is_empty(), "Spawn settlement is silent")
	for index in range(18):
		player.camera.bob.x = 0.50 if index < 9 else -0.50
		_state(player, move, Player.Mode.GROUND, Vector3.RIGHT * 9.0)
	_expect(move.events == [MoveAudio.Cue.STEP], "Bob trough or distance triggers one footstep")
	if not local:
		_expect(move._shots.any(func(v: Node) -> bool: return v.max_distance == 35.0), "Remote steps have a 35 m range")

	move.events.clear()
	_state(player, move, Player.Mode.AIR, Vector3.UP * 5.0)
	_state(player, move, Player.Mode.AIR, Vector3.DOWN * 2.0)
	_state(player, move, Player.Mode.AIR, Vector3.DOWN * 11.0)
	_state(player, move, Player.Mode.GROUND, Vector3.ZERO)
	_state(player, move, Player.Mode.AIR, Vector3.DOWN * 9.0)
	_state(player, move, Player.Mode.GROUND, Vector3.ZERO)
	_expect(move.events == [MoveAudio.Cue.JUMP, MoveAudio.Cue.THUD],
		"Jump and fast landing trigger once, including contact chatter")
	_expect(move._shots.all(func(v: Node) -> bool: return v.pitch_scale < 1.03), "Landing pitch uses the pre-contact fall speed")
	move.events.clear()
	for index in range(7):
		_state(player, move, Player.Mode.GROUND, Vector3.ZERO)
	_state(player, move, Player.Mode.AIR, Vector3.DOWN * 2.0)
	_state(player, move, Player.Mode.GROUND, Vector3.ZERO)
	_expect(move.events.is_empty(), "Slow floor contact is silent")

	# The burner runs for the whole flight; boost adds the afterburner layer over it.
	_state(player, move, Player.Mode.FLY, Vector3.UP * 3.0)
	_expect(move._burn_gain > 0.0 and move._burn_gain < 1.0 and move._afterburner_gain == 0.0, "Burner fades in")
	for index in range(8):
		_state(player, move, Player.Mode.FLY, Vector3.UP * 3.0)
	_state(player, move, Player.Mode.FLY, Vector3.RIGHT * 8.0, Vector3.ZERO, true)
	_expect(move._afterburner_gain > 0.0 and move._afterburner_gain < 1.0 and move._burn_gain == 1.0,
		"Afterburner fades in over the burner")
	for index in range(9):
		_state(player, move, Player.Mode.FLY, Vector3.RIGHT * 15.0, Vector3.ZERO, true)
	_expect(move.events == [MoveAudio.Cue.START, MoveAudio.Cue.IGNITE] and move._afterburner_gain == 1.0
		and move._burn_gain == 1.0, "Jet start and ignition never retrigger on sustained state")
	_expect(move._afterburner.playing and move._burn.playing and move._afterburner.volume_db > move._burn.volume_db,
		"Boost is the louder layer")
	_state(player, move, Player.Mode.FLY, Vector3.RIGHT * 8.0)
	_expect(move._afterburner_gain > 0.0 and move._afterburner_gain < 1.0 and move._burn_gain == 1.0
		and move.events.size() == 2, "Releasing boost leaves the burner without replaying start")
	move.events.clear()
	player.set_alive(false)
	for index in range(10):
		move.update(player, STEP)
	_expect(move.events == [MoveAudio.Cue.CUTOUT], "Dying in flight cuts the engine out once")
	_expect(is_zero_approx(move._burn_gain) and is_zero_approx(move._afterburner_gain)
		and not move._burn.playing and not move._afterburner.playing, "Death fades both loops to silence")

	player.set_alive(true)
	player.rig = Player.Rig.CLIMBER
	move.reset()
	move.events.clear()
	_state(player, move, Player.Mode.AIR, Vector3.ZERO)
	_state(player, move, Player.Mode.WALL, Vector3.ZERO, Vector3.BACK)
	for index in range(10):
		_state(player, move, Player.Mode.WALL, Vector3.UP * 10.0, Vector3.BACK)
	_state(player, move, Player.Mode.WALL, Vector3.ZERO, Vector3.RIGHT)
	_state(player, move, Player.Mode.TRANSFER, Vector3(2.96, 0.0, Tuning.WALL_DASH_SPEED))
	_state(player, move, Player.Mode.TRANSFER, Vector3(2.96, 0.0, Tuning.WALL_DASH_SPEED))
	_state(player, move, Player.Mode.WALL, Vector3.ZERO, Vector3.RIGHT)
	_state(player, move, Player.Mode.TRANSFER, Vector3.RIGHT * 15.0)
	_state(player, move, Player.Mode.AIR, Vector3.RIGHT * 13.0)
	# The claws let go as each transfer starts. A remote body hears the kick from the snapshot, just before that.
	var cue := MoveAudio.Cue
	var dash := [cue.RELEASE, cue.DASH] if local else [cue.DASH, cue.RELEASE]
	var leap := [cue.RELEASE, cue.LEAP] if local else [cue.LEAP, cue.RELEASE]
	_expect(move.events == [cue.CATCH, cue.SCRAPE, cue.CORNER] + dash + [cue.CATCH] + leap,
		"Wall catch, climb, corner, dash and leap issue the right edges: %s" % [move.events])
	if not local:
		move.reset()
		move.events.clear()
		_state(player, move, Player.Mode.WALL, Vector3.ZERO, Vector3.RIGHT)
		_state(player, move, Player.Mode.AIR, Vector3(2.96, -0.3, Tuning.WALL_DASH_SPEED))
		_state(player, move, Player.Mode.AIR, Vector3(2.96, -0.5, Tuning.WALL_DASH_SPEED))
		_state(player, move, Player.Mode.WALL, Vector3.ZERO, Vector3.RIGHT)
		_state(player, move, Player.Mode.AIR, Vector3(14.9, -0.4, 0.0))
		_state(player, move, Player.Mode.WALL, Vector3.ZERO, Vector3.RIGHT)
		_state(player, move, Player.Mode.AIR, Vector3.DOWN * 9.0)
		var departures := move.events.filter(func(cue: int) -> bool:
			return cue in [MoveAudio.Cue.DASH, MoveAudio.Cue.LEAP])
		_expect(departures == [MoveAudio.Cue.DASH, MoveAudio.Cue.LEAP],
			"Remote snapshots recover distinct skipped transfers once and keep ordinary drops silent")
	move.reset()
	await get_tree().create_timer(0.15).timeout
	move.queue_free()
	player.queue_free()
	await get_tree().process_frame


func _state(player: Player, move: MoveProbe, mode: int, velocity: Vector3,
		normal: Vector3 = Vector3.ZERO, boost: bool = false) -> void:
	player.position += velocity * STEP
	if player.is_local:
		player.mode = mode
		player.velocity = velocity
		player.wall_n = normal
		player.jetpack.boosting = boost
	else:
		player.apply_net_state({"pos": player.position, "yaw": 0.0, "pitch": 0.0, "vel": velocity,
			"flags": Player.FLAG_BOOST if boost else 0, "mode": mode, "wall_n": normal})
		move.observe_remote_transfer(player)
	move.update(player, STEP)


func _test_match_wiring() -> void:
	var match_scene := MATCH_SCENE.instantiate() as MatchScene
	match_scene.configure(0, false, false)
	add_child(match_scene)
	_expect(match_scene._hud != null, "Match HUD initializes for the feedback wiring check")
	if match_scene._hud == null:
		match_scene.queue_free()
		return
	match_scene._on_spawn(0, match_scene._arena.get_spawn_transform(0), Player.Rig.JETPACK, 1)
	var audio := match_scene._hit_audio
	if audio._confirm == null:
		audio._build_voices()
	var origin := match_scene._local.get_eye_position()
	match_scene._on_shot(0, origin, origin + Vector3.FORWARD * 5.0, false, false)
	_expect(audio._next_tick == 0 and match_scene._hit_fx._sparks.count == 0,
		"Misses do not play confirmation audio or spawn armour effects")
	match_scene._on_shot(2, origin, origin + Vector3.FORWARD * 5.0, true, false)
	_expect(audio._next_tick == 0 and match_scene._hit_fx._sparks.count == 8,
		"Authoritative practice shot spawns armour effects without a duplicate confirmation")
	match_scene._on_hit(2, false, false)
	_expect(audio._next_tick == 1 and audio._confirm.stream == audio._ticks[0],
		"Confirmed hit plays one tick")
	match_scene._on_elimination(0, 1)
	_expect(not audio._confirm.playing, "Death stops the outgoing confirmation")
	match_scene._on_damage(origin + Vector3.RIGHT * 4.0, 25, false)
	var expected_hurt := audio._hurt_pans[roundi(0.895 * HitAudio.PAN_STEPS)]
	_expect(audio._damage.stream == expected_hurt, "Fatal damage after elimination still pans right")
	var next_state := Net.match_state.duplicate()
	next_state.match_id += 1
	match_scene._on_match_state(next_state)
	_expect(not audio._damage.playing and match_scene._hit_fx._sparks.count == 0,
		"Round reset clears feedback")
	match_scene._on_hit(1, false, false)
	match_scene._on_leave("Left session")
	_expect(not audio._confirm.playing, "Leaving stops active confirmation audio")
	# Let the audio server retire stopped playback before the headless runner exits.
	await get_tree().create_timer(0.15).timeout
	match_scene.queue_free()
	await get_tree().process_frame


func _test_effects() -> void:
	var node_count := _effects.get_child_count()
	_expect(not _effects.is_processing(), "Particles sleep when idle")
	_effects.body_hit(Vector3.ZERO, Vector3.FORWARD)
	_expect(_effects._sparks.count == 8 and _effects._fragments.count == 4 and _effects._smoke.count == 0,
		"Body hits emit a small dry armour burst")
	for index in range(8):
		_expect(_effects._sparks.slots[index].velocity.z > 0.0, "Impact sparks rebound toward the shooter")
	_effects._process(0.31)
	_expect(not _effects.is_processing(), "Body burst retires in 310 ms")
	_effects.elimination(Vector3.ZERO)
	_expect(_effects._sparks.count == 24 and _effects._fragments.count == 15 and _effects._smoke.count == 5,
		"Elimination uses a larger burst with smoke")
	for index in range(12):
		_effects.elimination(Vector3.RIGHT * index)
	_expect(_effects._sparks.count == HitEffects.SPARK_COUNT and _effects._smoke.count == HitEffects.SMOKE_COUNT
		and _effects._fragments.count == HitEffects.FRAGMENT_COUNT and _effects.get_child_count() == node_count,
		"Pool saturation reuses existing resources")
	_effects._process(0.65)
	_expect(not _effects.is_processing(), "Elimination expires in 650 ms")
	_effects.elimination(Vector3.ZERO)
	_effects.clear()
	_expect(_effects._sparks.count == 0 and _effects._fragments.count == 0 and _effects._smoke.count == 0,
		"Clear retires a whole burst immediately")


func _preview() -> void:
	var camera := Camera3D.new()
	camera.position = Vector3(0.80, 1.64, 3.25)
	camera.fov = 26.0
	add_child(camera)
	camera.current = true
	camera.look_at(Vector3(0.04, 1.28, 0.0))

	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("#3e3a36")
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("#cbd0df")
	world.environment.ambient_light_energy = 0.55
	add_child(world)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-39.0, 24.0, -15.0)
	key.light_color = Color("#fff0d9")
	key.light_energy = 0.92
	add_child(key)

	_slab(Vector3(0, 1.4, -0.82), Vector3(12, 4, 0.20), Color("#494644"), 0.0)
	_slab(Vector3(0, -0.10, 0), Vector3(12, 0.20, 8), Color("#494444"), 0.0)
	_slab(Vector3(0, 0.52, -0.07), Vector3(0.18, 1.09, 0.19), Color("#404246"), 0.25)
	_slab(Vector3(0, 1.23, -0.09), Vector3(0.77, 0.82, 0.24), Color("#1f2428"), 0.45)
	_slab(Vector3(0.0, 1.24, 0.036), Vector3(0.67, 0.7, 0.075), Color("#626668"), 0.54)
	for side in [-1.0, 1.0]:
		_slab(Vector3(side * 0.23, 1.21, 0.085), Vector3(0.065, 0.51, 0.04), Color("#35383b"), 0.4)
		for y in [1.04, 1.43]:
			_slab(Vector3(side * 0.23, y, 0.113), Vector3(0.026, 0.02, 0.026), Color("#90918b"), 0.3)

	_effects._rng.seed = 271
	var strike := Vector3(0.055, 1.31, 0.090)
	_effects.body_hit(strike, Vector3(-0.12, -0.32, -1.0))
	_effects.set_process(false)
	_effects._process(0.057)
	await _capture("fx_body_hit.png")

	_effects.clear()
	_effects._rng.seed = 997
	_effects.elimination(strike + Vector3.BACK * 0.13)
	_effects.set_process(false)
	_effects._process(0.079)
	await _capture("fx_elimination.png")


func _slab(at: Vector3, size: Vector3, color: Color, metal: float) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metal
	material.roughness = 0.67
	mesh.material = material
	var slab := MeshInstance3D.new()
	slab.mesh = mesh
	slab.position = at
	add_child(slab)


func _capture(file: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var directory := ProjectSettings.globalize_path("res://../../shots").simplify_path()
	var destination := directory.path_join(file)
	_expect(DirAccess.make_dir_recursive_absolute(directory) == OK
		and get_viewport().get_texture().get_image().save_png(destination) == OK, "Capture " + destination)
	print("Captured ", destination)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)
