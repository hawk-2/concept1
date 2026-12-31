extends Node
## Does an exactly aimed shot register? A real server and clients over loopback,
## with and without a delayed line. The remote player is drawn by the real Player scene.

const Session = preload("res://net/session.gd")
const Player = preload("res://player/player.gd")
const PLAYER := preload("res://player/player.tscn")
const Duel = preload("res://match/duel.gd")
const Server = preload("res://server/duel_server.gd")
const Tuning = preload("res://core/tuning.gd")
const EYE := Vector3(0.0, 1.6, 0.0)
const CHEST := Vector3(0.0, 0.9, 0.0)
const HIGH := 27.0 # above every roof, so every line is clear
const HIT_MAP := "ruin" # the target and flight paths below use this map's geometry


# Holds every packet for a while, both ways, like a distant server.
class Line:
	extends Node
	var delay_ms := 0
	var to_port := 0
	var _listener := TCPServer.new()
	var _links: Array[Array] = [] # [near, far, queue to far, queue to near]

	func open(port: int) -> void:
		_listener.listen(port, "127.0.0.1")

	func _process(_delta: float) -> void:
		while _listener.is_connection_available():
			var far := StreamPeerTCP.new()
			far.connect_to_host("127.0.0.1", to_port)
			_links.append([_listener.take_connection(), far, [], []])
		var now := Time.get_ticks_msec()
		for link in _links:
			_carry(link[0], link[1], link[2], now)
			_carry(link[1], link[0], link[3], now)

	func _carry(from: StreamPeerTCP, to: StreamPeerTCP, queue: Array, now: int) -> void:
		from.poll()
		if from.get_status() == StreamPeerTCP.STATUS_CONNECTED and from.get_available_bytes() > 0:
			queue.append([now + delay_ms, from.get_data(from.get_available_bytes())[1]])
		if to.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			return
		while not queue.is_empty() and queue[0][0] <= now:
			to.put_data(queue.pop_front()[1])


class Client:
	var net: Session
	var slot := 0
	var at := Vector3.ZERO # where this client says it is
	var shown: Player # the other player as this client draws it
	var shots := 0
	var hits := 0


class ArmorySpawns extends Node3D:
	func get_spawn_transform(slot: int) -> Transform3D:
		return Transform3D(Basis.IDENTITY, Vector3(0.0, HIGH, -2.2 if slot == 0 else 0.0))


var _check: Callable
var _host: Session
var _line: Line
var _a: Client
var _b: Client
var _made: Array[Node] = []
var _gunner: Player
var _predicted: Array[int] = []


func run(check: Callable) -> void:
	_check = check
	var lag := func(stamp: Variant) -> int: return Server._lag([0, 0, 0, stamp], 10000)
	check.call(lag.call(9900) == 100 and lag.call(1) == Server.MAX_REWIND_MS and lag.call(10001) == 0
		and lag.call(-1) == 0 and lag.call(9900.0) == 0 and Server._lag([0, 0, 0], 10000) == 0,
		"A shot rewinds no further than the limit, and a nonsense stamp not at all")
	for one_way: int in [0, 50]:
		print("--- hit registration, %d ms round trip added" % (one_way * 2))
		if await _open(false, one_way):
			await _still_player()
			await _moving_victim()
		_close()
		if await _open(true, one_way):
			await _still_dummy()
			await _flying_shooter()
			await _after_a_stall()
		_close()


func run_switches(check: Callable) -> void:
	_check = check
	var previous := Settings.primary
	for one_way: int in [0, 50]:
		print("--- weapon switches, %d ms round trip added" % (one_way * 2))
		if await _open(false, one_way, true):
			await _switches()
		_close()
		for primary: int in [Duel.Weapon.SNIPER, Duel.Weapon.RIFLE]:
			Settings.primary = primary
			if await _open(false, one_way, true):
				await _spawns_holding(primary)
			_close()
	Settings.primary = previous


func _switches() -> void:
	var w := Duel.Weapon
	var server := _host._server
	var remote_swing: Array[Array] = []
	var local_swing: Array[int] = []
	_b.net.heavy_swing_started.connect(func(slot: int) -> void: remote_swing.append([&"windup", slot]))
	_a.net.heavy_swing_started.connect(func(slot: int) -> void: local_swing.append(slot))
	_b.net.shot_fired.connect(func(slot: int, _eye: Vector3, _end: Vector3, _hit: bool,
			_head: bool, weapon: int, _killed: bool) -> void:
		if slot == 0 and weapon == w.KNIFE_HEAVY:
			remote_swing.append([&"land", slot]))
	_arm()
	Settings.primary = w.RIFLE
	await _expect_weapon_hit(w.RIFLE, "Starting rifle")
	Settings.primary = w.SNIPER
	await _draw_weapon(w.SNIPER)
	await _expect_weapon_hit(w.SNIPER, "Menu change from rifle to sniper")
	await _weapon_ticks(_ticks_for(Tuning.WEAPONS[w.SNIPER].interval))
	await _expect_weapon_hit(w.SNIPER, "Sniper still registers on the next shot")

	_key(KEY_2)
	await _draw_weapon(w.PISTOL)
	await _expect_weapon_hit(w.PISTOL, "Number key equips pistol")
	_wheel(MOUSE_BUTTON_WHEEL_UP)
	await _draw_weapon(w.SNIPER, float(Tuning.WEAPONS[w.SNIPER].interval) - float(Tuning.WEAPONS[w.PISTOL].draw))
	await _expect_weapon_hit(w.SNIPER, "Wheel returns to the selected sniper")
	Settings.primary = w.RIFLE
	await _draw_weapon(w.RIFLE)
	await _expect_weapon_hit(w.RIFLE, "Menu change from sniper to rifle")

	_key(KEY_2)
	await _weapon_ticks(1)
	_wheel(MOUSE_BUTTON_WHEEL_DOWN)
	await _weapon_ticks(1)
	var eye := _gunner.get_shot_origin()
	var aim := eye.direction_to(_b.at + CHEST)
	_a.net.send_fire(eye, aim, w.PISTOL)
	_a.net.send_fire(eye, aim, w.KNIFE_HEAVY)
	await _draw_weapon(w.KNIFE)
	_check.call(server.rejected_shots.get(&"weapon", 0) == 1 and server.rejected_shots.get(&"draw", 0) == 1,
		"Switching mid-draw rejects the holstered pistol and the undrawn knife")
	_check.call(remote_swing.is_empty() and local_swing.is_empty(), "A refused heavy swing announces no windup")
	await _expect_weapon_hit(w.KNIFE, "The final choice after switching mid-draw registers")

	_key(KEY_2)
	await _draw_weapon(w.PISTOL)
	await _expect_weapon_hit(w.PISTOL, "Pistol after the knife")
	await _weapon_ticks(1, false, false, true)
	_check.call(await _until(func() -> bool: return server.rules.lives[0].reload_at < INF, 0.5),
		"Pistol reload is active on the server")
	_a.net.send_fire(eye, aim, w.PISTOL)
	_key(KEY_1)
	await _weapon_ticks(6)
	_key(KEY_2)
	await _draw_weapon(w.PISTOL)
	var life := server.rules.lives[0]
	_check.call(server.rejected_shots.get(&"reload", 0) == 1 and life.reload_at == INF and life.ammo[w.PISTOL] == 10,
		"The reload rejects a premature shot and cancels when holstered")
	await _expect_weapon_hit(w.PISTOL, "Returning during the canceled reload preserves the magazine")

	_key(KEY_3)
	await _draw_weapon(w.KNIFE)
	_count()
	await _weapon_ticks(1, false, true)
	_check.call(await _until(func() -> bool: return not server._swings.is_empty(), 0.25), "Heavy knife begins its windup")
	_key(KEY_1)
	await _draw_weapon(w.RIFLE)
	_check.call(server._swings.is_empty() and _a.shots == 0, "Switching away cancels the pending heavy hit")
	_check.call(remote_swing == [[&"windup", 0]] and local_swing.is_empty(),
		"Only the opponent gets the accepted windup even if its hit is canceled")
	await _travel(_b, Vector3(0, HIGH, 8))
	await _expect_weapon_hit(w.RIFLE, "Gun after a heavy swing uses gun range and damage")
	await _travel(_b, Vector3(0, HIGH, 0))
	_key(KEY_3)
	await _draw_weapon(w.KNIFE, Tuning.WEAPONS[w.KNIFE_HEAVY].interval)
	await _expect_weapon_hit(w.KNIFE_HEAVY, "Switching back allows a fresh heavy hit")
	_check.call(await _until(func() -> bool: return remote_swing == [[&"windup", 0], [&"windup", 0], [&"land", 0]], 0.5),
		"The opponent sees the windup before the heavy shot lands")

	Settings.primary = w.SNIPER
	_key(KEY_1)
	await _draw_weapon(w.SNIPER)
	var old_life := _a.net._lives[0]
	await _expect_weapon_hit(w.SNIPER, "Sniper scores the elimination", true)
	if not _check.call(await _until(func() -> bool: return _a.net._lives[0] != old_life), "Duel resets both lives"):
		return
	_a.net._submit_action.rpc_id(1, _a.net.match_state.match_id, old_life, Server.Action.FIRE,
		[eye, aim, w.SNIPER, -1, 1])
	await _expect_weapon_hit(w.SNIPER, "Selected sniper fires on the first tick after respawn")
	_check.call(server.rejected_shots.get(&"life", 0) == 1 and server.rules.lives[0].ammo[w.SNIPER] == 4,
		"Stale-life fire is counted and cannot consume the new magazine")

	Settings.primary = w.RIFLE
	await _draw_weapon(w.RIFLE)
	await _ammo_recovery(eye, aim)



# A real Player in the shooter's hands, wired as the match scene wires it.
func _arm() -> void:
	_gunner = PLAYER.instantiate() as Player
	_gunner.is_local = true
	_gunner.look_without_capture = true
	add_child(_gunner)
	_made.append(_gunner)
	_gunner.respawn(Transform3D(Basis.IDENTITY, _a.at), 0, _a.net.spawn_primary(0))
	_gunner.carbine.shot.connect(_a.net.send_fire)
	_gunner.carbine.shot.connect(func(_from: Vector3, _aim: Vector3, weapon: int) -> void:
		_predicted.append(weapon))
	_gunner.reload_started.connect(func() -> void: _a.net.send_reload(_gunner.carbine.weapon))
	_a.net.spawned.connect(func(slot: int, xform: Transform3D, rig: int, _id: int) -> void:
		if slot == 0:
			_gunner.respawn(xform, rig, _a.net.spawn_primary(0)))
	_a.net.ammo_synced.connect(func(ammo: int, weapon: int) -> void:
		_gunner.carbine.set_weapon_ammo(weapon, ammo))


func _spawns_holding(primary: int) -> void:
	var server := _host._server
	var gun := "sniper" if primary == Duel.Weapon.SNIPER else "rifle"
	_arm()
	for moment: String in ["at the first spawn", "after a round reset"]:
		var life := server.rules.lives[0]
		_check.call(life.held == primary and life.draw_at <= server.rules._now and server._states[0].weapon == primary
			and _a.net.spawn_primary(0) == primary and _b.net.spawn_primary(0) == primary
			and _b.shown.weapon == primary, "The %s is held on the server and both clients %s" % [gun, moment])
		_check.call(_gunner.weapon == primary and _gunner.carbine.weapon == primary and not _gunner.carbine.is_switching()
			and _gunner.carbine.ammo == Tuning.WEAPONS[primary].magazine, "The %s is drawn and full %s" % [gun, moment])
		# The countdown and the pause menu step the player with input off.
		var at := _gunner.global_position
		_gunner.input_enabled = false
		_gunner.step(_gunner.sample_command(), 1.0 / Engine.physics_ticks_per_second)
		_gunner.input_enabled = true
		_gunner.global_position = at
		_gunner.velocity = Vector3.ZERO
		_check.call(_gunner.carbine.weapon == primary and not _gunner.carbine.is_switching(),
			"Input off keeps the %s in hand %s" % [gun, moment])
		var old_life := _a.net._lives[0]
		await _expect_weapon_hit(primary, "First %s shot %s" % [gun, moment], true)
		if not _check.call(await _until(func() -> bool:
				return _a.net._lives[0] != old_life and _b.net._lives[0] == _a.net._lives[0]), "The round resets"):
			return
	_check.call(server.rejected_shots.is_empty(), "No %s shot was refused" % gun)


func _ticks_for(seconds: float) -> int:
	return 1 + ceili(seconds * Engine.physics_ticks_per_second)


func _draw_weapon(weapon: int, wait_at_least := 0.0) -> void:
	await _weapon_ticks(_ticks_for(maxf(Tuning.WEAPONS[weapon].draw, wait_at_least)))


func _expect_weapon_hit(weapon: int, label: String, kill := false) -> void:
	var rules := _host._server.rules
	var victim := rules.lives[1]
	victim.health = 1 if kill else Duel.MAX_HEALTH
	var heavy := weapon == Duel.Weapon.KNIFE_HEAVY
	_count()
	_predicted.clear()
	await _weapon_ticks(1, not heavy, heavy or weapon != Duel.Weapon.KNIFE)
	if weapon == Duel.Weapon.KNIFE:
		await _weapon_ticks(8, false, false)
	var hit := await _until(func() -> bool: return _a.hits == 1, 0.75)
	var health := 0 if kill else Duel.MAX_HEALTH - Duel.damage_of(false, weapon)
	var ammo := rules.lives[0].ammo[weapon]
	_check.call(hit and _a.shots == 1 and _predicted == [weapon] and victim.health == health
		and _gunner.carbine.weapon_ammo(weapon) == ammo,
		"%s: predicted %s, credited %d, damage %d, ammo %d/%d" % [label, _predicted, _a.hits,
			(1 if kill else Duel.MAX_HEALTH) - victim.health, _gunner.carbine.weapon_ammo(weapon), ammo])
	if not kill:
		await _weapon_ticks(1, false, false)


func _ammo_recovery(eye: Vector3, aim: Vector3) -> void:
	var server := _host._server
	var weapon := Duel.Weapon.RIFLE
	var life := server.rules.lives[0]
	life.ammo[weapon] = 0
	_count()
	await _weapon_ticks(1, true)
	_check.call(await _until(func() -> bool: return _gunner.carbine.ammo == 0)
		and server.rejected_shots.get(&"empty", 0) == 1 and _a.shots == 0, "Empty server magazine corrects a predicted shot")
	await _weapon_ticks(1)
	_check.call(await _until(func() -> bool: return _gunner.carbine.ammo == Tuning.MAGAZINE_SIZE), "Authoritative reload restores the empty magazine")
	# Repeating an already consumed sequence cannot fire again or drain a round.
	_a.net._submit_action.rpc_id(1, _a.net.match_state.match_id, _a.net._lives[0], Server.Action.FIRE,
		[eye, aim, weapon, -1, 1])
	_check.call(await _until(func() -> bool: return server.rejected_shots.get(&"sequence", 0) == 1), "Duplicate shot sequence is counted")
	server.rules.lives[1].health = Duel.MAX_HEALTH
	_count()
	_predicted.clear()
	var stale_counts: Array[int] = []
	var observe := func(ammo: int, kind: int) -> void:
		if kind == weapon and ammo != Tuning.MAGAZINE_SIZE - _predicted.size():
			stale_counts.append(ammo)
	_a.net.ammo_synced.connect(observe)
	await _weapon_ticks(43, true)
	var sent := _predicted.size()
	var registered := await _until(func() -> bool: return _a.hits == sent)
	_a.net.ammo_synced.disconnect(observe)
	_check.call(sent >= 6 and registered and stale_counts.is_empty()
		and _gunner.carbine.ammo == life.ammo[weapon] and life.ammo[weapon] == Tuning.MAGAZINE_SIZE - sent,
		"Every shot in the post-reload burst registers and the magazines agree")
	await _weapon_ticks(8)
	_count()
	_a.net.send_fire(eye, aim, weapon)
	_a.net.send_fire(eye, aim, weapon)
	_check.call(await _until(func() -> bool: return server.rejected_shots.get(&"interval", 0) == 1)
		and await _until(func() -> bool: return _a.hits == 1)
		and _gunner.carbine.ammo == Tuning.MAGAZINE_SIZE - sent - 1,
		"An interval rejection consumes no ammo and the reply corrects prediction")


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	_gunner._unhandled_input(event)


func _wheel(button: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	_gunner._unhandled_input(event)


func _weapon_ticks(ticks: int, fire := false, ads := false, reload := false) -> void:
	var delta := 1.0 / Engine.physics_ticks_per_second
	for tick in range(ticks):
		await get_tree().physics_frame
		var cmd := _gunner.sample_command()
		cmd.fire = fire
		cmd.ads = ads
		cmd.reload_pressed = reload
		var aim := _gunner.get_shot_origin().direction_to(_b.at + CHEST)
		_gunner.pitch = asin(aim.y)
		_gunner.yaw = atan2(-aim.x, -aim.z)
		_gunner._apply_look()
		_gunner.carbine.step(_gunner, cmd, delta)
		_gunner._read_weapon()
		_a.net.send_state(_gunner.get_net_state())


func _still_player() -> void:
	var missed := PackedStringArray()
	var from := Vector3(-29, HIGH, -29)
	await _travel(_a, from)
	for distance: float in [5.0, 10.0, 20.0, 30.0, 40.0, 60.0, 80.0]:
		await _travel(_b, from + Vector3(1, 0, 1).normalized() * distance)
		await _delay(0.6)
		_count()
		for shot in range(8):
			_shoot(_a.shown.view_position() + CHEST)
			await _delay(0.11)
		await _delay(0.3)
		if _a.hits != 8:
			missed.append("%d m: %d/8" % [distance, _a.hits])
	_check.call(missed.is_empty(), "Still shooter, still player, 5 to 80 m: every shot hits %s" % ", ".join(missed))


func _moving_victim() -> void:
	for distance: float in [20.0, 40.0, 60.0]:
		var middle := Vector3(0, HIGH, distance / 2.0)
		var eye_at := Vector3(0, HIGH, -distance / 2.0)
		var across := Vector3.RIGHT
		if distance > 50.0:
			middle = Vector3(21, HIGH, 21)
			eye_at = Vector3(-21, HIGH, -21)
			across = Vector3(1, 0, -1).normalized()
		await _travel(_a, eye_at)
		var along := -9.0
		var way := 1.0
		await _travel(_b, middle + across * along)
		_count()
		var sent := 0
		var gap := 0.0
		var ticks := 0
		while sent < 30:
			await get_tree().physics_frame
			along += way * 11.0 / Engine.physics_ticks_per_second
			if absf(along) > 9.0:
				way = -way
				along = clampf(along, -9.0, 9.0)
			_b.at = middle + across * along
			_send(_b, across * way * 11.0)
			ticks += 1
			# Only once the drawn body has been running this way for a while.
			if ticks % 8 == 0 and along * way > -4.0 and absf(along) < 8.5:
				await get_tree().process_frame
				var drawn := _a.shown.view_position()
				gap += (_host._server._puppets[1].global_position as Vector3).distance_to(drawn)
				_shoot(drawn + CHEST)
				sent += 1
		await _delay(0.4)
		var share := 100.0 * (sent - _a.hits) / sent
		print("MEASURE victim 11 m/s across at %d m: server body %.2f m from the drawn one, %.0f%% miss" % [
			distance, gap / sent, share])
		_check.call(share <= 4.0, "A shot at the drawn runner registers at %d m" % distance)


func _still_dummy() -> void:
	var target: Vector3 = _host._server._puppets[Duel.TARGET_SLOT].global_position
	var missed := PackedStringArray()
	for distance: float in [5.0, 10.0, 20.0, 30.0, 40.0]:
		await _travel(_a, _clear_spot(target + CHEST, distance) - EYE)
		_count()
		for shot in range(8):
			_shoot(target + CHEST)
			await _delay(0.11)
		await _delay(0.3)
		if _a.hits != 8:
			missed.append("%d m: %d/8" % [distance, _a.hits])
	_check.call(missed.is_empty(), "Still shooter, still dummy: every shot hits %s" % ", ".join(missed))


# An eye position that far from the point with nothing in between.
func _clear_spot(point: Vector3, distance: float) -> Vector3:
	var space := _host._server.get_world_3d().direct_space_state
	for up: float in [0.35, 0.5, 0.7, 1.0, 1.5]:
		for turn in range(24):
			var from := point + Vector3(cos(turn * TAU / 24.0), up, sin(turn * TAU / 24.0)).normalized() * distance
			if absf(from.x) > 29.0 or absf(from.z) > 29.0 or from.y > 29.0:
				continue
			if space.intersect_ray(PhysicsRayQueryParameters3D.create(from, point, Tuning.LEVEL_MASK)).is_empty():
				return from
	_check.call(false, "A clear line of %d m exists" % distance)
	return point


func _flying_shooter() -> void:
	var target: Vector3 = _host._server._puppets[Duel.TARGET_SLOT].global_position
	for speed: float in [11.0, 19.5]:
		await _travel(_a, Vector3(-28, 24, -6))
		_count()
		var sent := 0
		var ticks := 0
		while _a.at.x < 26.0:
			await get_tree().physics_frame
			_a.at.x += speed / Engine.physics_ticks_per_second
			_send(_a, Vector3(speed, 0, 0))
			ticks += 1
			if ticks % 7 == 0:
				_shoot(target + CHEST)
				sent += 1
		await _delay(0.4)
		print("MEASURE shooter flying %.1f m/s: %d of %d refused, %d missed" % [
			speed, sent - _a.shots, sent, _a.shots - _a.hits])
		_check.call(_a.hits == sent, "A shooter flying at %.1f m/s lands every shot on the dummy" % speed)


# A hitch holds back the states for a moment while the body flies on.
func _after_a_stall() -> void:
	var target: Vector3 = _host._server._puppets[Duel.TARGET_SLOT].global_position
	await _travel(_a, Vector3(-28, 24, -6))
	var step := 19.5 / Engine.physics_ticks_per_second
	for tick in range(120):
		await get_tree().physics_frame
		_a.at.x += step
		if tick < 30 or tick >= 66:
			_send(_a, Vector3(19.5, 0, 0))
	for tick in range(20):
		await get_tree().physics_frame
		_send(_a, Vector3.ZERO)
	_count()
	for shot in range(8):
		_shoot(target + CHEST)
		await _delay(0.11)
	await _delay(0.4)
	var apart: float = (_host._server._states[0].pos as Vector3).distance_to(_a.at)
	print("MEASURE after a 0.6 s stall at 19.5 m/s: server %.1f m behind, %d of 8 refused" % [apart, 8 - _a.shots])
	_check.call(_a.hits == 8 and apart < 0.5, "The server catches up after a stall")


func _open(practice: bool, one_way_ms: int, armory := false) -> bool:
	var port := _spare_port()
	_host = _session("HitHost")
	var args := {"port": str(port), "bind": "127.0.0.1", "countdown": "0.05", "match-time": "900",
		"map": "cyber" if armory else HIT_MAP}
	if practice:
		args["practice"] = ""
	if armory:
		args["respawn"] = "0.35"
	_host._start_server(args)
	if armory:
		var spawns := ArmorySpawns.new()
		_host._server.add_child(spawns)
		_host._server._arena = spawns
	_line = Line.new()
	_line.to_port = port
	_line.delay_ms = one_way_ms
	var front := _spare_port()
	_line.open(front)
	add_child(_line)
	_made.append(_line)
	var url := "ws://127.0.0.1:%d" % front
	_a = _client("HitA", url)
	if not await _until(func() -> bool: return _a.net.my_slot == 0):
		return _check.call(false, "Hit test shooter joins")
	if not practice:
		_b = _client("HitB", url)
		_b.slot = 1
	var playing := await _until(func() -> bool:
		return (_a.net.match_state.phase == "playing" and _a.at != Vector3.ZERO
			and (practice or (_b.net.match_state.phase == "playing" and _a.shown != null and _b.at != Vector3.ZERO))), 6.0)
	await _delay(0.3)
	return playing or _check.call(false, "Hit test match starts")


func _close() -> void:
	for node in _made:
		node.free()
	_made.clear()
	_a = null
	_b = null


func _session(branch_name: String) -> Session:
	var branch := Node.new()
	branch.name = branch_name
	add_child(branch)
	_made.append(branch)
	get_tree().set_multiplayer(MultiplayerAPI.create_default_interface(), branch.get_path())
	var net := Session.new()
	net.name = "Net"
	branch.add_child(net)
	return net


func _client(branch_name: String, url: String) -> Client:
	var client := Client.new()
	client.net = _session(branch_name)
	client.net.spawned.connect(func(slot: int, xform: Transform3D, rig: int, _life: int) -> void:
		if slot == client.net.my_slot:
			client.at = xform.origin
			return
		if client.shown == null:
			client.shown = PLAYER.instantiate() as Player
			client.shown.is_local = false
			add_child(client.shown)
			_made.append(client.shown)
		client.shown.respawn(xform, rig, client.net.spawn_primary(slot)))
	client.net.remote_state.connect(func(slot: int, s: Dictionary) -> void:
		if slot != client.net.my_slot and client.shown != null:
			client.shown.apply_net_state(s))
	client.net.shot_fired.connect(func(slot: int, _from: Vector3, _end: Vector3, hit: bool, _head: bool,
			_weapon: int, _killed: bool) -> void:
		if slot == client.slot or slot == Duel.TARGET_SLOT:
			client.shots += 1
			client.hits += int(hit))
	client.net.join(url)
	return client


func _send(client: Client, velocity: Vector3) -> void:
	client.net.send_state({
		"pos": client.at, "vel": velocity, "yaw": 0.0, "pitch": 0.0,
		"mode": 2, "flags": 0, "wall_n": Vector3.ZERO,
	})


# Flies there at a pace the server accepts, then waits for the server to agree.
func _travel(client: Client, to: Vector3) -> void:
	while client.at.distance_to(to) > 0.01:
		client.at = client.at.move_toward(to, 3.0)
		_send(client, Vector3.ZERO)
		await _delay(0.08)
	for tick in range(12):
		await get_tree().physics_frame
		_send(client, Vector3.ZERO)
	await _delay(0.2)


func _count() -> void:
	_a.shots = 0
	_a.hits = 0


# Never lets the victim die or the magazine run dry.
func _shoot(at: Vector3) -> void:
	var rules: Duel = _host._server.rules
	rules.lives[0].ammo[Duel.Weapon.RIFLE] = 30
	for slot: int in [1, Duel.TARGET_SLOT]:
		rules.lives[slot].health = Duel.MAX_HEALTH
	var eye := _a.at + EYE
	_a.net.send_fire(eye, eye.direction_to(at))


func _until(condition: Callable, limit: float = 3.0) -> bool:
	var end := Time.get_ticks_msec() + int(limit * 1000.0)
	while not condition.call() and Time.get_ticks_msec() < end:
		await _delay(0.02)
	return condition.call()


func _delay(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _spare_port() -> int:
	var socket := TCPServer.new()
	socket.listen(0, "127.0.0.1")
	var port := socket.get_local_port()
	socket.stop()
	return port
