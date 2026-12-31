extends Node

const Session = preload("res://net/session.gd")
const Server = preload("res://server/duel_server.gd")
const DuelServer = preload("res://server/duel_server.gd")
const Duel = preload("res://match/duel.gd")
const Hits = preload("res://tests/net_hits.gd")
const Tuning = preload("res://core/tuning.gd")
const Arena = preload("res://arena/arena.gd")
const ARENA := preload("res://arena/arena.tscn")
const Maps = preload("res://arena/maps/maps.gd")
const DUEL_MAP := "neon"
const HIGH_Y := 24.0

# A server from before the version check: it admits at once and says nothing about versions.
class OldServer:
	extends Node
	var admits := true

	func accept(peer: int) -> void:
		if admits:
			_event.rpc_id(peer, "joined", [0])

	@rpc("any_peer", "call_remote", "unreliable_ordered")
	func _submit_state(_match_id: int, _life_id: int, _seq: int, _state: Dictionary) -> void:
		pass

	@rpc("any_peer", "call_remote", "reliable")
	func _submit_action(_match_id: int, _life_id: int, _action: int, _args: Array) -> void:
		pass

	@rpc("authority", "call_remote", "unreliable_ordered")
	func _receive_state(_slot: int, _match_id: int, _life_id: int, _state: Dictionary) -> void:
		pass

	@rpc("authority", "call_remote", "reliable")
	func _event(_name: String, _args: Array) -> void:
		pass


# A client from before the version check: it connects and waits to be admitted.
class OldClient:
	extends Node
	var refused := ""
	var joined := false

	@rpc("any_peer", "call_remote", "unreliable_ordered")
	func _submit_state(_match_id: int, _life_id: int, _seq: int, _state: Dictionary) -> void:
		pass

	@rpc("any_peer", "call_remote", "reliable")
	func _submit_action(_match_id: int, _life_id: int, _action: int, _args: Array) -> void:
		pass

	@rpc("authority", "call_remote", "unreliable_ordered")
	func _receive_state(_slot: int, _match_id: int, _life_id: int, _state: Dictionary) -> void:
		pass

	@rpc("authority", "call_remote", "reliable")
	func _event(event: String, args: Array) -> void:
		if event == "refused":
			refused = args[0]
		elif event == "joined":
			joined = true

class Client:
	var net: Session
	var shots: Array[Array] = []
	var health: Dictionary[int, int] = {}
	var spawns: Dictionary[int, Transform3D] = {}
	var lives: Dictionary[int, int] = {}
	var remotes: Dictionary[int, Dictionary] = {}
	var eliminations: Array[Array] = []
	var hits: Array[Array] = []
	var phases: Array[String] = []
	var ammo: int = -1
	var mags: Dictionary[int, int] = {}
	var error: String = ""
	var status: String = ""
	var disconnect_reason: String = ""

	func wire() -> void:
		net.shot_fired.connect(func(slot: int, _start: Vector3, end: Vector3, hit: bool, _head: bool,
				weapon: int, killed: bool) -> void:
			shots.append([slot, end, hit, weapon, killed]))
		net.health_changed.connect(func(slot: int, hp: int) -> void: health[slot] = hp)
		net.spawned.connect(func(slot: int, xform: Transform3D, _rig: int, life_id: int) -> void:
			spawns[slot] = xform
			lives[slot] = life_id
			remotes.erase(slot))
		net.remote_state.connect(func(slot: int, s: Dictionary) -> void: remotes[slot] = s)
		net.eliminated.connect(func(victim: int, killer: int) -> void:
			eliminations.append([victim, killer]))
		net.hit_confirmed.connect(func(victim: int, killed: bool, _head: bool) -> void: hits.append([victim, killed]))
		net.ammo_synced.connect(func(value: int, weapon: int) -> void:
			ammo = value
			mags[weapon] = value)
		net.failed.connect(func(reason: String) -> void: error = reason)
		net.left.connect(func(reason: String) -> void: disconnect_reason = reason)
		net.status_changed.connect(func(value: String) -> void: status = value)
		net.match_state_changed.connect(func(state: Dictionary) -> void:
			if phases.is_empty() or phases.back() != state.phase:
				phases.append(state.phase))


var _failures: int = 0
var _server_pid: int = -1
var _clients: Array[Client] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	# The saved menu choice must not decide what these clients carry.
	Settings.primary = Duel.Weapon.RIFLE
	if OS.get_cmdline_user_args().has("--bounds"):
		await _cyber_bounds()
		get_tree().quit(0 if _failures == 0 else 1)
		return
	if OS.get_cmdline_user_args().has("--claws"):
		await _claws()
		get_tree().quit(0 if _failures == 0 else 1)
		return
	if OS.get_cmdline_user_args().has("--switches"):
		await _weapon_switches()
		get_tree().quit(0 if _failures == 0 else 1)
		return
	if OS.get_cmdline_user_args().has("--hits"):
		await _hit_registration()
		get_tree().quit(0 if _failures == 0 else 1)
		return
	var duel_done := await _duel()
	if not duel_done:
		_check(false, "Duel test reached all checkpoints")
	_close_sessions()
	var practice_done := await _practice()
	if not practice_done:
		_check(false, "Practice test reached all checkpoints")
	_close_sessions()
	await _host()
	_close_sessions()
	var versions_done := await _versions()
	if not versions_done:
		_check(false, "Version test reached all checkpoints")
	_close_sessions()
	var armour_done := await _armour()
	if not armour_done:
		_check(false, "Armour test reached all checkpoints")
	_close_sessions()
	_time_limit()
	await _cyber_bounds()
	_weapon_rules()
	_round_reset()
	_spawn_primaries()
	_knife_rules()
	await _heads()
	await _claws()
	await _weapon_shots()
	await _heavy_knife()
	await _heavy_knife_target()
	var armory_done := await _armory()
	if not armory_done:
		_check(false, "Weapon session test reached all checkpoints")
	_close_sessions()
	await _hit_registration()
	await _weapon_switches()
	get_tree().quit(0 if _failures == 0 else 1)


func _hit_registration() -> void:
	var hits := Hits.new()
	add_child(hits)
	await hits.run(_check)
	hits.free()


func _weapon_switches() -> void:
	var hits := Hits.new()
	add_child(hits)
	await hits.run_switches(_check)
	hits.free()


func _duel() -> bool:
	var port := _spare_port()
	if not _check(port > 0, "Reserve a spare loopback port"):
		return false
	_server_pid = Session._launch_server(port, false, ["--countdown=0.4", "--match-time=90", "--map=" + DUEL_MAP])
	if not _check(_server_pid > 0, "Start a real dedicated server child"):
		return false
	var ready := await _await_port(port, true)
	if not _check(ready, "Dedicated server accepts TCP connections"):
		return false
	var url := "ws://127.0.0.1:%d" % port
	var a := _client("ClientA")
	var b := _client("ClientB")
	var extra := _client("ClientExtra")
	a.net.join(url)
	var a_joined := await _until(func() -> bool: return a.net.my_slot == 0)
	if not _check(a_joined, "First client receives slot 0"):
		return false
	b.net.join(url)
	var b_joined := await _until(func() -> bool: return b.net.my_slot == 1)
	if not _check(b_joined, "Second client receives slot 1"):
		return false
	extra.net.join(url)
	var refused := await _until(func() -> bool: return not extra.error.is_empty())
	_check(refused and extra.error == Session.FULL and extra.net.my_slot == -1,
		"Third client is told the match is full")
	var playing := await _until(func() -> bool:
		return a.net.match_state.phase == "playing" and b.net.match_state.phase == "playing")
	if not _check(playing and "countdown" in a.phases and "countdown" in b.phases,
			"Both clients receive countdown then playing"):
		return false
	if not _check(a.spawns.size() == 2 and b.spawns.size() == 2, "Both clients receive both spawns"):
		return false
	_check(a.net.match_state.rigs == [0, 1] and b.net.match_state.rigs == [0, 1],
		"Slots start with opposite rigs")
	var first_match: int = a.net.match_state.match_id
	var first_a_life := a.lives[0]
	var first_b_life := b.lives[1]
	var start_a := a.spawns[0].origin
	var start_b := b.spawns[1].origin
	var eye := start_a + Vector3.UP * 1.6
	var arena := _test_arena(a.net.match_state.map)
	await get_tree().physics_frame
	var query := PhysicsRayQueryParameters3D.create(eye, start_b + Vector3.UP * 0.9, Tuning.LEVEL_MASK)
	query.hit_from_inside = true
	var cover := arena.get_world_3d().direct_space_state.intersect_ray(query)
	_fire_at(a, start_a, start_b)
	var blocked_shot := await _until(func() -> bool: return a.shots.size() == 1)
	_check(blocked_shot and not cover.is_empty() and not a.shots[0][2] and b.health[1] == 150
		and (a.shots[0][1] as Vector3).distance_to(cover.position) < 0.05,
		"Arena geometry stops the opening shot between the spawns")
	arena.queue_free()

	await _delay(0.25)
	a.net.send_fire(eye, Vector3.UP)
	a.net.send_fire(eye, Vector3.UP)
	await _delay(0.15)
	_check(a.shots.size() == 2 and a.ammo == 28, "Second immediate shot is rejected by cadence")
	await _delay(0.11)
	for round_index in range(28):
		a.net.send_fire(eye, Vector3.UP)
		await _delay(0.11)
	await _delay(0.1)
	_check(a.shots.size() == 30 and a.ammo == 0, "All thirty rounds are consumed")
	a.net.send_fire(eye, Vector3.UP)
	await _delay(0.18)
	_check(a.shots.size() == 30 and a.ammo == 0, "Empty magazine rejects further shots")
	a.net.send_reload()
	var reloaded := await _until(func() -> bool: return a.ammo == 30, 2.5)
	_check(reloaded, "Server reload restores the magazine")

	var top_a := Vector3(start_a.x, HIGH_Y, start_a.z)
	var top_b := Vector3(start_b.x, HIGH_Y, start_b.z)
	var high_a := await _travel(a, start_a, top_a, b)
	var high_b := await _travel(b, start_b, top_b, a)
	if not _check(high_a and high_b, "Validated movement reaches the other client"):
		return false
	var before_invalid := b.remotes[0].pos as Vector3
	_state(a, before_invalid + Vector3.UP * 100.0)
	await _delay(0.12)
	_state(a, top_a.lerp(top_b, 0.75))
	await _delay(0.12)
	_check(b.remotes[0].pos == before_invalid, "Out-of-bounds movement and teleports are rejected")
	_fire_at(a, top_a, top_b)
	var first_hit := await _until(func() -> bool: return b.health[1] == 137 and not a.hits.is_empty())
	if not _check(first_hit and a.hits.back() == [1, false], "Valid shot deals 13 damage"):
		return false
	await _delay(0.25)
	await _burst(a, top_a, top_b, 11)
	var first_kill := await _until(func() -> bool: return b.health[1] == 0)
	if not _check(first_kill and a.net.match_state.scores == [1, 0]
			and a.eliminations == [[1, 0]], "Twelve hits award exactly one elimination and point"):
		return false
	var killed_ms := Time.get_ticks_msec()
	var survivor_life := a.lives[0]
	_fire_at(a, top_a, top_b)
	await _delay(0.3)
	_check(a.eliminations.size() == 1 and a.net.match_state.scores[0] == 1,
		"Shooting the eliminated player cannot award another point")
	var respawned := await _until(func() -> bool:
		return b.lives[1] != first_b_life and b.health[1] == 150, 4.0)
	var elapsed := Time.get_ticks_msec() - killed_ms
	if not _check(respawned and elapsed >= 2600 and elapsed <= 3400
			and b.spawns[1].origin == start_b and b.ammo == 30,
			"Three-second respawn restores health and ammo at the fixed spawn"):
		return false
	var both := await _until(func() -> bool:
		return a.lives[0] != survivor_life and b.lives[0] == a.lives[0] and a.lives[1] == b.lives[1] and a.ammo == 30)
	_check(both and a.spawns[0].origin == start_a and b.spawns[0].origin == start_a
		and a.spawns[1].origin == start_b and a.health[0] == 150 and b.health[0] == 150,
		"The next round sends both players their spawns with full health and ammo")
	var previous_shots := a.shots.size()
	b.net._submit_action.rpc_id(1, first_match, first_b_life, Server.Action.FIRE,
		[start_b + Vector3.UP * 1.6, Vector3.UP, 0, -1, 1])
	await _delay(0.18)
	_check(a.shots.size() == previous_shots and b.ammo == 30,
		"Shot carrying a previous life ID has no effect after respawn")

	for point in range(2, 6):
		var old_life := b.lives[1]
		var raised := await _travel(a, start_a, top_a, b) and await _travel(b, start_b, top_b, a)
		var full := await _until(func() -> bool: return a.ammo == 30, 2.5)
		if not _check(raised and full, "Prepare next duel life for point %d" % point):
			return false
		await _burst(a, top_a, top_b, 12)
		var scored := await _until(func() -> bool: return a.net.match_state.scores[0] == point)
		if not _check(scored, "Elimination advances the score to %d" % point):
			return false
		if point < 5:
			var reset := await _until(func() -> bool: return b.lives[1] != old_life, 4.0)
			if not _check(reset, "Eliminated player respawns before point %d" % (point + 1)):
				return false
	_check(a.net.match_state.phase == "ended" and a.net.match_state.winner == 0
		and b.net.match_state.winner == 0 and a.eliminations.size() == 5,
		"Five points end the duel with slot 0 as winner")

	a.net.vote_rematch()
	var vote_seen := await _until(func() -> bool: return a.net.match_state.rematch_votes[0])
	_check(vote_seen and a.net.match_state.phase == "ended", "One vote keeps the duel ended")
	b.net.vote_rematch()
	var rematched := await _until(func() -> bool:
		return (a.net.match_state.match_id > first_match
			and a.net.match_state.phase == "playing" and b.net.match_state.phase == "playing"))
	_check(rematched and a.net.match_state.rigs == [1, 0] and b.net.match_state.rigs == [1, 0]
		and a.net.my_slot == 0 and b.net.my_slot == 1 and a.spawns[0].origin == start_a
		and b.spawns[1].origin == start_b and a.net.match_state.scores == [0, 0],
		"Both votes start a new match with swapped rigs and unchanged spawn slots")
	previous_shots = a.shots.size()
	a.net._submit_action.rpc_id(1, first_match, a.lives[0], Server.Action.FIRE, [eye, Vector3.UP, 0, -1, 1])
	a.net._submit_action.rpc_id(1, a.net.match_state.match_id, first_a_life,
		Server.Action.FIRE, [eye, Vector3.UP, 0, -1, 1])
	await _delay(0.2)
	_check(a.shots.size() == previous_shots and a.ammo == 30,
		"Previous match and previous life IDs are rejected independently")

	b.net.leave()
	var waiting := await _until(func() -> bool: return a.net.match_state.phase == "waiting")
	_check(waiting and a.net.match_state.present == [true, false]
		and "disconnected" in a.status.to_lower(), "Opponent disconnect returns survivor to waiting with notice")

	b.net.join(url)
	var rejoined := await _until(func() -> bool:
		return b.net.my_slot == 1 and a.net.match_state.phase == "playing")
	_check(rejoined, "Leave then rejoin takes the freed slot and starts a new match")
	# A lost connection sends nothing at all.
	b.net.set_process(false)
	var freed := await _until(func() -> bool: return a.net.match_state.present == [true, false], 14.0)
	_check(freed, "A silent player loses the slot")
	b.net.leave()
	b.net.set_process(true)
	b.net.join(url)
	_check(await _until(func() -> bool: return b.net.my_slot == 1), "The pair can play again after a lost connection")
	a.net.leave()
	b.net.leave()
	await _delay(0.5)
	a.net.join(url)
	b.net.join(url)
	var again := await _until(func() -> bool:
		return (a.net.my_slot + b.net.my_slot == 1 and a.net.match_state.phase == "playing"
			and b.net.match_state.phase == "playing"))
	_check(again, "Both leave and both click Play again")
	# Players who do nothing still ping, so the silence limit must never take their slot.
	await _delay(Session.SILENCE_LIMIT_MS / 1000.0 + 2.0)
	_check(a.net.match_state.present == [true, true] and b.net.match_state.present == [true, true]
		and a.net.my_slot >= 0 and b.net.my_slot >= 0, "Idle players keep their slots past the silence limit")
	return true


func _versions() -> bool:
	var port := _spare_port()
	_server_pid = Session._launch_server(port, false, ["--countdown=0.4"])
	if not _check(_server_pid > 0 and await _await_port(port, true), "Start a server for the version checks"):
		return false
	var url := "ws://127.0.0.1:%d" % port
	var older := _client("OlderClient")
	older.net.protocol = Session.PROTOCOL - 1
	older.net.join(url)
	_check(await _until(func() -> bool: return older.error == Session.OLD_CLIENT) and older.net.my_slot == -1,
		"An older client is told to update the game")
	var newer := _client("NewerClient")
	newer.net.protocol = Session.PROTOCOL + 1
	newer.net.join(url)
	_check(await _until(func() -> bool: return newer.error == Session.OLD_SERVER) and newer.net.my_slot == -1,
		"A newer client is told the server needs an update")

	var old := OldClient.new()
	var old_peer := _raw_peer("OldClient", old)
	old_peer.create_client(url)
	old.multiplayer.multiplayer_peer = old_peer
	var refused := await _until(func() -> bool: return old.refused == Session.OLD_CLIENT, 6.0)
	_check(refused and not old.joined, "A client without the check is refused as out of date")
	old_peer.close()

	var one := _client("AfterOne")
	var two := _client("AfterTwo")
	one.net.join(url)
	two.net.join(url)
	_check(await _until(func() -> bool: return one.net.match_state.phase == "playing"),
		"Refused clients took no slot and the server still runs")
	_close_sessions()

	for admits: bool in [true, false]:
		var fake_port := _spare_port()
		var fake := OldServer.new()
		fake.admits = admits
		var fake_peer := _raw_peer("OldServer%d" % int(admits), fake)
		fake_peer.create_server(fake_port, "127.0.0.1")
		fake.multiplayer.multiplayer_peer = fake_peer
		fake.multiplayer.peer_connected.connect(fake.accept)
		var client := _client("MeetsOldServer%d" % int(admits))
		var began := Time.get_ticks_msec()
		client.net.join("ws://127.0.0.1:%d" % fake_port)
		var told := await _until(func() -> bool: return client.error == Session.OLD_SERVER, 8.0)
		_check(told and client.net.my_slot == -1 and Time.get_ticks_msec() - began < 6000
			and not "playing" in client.phases,
			"An old server that %s is reported as needing an update" % ("admits at once" if admits else "stays silent"))
		fake_peer.close()

	var alone := _client("NoServer")
	alone.net.join("ws://no-such-host.invalid:9")
	_check(await _until(func() -> bool: return alone.error == Session.OFFLINE, 8.0),
		"An unreachable server name is reported as offline")
	return true


# The colour of each player's plates reaches the other, beside protocol 6 and not inside it.
func _armour() -> bool:
	var port := _spare_port()
	_server_pid = Session._launch_server(port, false, ["--countdown=0.4"])
	if not _check(_server_pid > 0 and await _await_port(port, true), "Start a server for the armour checks"):
		return false
	var url := "ws://127.0.0.1:%d" % port
	var one := _client("WhiteClient")
	one.net.armour = 1
	var two := _client("PlainClient")
	one.net.join(url)
	_check(await _until(func() -> bool: return one.net.my_slot == 0), "The first player joins")
	two.net.join(url)
	_check(await _until(func() -> bool: return two.net.opponent_armour == 1) and one.net.opponent_armour == 0,
		"Each player is told what the other wears, black until picked")
	two.net.armour = 1
	_check(await _until(func() -> bool: return one.net.opponent_armour == 1), "A change in the match reaches the other player")
	two.net.leave()
	var bot := _client("BotClient")
	bot.net._contrary = true
	bot.net.join(url)
	_check(await _until(func() -> bool: return one.net.opponent_armour == 0 and bot.net.opponent_armour == 1),
		"A newcomer replaces the last one's colour")
	one.net.armour = 0
	_check(await _until(func() -> bool: return one.net.opponent_armour == 1), "The practice bot wears what its opponent did not pick")
	return true


func _practice() -> bool:
	var player := _client("PracticeClient")
	player.net.practice(DUEL_MAP)
	var playing := await _until(func() -> bool:
		return (player.net.match_state.practice and player.net.match_state.phase == "playing"
			and player.health.get(2, -1) == 150), 12.0)
	if not _check(playing and player.net.my_slot == 0
			and player.net.match_state.present == [true, false]
			and player.net.match_state.time_left == 0.0,
			"Practice launches a local child and starts with one player and no timer"):
		return false
	var arena := _test_arena(player.net.match_state.map)
	var target := arena.get_target_transform()
	arena.queue_free()
	var origin := target.origin - target.basis.z * 8.0
	await _travel(player, player.spawns[0].origin, origin)
	_fire_at(player, origin, target.origin)
	var hit := await _until(func() -> bool: return player.health[2] == 137 and not player.hits.is_empty())
	if not _check(hit and player.hits.back() == [2, false] and player.shots.back()[0] == 2,
			"Practice target takes damage as slot 2"):
		return false
	await _delay(0.25)
	await _burst(player, origin, target.origin, 11)
	var down := await _until(func() -> bool: return player.health[2] == 0)
	var killed_ms := Time.get_ticks_msec()
	var reset := await _until(func() -> bool: return player.health[2] == 150, 3.0)
	_check(down and reset and Time.get_ticks_msec() - killed_ms >= 1750
		and player.net.match_state.scores == [0, 0], "Practice target resets after two seconds")
	var life := player.lives[0]
	player.net.request_rig(1)
	var switched := await _until(func() -> bool:
		return player.lives[0] != life and player.net.match_state.rigs[0] == 1)
	_check(switched and player.health[0] == 150 and player.ammo == 30,
		"Practice rig change gives the player a fresh life")
	var port := player.net._local_port
	player.net.leave()
	var exited := await _await_port(port, false)
	_check(exited, "Leaving practice kills the local server child")
	return true


func _host() -> void:
	var host := _client("HostClient")
	host.net.host(false)
	var waiting := await _until(func() -> bool:
		return host.net.match_state.present == [true, false], 12.0)
	if not _check(waiting and host.net.my_slot == 0 and host.net.match_state.phase == "waiting"
			and not host.net.match_state.practice, "Host joins its dedicated child and waits for a friend"):
		return
	var port := host.net._local_port
	host.net.leave()
	_check(await _await_port(port, false), "Leaving a hosted duel closes the dedicated child")


func _test_arena(map_name: String) -> Arena:
	var arena := ARENA.instantiate() as Arena
	arena.layout = Maps.layout(map_name)
	add_child(arena)
	return arena


func _time_limit() -> void:
	var tied := Duel.new()
	tied.configure({"countdown": "0.2", "match-time": "1.0"})
	tied.add_player(0)
	tied.add_player(1)
	tied.tick(0.21)
	tied.tick(1.01)
	_check(tied.state.phase == "playing" and tied.state.sudden_death
		and tied.state.time_left == 0.0, "Time limit enters sudden death on a tie")
	for hit_index in range(12):
		tied.hit(0, 1)
	_check(tied.state.phase == "ended" and tied.state.winner == 1,
		"Next elimination wins sudden death")

	var leader := Duel.new()
	leader.configure({"countdown": "0.2", "match-time": "1.0"})
	leader.add_player(0)
	leader.add_player(1)
	leader.tick(0.21)
	for hit_index in range(12):
		leader.hit(1, 0)
	leader.tick(1.01)
	_check(leader.state.phase == "ended" and leader.state.winner == 0,
		"Time limit awards the match to the leading player")


func _cyber_bounds() -> void:
	var server := Server.new()
	server.configure({"map": "concrete", "countdown": "0"})
	add_child(server)
	server.admit(11)
	server.admit(12)
	await _delay(0.05)
	var layout := server._arena.get("layout") as Script
	for slot in range(2):
		var match_id: int = server.rules.state.match_id
		var life_id := server.rules.lives[slot].id
		var state := server._states[slot].duplicate()
		var at: Vector3 = state.pos
		var edge := Vector3(at.x, at.y, signf(at.z) * (float(layout.BOUND) - 0.5))
		var seq := 1
		server.receive_state(11 + slot, match_id, life_id, seq, state)
		_check(server._state_seq[slot] == seq, "Cyber accepts movement at the spawn for slot %d" % slot)
		while not at.is_equal_approx(edge):
			await _delay(0.07)
			at = at.move_toward(edge, 2.0)
			state.pos = at
			state.arm_at = at + Vector3.UP
			state.vel = Vector3(0, 0, signf(at.z) * 20.0)
			seq += 1
			server.receive_state(11 + slot, match_id, life_id, seq, state)
		var past := server._past(slot, Time.get_ticks_msec())
		_check(server._state_seq[slot] == seq and server._puppets[slot].global_position.is_equal_approx(edge)
			and (past[0] as Vector3).is_equal_approx(edge) and server._states[slot].arm_at == state.arm_at,
			"Cyber relays and rewinds edge movement for slot %d" % slot)
		state.pos.z += signf(at.z)
		server.receive_state(11 + slot, match_id, life_id, seq + 1, state)
		state.pos = edge
		state.pos.y = float(layout.CEILING) + 0.1
		var ceiling_rejected := not server._valid_state(state)
		state.pos = edge
		state.vel *= 10.0
		server.receive_state(11 + slot, match_id, life_id, seq + 1, state)
		_check(server._state_seq[slot] == seq and ceiling_rejected,
			"Cyber rejects movement beyond the boundary, ceiling or speed limit for slot %d" % slot)
	server.queue_free()


func _heads() -> void:
	var server := DuelServer.new()
	server.configure({"countdown": "0"})
	add_child(server)
	var told: Array[Array] = []
	server.message.connect(func(peer: int, event: String, args: Array) -> void:
		if event in ["hit", "damaged"]:
			told.append([peer, event, args]))
	server.admit(11)
	server.admit(12)
	await _delay(0.2)
	server.rules.equip(0, Duel.Weapon.RIFLE)
	var feet := Vector3(0, 22, 0)
	server._states[0].pos = feet + Vector3(0, 0, 8)
	server._puppets[0].global_position = feet + Vector3(0, 0, 8)
	server._puppets[1].global_position = feet
	await _delay(0.1)
	var eye := feet + Vector3(0, 1.6, 8)
	var shoot := func(height: float) -> void:
		told.clear()
		server._fire(0, eye, eye.direction_to(feet + Vector3.UP * height))
		await _delay(0.15)
	await shoot.call(1.68)
	_check(told.size() == 2 and told[0][2] == [1, false, true] and told[1][2][1] == 25
		and server.rules.lives[1].health == 125, "A head shot deals 25 and says so")
	await shoot.call(0.9)
	_check(told.size() == 2 and told[0][2] == [1, false, false] and told[1][2][1] == 13
		and server.rules.lives[1].health == 112, "A chest shot deals 13")
	await shoot.call(2.05)
	_check(told.is_empty() and server.rules.lives[1].health == 112, "A shot just above the head misses")
	for z: float in [1.0, 0.4]:
		var wall := StaticBody3D.new()
		wall.collision_layer = 1
		var collision := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(4, 4, 0.05)
		collision.shape = box
		wall.add_child(collision)
		add_child(wall)
		wall.global_position = feet + Vector3(0, 1.6, z)
		await _delay(0.1)
		await shoot.call(1.68)
		var head_blocked: bool = told.is_empty() or not told[0][2][2]
		_check(head_blocked, "A wall %.1f m before the head stops the head shot" % z)
		wall.queue_free()
		await _delay(0.1)
	server.queue_free()


# What a climber sends while a claw is out: phase, sides, long, serial (wall_climber.gd).
func _claw_state(server: DuelServer, feet: Vector3, tip: Vector3, serial: int, phase := 3, sides := 2) -> Dictionary:
	var state := {"pos": feet, "vel": Vector3.ZERO, "yaw": 0.0, "pitch": 0.0, "mode": 4, "flags": 0,
		"wall_n": Vector3.ZERO, "claw_ms": 100}
	if phase != 0:
		state["claw"] = phase + sides * 8 + 32 + serial * 64
		state["claw_at"] = tip
	server.receive_state(12, server.rules.state.match_id, server.rules.lives[1].id, server._state_seq[1] + 1, state)
	return server._states[1]


func _claws() -> void:
	_check(Session.PROTOCOL == 7, "The protocol is 7")
	var server := DuelServer.new()
	server.configure({"countdown": "0"})
	add_child(server)
	var told: Array[Array] = []
	server.message.connect(func(peer: int, event: String, args: Array) -> void:
		if peer == 11 and event in ["hit", "damaged", "claw_hit"] or peer == 12 and event == "damaged":
			told.append([event, args]))
	var relayed: Array[Dictionary] = []
	server.state_relay.connect(func(peer: int, slot: int, _match: int, _life: int, state: Dictionary) -> void:
		if peer == 11 and slot == 1:
			relayed.append(state))
	server.admit(11)
	server.admit(12)
	await _delay(0.2)
	server.rules.equip(0, Duel.Weapon.RIFLE)
	var feet := Vector3(0, 22, 0)
	var eye := feet + Vector3(0, 1.6, 8)
	var tip := feet + Vector3(6, 2, 0)
	server._states[0].pos = feet + Vector3(0, 0, 8)
	server._puppets[0].global_position = feet + Vector3(0, 0, 8)
	server._states[1].pos = feet
	await _delay(0.1)
	var health := func() -> int: return server.rules.lives[1].health
	var shoot := func(at: Vector3, weapon: int = Duel.Weapon.RIFLE, lag := 0) -> void:
		told.clear()
		server._strike(0, eye, eye.direction_to(at), weapon, lag)

	_claw_state(server, feet, tip, 1)
	_check(not relayed.is_empty() and relayed[-1].claw == 3 + 16 + 32 + 64 and relayed[-1].claw_at == tip
		and relayed[-1].claw_ms == 100, "The opponent gets the claw's side, phase, tip and age")
	shoot.call(tip)
	_check(told.size() == 1 and told[0][0] == "claw_hit" and told[0][1].slice(0, 5) == [1, 0, 13, 13, false]
		and health.call() == 150, "A shot at the claw is told apart and costs no health")
	shoot.call(tip.lerp(feet + Vector3.UP * 1.4, 0.5))
	_check(told.size() == 1 and told[0][0] == "claw_hit" and told[0][1][3] == 26 and health.call() == 150,
		"The arm counts as well, into the same pool")
	shoot.call(tip + Vector3.UP * 0.7)
	_check(told.is_empty(), "A shot past the claw misses")
	shoot.call(feet + Vector3.UP * 0.7)
	_check(told.any(func(t: Array) -> bool: return t[0] == "damaged") and health.call() == 137,
		"The body beside its claw is still hurt")

	_claw_state(server, feet, feet + Vector3(0, 1.0, 3), 2)
	shoot.call(feet + Vector3.UP * 0.9)
	_check(told.size() == 1 and told[0][1][2] == 13 and told[0][1][3] == 13 and health.call() == 137,
		"A claw in front of the body takes the hit, and a new reach starts a new pool")
	_claw_state(server, feet, feet + Vector3(0, 1.0, 6.5), 2, 3, 3)
	shoot.call(feet + Vector3(0, 1.0, 6.5), Duel.Weapon.KNIFE)
	_check(told.size() == 1 and told[0][0] == "claw_hit" and told[0][1].slice(2, 5) == [75, 88, false]
		and health.call() == 137, "The knife cuts at the claw, and both claws share the pool")

	# What the shooter saw is what counts.
	await _delay(0.15)
	_claw_state(server, feet, tip, 2)
	await _delay(0.1)
	var seen := Time.get_ticks_msec()
	await _delay(0.05)
	_claw_state(server, feet, Vector3.ZERO, 0, 0)
	shoot.call(tip)
	_check(told.is_empty(), "A claw that is home is no target")
	shoot.call(tip, Duel.Weapon.RIFLE, Time.get_ticks_msec() - seen)
	_check(told.size() == 1 and told[0][0] == "claw_hit" and health.call() == 137, "A claw is hit where the shooter saw it")

	# 100 damage breaks the reach.
	var far := feet + Vector3(0, 1.5, -30)
	_claw_state(server, feet, tip, 3)
	for _i in range(7):
		shoot.call(tip)
	_check(told[0][1].slice(2, 5) == [13, 91, false], "91 damage leaves the reach whole")
	shoot.call(tip)
	_check(told[0][1].slice(2, 5) == [13, 104, true] and health.call() == 137 and server._states[1].claw & 7 == 5,
		"100 damage breaks it, with no health lost")
	_check(_claw_state(server, feet, tip, 3).claw & 7 == 5, "The server does not take a broken reach's claw back")
	_check(_claw_state(server, feet, tip, 4).claw & 7 == 5, "Nor a new reach while the claws are locked")
	shoot.call(tip)
	_check(told.is_empty(), "A broken claw is no target")
	await _delay(0.5)
	_check(not _claw_state(server, feet, tip, 5).has("claw"), "A little later it shows no claw at all")
	await _delay(1.1)
	_check(_claw_state(server, feet, tip, 6).claw & 7 == 3, "After the lock a new reach counts again")

	# A body that goes on being pulled after the break is left behind; one that lets go is not.
	for pulled: bool in [true, false]:
		await _delay(1.6)
		server._states[1].pos = feet
		_claw_state(server, feet, far, 7 + int(pulled))
		shoot.call(feet + Vector3(0, 1.5, -10)) # the arm, past the body's side
		server._strike_claw(0, 1, 7 + int(pulled), Duel.Weapon.SNIPER, eye, far)
		server._strike_claw(0, 1, 7 + int(pulled), Duel.Weapon.SNIPER, eye, far)
		var at := feet
		var started := server._now
		while server._now - started < 1.2:
			await _delay(0.033)
			var pace := 24.0 if pulled else 8.0
			at = feet + Vector3(0, 0, -pace * (server._now - started))
			_claw_state(server, at, far, 7 + int(pulled))
		var behind: float = server._states[1].pos.distance_to(at)
		_check(behind > 3.0 if pulled else behind < 0.01,
			"Going on at the reel's speed after a break is refused" if pulled else "Drifting on after a break is accepted (%.1f m apart)" % behind)
	server.queue_free()


func _duel_pair() -> Duel:
	var duel := Duel.new()
	duel.configure({"countdown": "0"})
	duel.add_player(0)
	duel.add_player(1)
	duel.tick(0.01)
	return duel


func _weapon_rules() -> void:
	var w := Duel.Weapon
	for case: Array in [[w.RIFLE, 13, 25], [w.SNIPER, 50, 100], [w.PISTOL, 20, 40], [w.KNIFE, 75, 75]]:
		var duel := _duel_pair()
		duel.hit(1, 0, false, case[0])
		var body: int = duel.lives[1].health
		duel = _duel_pair()
		var killed := duel.hit(1, 0, true, case[0])
		_check(body == 150 - case[1] and duel.lives[1].health == 150 - case[2]
			and not killed, "Weapon %d deals %d body and %d head" % case)

	var d := _duel_pair()
	var s := Duel.Shot
	d.equip(0, w.SNIPER)
	_check(d.fire(0, w.SNIPER) == s.ACCEPTED and d.lives[0].ammo[w.SNIPER] == 4, "A sniper shot takes a sniper round")
	d.tick(1.0)
	_check(d.fire(0, w.SNIPER) == s.INTERVAL, "The sniper bolt enforces its interval")
	_check(d.fire(0, w.RIFLE) == s.WEAPON and d.lives[0].ammo[w.RIFLE] == 30, "Shots name the equipped primary")
	d.reload(0, w.RIFLE)
	_check(d.lives[0].reload_at == INF, "Reload requires the equipped primary")
	d.tick(0.2)
	_check(d.fire(0, w.SNIPER) == s.ACCEPTED, "The sniper fires again after its interval")
	d.equip(0, w.PISTOL)
	d.tick(0.1)
	_check(d.fire(0, w.PISTOL) == s.DRAW, "Drawing the pistol takes time")
	d.tick(float(Tuning.WEAPONS[w.PISTOL].draw) - 0.1)
	_check(d.fire(0, w.PISTOL) == s.ACCEPTED and d.lives[0].ammo[w.PISTOL] == 11, "The drawn pistol fires from its own magazine")
	d.tick(0.05)
	_check(d.fire(0, w.PISTOL) == s.INTERVAL, "The pistol enforces its interval")
	d.reload(0, w.PISTOL)
	_check(d.fire(0, w.PISTOL) == s.RELOAD, "The pistol cannot fire while reloading")
	d.tick(1.1)
	_check(d.lives[0].ammo[w.PISTOL] == 11, "The pistol is still reloading before 1.2 s")
	d.tick(0.15)
	_check(d.lives[0].ammo[w.PISTOL] == 12 and d.lives[0].ammo[w.SNIPER] == 3,
		"Reload fills only the reloaded weapon")
	d.equip(0, w.SNIPER)
	d.tick(Tuning.WEAPONS[w.SNIPER].draw)
	d.reload(0, w.SNIPER)
	_check(d.lives[0].reload_at < INF, "The drawn sniper starts reloading")
	d.equip(0, w.PISTOL)
	d.tick(Tuning.WEAPONS[w.PISTOL].draw)
	_check(d.fire(0, w.PISTOL) == s.ACCEPTED, "The sidearm fires after interrupting a reload")
	d.tick(2.0)
	_check(d.lives[0].ammo[w.SNIPER] == 3 and d.lives[0].reload_at == INF, "Equipping another weapon abandons the reload")
	d.choose_rig(0, 1) # ignored outside practice
	for shot in range(2):
		d.hit(0, 1, true, w.SNIPER)
	d.tick(3.1)
	d.equip(0, w.RIFLE)
	_check(d.fire(0, w.RIFLE) == s.ACCEPTED and d.fire(0, w.SNIPER) == s.WEAPON, "Respawn can equip either primary")
	_check(d.fire(1, 9) == s.WEAPON, "An unknown weapon is refused")


func _round_reset() -> void:
	var w := Duel.Weapon
	var d := _duel_pair()
	d.equip(0, w.RIFLE)
	d.fire(0, w.RIFLE)
	d.reload(0, w.RIFLE)
	d.hit(0, 1, false, w.PISTOL)
	var survivor: int = d.lives[0].id
	d.hit(1, 0, false, w.KNIFE_HEAVY, true)
	_check(d.lives[1].health == 0 and d.state.scores == [1, 0], "A back hit from the heavy knife kills")
	d.tick(2.9)
	_check(d.lives[0].id == survivor and d.lives[1].health == 0, "The round waits out the pause")
	d.tick(0.2)
	var fresh := true
	for slot in range(2):
		var life := d.lives[slot]
		fresh = fresh and life.health == 150 and d.state.health[slot] == 150 and life.reload_at == INF \
			and life.held == -1 and life.ammo[w.RIFLE] == 30 \
			and life.ammo[w.SNIPER] == 5 and life.ammo[w.PISTOL] == 12
	_check(fresh and d.lives[0].id != survivor and d.state.rigs == [0, 1],
		"Both players start the next round fresh")


func _spawn_primaries() -> void:
	var w := Duel.Weapon
	var duel := Duel.new()
	duel.configure({"countdown": "0.0"})
	duel.add_player(0, w.SNIPER)
	duel.add_player(1)
	duel.tick(0.1)
	_check(duel.lives[0].held == w.SNIPER and duel.fire(0, w.SNIPER) == Duel.Shot.ACCEPTED,
		"A chosen sniper spawns in hand and fires at once")
	duel._finish(1)
	duel.vote(0, duel.state.match_id, duel.lives[0].id)
	duel.vote(1, duel.state.match_id, duel.lives[1].id)
	duel.tick(0.1)
	_check(duel.state.phase == "playing" and duel.lives[0].held == w.SNIPER
		and duel.lives[0].ammo[w.SNIPER] == Tuning.WEAPONS[w.SNIPER].magazine, "A rematch keeps the sniper in hand, full")
	_check(duel.equip(1, w.SNIPER) and duel.fire(1, w.SNIPER) == Duel.Shot.ACCEPTED,
		"An older client's first equip still costs no draw")
	var counting := Duel.new()
	counting.configure({"countdown": "0.2"})
	counting.add_player(0, w.RIFLE)
	counting.add_player(1)
	counting.choose_primary(0, w.SNIPER)
	counting.tick(0.21)
	_check(counting.equip(0, w.SNIPER) and counting.fire(0, w.SNIPER) == Duel.Shot.ACCEPTED,
		"A primary changed during the countdown fires as soon as play starts")


func _knife_rules() -> void:
	var w := Duel.Weapon
	_check(Duel.damage_of(false, w.KNIFE_HEAVY) == 100 and Duel.damage_of(false, w.KNIFE_HEAVY, true) == 150
		and Duel.damage_of(false, w.KNIFE, true) == 75, "Only the heavy knife gains from a back hit")
	var d := _duel_pair()
	var s := Duel.Shot
	d.equip(0, w.KNIFE)
	d.tick(Tuning.WEAPONS[w.KNIFE].draw)
	_check(d.fire(0, w.KNIFE_HEAVY) == s.ACCEPTED, "The heavy knife needs no ammunition")
	d.tick(0.9)
	_check(d.fire(0, w.KNIFE) == s.INTERVAL and d.fire(0, w.KNIFE_HEAVY) == s.INTERVAL, "A heavy swing holds back both knife attacks")
	d.tick(0.2)
	_check(d.fire(0, w.KNIFE) == s.ACCEPTED, "The slash follows a heavy swing after its interval")
	_check(d.lives[0].ammo[w.KNIFE] == 0, "The slash needs no ammunition")
	d.tick(0.3)
	_check(d.fire(0, w.KNIFE_HEAVY) == s.INTERVAL, "A slash holds back the heavy swing")
	d.tick(0.3)
	_check(d.fire(0, w.KNIFE_HEAVY) == s.ACCEPTED, "The heavy swing follows a slash after the slash's interval")
	d.tick(1.2)
	d.equip(0, w.PISTOL)
	d.equip(0, w.KNIFE)
	d.tick(0.1)
	_check(d.fire(0, w.KNIFE_HEAVY) == s.DRAW, "The heavy knife takes the knife's draw time")
	d.tick(float(Tuning.WEAPONS[w.KNIFE].draw) - 0.1)
	_check(d.fire(0, w.KNIFE_HEAVY) == s.ACCEPTED, "The drawn heavy knife swings")


# Victim facing against an attacker who stands toward +Z: yaw 0 shows them the back.
func _heavy_knife() -> void:
	var server := DuelServer.new()
	server.configure({"countdown": "0"})
	add_child(server)
	var told: Array[Array] = []
	server.message.connect(func(_peer: int, event: String, args: Array) -> void:
		if event in ["shot", "hit", "damaged"]:
			told.append([event, args]))
	server.admit(11)
	server.admit(12)
	await _delay(0.2)
	var feet := Vector3(0, 22, 0)
	var from := feet + Vector3(0, 0.9, 2.0)
	var swing := func(yaw: float) -> void:
		# A kill ends the round: wait for the next one.
		await _until(func() -> bool: return server._puppets.has(1), 4.0)
		server.rules.lives[1].health = 150
		server._puppets[1].global_position = feet
		server._states[1].yaw = yaw
		server._states[0].pos = from - Vector3.UP * 1.6
		server._puppets[0].global_position = from - Vector3.UP * 1.6
		server.rules.equip(0, Duel.Weapon.KNIFE)
		await _delay(1.2)
		told.clear()
		server._fire(0, from, Vector3.FORWARD, Duel.Weapon.KNIFE_HEAVY)
	for case: Array in [[PI, 100, "front"], [PI / 2.0, 100, "side"], [-PI / 2.0, 100, "other side"],
			[deg_to_rad(70.0), 100, "70 degrees off the back"], [deg_to_rad(50.0), 150, "50 degrees off the back"],
			[0.0, 150, "back"]]:
		await swing.call(case[0])
		await _delay(0.15)
		var early: bool = told.is_empty() and server.rules.lives[1].health == 150
		await _delay(0.3)
		_check(early and server.rules.lives[1].health == 150 - case[1] and told.size() == 4
			and told[0][1][5] == Duel.Weapon.KNIFE_HEAVY and told[0][1][6] == (case[1] == 150)
			and told[3][1][1] == case[1], "A heavy swing lands after its wind up: %s deals %d" % [case[2], case[1]])
	await swing.call(PI)
	server.rules.lives[0].health = 0
	await _delay(0.45)
	_check(told.is_empty() and server.rules.lives[1].health == 150, "A swing dies with the one who began it")
	server.queue_free()


func _heavy_knife_target() -> void:
	var server := DuelServer.new()
	server.configure({"practice": ""})
	add_child(server)
	server.admit(11)
	await _delay(0.2)
	server.rules.equip(0, Duel.Weapon.KNIFE)
	var target: Node3D = server._puppets[Duel.TARGET_SLOT]
	var facing := Vector3.FORWARD.rotated(Vector3.UP, server._states[Duel.TARGET_SLOT].yaw)
	for case: Array in [[1.0, 50, "front"], [-1.0, 0, "back"]]:
		server.rules.lives[Duel.TARGET_SLOT].health = 150
		var from: Vector3 = target.global_position + facing * 2.0 * case[0] + Vector3.UP * 0.9
		server._states[0].pos = from - Vector3.UP * 1.6
		server._puppets[0].global_position = from - Vector3.UP * 1.6
		await _delay(1.2)
		server._fire(0, from, -facing * case[0], Duel.Weapon.KNIFE_HEAVY)
		await _delay(0.45)
		_check(server.rules.lives[Duel.TARGET_SLOT].health == case[1],
			"The still target has a %s for the heavy knife" % case[2])
	server.queue_free()


func _weapon_shots() -> void:
	var server := DuelServer.new()
	server.configure({"countdown": "0"})
	add_child(server)
	var told: Array[Array] = []
	server.message.connect(func(_peer: int, event: String, args: Array) -> void:
		if event in ["shot", "damaged", "ammo"]:
			told.append([event, args]))
	server.admit(11)
	server.admit(12)
	await _delay(0.2)
	server.rules.equip(0, Duel.Weapon.KNIFE)
	var feet := Vector3(0, 22, 0)
	server._puppets[1].global_position = feet
	# Fires at the other player's chest from a distance, measured to the body's axis.
	var shoot := func(distance: float, weapon: int) -> void:
		var from := feet + Vector3(0, 0.9, distance)
		server._states[0].pos = from - Vector3.UP * 1.6
		server._puppets[0].global_position = from - Vector3.UP * 1.6
		await _delay(0.6)
		told.clear()
		server._fire(0, from, Vector3.FORWARD, weapon)
		await _delay(0.05)
	await shoot.call(3.2, Duel.Weapon.KNIFE)
	_check(told.size() == 2 and told[0][0] == "shot" and not told[0][1][3]
		and server.rules.lives[1].health == 150, "The knife misses beyond 2.4 m")
	await shoot.call(2.5, Duel.Weapon.KNIFE)
	_check(server.rules.lives[1].health == 75 and told.size() == 3 and told[0][1][5] == Duel.Weapon.KNIFE
		and not told[0][1][6] and told[2][1][1] == 75, "The knife hits in reach and reports 75")
	await shoot.call(2.5, Duel.Weapon.KNIFE)
	_check(server.rules.lives[1].health == 0 and told[0][0] == "shot" and told[0][1][6],
		"The killing shot is flagged for everyone")
	server.queue_free()


func _armory() -> bool:
	var port := _spare_port()
	_server_pid = Session._launch_server(port, false, ["--countdown=0.2", "--map=neon"])
	if not _check(_server_pid > 0 and await _await_port(port, true), "Start a server with a map name"):
		return false
	var url := "ws://127.0.0.1:%d" % port
	var a := _client("ArmoryA")
	var b := _client("ArmoryB")
	var map_at_join: Array[String] = []
	a.net.joined.connect(func(_slot: int) -> void: map_at_join.append(a.net.match_state.map))
	a.net.join(url)
	if not _check(await _until(func() -> bool: return a.net.my_slot == 0), "First weapon client joins"):
		return false
	_check(map_at_join == ["neon"], "The map is known before the joined signal")
	b.net.join(url)
	if not _check(await _until(func() -> bool:
			return a.net.match_state.phase == "playing" and b.net.match_state.phase == "playing"),
			"Weapon clients start playing"):
		return false
	_check(a.net.match_state.map == "neon" and b.net.match_state.map == "neon",
		"The match state carries the map name")
	await _delay(0.2)
	_check(a.mags == {1: 5, 2: 12, 0: 30}, "A spawn reports every magazine")
	var eye := a.spawns[0].origin + Vector3.UP * 1.6
	_state(a, a.spawns[0].origin, Duel.Weapon.PISTOL)
	await _delay(float(Tuning.WEAPONS[Duel.Weapon.PISTOL].draw) + Session.STATE_INTERVAL)
	a.net.send_fire(eye, Vector3.UP, Duel.Weapon.PISTOL)
	var shot := await _until(func() -> bool: return b.shots.size() == 1 and a.mags[2] == 11)
	_check(shot and b.shots[0][3] == Duel.Weapon.PISTOL and not b.shots[0][4],
		"Both the shot and the ammo name the weapon")
	a.net.send_reload(Duel.Weapon.PISTOL)
	_check(await _until(func() -> bool: return a.mags[2] == 12), "The pistol reloads over the network")
	return true


func _raw_peer(branch_name: String, node: Node) -> WebSocketMultiplayerPeer:
	var branch := Node.new()
	branch.name = branch_name
	add_child(branch)
	get_tree().set_multiplayer(MultiplayerAPI.create_default_interface(), branch.get_path())
	node.name = "Net"
	branch.add_child(node)
	return WebSocketMultiplayerPeer.new()


func _client(branch_name: String) -> Client:
	var branch := Node.new()
	branch.name = branch_name
	add_child(branch)
	get_tree().set_multiplayer(MultiplayerAPI.create_default_interface(), branch.get_path())
	var client := Client.new()
	client.net = Session.new()
	client.net.name = "Net"
	branch.add_child(client.net)
	client.wire()
	_clients.append(client)
	return client


func _state(client: Client, pos: Vector3, weapon: int = Duel.Weapon.RIFLE) -> void:
	client.net.send_state({
		"pos": pos, "vel": Vector3.ZERO, "yaw": 0.0, "pitch": 0.0,
		"mode": 2, "flags": 0, "wall_n": Vector3.ZERO, "weapon": weapon,
	})


func _travel(client: Client, from: Vector3, to: Vector3, observer: Client = null) -> bool:
	var pos := from
	while not pos.is_equal_approx(to):
		pos = pos.move_toward(to, 3.0)
		_state(client, pos)
		await _delay(0.08)
	_state(client, to)
	if observer == null:
		await _delay(0.15)
		return true
	var slot := client.net.my_slot
	var arrived := await _until(func() -> bool:
		return (observer.remotes.has(slot)
			and (observer.remotes[slot].pos as Vector3).is_equal_approx(to)))
	await _delay(0.15)
	return arrived


func _fire_at(client: Client, from: Vector3, target: Vector3) -> void:
	var eye := from + Vector3.UP * 1.6
	client.net.send_fire(eye, eye.direction_to(target + Vector3.UP * 0.9))


func _burst(client: Client, from: Vector3, target: Vector3, count: int) -> void:
	for shot in range(count):
		_fire_at(client, from, target)
		if shot < count - 1:
			await _delay(0.11)


func _until(condition: Callable, limit: float = 2.5) -> bool:
	var end := Time.get_ticks_msec() + int(limit * 1000.0)
	while not condition.call() and Time.get_ticks_msec() < end:
		await _delay(0.02)
	return condition.call()


func _delay(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _spare_port() -> int:
	var socket := TCPServer.new()
	if socket.listen(0, "127.0.0.1") != OK:
		return -1
	var port := socket.get_local_port()
	socket.stop()
	return port


func _await_port(port: int, listening: bool) -> bool:
	var deadline := Time.get_ticks_msec() + 5000
	var socket := StreamPeerTCP.new()
	var attempt_deadline := 0
	while Time.get_ticks_msec() < deadline:
		if socket.get_status() == StreamPeerTCP.STATUS_NONE:
			socket.connect_to_host("127.0.0.1", port)
			attempt_deadline = Time.get_ticks_msec() + 1000
		await _delay(0.02)
		socket.poll()
		if socket.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			socket.disconnect_from_host()
			if listening:
				return true
		elif socket.get_status() == StreamPeerTCP.STATUS_ERROR:
			if not listening:
				return true
			socket = StreamPeerTCP.new()
		elif Time.get_ticks_msec() >= attempt_deadline:
			# Windows never reports a refused loopback connection; an open port accepts at once.
			if not listening:
				return true
			socket.disconnect_from_host()
			socket = StreamPeerTCP.new()
	return false


func _check(condition: bool, label: String) -> bool:
	print("%s %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1
	return condition


func _close_sessions() -> void:
	for client in _clients:
		client.net.leave()
	_clients.clear()
	if _server_pid > 0 and OS.is_process_running(_server_pid):
		OS.kill(_server_pid)
	_server_pid = -1


func _exit_tree() -> void:
	if _server_pid > 0 and OS.is_process_running(_server_pid):
		OS.kill(_server_pid)
