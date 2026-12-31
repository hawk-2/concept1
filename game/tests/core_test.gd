extends Node3D

const PlayerCommand = preload("res://player/player_command.gd")
const Player = preload("res://player/player.gd")
const Tuning = preload("res://core/tuning.gd")
const Duel = preload("res://match/duel.gd")
const DELTA := 1.0 / 60.0
const LOOK_YAW := 0.35
const LOOK_PITCH := -0.25

@onready var player: Player = $Player

var _failed: int
var _tick: int
var _shot_origin: Vector3
var _shot_ticks: Array[int] = []
var _last_shot_direction: Vector3
var _reloaded: int
var _reload_tick: int


func _ready() -> void:
	player.fire_requested.connect(_on_shot)
	player.reload_started.connect(_on_reload)
	await _test_movement()
	await _test_drop()
	await _test_crouch_and_aim()
	await _test_carbine()
	await _test_recoil()
	await _test_spread()
	await _test_camera_motion()
	await _test_jetpack_weight()
	await _test_tank()
	await _test_heavy_turns()
	await _test_strafe_bonus()
	await _test_weapon_speed()
	await _test_ceiling()
	await _test_no_ceiling()
	await _test_weapon_input()
	await _test_fresh_press()
	await _test_remote()
	await _test_smooth_view()
	_test_practice_rig()
	print("Core checks finished with %d failure(s)." % _failed)
	get_tree().quit(0 if _failed == 0 else 1)


# The rules behind the menu's rig choice: the player takes it, the bot the other.
func _test_practice_rig() -> void:
	for rig: int in [0, 1]:
		var duel := Duel.new()
		var dealt := {}
		duel.spawned.connect(func(slot: int, dealt_rig: int, _life: int) -> void: dealt[slot] = dealt_rig)
		duel.configure({"bind": "127.0.0.1", "countdown": "0"})
		duel.add_player(0)
		duel.choose_rig(0, rig)
		duel.add_player(1)
		_expect(dealt[0] == rig and dealt[1] == 1 - rig, "Rig %d: the player spawns in it, the bot in the other" % rig)
		duel.tick(0.1)
		dealt.clear()
		duel.choose_rig(0, 1 - rig)
		_expect(dealt.get(0) == 1 - rig and dealt.get(1) == rig, "A change in the match respawns both, swapped")
		duel.choose_rig(1, 1 - rig)
		_expect(duel.state.rigs == [1 - rig, rig], "The bot cannot pick")
		for i in Duel.SCORE_LIMIT:
			duel.lives[1].health = 1
			duel.hit(1, 0)
		duel.vote(0, duel.state.match_id, duel.lives[0].id)
		duel.vote(1, duel.state.match_id, duel.lives[1].id)
		_expect(duel.state.phase != "ended" and duel.state.rigs == [1 - rig, rig], "A practice rematch keeps the pick")
		duel.remove_player(1)
		_expect(duel.state.rigs == [1 - rig, rig], "The pick holds if the bot drops")
		var online := Duel.new()
		online.configure({})
		online.add_player(0)
		online.add_player(1)
		online.choose_rig(0, rig)
		_expect(online.state.rigs == [0, 1], "An online duel ignores a preference")


func _test_movement() -> void:
	_full_tank = true # running light would change every thrust
	await _respawn()
	var start := player.global_position
	var cmd := _command()
	cmd.move = Vector2.RIGHT
	for _i in range(60):
		await _step(cmd)
	var ground_speed := start.distance_to(player.global_position)
	_expect(player.mode == Player.Mode.GROUND and absf(ground_speed - 6.6) < 0.02,
		"Ground speed is %.2f m/s" % ground_speed)
	await _respawn()
	await _takeoff()
	_expect(player.mode == Player.Mode.FLY, "A second press of Space in the air starts flight")
	player.global_position = Vector3(0.0, 20.0, 0.0)
	player.velocity = Vector3.ZERO

	cmd = _command()
	cmd.boost = true
	cmd.move = Vector2.UP
	for _i in range(30):
		await _step(cmd)
	_expect(player.mode == Player.Mode.FLY and absf(player.velocity.z + 11.0) < 0.01 and not player.jetpack.boosting,
		"The boost input does nothing: flight holds 11 m/s cruise")

	cmd.boost = false
	cmd.move = Vector2.DOWN
	for _i in range(27):
		await _step(cmd)
	var still_turning := player.velocity.z < 10.9
	for _i in range(2):
		await _step(cmd)
	_expect(still_turning and player.velocity.z >= 10.9,
		"A full cruise reversal takes 0.48 s: brake to 3 m/s, then the kick the new way")

	cmd.move = Vector2.UP
	cmd.descend = true
	player.global_position.y = 40.0
	player.jetpack.fuel = 1.0
	for _i in range(110):
		await _step(cmd)
	_expect(player.velocity.is_equal_approx(Vector3(0.0, -11.0, -11.0)),
		"Cruise descent maintains 11 m/s forward and 11 m/s down")
	cmd.move = Vector2(1.0, -1.0)
	cmd.descend = false
	cmd.ascend = true
	for _i in range(31):
		await _step(cmd)
	_expect(absf(Vector2(player.velocity.x, player.velocity.z).length() - 11.825) < 0.01
		and absf(player.velocity.y - 9.0) < 0.01,
		"Horizontal diagonals cap at 11.83 m/s, half the strafe bonus, while rising at 9 m/s")
	for _i in range(20):
		await _step(_command())
	_expect(player.velocity.y == 0.0 and player.velocity.length() > 0.0,
		"Height settles before the horizontal cruise glide")
	for _i in range(2):
		await _step(_command())
	start = player.global_position
	await _step(_command())
	_expect(player.velocity == Vector3.ZERO and player.global_position == start,
		"A diagonal cruise stops in 0.38 s and hovers exactly still")

	_full_tank = false
	await _test_flight_contacts()
	await _test_keys()
	await _test_held_takeoff()


func _test_keys() -> void:
	_expect(not InputMap.has_action(&"boost"), "There is no boost action")
	_press_key(KEY_SPACE, true)
	_expect(Input.is_action_pressed(&"jump") and Input.is_action_pressed(&"ascend")
		and not Input.is_action_pressed(&"descend"), "Space jumps and rises")
	for key: Key in [KEY_SHIFT, KEY_CTRL, KEY_C]:
		var label := OS.get_keycode_string(key)
		_press_key(key, true)
		_expect(Input.is_action_pressed(&"descend") and Input.is_action_pressed(&"ascend"),
			"%s registers while Space is held" % label)
		_expect(Input.is_action_pressed(&"crouch") == (key != KEY_SHIFT), "%s crouch binding" % label)
		_expect(Input.is_action_pressed(&"grab") == (key == KEY_SHIFT), "%s grab binding" % label)
		_press_key(key, false)
		_expect(not Input.is_action_pressed(&"descend"), "Releasing %s stops the descent" % label)
	_press_key(KEY_SPACE, false)

	# What the sampled command carries, on the ground and in the air.
	await _respawn()
	player.look_without_capture = true
	_press_key(KEY_CTRL, true)
	var cmd := player.sample_command()
	_expect(cmd.crouch and cmd.descend and not cmd.boost, "Ctrl on the ground crouches")
	player.global_position = Vector3(0.0, 8.0, 0.0)
	await _step(_command())
	cmd = player.sample_command()
	_expect(not cmd.crouch and cmd.descend, "Ctrl in the air only descends")
	_press_key(KEY_CTRL, false)
	player.look_without_capture = false


# Holding Space is enough: no second press.
func _test_held_takeoff() -> void:
	await _respawn()
	var cmd := _command()
	cmd.jump = true
	cmd.ascend = true
	cmd.jump_pressed = true
	await _step(cmd)
	cmd.jump_pressed = false
	for _i in range(40):
		await _step(cmd)
	_expect(player.jetpack.flying and player.mode == Player.Mode.FLY
		and absf(player.velocity.y - Tuning.FLIGHT_RISE_SPEED) < 0.01, "Holding Space jumps, then rises on the engine")
	await _respawn()
	cmd.jump_pressed = true
	await _step(cmd)
	for _i in range(40):
		await _step(_command())
	_expect(not player.jetpack.flying and player.mode == Player.Mode.GROUND, "A tap of Space is only a jump")


func _test_flight_contacts() -> void:
	# The overhang supplies both a wall face and a roof.
	player.global_position = Vector3(6.5, 1.5, 0.0)
	var cmd := _command()
	cmd.move = Vector2.RIGHT
	for _i in range(24):
		await _step(cmd)
	_expect(player.get_slide_collision_count() > 0 and absf(player.velocity.x) < 0.01,
		"Hitting a wall spends the inward flight speed")
	cmd.move = Vector2.LEFT
	await _step(cmd)
	_expect(player.velocity.x < -0.5 and player.velocity.x > -3.0,
		"Leaving a wall builds fresh speed")

	player.global_position = Vector3(10.0, 0.20, 0.0)
	player.velocity = Vector3(0.0, 9.0, 0.0)
	cmd.move = Vector2.RIGHT
	cmd.ascend = true
	await _step(cmd)
	_expect(player.get_slide_collision_count() > 0 and absf(player.velocity.y) < 0.01
		and player.velocity.x > 0.0, "Hitting a roof clips lift and keeps lateral thrust")

	player.global_position = Vector3(0.0, 2.0, 0.0)
	player.velocity = Vector3.ZERO
	cmd.move = Vector2.ZERO
	cmd.ascend = false
	cmd.descend = true
	for _i in range(30):
		await _step(cmd)
	_expect(player.mode == Player.Mode.GROUND and not player.jetpack.flying, "Descending to the ground ends flight")


func _test_drop() -> void:
	await _respawn()
	await _takeoff()
	var cmd := _command()
	cmd.ascend = true
	for _i in range(40):
		await _step(cmd)
	await _cut_engine()
	_expect(not player.jetpack.flying and player.mode == Player.Mode.AIR and player.velocity.y <= Tuning.CUT_RISE_KEEP,
		"Double-tap descend in flight cuts the jetpack")
	var height := player.global_position.y
	for _i in range(10):
		await _step(_command())
	_expect(player.global_position.y < height and player.velocity.y < -4.0, "The player falls after the drop")
	await _takeoff()
	_expect(player.jetpack.flying and player.mode == Player.Mode.FLY, "Another double tap restarts flight mid-air")


func _test_crouch_and_aim() -> void:
	await _respawn()
	var cmd := _command(LOOK_YAW, LOOK_PITCH)
	cmd.ads = true
	await _step(cmd)
	var ground_aim := player.get_aim_direction()
	await _takeoff(LOOK_YAW, LOOK_PITCH)
	await _step(cmd)
	var fly_aim := player.get_aim_direction()
	cmd.move = Vector2.RIGHT
	await _step(cmd)
	var moving_aim := player.get_aim_direction()
	cmd.crouch = true
	cmd.fire = true
	await _step(cmd)
	_expect(player.crouched and ground_aim.is_equal_approx(fly_aim)
		and ground_aim.is_equal_approx(moving_aim),
		"Aim direction is identical on ground, in flight and at speed")
	_expect(ground_aim.is_equal_approx(_last_shot_direction),
		"Firing in flight, crouched and in ADS preserves the aim direction")
	_expect(player.get_hud_state()["ads"] and player.camera.fov < Settings.fov,
		"ADS zooms during traversal")
	_expect(absf(player.get_eye_position().y - player.global_position.y - 0.8) < 0.001,
		"Air crouch lowers the viewpoint while leaving flight active")

	player.global_position = Vector3(10.0, 1.0, 0.0)
	player.velocity = Vector3.ZERO
	cmd.move = Vector2.ZERO
	cmd.crouch = false
	cmd.fire = false
	await _step(cmd)
	_expect(player.crouched and player.mode == Player.Mode.FLY and absf(player.global_position.y - 1.0) < 0.01,
		"Air crouch holds under an overhang and preserves hover altitude")
	cmd.yaw = 0.0
	cmd.move = Vector2.RIGHT
	for _i in range(28):
		await _step(cmd)
	_expect(not player.crouched and player.mode == Player.Mode.FLY,
		"Standing resumes once clear of the overhang")


func _test_carbine() -> void:
	await _respawn()
	_shot_ticks.clear()
	var cmd := _command(LOOK_YAW, LOOK_PITCH)
	cmd.fire = true
	var interval := roundi(Tuning.FIRE_INTERVAL / DELTA)
	var reload_ticks := roundi(Tuning.RELOAD_DURATION / DELTA)
	var burst := interval * (Tuning.MAGAZINE_SIZE - 1) + 2
	for _i in range(burst):
		await _step(cmd)
	_expect(_shot_ticks.size() == 30, "Held trigger empties exactly 30 rounds")
	var cadence_ok := true
	for index in range(_shot_ticks.size()):
		cadence_ok = cadence_ok and absi(_shot_ticks[index] - _shot_ticks[0] - index * interval) <= 1
	_expect(cadence_ok, "Rifle fires every 0.1 s within one physics tick")
	_expect(_shot_ticks[0] == _tick - burst + 1, "The first shot fires on the first trigger tick")
	_expect(_reloaded == 1 and player.get_hud_state()["reloading"], "An empty magazine reloads by itself")
	while _tick < _reload_tick + reload_ticks - 1:
		await _step(cmd)
	_expect(_shot_ticks.size() == 30 and player.carbine.ammo == 0, "Reload blocks firing before 1.6 s")
	await _step(cmd)
	_expect(_shot_ticks.size() == 31 and player.carbine.ammo == 29,
		"Reload replenishes the magazine and allows fire at 1.6 s")
	cmd.fire = false
	cmd.reload_pressed = true
	await _step(cmd)
	_expect(_reloaded == 2 and player.get_hud_state()["reloading"], "R reloads a partly used magazine")
	player.set_ammo(4)
	_expect(player.get_hud_state()["ammo"] == 4, "Server ammo sync updates the carbine and HUD")


var _recoil_drift: float # widest sideways excursion during a burst, in degrees


func _test_spread() -> void:
	await _respawn()
	var carbine = player.carbine
	carbine.ads = false
	player.velocity = Vector3.ZERO
	_expect(is_equal_approx(rad_to_deg(carbine.spread(player)), 0.6), "Standing hip spread is 0.6 degrees")
	player.velocity = Vector3(30, 0, 0)
	_expect(is_equal_approx(rad_to_deg(carbine.spread(player)), 1.1), "Moving spread stops at 1.1 degrees")
	var widest := 0.0
	for i in range(300):
		widest = maxf(widest, Vector3.FORWARD.angle_to(carbine._scatter(Vector3.FORWARD, carbine.spread(player))))
	_expect(widest <= deg_to_rad(1.1) + 0.0001 and widest > deg_to_rad(0.8), "Shots stay inside the cone (%.3f)" % rad_to_deg(widest))
	carbine.ads = true
	_expect(carbine.spread(player) == 0.0, "Sights are exact")
	await _respawn()
	carbine.ads = false
	var before := player.pitch
	carbine.flinch(true)
	var peak := 0.0
	for i in range(20):
		await _step(_command(player.yaw, player.pitch))
		peak = maxf(peak, rad_to_deg(player.pitch - before))
	_expect(peak > 1.2 and peak < 1.9 and absf(player.pitch - before) < 0.0001,
		"A head hit flinches the aim (%.2f degrees) and puts it back" % peak)
	await _respawn()


func _test_recoil() -> void:
	var burst := func(ads: bool, count: int) -> Vector2:
		await _respawn()
		_recoil_drift = 0.0
		for _i in range(count * roundi(Tuning.FIRE_INTERVAL / DELTA)):
			var cmd := _command(player.yaw, player.pitch)
			cmd.fire = true
			cmd.ads = ads
			await _step(cmd)
			_recoil_drift = maxf(_recoil_drift, absf(rad_to_deg(player.yaw)))
		return Vector2(rad_to_deg(player.yaw), rad_to_deg(player.pitch))
	var first: Vector2 = await burst.call(false, 10)
	_expect(first.y > 4.3 and first.y < 4.7 and absf(first.x) < 0.25,
		"Ten shots lift the aim about 4.5 degrees with little drift (%.2f, %.3f degrees)" % [first.y, first.x])
	for _i in range(40):
		await _step(_command(player.yaw, player.pitch))
	_expect(absf(player.pitch) < 0.0005, "The aim settles back after the burst")
	var second: Vector2 = await burst.call(false, 10)
	_expect(first.distance_to(second) < 0.01, "The recoil pattern repeats exactly")
	var sighted: Vector2 = await burst.call(true, 10)
	_expect(sighted.y < first.y, "Aiming down sights reduces recoil")
	var magazine: Vector2 = await burst.call(false, Tuning.MAGAZINE_SIZE)
	_expect(absf(magazine.y - 9.06) < 0.05, "A full magazine climbs about 9 degrees (%.2f)" % magazine.y)
	_expect(magazine.x > -0.25 and magazine.x < 0.25 and _recoil_drift < 0.25,
		"The pattern stays under a quarter of a degree sideways (ends %.3f, widest %.3f)" % [magazine.x, _recoil_drift])
	for _i in range(60):
		await _step(_command(player.yaw, player.pitch))
	# Only the climb returns; the tiny weave is left where it landed.
	_expect(absf(player.pitch) < 0.0005 and absf(rad_to_deg(player.yaw)) < 0.25,
		"The aim settles back within a second of a full magazine (pitch %.4f, yaw %.3f degrees)" %
		[rad_to_deg(player.pitch), rad_to_deg(player.yaw)])

	# A player who pulls down by hand keeps that aim.
	await burst.call(false, 10)
	var held := player.pitch - deg_to_rad(5.0)
	await _step(_command(player.yaw, held))
	for _i in range(40):
		await _step(_command(player.yaw, player.pitch))
	_expect(absf(player.pitch - held) < 0.0005, "Pulling down by hand is never undone")


func _test_camera_motion() -> void:
	await _respawn()
	var aligned := true
	var close := true
	for index in range(90):
		var cmd := _command(LOOK_YAW, LOOK_PITCH)
		cmd.move = Vector2(1.0, -1.0).normalized()
		cmd.jump_pressed = index == 30
		await _step(cmd)
		await get_tree().process_frame
		aligned = aligned and (-player.camera.global_basis.z).dot(player.get_aim_direction()) > 0.9999999
		close = close and player.camera.view_shift.length() <= 0.0901
	_expect(aligned, "Camera motion never turns the crosshair off the aim")
	_expect(close, "Camera motion stays within 9 cm of the eye")
	_shot_origin = Vector3.INF
	var fire := _command(LOOK_YAW, LOOK_PITCH)
	fire.fire = true
	var eye := player.camera.shift
	var feet := player.global_position
	await _step(fire)
	var from := feet + player.head.position + player.head.global_basis * eye
	_expect(_shot_origin.is_finite() and _shot_origin.distance_to(from) < 0.02,
		"Shots preserve the tick-start eye and base camera sway")


func _test_jetpack_weight() -> void:
	var motion := Settings.camera_motion
	Settings.camera_motion = 1.0
	await _respawn()
	player.set_process(false)
	await _takeoff(LOOK_YAW, LOOK_PITCH)
	player.camera.update(player, DELTA)
	_expect(player.camera.view_shift.z - player.camera.shift.z > 0.01, "Ignition kicks the drawn jetpack camera")

	var cmd := _command(LOOK_YAW, LOOK_PITCH)
	cmd.move = Vector2.UP
	for _i in range(20):
		await _step(cmd)
		player.camera.update(player, DELTA)
	# A wish 45 degrees off the motion steers: the camera trails the sideways change and rolls into it.
	cmd.move = Vector2(1.0, -1.0)
	await _step(cmd)
	player.camera.update(player, DELTA)
	player._place_view()
	_expect(player.camera.view_shift.x < player.camera.shift.x and player.camera.roll < 0.0,
		"The camera trails and rolls into the direction change")
	var origin := player.get_shot_origin()
	var aim := player.get_aim_direction()
	var eye := player.global_position + player.head.position + player.head.global_basis * player.camera.shift
	_expect(eye.is_equal_approx(origin) and player.camera.view_shift != player.camera.shift
		and (-player.camera.global_basis.z).is_equal_approx(aim),
		"Jetpack camera weight leaves both the eye ray and crosshair direction unchanged")
	cmd.ads = true
	cmd.fire = true
	await _step(cmd)
	_expect(_shot_origin.is_equal_approx(origin) and _last_shot_direction.is_equal_approx(aim),
		"A shot fired while the camera trails follows the same ray")
	Settings.camera_motion = 0.0
	player.camera.update(player, DELTA)
	_expect(player.camera.view_shift == Vector3.ZERO and is_zero_approx(player.camera.roll),
		"Zero camera motion disables the jetpack weight in flight")
	Settings.camera_motion = 1.0

	player.jetpack.reset()
	var dips: Array[float] = []
	for speed in [5.0, 16.0]:
		player.camera.reset()
		player.mode = Player.Mode.AIR
		player.velocity = Vector3.DOWN * speed
		player.camera.update(player, DELTA)
		player.mode = Player.Mode.GROUND
		player.velocity = Vector3.ZERO
		player.camera.update(player, DELTA)
		dips.append(player.camera.view_shift.y - player.camera.shift.y)
	_expect(dips[1] < dips[0] and dips[0] < 0.0, "Harder landings add a firmer visual dip")
	player.set_process(true)
	Settings.camera_motion = motion


func _test_weapon_input() -> void:
	await _respawn()
	player.look_without_capture = true
	var primary := Settings.primary
	Settings.primary = Tuning.Weapon.SNIPER
	_expect(player.sample_command().primary == Tuning.Weapon.SNIPER, "Commands carry the configured primary")
	Settings.primary = primary
	var keys: Array[Key] = [KEY_2, KEY_3, KEY_1, KEY_Q, KEY_Q]
	var slots: Array[int] = [1, 2, 0, 2, 0]
	for i in range(keys.size()):
		var key := keys[i]
		var expected := slots[i]
		_press_key(key, true)
		var requested := player.sample_command().weapon
		_press_key(key, true, true)
		var once := player.sample_command().weapon == -1
		_press_key(key, false)
		_expect(requested == expected and once and player.sample_command().weapon == -1,
			"%s requests slot %d once" % [OS.get_keycode_string(key), expected])
	for button: MouseButton in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var expected := Player.WeaponSlot.KNIFE if button == MOUSE_BUTTON_WHEEL_UP else Player.WeaponSlot.PRIMARY
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.pressed = true
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		_expect(player.sample_command().weapon == expected and player.sample_command().weapon == -1,
			"Wheel button %d wraps to slot %d once" % [button, expected])
		event = event.duplicate() as InputEventMouseButton
		event.pressed = false
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		_expect(player.sample_command().weapon == -1, "Wheel release makes no slot request")
	var scripted := _command()
	scripted.weapon = Player.WeaponSlot.PISTOL
	await _step(scripted)
	var held: Variant = player.carbine.get(&"weapon")
	_expect(player._weapon_slot == Player.WeaponSlot.PISTOL
		and player.weapon == (held if held is int else Tuning.Weapon.RIFLE),
		"Scripted commands select slots directly and publish the carbine's held weapon")
	player.look_without_capture = false


# What was held when the last life ended does nothing in the new one until it is pressed again.
func _test_fresh_press() -> void:
	await _respawn()
	player.look_without_capture = true
	var hold := func(down: bool) -> void:
		for key: Key in [KEY_SPACE, KEY_SHIFT, KEY_CTRL, KEY_W]:
			_press_key(key, down)
		for button: MouseButton in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			var event := InputEventMouseButton.new()
			event.button_index = button
			event.pressed = down
			Input.parse_input_event(event)
		Input.flush_buffered_events()
	hold.call(true)
	var cmd := player.sample_command()
	_expect(cmd.fire and cmd.ads and cmd.jump and cmd.descend and cmd.grab, "Held keys and buttons act in this life")
	await _step(cmd)
	player.set_alive(false)
	for rig: int in [Player.Rig.JETPACK, Player.Rig.CLIMBER]:
		player.respawn(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.02, 0.0)), rig)
		_shot_ticks.clear()
		var quiet := true
		for _i in range(30):
			await get_tree().physics_frame
			cmd = player.sample_command()
			quiet = quiet and not (cmd.fire or cmd.ads or cmd.jump or cmd.ascend or cmd.descend or cmd.crouch or cmd.grab
				or cmd.jump_pressed or cmd.grab_pressed)
			player.step(cmd, DELTA)
		_expect(quiet and _shot_ticks.is_empty() and player.is_on_floor(),
			"Fire, aim, Space and Shift held through a respawn do nothing (rig %d)" % rig)
		_expect(cmd.move.y < -0.9, "W held through it still walks")
	hold.call(false)
	player.sample_command()
	hold.call(true)
	cmd = player.sample_command()
	_expect(cmd.fire and cmd.ads and cmd.jump and cmd.ascend and cmd.descend and cmd.grab, "Pressed again they all work")
	hold.call(false)
	player.look_without_capture = false


func _test_remote() -> void:
	var scene := preload("res://player/player.tscn")
	var puppet: Player = scene.instantiate()
	puppet.is_local = false
	add_child(puppet)
	puppet.respawn(Transform3D(Basis.IDENTITY, Vector3(0.0, 3.0, 0.0)), Player.Rig.JETPACK)
	var state := {
		"pos": Vector3(0.0, 3.0, 0.0), "vel": Vector3.RIGHT * 13.0, "yaw": 0.0,
		"pitch": 0.0, "mode": Player.Mode.FLY, "flags": Player.FLAG_CROUCH,
		"wall_n": Vector3.ZERO,
	}
	puppet.apply_net_state(state)
	state["pos"] = Vector3(3.0, 3.0, 0.0)
	player.weapon = Tuning.Weapon.KNIFE
	state["weapon"] = player.get_net_state()["weapon"]
	puppet.apply_net_state(state)
	for _i in range(3):
		await get_tree().physics_frame
	_expect(puppet.global_position.x > 0.0 and puppet.global_position.x < 3.0
		and puppet.crouched and puppet.get_net_state()["flags"] == state["flags"]
		and not puppet.is_boosting(),
		"Remote jetpack interpolates and shows transmitted crouch")
	_expect(puppet.weapon == Tuning.Weapon.KNIFE and puppet.get_net_state()["weapon"] == Tuning.Weapon.KNIFE
		and is_equal_approx(puppet.speed_scale(), Tuning.WEAPONS[Tuning.Weapon.KNIFE].speed),
		"The held weapon and its speed scale survive a snapshot round trip")
	puppet.set_alive(false)
	_expect(not puppet.is_visible_in_tree() and puppet.collision_layer == 0, "Death removes the puppet from view and collision")
	puppet.queue_free()


func _test_smooth_view() -> void:
	var motion := Settings.camera_motion
	Settings.camera_motion = 0.0
	await _respawn()
	await _takeoff()
	player.look_without_capture = true
	var sens := Settings.look_scale(false)

	# The next rendered frame shows the turn, before any tick has taken it.
	player._mouse_motion = Vector2(40, -12)
	player._process(0.004)
	var shown := Vector2(player.camera.global_rotation.y, player.camera.global_rotation.x)
	_expect(shown.distance_to(Vector2(-40, 12) * sens) < 0.00001 and is_zero_approx(player.yaw),
		"Mouse look shows in the very next frame")
	var cmd := player.sample_command()
	player.step(cmd, DELTA)
	player._process(0.004)
	_expect(Vector2(player.yaw, player.pitch).distance_to(shown) < 0.00001
		and Vector2(player.camera.global_rotation.y, player.camera.global_rotation.x).distance_to(shown) < 0.00001,
		"The tick takes the same turn and the view does not move twice")

	await get_tree().physics_frame
	var start := Vector2(player.yaw, player.pitch)
	for tick in range(5):
		for _frame in range(4):
			player._mouse_motion += Vector2(3, 1)
			player._process(0.004)
		player.step(player.sample_command(), DELTA)
		await get_tree().physics_frame
	_expect((Vector2(player.yaw, player.pitch) - start).distance_to(Vector2(-60, -20) * sens) < 0.00001,
		"Ticks carry exactly the mouse travel of the frames")

	# Position: between the last two ticks.
	var strafe := _command()
	strafe.move = Vector2.LEFT # away from the overhang
	for _i in range(30):
		await _step(strafe)
	await get_tree().physics_frame
	var before := player.global_position
	player.step(strafe, DELTA)
	var after := player.global_position
	player._process(0.004)
	var drawn := before.lerp(after, Engine.get_physics_interpolation_fraction())
	_expect(before.distance_to(after) > 0.15 and player.view_position().is_equal_approx(drawn)
		and player.camera.global_position.distance_to(drawn + player.head.position) < 0.0001,
		"The camera is drawn between the last two tick positions")

	# Firing at full strafe speed.
	strafe.fire = true
	strafe.ads = true # sights are exact, so the direction is the aim
	await get_tree().physics_frame
	player._process(0.004)
	var seen := player.camera.global_position
	before = player.global_position
	var aim := player.get_aim_direction()
	_shot_origin = Vector3.INF
	player.step(strafe, DELTA)
	var off := (_shot_origin - seen).slide(aim).length()
	_expect(_shot_origin.distance_to(before + player.head.position) < 0.0001
		and _last_shot_direction.is_equal_approx(aim)
		and off <= Tuning.FLIGHT_SPEED * (1.0 + Tuning.FLIGHT_STRAFE_BONUS) * DELTA + 0.0001,
		"A shot leaves the tick-start eye along the aim, %.1f cm beside the drawn crosshair" % (off * 100.0))

	# Nothing glides after a jump in place.
	await get_tree().physics_frame
	player.step(_command(), DELTA)
	player.global_position += Vector3(20.0, 0.0, 0.0)
	player._process(0.004)
	_expect(player.view_position().is_equal_approx(player.global_position), "A teleport is drawn at once")
	await _step(strafe)
	player.respawn(Transform3D(Basis.IDENTITY, Vector3(30.0, 0.02, 30.0)), Player.Rig.JETPACK)
	player._process(0.004)
	_expect(player.camera.global_position.distance_to(Vector3(30.0, 0.02, 30.0) + player.head.position) < 0.0001,
		"A respawn is drawn at once")
	player.look_without_capture = false
	Settings.camera_motion = motion


# Flies until the engine stops; returns the ticks it took, or -1.
func _fly_dry(cmd: PlayerCommand) -> int:
	for tick in range(600):
		if not player.jetpack.flying:
			return tick
		await _step(cmd)
	return -1


func _test_tank() -> void:
	_full_tank = false
	await _respawn()
	await _takeoff()
	player.global_position = Vector3(30.0, 12.0, 30.0)
	player.velocity = Vector3.ZERO
	# The takeoff tick and the tick that finds the tank dry are both counted.
	var ticks: int = await _fly_dry(_command())
	_expect(absi(ticks - roundi(Tuning.FLIGHT_FUEL_TIME / DELTA)) <= 1 and player.jetpack.fuel == 0.0,
		"One tank lasts %.2f s of flight" % (ticks * DELTA))
	var dry_tick := _tick # the tick that found the tank dry
	var cmd := _command()
	cmd.move = Vector2.RIGHT
	for _i in range(9):
		await _step(cmd)
	_expect(player.mode == Player.Mode.AIR and absf(player.velocity.y + Tuning.GRAVITY * 10.0 * DELTA) < 0.01
		and absf(player.velocity.x - Tuning.GROUND_SPEED) < 0.01,
		"A dry tank falls under gravity and steers like a jump (%.2f m/s down)" % -player.velocity.y)
	cmd.jump = true
	cmd.jump_pressed = true
	cmd.ascend = true
	await _step(cmd)
	_expect(not player.jetpack.flying and player.velocity.y < 0.0 and player.jetpack.fuel == 0.0,
		"A dry tank cannot restart in the air")
	# The engine is off, so the tank refills on the way down: the delay after it stopped, then the standing rate.
	while _tick - dry_tick < 120 and player.jetpack.fuel == 0.0:
		await _step(_command())
	_expect(absi(_tick - dry_tick - roundi(Tuning.FLIGHT_REFUEL_DELAY / DELTA)) <= 1,
		"Refill starts %.2f s after the engine stopped, while falling" % ((_tick - dry_tick) * DELTA))
	var before: float = player.jetpack.fuel
	await _run(_command(), 12)
	_expect(player.mode == Player.Mode.AIR and absf(player.jetpack.fuel - before - 12.0 * DELTA / Tuning.FLIGHT_REFUEL_TIME)
		<= 2.0 * DELTA / Tuning.FLIGHT_REFUEL_TIME,
		"Falling fills the tank at the standing rate (%.3f in 0.2 s)" % (player.jetpack.fuel - before))
	for _i in range(120):
		if player.is_on_floor():
			break
		await _step(_command())
	_expect(player.is_on_floor() and player.jetpack.fuel > 0.0, "The tank is part full on touchdown")
	while _tick - dry_tick < 300 and player.jetpack.fuel < 1.0:
		await _step(_command())
	_expect(absf((_tick - dry_tick) * DELTA - Tuning.FLIGHT_REFUEL_DELAY - Tuning.FLIGHT_REFUEL_TIME) <= 0.04,
		"The tank is full %.2f s after the engine stopped, falling then standing" % ((_tick - dry_tick) * DELTA))

	# Space held on a dry tank: the engine waits for FLIGHT_START_FUEL, burns it, and waits again.
	await _respawn()
	await _takeoff()
	player.global_position = Vector3(30.0, 40.0, 30.0)
	player.velocity = Vector3.ZERO
	await _fly_dry(_command())
	dry_tick = _tick
	var waits := roundi((Tuning.FLIGHT_REFUEL_DELAY + Tuning.FLIGHT_START_FUEL * Tuning.FLIGHT_REFUEL_TIME) / DELTA) + 1
	var burns := roundi(Tuning.FLIGHT_START_FUEL * Tuning.FLIGHT_FUEL_TIME / DELTA)
	cmd = _command()
	cmd.jump = true
	cmd.ascend = true
	for attempt in range(2):
		var waited := 0
		while waited < 200 and not player.jetpack.flying:
			await _step(cmd)
			waited += 1
		_expect(player.jetpack.flying and player.velocity.y < 0.0 and absi(waited - waits) <= 1,
			"With Space held the engine starts %.2f s after the tank ran dry, with %.2f of a tank" \
				% [waited * DELTA, player.jetpack.fuel])
		var flown := 0
		while flown < 200 and player.jetpack.flying:
			await _step(cmd)
			flown += 1
		_expect(not player.jetpack.flying and player.jetpack.fuel == 0.0 and absi(flown - burns) <= 1,
			"That much fuel flies for %.2f s, then the tank is dry again" % (flown * DELTA))

	# A cut engine refills after the delay, in the air as on the ground.
	await _respawn()
	await _takeoff()
	player.global_position = Vector3(30.0, 12.0, 30.0)
	for _i in range(60):
		await _step(_command())
	await _cut_engine()
	var left: float = player.jetpack.fuel
	for _i in range(10):
		await _step(_command())
	_expect(left > 0.5 and left < 0.9 and player.mode == Player.Mode.AIR and player.jetpack.fuel == left,
		"The refill waits %.2f s after a cut" % Tuning.FLIGHT_REFUEL_DELAY)
	for _i in range(12):
		await _step(_command())
	_expect(player.jetpack.fuel > left and player.mode == Player.Mode.AIR, "A cut engine refills while falling")

	# Any surface refills, a roof as much as the ground.
	await _respawn()
	player.global_position = Vector3(10.0, 2.57, 0.0) # on top of the overhang
	player.jetpack.fuel = 0.0
	for _i in range(60):
		await _step(_command())
	_expect(player.global_position.y > 2.0 and player.jetpack.fuel > 0.3, "A roof refills the tank")


# Heavy turns. A wish further than FLIGHT_TURN_ANGLE off the motion brakes from the very tick and
# nothing is thrust the new way until the speed is under FLIGHT_TURN_SPEED. A wish inside the angle
# steers, no faster than a brake and a fresh start would turn the motion.
func _test_heavy_turns() -> void:
	_full_tank = true # running light would change every thrust
	await _respawn()
	await _takeoff()
	player.global_position = Vector3(0.0, 20.0, 0.0)
	player.velocity = Vector3.ZERO
	var cmd := _command()
	cmd.move = Vector2.UP
	await _run(cmd, 30)
	var brake_ticks := ceili(((Tuning.FLIGHT_SPEED - Tuning.FLIGHT_TURN_SPEED) / Tuning.FLIGHT_TURN_BRAKE) / DELTA)
	var due: float = (Tuning.FLIGHT_SPEED - Tuning.FLIGHT_TURN_SPEED) / Tuning.FLIGHT_TURN_BRAKE \
		+ (Tuning.FLIGHT_SPEED + Tuning.FLIGHT_TURN_SPEED) / Tuning.STEAM_ACCELERATION
	cmd.move = Vector2.DOWN
	var before := player.velocity.z
	await _step(cmd)
	_expect(player.jetpack._braking and absf(player.velocity.z - before - Tuning.FLIGHT_TURN_BRAKE * DELTA) < 0.001,
		"The brake starts on the very tick a new direction arrives")
	var ticks := 1
	var brakes := 1
	var shedding := true # only the old speed comes off, never any speed the new way
	while brakes < 60:
		before = player.velocity.z
		await _step(cmd)
		ticks += 1
		if not player.jetpack._braking:
			break
		brakes += 1
		shedding = shedding and player.velocity.z <= 0.0 \
			and absf(player.velocity.z - before - Tuning.FLIGHT_TURN_BRAKE * DELTA) < 0.001
	_expect(shedding and absi(brakes - brake_ticks) <= 1 and absf(player.velocity.z) < Tuning.FLIGHT_TURN_SPEED,
		"%.2f s of brake sheds the old speed to under %.0f m/s, thrusting nothing the new way" \
			% [brakes * DELTA, Tuning.FLIGHT_TURN_SPEED])
	while player.velocity.z < 0.99 * Tuning.FLIGHT_SPEED and ticks < 120:
		await _step(cmd)
		ticks += 1
	_expect(absf(ticks * DELTA - due) <= 2.0 * DELTA, "A full-speed reversal takes %.2f s" % (ticks * DELTA))

	# The brake holds until the speed is under FLIGHT_TURN_SPEED, even with the wish back inside the angle.
	await _run(cmd, 70) # the kick has faded
	player.jetpack.fuel = 1.0
	cmd.move = Vector2.UP
	await _run(cmd, 5)
	cmd.move = Vector2.DOWN
	var held := 0
	while player.jetpack._braking and held < 60:
		await _step(cmd)
		held += 1
	_expect(held > 0 and absi(held - (brake_ticks - 5)) <= 1,
		"The brake runs its %.2f s even when the wish returns to the old way (%d more ticks)" % [brake_ticks * DELTA, held])
	await _run(cmd, 75)

	# A wish inside the angle steers, and the motion turns no faster than the bound lets it.
	cmd.move = Vector2(1.0, 1.0)
	var bound := true
	for _i in range(12):
		var was := Vector2(player.velocity.x, player.velocity.z)
		await _step(cmd)
		var now := Vector2(player.velocity.x, player.velocity.z)
		bound = bound and absf(was.angle_to(now)) <= player.jetpack.STEER_ACCELERATION / was.length() * DELTA + 0.0005 \
			and now.length() > Tuning.FLIGHT_SPEED * 0.85
	_expect(bound and not player.jetpack._braking, "A wish 45 degrees off steers at the turn bound, without braking")

	# Lift against the motion brakes the same way.
	cmd = _command()
	cmd.ascend = true
	await _run(cmd, 40)
	cmd.ascend = false
	cmd.descend = true
	var rise := player.velocity.y
	await _step(cmd)
	_expect(player.jetpack._braking_rise and absf(rise - player.velocity.y - Tuning.FLIGHT_TURN_BRAKE * DELTA) < 0.001,
		"Descend against a rise starts braking on the very tick")


# Flying sideways to the view is up to 15% faster. The bonus ramps, and only level flight has it.
func _test_strafe_bonus() -> void:
	_full_tank = true # running light would change every thrust
	var full := Tuning.FLIGHT_SPEED * (1.0 + Tuning.FLIGHT_STRAFE_BONUS)
	_expect(is_equal_approx(full, 12.65), "The strafe tops out at 12.65 m/s")
	var half := Tuning.FLIGHT_SPEED * (1.0 + Tuning.FLIGHT_STRAFE_BONUS * 0.5)
	# Turned views as well: sideways is the view's, not the world's.
	for turn: float in [0.0, 1.1]:
		for way: Array in [["right", Vector2.RIGHT, full], ["left", Vector2.LEFT, full], ["forward", Vector2.UP, Tuning.FLIGHT_SPEED],
				["back", Vector2.DOWN, Tuning.FLIGHT_SPEED], ["ahead and right", Vector2(1, -1), half], ["back and left", Vector2(-1, 1), half]]:
			await _fly_high()
			var cmd := _command()
			cmd.yaw = turn
			cmd.move = way[1]
			await _run(cmd, 60)
			var level := Vector2(player.velocity.x, player.velocity.z).length()
			_expect(player.mode == Player.Mode.FLY and absf(level - way[2]) < 0.01, "Flying %s, view turned %.1f: %.2f m/s" % [way[0], turn, level])

	# In: from cruise ahead with the view swung a quarter, so the way stays and only the keys become a strafe.
	await _fly_high()
	var cmd := _command()
	cmd.move = Vector2.UP
	await _run(cmd, 60)
	var ramp := roundi(Tuning.FLIGHT_STRAFE_RAMP / DELTA)
	for strafing: bool in [true, false]:
		cmd.yaw = PI * 0.5 if strafing else 0.0
		cmd.move = Vector2.RIGHT if strafing else Vector2.UP
		var goal := full if strafing else Tuning.FLIGHT_SPEED
		var ticks := 0
		var step := 0.0
		while absf(player.velocity.length() - goal) > 0.001 and ticks < 90:
			var before := player.velocity.length()
			await _step(cmd)
			step = maxf(step, absf(player.velocity.length() - before))
			ticks += 1
		_expect(absi(ticks - ramp) <= 1 and step < Tuning.FLIGHT_SPEED * Tuning.FLIGHT_STRAFE_BONUS / ramp + 0.001 and not player.jetpack.braking,
			"The bonus %s over %.2f s, %.3f m/s a tick at most" % ["builds" if strafing else "fades", ticks * DELTA, step])

	# Rise and descent keep their speeds during a strafe.
	cmd = _command()
	cmd.move = Vector2.RIGHT
	cmd.ascend = true
	await _run(cmd, 60)
	var rise := player.velocity.y
	cmd.ascend = false
	cmd.descend = true
	await _run(cmd, 40)
	_expect(absf(rise - Tuning.FLIGHT_RISE_SPEED) < 0.01 and absf(player.velocity.y + Tuning.FLIGHT_DESCEND_SPEED) < 0.01,
		"A strafe rises at %.2f and descends at %.2f m/s as ever" % [rise, -player.velocity.y])

	# A strafe turned round brakes as heavily as any other reversal.
	await _fly_high()
	cmd = _command()
	cmd.move = Vector2.RIGHT
	await _run(cmd, 60)
	cmd.move = Vector2.LEFT
	var brakes := 0
	var even := true
	while brakes < 60:
		var before := player.velocity.x
		await _step(cmd)
		if not player.jetpack._braking:
			break
		brakes += 1
		even = even and absf(before - player.velocity.x - Tuning.FLIGHT_TURN_BRAKE * DELTA) < 0.001
	var due := ceili((full - Tuning.FLIGHT_TURN_SPEED) / Tuning.FLIGHT_TURN_BRAKE / DELTA)
	_expect(even and absi(brakes - due) <= 1, "Right to left sheds the speed at the same brake (%.2f s)" % (brakes * DELTA))

	# On foot and in a jump nothing changes, and nothing is left over from the flight.
	await _respawn()
	cmd = _command()
	cmd.move = Vector2.RIGHT
	await _run(cmd, 60)
	var walk := player.velocity.length()
	cmd.jump_pressed = true
	await _step(cmd)
	cmd.jump_pressed = false
	await _run(cmd, 5)
	_expect(absf(walk - Tuning.GROUND_SPEED) < 0.01 and player.mode == Player.Mode.AIR
		and absf(player.velocity.x - Tuning.GROUND_SPEED) < 0.01 and is_zero_approx(player.jetpack._strafe),
		"No bonus on foot or in a jump (%.2f m/s)" % walk)


func _fly_high() -> void:
	await _respawn()
	await _takeoff()
	player.global_position = Vector3(0.0, 20.0, 0.0)
	player.velocity = Vector3.ZERO


# The held weapon scales every top speed (Tuning.WEAPONS "speed"): walking, air control and flight.
func _test_weapon_speed() -> void:
	_full_tank = true # running light would change every thrust
	for kind: int in [Tuning.Weapon.KNIFE, Tuning.Weapon.PISTOL, Tuning.Weapon.RIFLE, Tuning.Weapon.SNIPER]:
		var label: String = Tuning.WEAPONS[kind].name
		var scale: float = Tuning.WEAPONS[kind].speed
		await _respawn()
		var cmd := _hold(kind)
		cmd.move = Vector2.RIGHT
		var from := player.global_position
		await _run(cmd, 60)
		var walked := from.distance_to(player.global_position)
		_expect(player.weapon == kind and player.mode == Player.Mode.GROUND
			and absf(walked - Tuning.GROUND_SPEED * scale) < 0.02,
			"Walking with the %s covers %.2f m in a second" % [label, walked])
		cmd.crouch = true
		cmd.move = Vector2.LEFT # back, clear of the overhang
		await _step(cmd)
		from = player.global_position
		await _run(cmd, 30)
		var crept := from.distance_to(player.global_position) * 2.0
		_expect(player.crouched and absf(crept - 3.6 * scale) < 0.02, "Crouched with the %s it covers %.2f m in a second" % [label, crept])
		cmd.crouch = false
		cmd.move = Vector2.RIGHT
		await _run(cmd, 2)
		cmd.jump_pressed = true
		await _step(cmd)
		cmd.jump_pressed = false
		await _run(cmd, 10)
		_expect(player.mode == Player.Mode.AIR and absf(player.velocity.x - Tuning.GROUND_SPEED * scale) < 0.01,
			"Air control with the %s steers at %.2f m/s" % [label, player.velocity.x])

		await _respawn()
		await _takeoff()
		player.global_position = Vector3(0.0, 20.0, 0.0)
		player.velocity = Vector3.ZERO
		cmd = _hold(kind)
		await _step(cmd)
		cmd.move = Vector2.UP
		await _run(cmd, 60)
		var cruise := -player.velocity.z
		cmd.ascend = true
		await _run(cmd, 60)
		var rise := player.velocity.y
		cmd.ascend = false
		cmd.descend = true
		await _run(cmd, 60)
		_expect(absf(cruise - Tuning.FLIGHT_SPEED * scale) < 0.01 and absf(rise - Tuning.FLIGHT_RISE_SPEED * scale) < 0.01
			and absf(player.velocity.y + Tuning.FLIGHT_DESCEND_SPEED * scale) < 0.01,
			"Flight with the %s: cruise %.2f, rise %.2f, descend %.2f m/s" % [label, cruise, rise, -player.velocity.y])

	# A switch in flight moves the cap; the usual deceleration eases the speed to it, never a snap.
	await _respawn()
	await _takeoff()
	player.global_position = Vector3(0.0, 20.0, 0.0)
	player.velocity = Vector3.ZERO
	var knife := _hold(Tuning.Weapon.KNIFE)
	await _step(knife)
	knife.move = Vector2.UP
	await _run(knife, 60)
	var fast := -player.velocity.z
	var sniper := _hold(Tuning.Weapon.SNIPER)
	sniper.move = Vector2.UP
	var gentle := true
	for _i in range(30):
		var before := -player.velocity.z
		await _step(sniper)
		gentle = gentle and before + player.velocity.z <= Tuning.FLIGHT_GLIDE_DECELERATION * DELTA + 1e-4 \
			and before + player.velocity.z >= -1e-4
	_expect(gentle and absf(fast - Tuning.FLIGHT_SPEED * Tuning.WEAPONS[Tuning.Weapon.KNIFE].speed) < 0.01
		and absf(player.velocity.z + Tuning.FLIGHT_SPEED * Tuning.WEAPONS[Tuning.Weapon.SNIPER].speed) < 0.01,
		"Knife to sniper in flight eases %.2f m/s down to %.2f m/s at the glide deceleration" % [fast, -player.velocity.z])
	var steady := true
	for _i in range(40):
		var before := -player.velocity.z
		await _step(knife)
		steady = steady and -player.velocity.z - before <= Tuning.FLIGHT_ACCELERATION * player.jetpack.lightness() * DELTA + 1e-4 \
			and -player.velocity.z - before >= -1e-4
	_expect(steady and absf(player.velocity.z + fast) < 0.01,
		"Sniper to knife in flight builds back to %.2f m/s at the flight acceleration" % fast)


## A command that holds the given weapon: the rifle or sniper in the primary slot, else its own slot.
func _hold(kind: int) -> PlayerCommand:
	var cmd := _command()
	cmd.primary = Tuning.Weapon.SNIPER if kind == Tuning.Weapon.SNIPER else Tuning.Weapon.RIFLE
	cmd.weapon = Player.WeaponSlot.PRIMARY if kind == Tuning.Weapon.RIFLE or kind == Tuning.Weapon.SNIPER \
		else (Player.WeaponSlot.PISTOL if kind == Tuning.Weapon.PISTOL else Player.WeaponSlot.KNIFE)
	return cmd


func _run(cmd: PlayerCommand, count: int) -> void:
	for _i in range(count):
		await _step(cmd)


func _test_ceiling() -> void:
	await _respawn()
	await _takeoff()
	player.global_position = Vector3(30.0, 4.0, 30.0)
	var ceiling := 20.0 # the game has no height limit; this check sets its own
	player.flight_ceiling = ceiling
	var cmd := _command()
	cmd.ascend = true
	var highest := 0.0
	for _i in range(150):
		await _step(cmd)
		highest = maxf(highest, player.global_position.y)
	_expect(highest <= ceiling and highest > ceiling - 0.1 and player.velocity.y < 0.2,
		"Lift fades out at the ceiling (%.3f of %.1f m)" % [highest, ceiling])
	cmd.move = Vector2.RIGHT
	for _i in range(20):
		await _step(cmd)
	_expect(absf(player.velocity.x - Tuning.FLIGHT_SPEED * (1.0 + Tuning.FLIGHT_STRAFE_BONUS)) < 0.01 and player.global_position.y <= ceiling,
		"Sideways flight at the ceiling is unaffected")
	cmd.move = Vector2.ZERO
	cmd.ascend = false
	cmd.descend = true
	for _i in range(12):
		await _step(cmd)
	_expect(absf(player.velocity.y + Tuning.FLIGHT_DESCEND_SPEED) < 0.01, "Descent from the ceiling is unaffected")

	# Thrown above it: the body sinks back even with lift held.
	player.jetpack.fuel = 1.0
	player.global_position = Vector3(30.0, ceiling + 4.0, 30.0)
	player.velocity = Vector3.UP * 9.0
	cmd.descend = false
	cmd.ascend = true
	for _i in range(30):
		await _step(cmd)
	_expect(player.velocity.y < -5.0, "Above the ceiling the body sinks (%.2f m/s)" % player.velocity.y)
	for _i in range(120):
		await _step(cmd)
	_expect(player.global_position.y >= ceiling - 0.01 and player.global_position.y < ceiling + 0.1,
		"It settles back at the ceiling (%.3f m)" % player.global_position.y)

	player.flight_ceiling = 6.0
	await _respawn()
	_expect(player.flight_ceiling == 6.0, "A respawn keeps the map's ceiling")
	await _takeoff()
	cmd.ascend = true
	for _i in range(120):
		await _step(cmd)
	_expect(player.global_position.y <= 6.0 and player.global_position.y > 5.9,
		"A lower map ceiling holds the body at %.2f m" % player.global_position.y)
	player.flight_ceiling = Tuning.FLIGHT_CEILING_DEFAULT


# With the default there is nothing to stop a climb on one tank.
func _test_no_ceiling() -> void:
	await _respawn()
	await _takeoff()
	player.global_position = Vector3(30.0, 30.0, 30.0)
	var cmd := _command()
	cmd.ascend = true
	for _i in range(120):
		await _step(cmd)
	_expect(player.global_position.y > 45.0 and absf(player.velocity.y - Tuning.FLIGHT_RISE_SPEED) < 0.01,
		"No height limit: still rising at full speed at %.1f m" % player.global_position.y)


func _respawn() -> void:
	await get_tree().physics_frame
	player.respawn(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.02, 0.0)), Player.Rig.JETPACK)
	for _i in range(12):
		await _step(_command())


func _takeoff(yaw: float = 0.0, pitch: float = 0.0) -> void:
	var cmd := _command(yaw, pitch)
	cmd.jump = true
	cmd.jump_pressed = true
	await _step(cmd)
	cmd.jump = false
	cmd.jump_pressed = false
	for _i in range(6):
		await _step(cmd)
	cmd.jump = true
	cmd.jump_pressed = true
	await _step(cmd)


func _cut_engine() -> void:
	for down: bool in [false, true, false, true]:
		var cmd := _command()
		cmd.descend = down
		for _i in range(3):
			await _step(cmd)


var _full_tank: bool # until the next test that measures the engine by its fuel


func _step(cmd: PlayerCommand) -> void:
	if _full_tank:
		player.jetpack.fuel = 1.0
	await get_tree().physics_frame
	_tick += 1
	player.step(cmd, DELTA)


func _command(yaw: float = 0.0, pitch: float = 0.0) -> PlayerCommand:
	var cmd := PlayerCommand.new()
	cmd.yaw = yaw
	cmd.pitch = pitch
	return cmd


func _on_shot(origin: Vector3, direction: Vector3) -> void:
	_shot_origin = origin
	_shot_ticks.append(_tick)
	_last_shot_direction = direction


func _on_reload() -> void:
	_reloaded += 1
	_reload_tick = _tick


func _expect(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failed += 1
		print("FAIL ", label)


func _press_key(key: Key, pressed: bool, echo: bool = false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.location = KEY_LOCATION_LEFT if key != KEY_C else KEY_LOCATION_UNSPECIFIED
	event.shift_pressed = Input.is_physical_key_pressed(KEY_SHIFT)
	event.pressed = pressed
	event.echo = echo
	Input.parse_input_event(event)
	Input.flush_buffered_events()
