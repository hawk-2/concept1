extends Node

signal status_changed(text: String)
signal joined(slot: int)
signal failed(reason: String)
signal left(reason: String)
signal tunnel_ready(url: String)
signal match_state_changed(state: Dictionary)
signal spawned(slot: int, xform: Transform3D, rig: int, life_id: int)
signal remote_state(slot: int, s: Dictionary)
signal heavy_swing_started(slot: int)
signal shot_fired(slot: int, origin: Vector3, end: Vector3, hit: bool, head: bool, weapon: int, killed: bool)
signal health_changed(slot: int, hp: int)
signal hit_confirmed(victim_slot: int, killed: bool, head: bool)
signal damaged(from_pos: Vector3, amount: int, head: bool)
signal eliminated(victim_slot: int, killer_slot: int)
## A shot struck a climber's claw or arm: amount of this shot, total on this reach. broken ends the reach.
signal claw_hit(victim_slot: int, shooter_slot: int, amount: int, total: int, broken: bool, at: Vector3)
signal ammo_synced(ammo: int, weapon: int)

const Server = preload("res://server/duel_server.gd")
const Rooms = preload("res://server/duel_rooms.gd")
const Duel = preload("res://match/duel.gd")
const Tuning = preload("res://core/tuning.gd")
const Colors = preload("res://player/body/colors.gd")
const TunnelWatchdog = preload("res://net/tunnel_watchdog.gd")
const SERVER_SCENE := "res://server/dedicated.tscn"
const LOOPBACK := "127.0.0.1"
const STATE_INTERVAL := 1.0 / 30.0
# Uncapped, a headless server loops about 145 times a second and uses up a shared CPU's allowance.
const SERVER_FPS := 60
# State relays are latest-only: none is added behind this much unsent data.
const RELAY_BACKLOG := 4096
const CONNECT_TIMEOUT_MS := 10000
# A sleeping server takes about 30 s to wake.
const RETRY_WINDOW_MS := 45000
const WAKING_AFTER_MS := 3000
# Raise when old and new builds can no longer play together.
# 7: the climber's faster floors, long claws and claw hits.
const PROTOCOL := 7
# Raw packets, so the RPC list stays the same as in builds without a version check.
const HELLO := 1
const PING := 2
const PONG := 3
const PRIMARY := 4 # Optional, sent before HELLO and when changed.
# Optional too, and ignored by builds without it: a client sends its armour, the server passes on the other's.
const ARMOUR := 5
const HELLO_TIMEOUT_MS := 4000
const PING_INTERVAL_MS := 1000
const SILENCE_LIMIT_MS := 10000
const OFFLINE := "No internet, or the server is down."
const FULL := "Match in progress. The server is full."
const OLD_CLIENT := "Update the game"
const OLD_SERVER := "The server needs an update"
const LOST := "Connection to the server was lost."

var my_slot: int = -1
var match_state: Dictionary = {}
var protocol: int = PROTOCOL # tests change it
var armour: int = -1 # this player's pick; -1 follows the setting. Tests and the practice bot set it.
var opponent_armour: int = 0 # black until the server says otherwise
var _sent_armour: int = -1
var _armours: Dictionary[int, int] = {} # server: player -> armour
var _contrary: bool # the practice bot wears what its opponent did not pick
var _checked: bool # the server passed the version check
var _rejected: bool
var _hello_deadline: int = 0
var _heard_at: int = 0
var _next_ping: int = 0
var _waking_at: int = 0
var _attempt: int = 0
var _unchecked: Dictionary[int, int] = {} # server: connected, primary or -1, no version yet
var _heard: Dictionary[int, int] = {} # server: player -> last ping
var _lives: Array[int] = [-1, -1]
var _spawn_primaries: Array[int] = [-1, -1]
# Server stamps of the other players' states: the newest, and the moment now drawn.
var _newest: Array[int] = [-1, -1]
var _viewed: Array[float] = [-1.0, -1.0]
var _server: Server
var _rooms: Rooms
var _tunnel_worker: Node
var _local_server: bool
var _map: String = Duel.DEFAULT_MAP # for the local server
var _peer: WebSocketMultiplayerPeer
var _state_seq: int = 0
var _sent_primary: int = -1
var _sent_weapon: int = -1
var _shot_seq: Dictionary[int, int] = {} # per magazine, for this life
var _queued_state: Dictionary = {}
var _state_elapsed: float = 0.0
var _connect_deadline: int = 0
var _retry_url: String = ""
var _retry_until: int = 0
var _server_idle_deadline: int = 0
var _next_child_check: int = 0
var _server_pid: int = -1
var _local_port: int = 0
var _startup_probe: StreamPeerTCP
var _want_tunnel: bool = false
var _tunnel_pid: int = -1
var _tunnel_result: String
var _tunnel_announced: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_reset_client()
	var args := _user_args()
	_contrary = args.has("fightbot")
	if args.has("tunnel-watchdog"):
		_start_tunnel_watchdog.call_deferred(args)
		return
	if args.has("server"):
		_start_server.call_deferred(args)
		return
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	(multiplayer as SceneMultiplayer).peer_packet.connect(_on_client_packet)


func _user_args() -> Dictionary:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--"):
			var parts := arg.substr(2).split("=", true, 1)
			args[parts[0]] = parts[1] if parts.size() == 2 else ""
	return args


func _start_server(args: Dictionary) -> void:
	var requested_port: String = args.get("port", "8080")
	var port := requested_port.to_int()
	if not requested_port.is_valid_int() or port < 1 or port > 65535:
		push_error("Invalid dedicated server port: %s" % requested_port)
		get_tree().quit(1)
		return
	var bind_address: String = args.get("bind", "*")
	_local_server = bind_address == LOOPBACK
	if not _local_server:
		args.erase("near-spawns") # a test flag
	var peer := WebSocketMultiplayerPeer.new()
	var err := peer.create_server(port, bind_address)
	if err != OK:
		push_error("Could not listen on %s:%d (%s)" % [bind_address, port, error_string(err)])
		get_tree().quit(1)
		return

	Engine.max_fps = SERVER_FPS
	protocol = str(args.get("protocol", str(PROTOCOL))).to_int()
	if _local_server or args.has("practice"):
		_server = Rooms.create_room(self, args)
		_server.message.connect(_send_event)
		_server.state_relay.connect(_relay_state)
	else:
		_rooms = Rooms.new()
		_rooms.configure(args)
		_rooms.message.connect(_send_event)
		_rooms.state_relay.connect(_relay_state)
		add_child(_rooms)
	var scene_api := multiplayer as SceneMultiplayer
	scene_api.server_relay = false
	scene_api.peer_connected.connect(_accept_peer)
	scene_api.peer_disconnected.connect(_drop_peer)
	scene_api.peer_packet.connect(_on_server_packet)
	if _local_server:
		_server_idle_deadline = Time.get_ticks_msec() + 30000
	_peer = peer
	scene_api.multiplayer_peer = peer
	print("Dedicated server ready on %s:%d%s" % [bind_address, port,
		" (practice)" if args.has("practice") else ""])


# A player gets a slot only after sending a matching protocol number.
func _accept_peer(peer_id: int) -> void:
	_unchecked[peer_id] = -1
	await get_tree().create_timer(HELLO_TIMEOUT_MS / 1000.0).timeout
	if _unchecked.erase(peer_id):
		# Builds older than the check understand this refusal.
		_refuse(peer_id, OLD_CLIENT)


func _on_server_packet(peer_id: int, packet: PackedByteArray) -> void:
	if packet.is_empty():
		return
	if packet[0] == PING and _heard.has(peer_id):
		_heard[peer_id] = Time.get_ticks_msec()
		_send_bytes(peer_id, PackedByteArray([PONG]))
	elif packet[0] == PRIMARY and packet.size() == 2 and packet[1] in Duel.PRIMARIES:
		if _unchecked.has(peer_id):
			_unchecked[peer_id] = packet[1]
		elif _heard.has(peer_id):
			var room := _room_for(peer_id)
			if room != null:
				room.set_primary(peer_id, packet[1])
	elif packet[0] == ARMOUR and packet.size() == 2 and packet[1] < Colors.ARMOURS.size():
		if _unchecked.has(peer_id) or _heard.has(peer_id):
			_armours[peer_id] = packet[1]
			_tell_armour()
	elif packet[0] == HELLO and packet.size() == 3 and _unchecked.has(peer_id):
		var primary: int = _unchecked[peer_id]
		_unchecked.erase(peer_id)
		var theirs := packet.decode_u16(1)
		_send_event(peer_id, "hello", [protocol])
		if theirs != protocol:
			_refuse(peer_id, OLD_CLIENT if theirs < protocol else OLD_SERVER)
		elif _admit_peer(peer_id, primary):
			_heard[peer_id] = Time.get_ticks_msec()
			_server_idle_deadline = 0
			_tell_armour()
		else:
			_close_later(peer_id)


func _admit_peer(peer_id: int, primary: int) -> bool:
	return _rooms.admit(peer_id, primary) if _rooms != null else _server.admit(peer_id, true, primary)


func _is_serving() -> bool:
	return _server != null or _rooms != null


func _room_for(peer_id: int) -> Server:
	return _rooms.room_for(peer_id) if _rooms != null else _server


func _refuse(peer_id: int, reason: String) -> void:
	_send_event(peer_id, "refused", [reason])
	_close_later(peer_id)


# Give the reliable refusal time to reach the rejected client before closing.
func _close_later(peer_id: int) -> void:
	await get_tree().create_timer(0.5).timeout
	if multiplayer.get_peers().has(peer_id):
		_peer.disconnect_peer(peer_id)


func _drop_peer(peer_id: int) -> void:
	_unchecked.erase(peer_id)
	_armours.erase(peer_id)
	if not _heard.erase(peer_id):
		return
	if _rooms != null:
		_rooms.drop(peer_id)
	else:
		_server.drop(peer_id)
	_tell_armour() # a survivor may have moved to another room
	if _local_server and _heard.is_empty():
		_server_idle_deadline = Time.get_ticks_msec() + 5000


# A lost connection never says goodbye, so silence frees the slot.
func _drop_silent_players(now: int) -> void:
	for peer_id: int in _heard.keys():
		if now - _heard[peer_id] > SILENCE_LIMIT_MS:
			print("Dropped a silent player")
			_drop_peer(peer_id)
			if multiplayer.get_peers().has(peer_id):
				(multiplayer as SceneMultiplayer).disconnect_peer(peer_id)


# Each player hears what the other one in the room wears.
func _tell_armour() -> void:
	for peer_id: int in _heard:
		var room := _room_for(peer_id)
		if room == null:
			continue
		for other: int in room.players:
			if other != 0 and other != peer_id and _peer_is_open(peer_id):
				_send_bytes(peer_id, PackedByteArray([ARMOUR, _armours.get(other, 0)]))


func join(url: String) -> void:
	if _is_serving():
		return
	_disconnect()
	# A stopped Fly machine needs a few seconds to wake, so keep retrying for a while.
	_retry_url = url.strip_edges()
	_retry_until = Time.get_ticks_msec() + RETRY_WINDOW_MS
	_connect_deadline = _retry_until
	_waking_at = Time.get_ticks_msec() + WAKING_AFTER_MS
	_connect(_retry_url)


func _connect(url: String) -> void:
	if not (url.begins_with("ws://") or url.begins_with("wss://")):
		_fail("Enter a ws:// or wss:// server address.")
		return
	if _waking_at > 0 or _retry_url.is_empty():
		status_changed.emit("Connecting")
	var peer := WebSocketMultiplayerPeer.new()
	peer.handshake_timeout = 10.0
	var err := peer.create_client(url)
	if err != OK:
		_fail("Could not connect: %s" % error_string(err))
		return
	_peer = peer
	multiplayer.multiplayer_peer = peer
	if _connect_deadline == 0:
		_connect_deadline = Time.get_ticks_msec() + CONNECT_TIMEOUT_MS


func host(with_tunnel: bool, map: String = Duel.DEFAULT_MAP) -> void:
	_start_local(false, with_tunnel, map)


func practice(map: String = Duel.DEFAULT_MAP) -> void:
	_start_local(true, false, map)


func leave() -> void:
	if _is_serving():
		return
	_disconnect()
	left.emit("Left session")


func _start_local(is_practice: bool, with_tunnel: bool, map: String) -> void:
	if _is_serving():
		return
	_disconnect()
	_map = map
	status_changed.emit("Starting practice server" if is_practice else "Starting server")
	var reservation := TCPServer.new()
	if reservation.listen(0, LOOPBACK) != OK:
		_fail("Could not reserve a local server port.")
		return
	_local_port = reservation.get_local_port()
	reservation.stop()
	_server_pid = _launch_server(_local_port, is_practice, ["--map=" + _map])
	if _server_pid <= 0:
		_fail("Could not start the local server.")
		return
	_want_tunnel = with_tunnel
	_connect_deadline = Time.get_ticks_msec() + CONNECT_TIMEOUT_MS


static func _launch_server(port: int, is_practice: bool, extra: PackedStringArray = []) -> int:
	var args := PackedStringArray(["--headless"])
	if OS.has_feature("editor"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	# Exported builds reject a scene path on the command line; main.gd starts the server on "--server".
	if OS.has_feature("editor"):
		args.append(SERVER_SCENE)
	args.append_array(["--", "--server", "--port=%d" % port, "--bind=" + LOOPBACK])
	if is_practice:
		args.append("--practice")
	args.append_array(extra)
	return OS.create_process(OS.get_executable_path(), args)


func _process(delta: float) -> void:
	if _tunnel_worker != null:
		return
	var now := Time.get_ticks_msec()
	if _is_serving():
		_drop_silent_players(now)
		if _server_idle_deadline > 0 and now >= _server_idle_deadline:
			print("Local server stopped after waiting without clients.")
			get_tree().quit()
		return
	if _connect_deadline > 0 and now >= _connect_deadline:
		_fail(OFFLINE)
		return
	if _hello_deadline > 0 and now >= _hello_deadline:
		_fail(OLD_SERVER)
		return
	if _waking_at > 0 and now >= _waking_at:
		_waking_at = 0
		status_changed.emit("Waking the server")
	if _checked and _can_reach():
		if now - _heard_at > SILENCE_LIMIT_MS:
			_on_server_disconnected()
			return
		_sync_primary()
		_sync_armour()
		if now >= _next_ping:
			_next_ping = now + PING_INTERVAL_MS
			_send_bytes(1, PackedByteArray([PING]))
	if _server_pid > 0 and now >= _next_child_check:
		_next_child_check = now + 250
		if not OS.is_process_running(_server_pid):
			_server_pid = -1
			_on_server_disconnected()
			return
	if _local_port > 0 and _peer == null:
		_poll_local_start()
	if _tunnel_pid > 0:
		_poll_tunnel()

	_state_elapsed += delta
	if _state_elapsed >= STATE_INTERVAL and not _queued_state.is_empty() and _can_send():
		_state_elapsed = fmod(_state_elapsed, STATE_INTERVAL)
		_state_seq += 1
		_submit_state.rpc_id(1, match_state.match_id, _lives[my_slot], _state_seq, _queued_state)
		_queued_state = {}


func _poll_local_start() -> void:
	if _startup_probe == null:
		_startup_probe = StreamPeerTCP.new()
		if _startup_probe.connect_to_host(LOOPBACK, _local_port) != OK:
			_startup_probe = null
			return
	_startup_probe.poll()
	match _startup_probe.get_status():
		StreamPeerTCP.STATUS_CONNECTED:
			_startup_probe.disconnect_from_host()
			_startup_probe = null
			_connect("ws://%s:%d" % [LOOPBACK, _local_port])
		StreamPeerTCP.STATUS_ERROR, StreamPeerTCP.STATUS_NONE:
			_startup_probe = null


func _start_tunnel() -> void:
	var binary := "cloudflared.exe" if OS.get_name() == "Windows" else "cloudflared"
	var executable := OS.get_executable_path().get_base_dir().path_join(binary)
	if not FileAccess.file_exists(executable):
		executable = ""
		var separator := ";" if OS.get_name() == "Windows" else ":"
		for entry in OS.get_environment("PATH").split(separator, false):
			var candidate := entry.strip_edges().trim_prefix("\"").trim_suffix("\"").path_join(binary)
			if FileAccess.file_exists(candidate):
				executable = candidate
				break
	if executable.is_empty():
		status_changed.emit("cloudflared was not found. Hosting locally.")
		return
	var args := PackedStringArray(["--headless"])
	if OS.has_feature("editor"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	_tunnel_result = "user://invite-%d-%d.txt" % [OS.get_process_id(), Time.get_ticks_usec()]
	args.append_array(["--", "--tunnel-watchdog", "--port=%d" % _local_port,
		"--cloudflared=" + executable, "--invite-result=" + _tunnel_result])
	_tunnel_pid = OS.create_process(OS.get_executable_path(), args)
	if _tunnel_pid <= 0:
		status_changed.emit("Could not start cloudflared. Hosting locally.")
		return
	status_changed.emit("Starting invite tunnel")


func _start_tunnel_watchdog(args: Dictionary) -> void:
	var worker := TunnelWatchdog.new()
	worker.configure(str(args.get("cloudflared", "")), str(args.get("port", "")).to_int(),
		str(args.get("invite-result", "")))
	_tunnel_worker = worker
	add_child(worker)


func _poll_tunnel() -> void:
	if not _tunnel_announced and FileAccess.file_exists(_tunnel_result):
		var url := FileAccess.get_file_as_string(_tunnel_result).strip_edges()
		if url.begins_with("wss://") and url.ends_with(".trycloudflare.com"):
			_tunnel_announced = true
			tunnel_ready.emit(url)
			status_changed.emit("Invite tunnel ready")
	if not OS.is_process_running(_tunnel_pid):
		_tunnel_pid = -1
		status_changed.emit("Invite tunnel stopped. Hosting locally.")


func _on_connected() -> void:
	_connect_deadline = 0
	_waking_at = 0
	_hello_deadline = Time.get_ticks_msec() + HELLO_TIMEOUT_MS
	var packet := PackedByteArray([HELLO, 0, 0])
	packet.encode_u16(1, protocol)
	_sent_primary = -1
	_sync_primary()
	_sent_armour = -1
	_sync_armour()
	_send_bytes(1, packet)


func _selected_primary() -> int:
	return Settings.primary if Settings.primary in Duel.PRIMARIES else Tuning.Weapon.RIFLE


func _sync_primary() -> void:
	var primary := _selected_primary()
	if primary != _sent_primary:
		_sent_primary = primary
		_send_bytes(1, PackedByteArray([PRIMARY, primary]))


func _sync_armour() -> void:
	var pick := armour if armour >= 0 else Colors.armour_index(Settings.armour)
	if pick != _sent_armour:
		_sent_armour = pick
		_send_bytes(1, PackedByteArray([ARMOUR, pick]))


func spawn_primary(slot: int) -> int:
	var primary := _spawn_primaries[slot]
	if primary >= 0:
		return primary
	return _selected_primary() if slot == my_slot else Tuning.Weapon.RIFLE


func _on_client_packet(_id: int, packet: PackedByteArray) -> void:
	if not packet.is_empty() and packet[0] == PONG:
		_heard_at = Time.get_ticks_msec()
	elif packet.size() == 2 and packet[0] == ARMOUR and packet[1] < Colors.ARMOURS.size():
		opponent_armour = packet[1]
		if _contrary:
			armour = 1 - opponent_armour


func _send_bytes(peer_id: int, packet: PackedByteArray) -> void:
	(multiplayer as SceneMultiplayer).send_bytes(packet, peer_id, MultiplayerPeer.TRANSFER_MODE_RELIABLE)


func _on_connection_failed() -> void:
	if not _retry_url.is_empty() and Time.get_ticks_msec() < _retry_until:
		var url := _retry_url
		var until := _retry_until
		var attempt := _attempt
		if _peer != null:
			multiplayer.multiplayer_peer = null
			_peer.close()
			_peer = null
		if not _name_resolves(url):
			_fail(OFFLINE)
			return
		_waking_at = 0
		status_changed.emit("Waking the server")
		get_tree().create_timer(1.5).timeout.connect(func() -> void:
			if _attempt == attempt and _peer == null:
				_connect_deadline = until
				_connect(url))
		return
	_fail(OFFLINE)


# Without internet the host name does not resolve; waiting would not help.
func _name_resolves(url: String) -> bool:
	var host := url.get_slice("://", 1).get_slice("/", 0).get_slice(":", 0)
	return host.is_valid_ip_address() or host.begins_with("[") or not IP.resolve_hostname(host).is_empty()


func _on_server_disconnected() -> void:
	var was_joined := my_slot >= 0
	_disconnect()
	if was_joined:
		left.emit(LOST)
	else:
		failed.emit("The server closed the connection.")


func _fail(reason: String) -> void:
	_disconnect()
	failed.emit(reason)


func _disconnect() -> void:
	_attempt += 1
	if _peer != null:
		multiplayer.multiplayer_peer = null
		_peer.close()
		_peer = null
	_stop_children()
	_connect_deadline = 0
	_retry_url = ""
	_retry_until = 0
	_waking_at = 0
	_reset_client()


func _reset_client() -> void:
	my_slot = -1
	opponent_armour = 0
	_checked = false
	_rejected = false
	_hello_deadline = 0
	_next_ping = 0
	_lives = [-1, -1]
	_spawn_primaries = [-1, -1]
	_newest = [-1, -1]
	_viewed = [-1.0, -1.0]
	_queued_state = {}
	_state_elapsed = 0.0
	_state_seq = 0
	_reset_armory()
	match_state = Duel.new().state


func _reset_armory() -> void:
	_sent_weapon = -1
	_shot_seq.clear()


func _stop_children() -> void:
	if _startup_probe != null:
		_startup_probe.disconnect_from_host()
		_startup_probe = null
	# Stop the server first. The watchdog owns cloudflared and exits when this
	# loopback port closes, even if the client was terminated without cleanup.
	if _server_pid > 0 and OS.is_process_running(_server_pid):
		OS.kill(_server_pid)
	_tunnel_pid = -1
	_server_pid = -1
	_next_child_check = 0
	_local_port = 0
	_tunnel_result = ""
	_tunnel_announced = false
	_want_tunnel = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_close()


func _exit_tree() -> void:
	_close()


# Say goodbye so the server frees the slot at once.
func _close() -> void:
	if not _is_serving() and _peer != null:
		_peer.close()
		_peer.poll()
	_stop_children()


func _can_reach() -> bool:
	return _peer != null and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func _can_send() -> bool:
	return my_slot >= 0 and _lives[my_slot] >= 0 and _can_reach()


# The drawn body trails its states by a blend (Player._physics_process). The same blend run
# on their stamps tells the server which moment is on screen.
func _physics_process(delta: float) -> void:
	var weight := 1.0 - exp(-Tuning.REMOTE_BLEND_RATE * delta)
	weight = 1.0 / maxf(1.0, 1.0 / weight - 0.5)
	for slot in range(2):
		if _newest[slot] >= 0:
			_viewed[slot] = _newest[slot] if _viewed[slot] < 0.0 else lerpf(_viewed[slot], _newest[slot], weight)


func send_state(s: Dictionary) -> void:
	if _can_send() and match_state.phase == "playing":
		var weapon: int = s.get("weapon", -1)
		if weapon >= 0 and weapon != _sent_weapon:
			# A switch must arrive in order with reload and fire, even if no shot follows.
			_equip(weapon)
		_queued_state = s.duplicate()


func _equip(weapon: int) -> void:
	_sent_weapon = weapon
	_action(Server.Action.EQUIP, [weapon])


func send_fire(origin: Vector3, dir: Vector3, weapon: int = 0) -> void:
	if not _can_send() or match_state.phase != "playing" or not Tuning.WEAPONS.has(weapon):
		return
	# A server that was not told the primary needs equip before the first shot.
	if _sent_weapon == -1 and weapon in Duel.PRIMARIES:
		_equip(weapon)
	var seq := 0
	if Tuning.WEAPONS[weapon].magazine > 0:
		seq = _shot_seq.get(weapon, 0) + 1
		_shot_seq[weapon] = seq
	_action(Server.Action.FIRE, [origin, dir, weapon, int(_viewed[1 - my_slot]), seq])


func send_reload(weapon: int = 0) -> void:
	_action(Server.Action.RELOAD, [weapon])


func vote_rematch() -> void:
	_action(Server.Action.VOTE, [])


func request_rig(rig: int) -> void:
	_action(Server.Action.RIG, [rig])


func _action(action: int, args: Array) -> void:
	if _can_send():
		_submit_action.rpc_id(1, match_state.match_id, _lives[my_slot], action, args)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _submit_state(match_id: int, life_id: int, seq: int, state: Dictionary) -> void:
	var sender := multiplayer.get_remote_sender_id()
	var room := _room_for(sender)
	if room != null:
		room.receive_state(sender, match_id, life_id, seq, state)


@rpc("any_peer", "call_remote", "reliable")
func _submit_action(match_id: int, life_id: int, action: int, args: Array) -> void:
	var sender := multiplayer.get_remote_sender_id()
	var room := _room_for(sender)
	if room != null:
		room.queue_action(sender, match_id, life_id, action, args)


func _send_event(peer_id: int, event: String, args: Array) -> void:
	if _peer_is_open(peer_id):
		_event.rpc_id(peer_id, event, args)


func _relay_state(peer_id: int, slot: int, match_id: int, life_id: int, state: Dictionary) -> void:
	if _peer_is_open(peer_id) and _peer.get_peer(peer_id).get_current_outbound_buffered_amount() < RELAY_BACKLOG:
		_receive_state.rpc_id(peer_id, slot, match_id, life_id, state)


func _peer_is_open(peer_id: int) -> bool:
	if not multiplayer.get_peers().has(peer_id):
		return false
	var socket := _peer.get_peer(peer_id)
	return socket != null and socket.get_ready_state() == WebSocketPeer.STATE_OPEN


@rpc("authority", "call_remote", "unreliable_ordered")
func _receive_state(slot: int, match_id: int, life_id: int, state: Dictionary) -> void:
	if match_id == match_state.match_id and life_id == _lives[slot] and match_state.phase == "playing":
		_newest[slot] = state.get("t", -1)
		remote_state.emit(slot, state)


@rpc("authority", "call_remote", "reliable")
func _event(event: String, args: Array) -> void:
	if _rejected:
		return
	# A server without the version check admits at once: it is older than this game.
	if not _checked and event != "hello" and event != "refused":
		_reject(OLD_SERVER)
		return
	match event:
		"hello":
			if args[0] != protocol:
				_reject(OLD_SERVER if args[0] < protocol else OLD_CLIENT)
				return
			_checked = true
			_heard_at = Time.get_ticks_msec()
		"joined":
			my_slot = args[0]
			# The arena is built on joining, before the first match state arrives, so the map comes with this.
			if args.size() > 1:
				match_state.map = str(args[1])
			_hello_deadline = 0
			_connect_deadline = 0
			status_changed.emit("Connected")
			joined.emit(my_slot)
			if _want_tunnel and _peer != null and _local_port > 0:
				_start_tunnel()
		"refused":
			_reject(FULL if args[0] == "Room full" else str(args[0]))
		"notice":
			status_changed.emit(args[0])
		"match":
			if args[0].match_id != match_state.match_id:
				_lives = [-1, -1]
				_spawn_primaries = [-1, -1]
				_queued_state = {}
				_reset_armory()
			match_state = args[0]
			match_state_changed.emit(match_state)
		"spawn":
			var slot: int = args[0]
			_lives[slot] = args[3]
			_spawn_primaries[slot] = args[4] if args.size() > 4 else -1
			_newest[slot] = -1
			_viewed[slot] = -1.0
			if slot == my_slot:
				_queued_state = {}
				_reset_armory()
				_sent_weapon = _spawn_primaries[slot]
			spawned.emit(slot, args[1], args[2], args[3])
		"health":
			if args[0] in [0, 1]:
				match_state.health[args[0]] = args[1]
			if args[0] == my_slot and args[1] == 0:
				_queued_state = {}
			health_changed.emit(args[0], args[1])
		"ammo":
			# The server count includes only the shots it has processed.
			var pending := maxi(0, int(_shot_seq.get(args[1], 0)) - int(args[2]))
			ammo_synced.emit(maxi(0, int(args[0]) - pending), args[1])
		"heavy_swing":
			heavy_swing_started.emit(args[0])
		"shot":
			shot_fired.emit(args[0], args[1], args[2], args[3], args[4], args[5], args[6])
		"hit":
			hit_confirmed.emit(args[0], args[1], args[2])
		"claw_hit":
			claw_hit.emit(args[0], args[1], args[2], args[3], args[4], args[5])
		"damaged":
			damaged.emit(args[0], args[1], args[2])
		"eliminated":
			eliminated.emit(args[0], args[1])


# Polling is still inside the multiplayer API. Close after the RPC returns.
func _reject(reason: String) -> void:
	_rejected = true
	_hello_deadline = 0
	_fail.call_deferred(reason)
