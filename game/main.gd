extends Node

const DEDICATED := preload("res://server/dedicated.tscn")
const MENU_PATH := "res://ui/main_menu.tscn"
const MATCH_PATH := "res://game/match_scene.tscn"
const Updater := preload("res://core/updater.gd")

var _menu: Control
var _match: Node3D
var _bot_url: String
var _bot_practice: bool
var _fight_skill := -1.0 # at or above 0 this process is a fighting bot for someone's practice
var _opponent_pid := -1 # the bot process this player practises against
var _connecting: bool
var _practicing: bool
var _restart_practice: bool
var _opponent_left: bool
var _phase: String
var _updater: Node # fetching a newer build, if there is one


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if "--tunnel-watchdog" in args:
		return
	if "--server" in args:
		# The Net autoload initializes the dedicated process and its collision world.
		add_child(DEDICATED.instantiate())
		return
	for arg in args:
		if arg.begins_with("--bot="):
			_bot_url = arg.trim_prefix("--bot=")
		if arg.begins_with("--fightbot="):
			_bot_url = arg.trim_prefix("--fightbot=")
			_fight_skill = 0.5
		if arg.begins_with("--skill="):
			_fight_skill = clampf(arg.trim_prefix("--skill=").to_float(), 0.0, 1.0)
	_bot_practice = "--bot-practice" in args
	preload("res://audio/ui_audio.gd").attach(get_tree())
	var scene := load(MENU_PATH) as PackedScene
	if scene == null:
		_fail_launch("The main menu could not be loaded.")
		return
	_menu = scene.instantiate() as Control
	if _menu == null or not _menu.has_method("set_state"):
		_fail_launch("The main menu script could not be loaded.")
		return
	# Above the match HUD, so the menu can cover a match that is still waiting.
	var front := CanvasLayer.new()
	front.layer = 100
	add_child(front)
	front.add_child(_menu)
	_menu.connect("play_pressed", _play)
	_menu.connect("practice_pressed", _practice)
	_menu.connect("cancel_pressed", Net.leave)
	Settings.map_changed.connect(_on_map_changed)
	if _menu.has_signal("film_pressed"):
		_menu.connect("film_pressed", _film)
	for arg in args:
		if arg.begins_with("--server-url="):
			Settings.server_url = arg.trim_prefix("--server-url=")
	Net.status_changed.connect(_on_status)
	Net.failed.connect(_on_failed)
	Net.left.connect(_on_left)
	Net.joined.connect(_on_joined)
	Net.match_state_changed.connect(_on_match_state)
	if not _bot_url.is_empty():
		_join.call_deferred(_bot_url)
	elif Updater.wanted():
		_updater = Updater.new()
		_updater.set("may_restart", func() -> bool: return _match == null and not _connecting and not _practicing and _menu.visible)
		add_child(_updater)
	_dev_flags()


# Developer flags: "--server-url=URL" points Play elsewhere, "--autoplay" presses Play, "--autopractice" starts practice,
# "--autohost" hosts with an invite link, "--autorig=N" picks a rig, "--shot=PATH" saves a screenshot after 6 s and quits.
func _dev_flags() -> void:
	var args := OS.get_cmdline_user_args()
	if "--autoplay" in args:
		_play.call_deferred()
	if "--autopractice" in args:
		_practice.call_deferred()
	if "--autohost" in args:
		Net.tunnel_ready.connect(func(url: String) -> void: print("INVITE ", url))
		Net.status_changed.connect(func(text: String) -> void: print("STATUS ", text))
		_host.call_deferred(true)
	for arg in args:
		if arg.begins_with("--autorig="):
			var rig := int(arg.trim_prefix("--autorig="))
			get_tree().create_timer(3.0).timeout.connect(func() -> void: Net.request_rig(rig))
		if arg.begins_with("--shot="):
			var path := arg.trim_prefix("--shot=")
			get_tree().create_timer(6.0).timeout.connect(func() -> void:
				get_viewport().get_texture().get_image().save_png(path)
				Net.leave()
				get_tree().quit())


func _prepare_connection(headline: String) -> bool:
	if _connecting or is_instance_valid(_match):
		return false
	_connecting = true
	_practicing = false
	_opponent_left = false
	_phase = "waiting"
	_menu.call("show_error", "")
	_menu.call("set_state", headline)
	return true


func _join(url: String) -> void:
	if _prepare_connection("Connecting"):
		Net.join(url)


func _play() -> void:
	_join(Settings.server_url)


func _host(with_tunnel: bool) -> void:
	if _prepare_connection("Starting"):
		Net.host(with_tunnel, Settings.map)


func _practice() -> void:
	if _prepare_connection("Starting practice"):
		_practicing = true
		# Against a bot, practice is a private duel: this process hosts it and a second one plays the bot.
		if Settings.practice_opponent > 0:
			Net.host(false, Settings.map)
		else:
			Net.practice(Settings.map)


func _on_joined(slot: int) -> void:
	var scene := load(MATCH_PATH) as PackedScene
	var match_node := scene.instantiate() as Node3D if scene != null else null
	if match_node == null or not match_node.has_method("configure"):
		if match_node != null:
			match_node.free()
		_on_unavailable_match.call_deferred()
		return
	_match = match_node
	_match.call("configure", slot, not _bot_url.is_empty(), _bot_practice)
	_match.set("practising", _practicing and _bot_url.is_empty())
	if _fight_skill >= 0.0:
		_match.call("set_fight_bot", _fight_skill)
	elif _practicing and Settings.practice_opponent > 0 and _bot_url.is_empty():
		_start_opponent()
	_connecting = false
	add_child(_match)
	_show_waiting(Net.match_state)


func _on_match_state(state: Dictionary) -> void:
	if is_instance_valid(_match):
		_show_waiting(state)


# A duel without an opponent stays behind the menu, which says what it is waiting for.
func _show_waiting(state: Dictionary) -> void:
	var previous := _phase
	_phase = state.phase
	if _phase != "waiting" or state.practice or _practicing:
		_opponent_left = false
		_menu.hide()
		return
	if previous != "waiting":
		_opponent_left = true
	if _opponent_left:
		_menu.call("set_state", "Opponent left", "Waiting for another player. Send the game to a friend and press Play together.")
	else:
		_menu.call("set_state", "Waiting for another player", "Send the game to a friend and press Play together.")
	_menu.show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_unavailable_match() -> void:
	var reason := "The match scene could not be loaded."
	if not _bot_url.is_empty():
		_fail_launch(reason)
	else:
		Net.leave()
		_on_failed(reason)


func _on_status(status: String) -> void:
	if is_instance_valid(_match):
		_match.call("show_session_status", status)
		return
	if not _connecting:
		return
	match status:
		"Connecting":
			_menu.call("set_state", "Connecting", "" if _practicing else "The first connection can take 30 seconds while the server wakes.")
		"Waking the server":
			_menu.call("set_state", "Waking the server", "The server sleeps when nobody plays. The first connection can take 30 seconds.")


func _close_match() -> void:
	_connecting = false
	_practicing = false
	_stop_opponent()
	if is_instance_valid(_match):
		_match.hide()
		_match.queue_free()
		_match = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_menu.show()
	_menu.call("set_state", "")


func _on_failed(reason: String) -> void:
	_close_match()
	_menu.call("show_error", reason)
	if not _bot_url.is_empty():
		_fail_launch(reason)


func _on_left(reason: String) -> void:
	_close_match()
	if _restart_practice:
		_restart_practice = false
		_practice.call_deferred()
		return
	_menu.call("show_error", "" if reason == "Left session" else reason)
	if not _bot_url.is_empty():
		_fail_launch(reason)


func _fail_launch(reason: String) -> void:
	push_error(reason)
	get_tree().quit(1)


# The practice opponent: a headless copy of the game that joins the local duel and plays the fight bot.
func _start_opponent() -> void:
	_stop_opponent()
	var args := PackedStringArray(["--headless"])
	if OS.has_feature("editor"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	var skill := 0.3 if Settings.practice_opponent == 1 else 0.8
	args.append_array(["--", "--fightbot=ws://127.0.0.1:%d" % int(Net.get(&"_local_port")), "--skill=%.2f" % skill])
	_opponent_pid = OS.create_process(OS.get_executable_path(), args)


func _stop_opponent() -> void:
	if _opponent_pid > 0 and OS.is_process_running(_opponent_pid):
		OS.kill(_opponent_pid)
	_opponent_pid = -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		_stop_opponent()


# Two bots fight, watched from outside. Esc comes back to the menu.
func _film() -> void:
	if is_instance_valid(_match) or _connecting:
		Net.leave()
	var scene := load("res://film/film.tscn") as PackedScene
	if scene == null:
		return
	var film := scene.instantiate()
	_menu.hide()
	add_child(film)
	film.tree_exited.connect(func() -> void:
		if is_instance_valid(_menu):
			_menu.show()
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE)


## Choosing another arena in the pause menu during practice starts practice again there.
func _on_map_changed() -> void:
	if _practicing and is_instance_valid(_match) and _bot_url.is_empty():
		_restart_practice = true
		Net.leave()
