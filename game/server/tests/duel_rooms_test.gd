extends Node

const Session = preload("res://net/session.gd")
const Rooms = preload("res://server/duel_rooms.gd")
const Server = preload("res://server/duel_server.gd")
const Duel = preload("res://match/duel.gd")
const Tuning = preload("res://core/tuning.gd")

class Client:
	var net: Session
	var joined: int = 0
	var error: String
	var spawns: Dictionary[int, Vector3] = {}
	var moves: Dictionary[int, Vector3] = {}
	var shots: Array[int] = []
	var hits: Array[int] = []
	var at: Vector3

	func wire() -> void:
		net.joined.connect(func(_slot: int) -> void: joined += 1)
		net.failed.connect(func(reason: String) -> void: error = reason)
		net.spawned.connect(func(slot: int, xform: Transform3D, _rig: int, _life: int) -> void:
			spawns[slot] = xform.origin
			if slot == net.my_slot:
				at = xform.origin)
		net.remote_state.connect(func(slot: int, state: Dictionary) -> void: moves[slot] = state.pos)
		net.shot_fired.connect(func(slot: int, _from: Vector3, _end: Vector3, _hit: bool,
				_head: bool, _weapon: int, _lethal: bool) -> void: shots.append(slot))
		net.hit_confirmed.connect(func(slot: int, _killed: bool, _head: bool) -> void: hits.append(slot))

	func move_to(pos: Vector3) -> void:
		at = pos
		net.send_state({"pos": at, "vel": Vector3.ZERO, "yaw": 0.0, "pitch": 0.0,
			"mode": 0, "flags": 0, "wall_n": Vector3.ZERO})

	func fire_at(target: Vector3) -> void:
		var eye := at + Vector3.UP * Tuning.STAND_EYE
		net.send_fire(eye, eye.direction_to(target + Vector3.UP * 0.9))

	func playing() -> bool:
		return net.match_state.phase == "playing"

	func room_at(rooms: Rooms) -> Server:
		return rooms.room_for(net.multiplayer.get_unique_id())


var _clients: Array[Client] = []
var _url: String
var _failures: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Settings.primary = Tuning.Weapon.RIFLE
	var reservation := TCPServer.new()
	if not _check(reservation.listen(0, "::1") == OK, "Reserve an IPv6 loopback port"):
		get_tree().quit(1)
		return
	var port := reservation.get_local_port()
	reservation.stop()
	_url = "ws://[::1]:%d" % port
	var host := _session("Host")
	host._start_server({"port": str(port), "bind": "::1", "countdown": "0.05", "map": "ruin"})
	_stall_rule()
	await _exercise(host._rooms)
	for client in _clients:
		client.net.leave()
	_check(await _until(func() -> bool: return host._rooms.get_child_count() == 0),
		"Disconnecting everyone frees all room worlds")
	get_tree().quit(0 if _failures == 0 else 1)


# Shots a stalled line delivers together are not refused as too fast; the rate still holds.
func _stall_rule() -> void:
	var duel := Duel.new()
	duel.configure({"practice": ""})
	duel.add_player(0, Tuning.Weapon.RIFLE)
	duel.tick(1.0)
	_check(duel.fire(0) == Duel.Shot.ACCEPTED and duel.fire(0) == Duel.Shot.INTERVAL, "Two shots at once are too fast")
	duel.stalled(0, 0.2)
	var accepted := 0
	for shot in range(8):
		accepted += int(duel.fire(0) == Duel.Shot.ACCEPTED)
	_check(accepted == 2, "A stall forgives the shots it held back, and no more")


func _exercise(rooms: Rooms) -> void:
	for index in range(5):
		var client := _client()
		if not _check(await _until(func() -> bool: return client.joined == 1), "Admit player %d" % (index + 1)):
			return
	var a := _clients[0]
	var b := _clients[1]
	var c := _clients[2]
	var d := _clients[3]
	var e := _clients[4]
	var first := a.room_at(rooms)
	var second := c.room_at(rooms)
	var waiting := e.room_at(rooms)
	var ready := await _until(func() -> bool: return a.playing() and b.playing() and c.playing() and d.playing())
	if not _check(ready and first == b.room_at(rooms) and second == d.room_at(rooms)
			and first != second and waiting != first and waiting != second
			and e.net.match_state.phase == "waiting" and e.net.match_state.present == [true, false],
			"Five clients pair in order into two playing duels and one waiting room"):
		return
	for client in _clients:
		_check(client.net.match_state.map == "concrete", "Each client joins the concrete city")
	var first_space := first.get_world_3d().space
	var second_space := second.get_world_3d().space
	var waiting_space := waiting.get_world_3d().space
	_check(first_space != second_space and first_space != waiting_space and second_space != waiting_space
		and PhysicsServer3D.body_get_space(first._puppets[0].get_rid()) == first_space
		and PhysicsServer3D.body_get_space(second._puppets[0].get_rid()) == second_space,
		"Each room has its own physics space and puppets")
	for room: Server in [first, second, waiting]:
		var ray := PhysicsRayQueryParameters3D.create(Vector3(0, 29, 0), Vector3.ZERO, Tuning.LEVEL_MASK)
		var hit := room.get_world_3d().direct_space_state.intersect_ray(ray)
		_check(not hit.is_empty() and (hit.position as Vector3).is_equal_approx(Vector3(0, 18, 0)),
			"Each physics space contains the Cyber City spire")

	var other_pos := d.at
	if not await _shoot(a, b):
		return
	_check(c.shots.is_empty() and d.shots.is_empty() and e.shots.is_empty()
		and c.moves.is_empty() and d.moves.is_empty() and e.moves.is_empty()
		and d.net.match_state.health == [150, 150]
		and second._puppets[1].global_position == other_pos and second._history[1].size() == 1,
		"Movement, rewind history, shots and damage stay in the originating duel")

	var old_a: int = a.net.match_state.match_id
	var old_e: int = e.net.match_state.match_id
	b.net.leave()
	var paired := await _until(func() -> bool: return a.playing() and e.playing() and a.room_at(rooms) == waiting)
	if not _check(paired and a.net.my_slot == 0 and e.net.my_slot == 0 and a.joined == 1 and e.joined == 1
			and a.net.match_state.match_id > old_a and e.net.match_state.match_id > old_e
			and a.spawns[0] == e.spawns[1] and a.spawns[1] == e.spawns[0]
			and a.net.match_state.rigs == [1, 0] and e.net.match_state.rigs == [0, 1]
			and not is_instance_valid(first), "A departure pairs two waiting players and preserves both client slots"):
		return
	if not await _shoot(e, a):
		return
	_check(a.shots.back() == 1 and e.shots.back() == 0 and a.net.match_state.health == [137, 150]
		and e.net.match_state.health == [150, 137], "A migrated client receives shots and health in its original slot")

	e.net.leave()
	if not _check(await _until(func() -> bool:
			return a.net.match_state.phase == "waiting" and a.net.match_state.present == [true, false]),
			"A survivor waits when there is no other waiting player"):
		return
	var replacement := _client()
	_check(await _until(func() -> bool: return a.playing() and replacement.playing() and replacement.room_at(rooms) == waiting),
		"The next arrival fills the survivor's room")

	for index in range((Rooms.MAX_ROOMS - 2) * 2):
		var client := _client()
		if not _check(await _until(func() -> bool: return client.joined == 1), "Admit capacity player %d" % (index + 5)):
			return
	var extra := _client()
	_check(await _until(func() -> bool: return extra.error == Rooms.BUSY)
		and extra.net.my_slot == -1 and rooms.get_child_count() == Rooms.MAX_ROOMS,
		"The cap refuses the next client with the busy message")
	c.net.leave()
	if not _check(await _until(func() -> bool: return d.net.match_state.phase == "waiting"),
			"A vacancy opens at capacity"):
		return
	extra.net.join(_url)
	_check(await _until(func() -> bool: return extra.playing() and d.playing())
		and extra.room_at(rooms) == second and rooms.get_child_count() == Rooms.MAX_ROOMS,
		"A new player can fill a vacancy without opening a room at capacity")


func _shoot(shooter: Client, target: Client) -> bool:
	var previous_shots := shooter.shots.size()
	for step in range(6):
		shooter.move_to(shooter.at + Vector3.UP * 3.0)
		target.move_to(target.at + Vector3.UP * 3.0)
		await get_tree().create_timer(0.08).timeout
	var relayed := await _until(func() -> bool:
		return (shooter.moves.get(1 - shooter.net.my_slot) == target.at
			and target.moves.get(1 - target.net.my_slot) == shooter.at))
	if not _check(relayed, "Both movements reach their respective opponent"):
		return false
	await get_tree().create_timer(0.3).timeout
	shooter.fire_at(target.at)
	return _check(await _until(func() -> bool:
		return shooter.shots.size() > previous_shots and target.net.match_state.health[target.net.my_slot] == 137)
		and shooter.hits == [1 - shooter.net.my_slot], "A clear rifle shot damages the intended opponent")


func _session(branch_name: String) -> Session:
	var branch := Node.new()
	branch.name = branch_name
	add_child(branch)
	get_tree().set_multiplayer(MultiplayerAPI.create_default_interface(), branch.get_path())
	var net := Session.new()
	net.name = "Net"
	branch.add_child(net)
	return net


func _client() -> Client:
	var client := Client.new()
	client.net = _session("Client%d" % _clients.size())
	client.wire()
	_clients.append(client)
	client.net.join(_url)
	return client


func _until(condition: Callable) -> bool:
	var end := Time.get_ticks_msec() + 4000
	while not condition.call() and Time.get_ticks_msec() < end:
		await get_tree().create_timer(0.02).timeout
	return condition.call()


func _check(passed: bool, description: String) -> bool:
	print("%s %s" % ["PASS" if passed else "FAIL", description])
	_failures += int(not passed)
	return passed
