extends Node
## Lag measurement, not a pass/fail test.
##   godot --headless --path game res://server/tests/lag_bench.tscn                 hit latency over a bad line
##   godot --headless --path game res://server/tests/lag_bench.tscn -- --load=8     server cost with 8 rooms
## Both start the server as its own process. --load reads its CPU time and memory (Windows only).

const Session = preload("res://net/session.gd")
const Tuning = preload("res://core/tuning.gd")
const Server = preload("res://server/duel_server.gd")
const BENCH := "res://server/tests/lag_bench.tscn"
const REFUSED := "user://lag_bench_refused.txt"
const CHEST := Vector3(0.0, 0.9, 0.0)
const LOAD_SECONDS := 20.0
const SHOTS := 30
const MAGAZINES := 4


# A distant, uneven line. TCP keeps order, so a late packet holds back the ones behind it.
class Line:
	extends Node
	var delay_ms := 0
	var jitter_ms := 0
	var stall_ms := 0 # a lost packet waits for its retransmission
	var to_port := 0
	var rng := RandomNumberGenerator.new()
	var _listener := TCPServer.new()
	var _links: Array[Array] = [] # [near, far, queue to far, queue to near]

	func open(port: int) -> void:
		rng.seed = 7
		_listener.listen(port, "127.0.0.1")

	func _process(_delta: float) -> void:
		while _listener.is_connection_available():
			var near := _listener.take_connection()
			near.set_no_delay(true)
			var far := StreamPeerTCP.new()
			far.connect_to_host("127.0.0.1", to_port)
			_links.append([near, far, [], []])
		for link in _links:
			_carry(link[0], link[1], link[2])
			_carry(link[1], link[0], link[3])

	func _carry(from: StreamPeerTCP, to: StreamPeerTCP, queue: Array) -> void:
		var now := Time.get_ticks_msec()
		from.poll()
		if from.get_status() == StreamPeerTCP.STATUS_CONNECTED and from.get_available_bytes() > 0:
			var due := now + delay_ms + rng.randi_range(0, jitter_ms)
			if stall_ms > 0 and rng.randf() < 0.02:
				due += stall_ms
			if not queue.is_empty():
				due = maxi(due, queue.back()[0])
			queue.append([due, from.get_data(from.get_available_bytes())[1]])
		to.poll()
		if to.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			return
		to.set_no_delay(true)
		while not queue.is_empty() and queue[0][0] <= now:
			to.put_data(queue.pop_front()[1])


class Client:
	var net: Session
	var at := Vector3.ZERO
	var fired_at := 0
	var marker: Array[int] = []
	var felt: Array[int] = []
	var other: Client
	var behind := 1 << 62 # least gap seen between this clock and a state's server stamp

	func wire() -> void:
		net.spawned.connect(func(slot: int, xform: Transform3D, _rig: int, _life: int) -> void:
			if slot == net.my_slot:
				at = xform.origin)
		net.remote_state.connect(func(_slot: int, state: Dictionary) -> void:
			behind = mini(behind, Time.get_ticks_msec() - int(state.t)))
		net.hit_confirmed.connect(func(_slot: int, _killed: bool, _head: bool) -> void:
			marker.append(Time.get_ticks_msec() - fired_at))
		net.damaged.connect(func(_from: Vector3, _amount: int, _head: bool) -> void:
			felt.append(Time.get_ticks_msec() - other.fired_at))

	func send() -> void:
		net.send_state({"pos": at, "vel": Vector3.ZERO, "yaw": 0.0, "pitch": 0.0,
			"mode": 0, "flags": 0, "wall_n": Vector3.ZERO})

	func fire_at(target: Vector3) -> void:
		var eye := at + Vector3.UP * Tuning.STAND_EYE
		fired_at = Time.get_ticks_msec()
		net.send_fire(eye, eye.direction_to(target + CHEST))


var _clients: Array[Client] = []
var _sessions: int = 0
var _served: Session # set in the server process of the latency run
var _written: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Settings.primary = Tuning.Weapon.RIFLE
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--serve="):
			_serve(arg.trim_prefix("--serve="))
			return
		if arg.begins_with("--load="):
			await _load(arg.trim_prefix("--load=").to_int())
			get_tree().quit()
			return
	# [one way, jitter, retransmission stall] in ms
	for line: Array in [[0, 0, 0], [30, 10, 0], [75, 30, 0], [75, 30, 200]]:
		await _latency(line[0], line[1], line[2])
	get_tree().quit()


# The real server, except that nobody dies or runs dry.
func _serve(port: String) -> void:
	_served = _session()
	_served._start_server({"port": port, "bind": "127.0.0.1", "countdown": "0.05", "near-spawns": ""})


func _physics_process(_delta: float) -> void:
	if _served == null:
		for client in _clients:
			client.send()
		return
	var rules := _served._server.rules
	for slot in range(2):
		rules.lives[slot].health = 150
		rules.lives[slot].ammo[Tuning.Weapon.RIFLE] = 30
	if Time.get_ticks_msec() - _written > 200:
		_written = Time.get_ticks_msec()
		FileAccess.open(REFUSED, FileAccess.WRITE).store_string(str(_served._server.rejected_shots))


func _free_port() -> int:
	var reservation := TCPServer.new()
	reservation.listen(0, "127.0.0.1")
	var port := reservation.get_local_port()
	reservation.stop()
	return port


func _session() -> Session:
	var branch := Node.new()
	_sessions += 1
	branch.name = "Session%d" % _sessions
	add_child(branch)
	get_tree().set_multiplayer(MultiplayerAPI.create_default_interface(), branch.get_path())
	var net := Session.new()
	net.name = "Net"
	branch.add_child(net)
	return net


func _client(url: String) -> Client:
	var client := Client.new()
	client.net = _session()
	client.wire()
	_clients.append(client)
	client.net.join(url)
	while client.net.my_slot < 0:
		await get_tree().create_timer(0.02).timeout
	return client


func _start(scene: String, user_args: PackedStringArray) -> int:
	var args := PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"), scene, "--"])
	args.append_array(user_args)
	return OS.create_process(OS.get_executable_path(), args)


func _latency(one_way: int, jitter: int, stall: int) -> void:
	var port := _free_port()
	var pid := _start(BENCH, ["--serve=%d" % port])
	await get_tree().create_timer(3.0).timeout
	var line := Line.new()
	line.delay_ms = one_way
	line.jitter_ms = jitter
	line.stall_ms = stall
	line.to_port = port
	line.open(_free_port())
	add_child(line)
	var url := "ws://127.0.0.1:%d" % line._listener.get_local_port()
	var a := await _client(url)
	var b := await _client(url)
	a.other = b
	b.other = a
	while a.net.match_state.phase != "playing" or b.net.match_state.phase != "playing":
		await get_tree().create_timer(0.02).timeout
	await get_tree().create_timer(1.5).timeout

	# Single shots: click to the shooter's marker and to the victim's health.
	var rewinds: Array[int] = []
	for shot in range(SHOTS):
		# The two processes count time from their own starts; the freshest state gives the difference.
		rewinds.append(Time.get_ticks_msec() - a.behind - int(a.net._viewed[1 - a.net.my_slot]) + 2 * one_way + jitter / 2)
		a.fire_at(b.at)
		await get_tree().create_timer(0.35 + 0.007 * (shot % 5)).timeout
	await get_tree().create_timer(1.0).timeout
	var marker := a.marker.duplicate()
	var felt := b.felt.duplicate()

	# Held trigger: whole magazines at the true rate.
	var accepted_before := a.marker.size()
	var interval: float = Tuning.WEAPONS[Tuning.Weapon.RIFLE].interval
	for magazine in range(MAGAZINES):
		var wait := 0.0
		var left := 30
		while left > 0:
			await get_tree().physics_frame
			wait -= 1.0 / Engine.physics_ticks_per_second
			if wait <= 0.00001:
				wait += interval
				a.fire_at(b.at)
				left -= 1
		await get_tree().create_timer(1.0).timeout
	print("BENCH line %d ms one way, %d ms jitter, %d ms stalls: marker %s, victim %s, held fire %d/%d hit, refused %s"
		% [one_way, jitter, stall, _spread(marker), _spread(felt), a.marker.size() - accepted_before,
		MAGAZINES * 30, FileAccess.get_file_as_string(REFUSED)])
	print("BENCH     rewind the shooter's view calls for: %s (limit %d)" % [_spread(rewinds), Server.MAX_REWIND_MS])

	for client in _clients:
		client.net.leave()
	await get_tree().create_timer(0.3).timeout
	for client in _clients:
		client.net.get_parent().queue_free()
	_clients.clear()
	line.queue_free()
	OS.kill(pid)
	await get_tree().create_timer(0.5).timeout


func _spread(values: Array) -> String:
	if values.is_empty():
		return "none"
	var sorted := values.duplicate()
	sorted.sort()
	var total := 0
	for value: int in sorted:
		total += value
	return "%d avg / %d p95 / %d max ms (n=%d)" % [total / sorted.size(),
		sorted[int((sorted.size() - 1) * 0.95)], sorted.back(), sorted.size()]


func _load(rooms: int) -> void:
	var port := _free_port()
	var pid := _start("res://server/dedicated.tscn", ["--server", "--port=%d" % port, "--countdown=0.05"])
	await get_tree().create_timer(3.0).timeout
	var empty := _usage(pid)
	await get_tree().create_timer(5.0).timeout
	var idle := _usage(pid)
	print("BENCH server empty: %.1f%% of one core, %.0f MB" % [(idle[0] - empty[0]) / 5.0 * 100.0, idle[1]])
	for index in range(rooms * 2):
		await _client("ws://127.0.0.1:%d" % port)
	await get_tree().create_timer(3.0).timeout
	var before := _usage(pid)
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < LOAD_SECONDS * 1000.0:
		# Every player fires about three times a second.
		for client in _clients:
			client.at.x += 0.02 if (Time.get_ticks_msec() / 2000) % 2 == 0 else -0.02
			client.fire_at(client.at + Vector3.FORWARD * 10.0)
		await get_tree().create_timer(0.3).timeout
	var after := _usage(pid)
	var seconds := (Time.get_ticks_msec() - start) / 1000.0
	var cpu: float = (after[0] - before[0]) / seconds
	print("BENCH %d rooms: %.1f%% of one core, %.3f ms of CPU per 60 Hz tick, %.0f MB"
		% [rooms, cpu * 100.0, cpu / 60.0 * 1000.0, after[1]])
	OS.kill(pid)


# [CPU seconds used, working set MB] of a process.
func _usage(pid: int) -> Array:
	var output := []
	# The console build is a wrapper: the engine is its child.
	OS.execute("powershell", ["-NoProfile", "-Command",
		("$c = Get-CimInstance Win32_Process -Filter 'ParentProcessId=%d' | ? Name -like 'Godot*';"
		+ " $p = Get-Process -Id $(if ($c) { $c.ProcessId } else { %d });"
		+ " '{0} {1}' -f $p.TotalProcessorTime.TotalSeconds, ($p.WorkingSet64/1MB)") % [pid, pid]], output)
	var parts := str(output[0]).strip_edges().split(" ")
	return [parts[0].to_float(), parts[1].to_float()]
