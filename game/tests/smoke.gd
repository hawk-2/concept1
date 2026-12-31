extends Node

const LOOPBACK := "127.0.0.1"
const LANES := ["core_test", "arena_test", "ui_test", "climber_test", "net_test", "effects_test",
	"visor_test", "feedback_test", "hit_feedback_test", "hands_test"]

class Child:
	var label: String
	var pid: int
	var stdout: FileAccess
	var stderr: FileAccess
	var out_tail: String
	var err_tail: String
	var exit_code: int
	var done: bool
	var passed: bool
	var failed: bool
	var log: String

var _children: Array[Child] = []
var _failed: bool
var _deadline: int


func _ready() -> void:
	_deadline = Time.get_ticks_msec() + 900000
	_run.call_deferred()


func _run() -> void:
	var suites: Array[Child] = []
	for lane: String in LANES:
		var scene := "res://tests/%s.tscn" % lane
		if not ResourceLoader.exists(scene):
			print("SKIP %s scene is absent" % lane)
			continue
		var child := _launch(lane, [scene])
		if child != null:
			suites.append(child)
	await _wait_for(suites, 720.0)
	for child in suites:
		_check(child.done and child.exit_code == 0 and child.passed and not child.failed,
			"%s child completed successfully" % child.label)
		_stop(child)
	await _duel()
	await _practice()
	await _refusals()
	for child in _children:
		_stop(child)
	get_tree().quit(1 if _failed else 0)


func _duel() -> void:
	var port := _spare_port()
	if not _check(port > 0, "Reserve a local duel port"):
		return
	var server := _launch("duel-server", ["--", "--server", "--bind=" + LOOPBACK,
		"--port=%d" % port, "--countdown=0.4", "--respawn=0.5", "--match-time=7", "--near-spawns"])
	if server == null:
		return
	if not await _ready_server(server):
		_stop(server)
		return
	var a := _launch("duel-bot-a", ["--", "--bot=" + _url(port)])
	var b := _launch("duel-bot-b", ["--", "--bot=" + _url(port)])
	if a != null and b != null:
		await _wait_for([a, b], 39.0, true)
		_check(a.done and a.exit_code == 0 and a.passed and not a.failed,
			"First main-scene bot completed the duel and rematch")
		_check(b.done and b.exit_code == 0 and b.passed and not b.failed,
			"Second main-scene bot completed the duel and rematch")
	if a != null:
		_stop(a)
	if b != null:
		_stop(b)
	_stop(server)


func _practice() -> void:
	var port := _spare_port()
	if not _check(port > 0, "Reserve a local practice port"):
		return
	var server := _launch("practice-server", ["--", "--server", "--practice",
		"--bind=" + LOOPBACK, "--port=%d" % port])
	if server == null:
		return
	if await _ready_server(server):
		var bot := _launch("practice-bot", ["--", "--bot=" + _url(port), "--bot-practice"])
		if bot != null:
			await _wait_for([bot], 39.0, true)
			_check(bot.done and bot.exit_code == 0 and bot.passed and not bot.failed,
				"Main-scene practice bot damaged the target and switched rig")
			_stop(bot)
	_stop(server)


# The real game against servers of another version, and a third player at a full one.
func _refusals() -> void:
	for case: Array in [[7, "Update the game"], [0, "The server needs an update"]]:
		var port := _spare_port()
		var server := _launch("v%d-server" % case[0], ["--", "--server", "--bind=" + LOOPBACK,
			"--port=%d" % port, "--protocol=%d" % case[0]])
		if server != null and await _ready_server(server):
			await _refused(port, "v%d-bot" % case[0], case[1])
		if server != null:
			_stop(server)
	var full_port := _spare_port()
	var full := _launch("full-server", ["--", "--server", "--bind=" + LOOPBACK, "--port=%d" % full_port])
	if full == null or not await _ready_server(full):
		return
	var seated: Array[Child] = []
	for index in range(2):
		seated.append(_launch("seated-%d" % index, ["--", "--server-url=" + _url(full_port), "--autoplay"]))
	var until := mini(_deadline, Time.get_ticks_msec() + 4000)
	while Time.get_ticks_msec() < until:
		await _poll()
	await _refused(full_port, "third-bot", "Match in progress. The server is full.")
	for child in seated:
		_stop(child)
	_stop(full)


func _refused(port: int, label: String, reason: String) -> void:
	var bot := _launch(label, ["--", "--bot=" + _url(port)])
	if bot == null:
		return
	await _wait_for([bot], 20.0)
	_check(bot.done and bot.exit_code == 1 and reason in bot.log, "%s was refused: %s" % [label, reason])


func _ready_server(server: Child) -> bool:
	var until := mini(_deadline, Time.get_ticks_msec() + 6000)
	while not server.passed and not server.done and Time.get_ticks_msec() < until:
		await _poll()
	return _check(server.passed and not server.done and not server.failed,
		"%s became ready through the default main scene" % server.label)


func _wait_for(children: Array[Child], seconds: float, stop_on_failure: bool = false) -> void:
	var until := mini(_deadline, Time.get_ticks_msec() + int(seconds * 1000.0))
	while Time.get_ticks_msec() < until:
		var finished := true
		for child in children:
			if stop_on_failure and (child.failed or (child.done and child.exit_code != 0)):
				return
			finished = finished and child.done
		if finished:
			return
		await _poll()
	_check(false, "Timed out waiting for %s" % children[0].label)


func _launch(label: String, args: PackedStringArray) -> Child:
	var command := PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://")])
	command.append_array(args)
	var pipes := OS.execute_with_pipe(OS.get_executable_path(), command, false)
	if pipes.is_empty():
		_check(false, "Could not launch %s" % label)
		return null
	var child := Child.new()
	child.label = label
	child.pid = pipes.pid
	child.stdout = pipes.stdio
	child.stderr = pipes.stderr
	_children.append(child)
	return child


func _poll() -> void:
	for child in _children:
		if child.done:
			continue
		_drain(child)
		if not OS.is_process_running(child.pid):
			child.exit_code = OS.get_process_exit_code(child.pid)
			child.done = true
			_drain(child, true)
			print("[%s] exit %d" % [child.label, child.exit_code])
	await get_tree().create_timer(0.025).timeout


func _drain(child: Child, flush: bool = false) -> void:
	child.out_tail = _read(child, child.stdout, child.out_tail, flush)
	child.err_tail = _read(child, child.stderr, child.err_tail, flush)


func _read(child: Child, pipe: FileAccess, tail: String, flush: bool) -> String:
	var bytes := pipe.get_buffer(65536)
	while not bytes.is_empty():
		tail += bytes.get_string_from_utf8()
		bytes = pipe.get_buffer(65536)
	var lines := tail.split("\n")
	var remainder: String = lines[lines.size() - 1]
	for index in range(lines.size() - 1):
		_log_line(child, lines[index])
	if flush and not remainder.is_empty():
		_log_line(child, remainder)
		return ""
	return remainder


func _log_line(child: Child, line: String) -> void:
	if line.is_empty():
		return
	print("[%s] %s" % [child.label, line])
	child.log += line + "\n"
	if line.begins_with("PASS ") or line.begins_with("Dedicated server ready"):
		child.passed = true
	if line.begins_with("FAIL ") or line.begins_with("SCRIPT ERROR:"):
		child.failed = true


func _spare_port() -> int:
	var socket := TCPServer.new()
	if socket.listen(0, LOOPBACK) != OK:
		return -1
	var port := socket.get_local_port()
	socket.stop()
	return port


func _url(port: int) -> String:
	return "ws://%s:%d" % [LOOPBACK, port]


func _stop(child: Child) -> void:
	if child.done:
		return
	OS.kill(child.pid)
	child.done = true
	_drain(child, true)


func _check(result: bool, label: String) -> bool:
	print("%s %s" % ["PASS" if result else "FAIL", label])
	_failed = _failed or not result
	return result


func _exit_tree() -> void:
	for child in _children:
		_stop(child)
