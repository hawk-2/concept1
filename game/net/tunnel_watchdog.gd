extends Node

const LOOPBACK := "127.0.0.1"
const PROBE_INTERVAL_MS := 500
const PROBE_TIMEOUT_MS := 1500

var _executable: String
var _port: int
var _result_path: String
var _log_text: String
var _announced: bool
var _address := RegEx.create_from_string("https://[a-zA-Z0-9-]+\\.trycloudflare\\.com")
var _probe: StreamPeerTCP
var _next_probe: int
var _probe_deadline: int
var _cloudflared_pid: int = -1
var _stdout: FileAccess
var _stderr: FileAccess


func configure(executable: String, port: int, result_path: String) -> void:
	_executable = executable
	_port = port
	_result_path = result_path


func _process(_delta: float) -> void:
	if _port < 1 or _port > 65535 or not FileAccess.file_exists(_executable):
		get_tree().quit(1)
		return
	var now := Time.get_ticks_msec()
	if _probe == null and now >= _next_probe:
		_probe = StreamPeerTCP.new()
		_probe_deadline = now + PROBE_TIMEOUT_MS
		if _probe.connect_to_host(LOOPBACK, _port) != OK:
			get_tree().quit()
			return
	if _probe != null:
		_probe.poll()
		match _probe.get_status():
			StreamPeerTCP.STATUS_CONNECTED:
				_probe.disconnect_from_host()
				_probe = null
				_next_probe = now + PROBE_INTERVAL_MS
				if _cloudflared_pid <= 0:
					_start_cloudflared()
			StreamPeerTCP.STATUS_NONE, StreamPeerTCP.STATUS_ERROR:
				get_tree().quit()
				return
		if _probe != null and now >= _probe_deadline:
			get_tree().quit()
			return
	if _cloudflared_pid > 0:
		_read_output()
		if not OS.is_process_running(_cloudflared_pid):
			_cloudflared_pid = -1
			get_tree().quit()


func _start_cloudflared() -> void:
	var io := OS.execute_with_pipe(_executable, [
		"tunnel", "--url", "http://%s:%d" % [LOOPBACK, _port], "--no-autoupdate",
	], false)
	_cloudflared_pid = io.get("pid", -1)
	if _cloudflared_pid <= 0:
		get_tree().quit(1)
		return
	_stdout = io.get("stdio")
	_stderr = io.get("stderr")


func _read_output() -> void:
	var output := _stdout.get_buffer(4096)
	var errors := _stderr.get_buffer(4096)
	if _announced:
		return
	_log_text = (_log_text + output.get_string_from_utf8() + errors.get_string_from_utf8()).right(8192)
	var match_result := _address.search(_log_text)
	if match_result != null:
		var result := FileAccess.open(_result_path, FileAccess.WRITE)
		if result != null:
			result.store_string("wss://" + match_result.get_string().trim_prefix("https://"))
			result.close()
			_announced = true


func _exit_tree() -> void:
	if _cloudflared_pid > 0 and OS.is_process_running(_cloudflared_pid):
		OS.kill(_cloudflared_pid)
	if _announced:
		DirAccess.remove_absolute(_result_path)
