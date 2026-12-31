extends Node
## Human preview of the UI: res://tests/ui_preview.tscn (run without --headless).
## Steps through fixture states every STEP_SECONDS. Right arrow or Space advances, Esc quits.
## Headless: runs every step once without waiting, then exits 0.

const UiTest := preload("res://tests/ui_test.gd")

const STEP_SECONDS := 3.0
const HEADLESS_SECONDS := 0.05

var _steps: Array[Dictionary] = []
var _index: int = -1
var _timer: Timer
var _hud: CanvasLayer
var _caption: Label


func _ready() -> void:
	var headless: bool = DisplayServer.get_name() == "headless"
	_timer = Timer.new()
	_timer.wait_time = HEADLESS_SECONDS if headless else STEP_SECONDS
	_timer.timeout.connect(_next)
	add_child(_timer)

	var hud: CanvasLayer = (load("res://ui/duel_hud.tscn") as PackedScene).instantiate()
	add_child(hud)
	var menu: Control = (load("res://ui/main_menu.tscn") as PackedScene).instantiate()
	add_child(menu)
	var pause: Control = (load("res://ui/pause_menu.tscn") as PackedScene).instantiate()
	add_child(pause)
	_hud = hud

	_caption = Label.new()
	_caption.name = "Caption"
	var settings := LabelSettings.new()
	settings.font_size = 16
	settings.font_color = Color(1, 1, 0.4)
	settings.outline_size = 6
	settings.outline_color = Color.BLACK
	_caption.label_settings = settings
	_caption.position = Vector2(16, 690)
	add_child(_caption)

	var jet: Dictionary = UiTest.player_state(UiTest.JETPACK)
	var climb: Dictionary = UiTest.player_state(UiTest.CLIMBER)
	_steps = [
		{"name": "main menu", "menu": true, "run": func() -> void:
			menu.set_state("")
			menu.show_error("")},
		{"name": "main menu: waking the server", "menu": true, "run": func() -> void:
			menu.set_state("Waking the server", "It sleeps when nobody plays. This can take about 30 s.")},
		{"name": "main menu: waiting for the other player", "menu": true, "run": func() -> void:
			menu.set_state("Waiting for the other player", "The match starts when they press Play.")},
		{"name": "main menu: server needs an update", "menu": true, "run": func() -> void:
			menu.set_state("")
			menu.show_error("The server needs an update")},
		{"name": "HUD: jetpack, playing, slot 0, 2 - 1", "run": func() -> void:
			hud.set_player_state(jet)
			hud.set_health(150)
			hud.set_match_state(UiTest.match_state("playing", 0, [2, 1], 183.0), 0)},
		{"name": "HUD: jetpack low fuel, low health, ADS", "run": func() -> void:
			hud.set_player_state(jet.merged({"fuel": 0.03, "ads": true, "ammo": 3, "speed": 13.0}))
			hud.set_health(25)},
		{"name": "HUD: jetpack reloading", "run": func() -> void:
			hud.set_player_state(jet.merged({"reloading": true, "ads": false, "ammo": 0}))},
		{"name": "HUD: climber attached, transfer half charged, slot 1", "run": func() -> void:
			hud.set_player_state(climb)
			hud.set_health(100)
			hud.set_match_state(UiTest.match_state("playing", 1, [2, 4], 20.0), 1)},
		{"name": "HUD: climber wall in reach, full charge", "run": func() -> void:
			hud.set_player_state(climb.merged({"wall_ctx": "GRAB", "transfer_ready": 1.0, "ads": true}))},
		{"name": "HUD: hit marker and damage from the right", "run": func() -> void:
			hud.flash_hit(false)
			hud.show_damage_from(PI * 0.5)},
		{"name": "HUD: kill marker and damage from behind", "run": func() -> void:
			hud.flash_hit(true)
			hud.show_damage_from(PI)},
		{"name": "HUD: banner", "run": func() -> void:
			hud.show_banner("Opponent eliminated", 60.0)},
		{"name": "HUD: waiting for opponent", "run": func() -> void:
			hud.set_match_state(UiTest.match_state("waiting", 0, [0, 0], 0.0), 0)},
		{"name": "HUD: countdown", "run": func() -> void:
			hud.set_match_state(UiTest.match_state("countdown", 0, [0, 0], 2.2), 0)},
		{"name": "HUD: sudden death", "run": func() -> void:
			hud.set_match_state(UiTest.match_state("playing", 0, [3, 3], 0.0, {"sudden_death": true}), 0)},
		{"name": "HUD: opponent disconnected", "run": func() -> void:
			hud.set_match_state(UiTest.match_state("playing", 0, [1, 1], 100.0, {"present": [true, false]}), 0)},
		{"name": "HUD: ended, you win, no votes", "run": func() -> void:
			hud.set_match_state(UiTest.match_state("ended", 0, [5, 3], 0.0, {"winner": 0}), 0)},
		{"name": "HUD: ended, you lose, one vote", "run": func() -> void:
			hud.set_match_state(UiTest.match_state("ended", 1, [5, 2], 0.0, {"winner": 0, "rematch_votes": [false, true]}), 1)},
		{"name": "HUD: ended, both voted", "run": func() -> void:
			hud.set_match_state(UiTest.match_state("ended", 0, [5, 3], 0.0, {"winner": 0, "rematch_votes": [true, true]}), 0)},
		{"name": "HUD: practice", "run": func() -> void:
			hud.set_player_state(jet)
			hud.set_health(150)
			hud.set_match_state(UiTest.match_state("playing", 0, [0, 0], 0.0, {"practice": true}), 0)},
		{"name": "pause menu", "pause": true},
	]
	if not headless:
		print("UI preview: %d steps, %.0f s each. Right arrow / Space = next, Esc = quit." % [_steps.size(), STEP_SECONDS])
	_next()
	_timer.start()


func _unhandled_input(event: InputEvent) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			get_tree().quit()
		elif event.keycode == KEY_RIGHT or event.keycode == KEY_SPACE:
			_next()
			_timer.start()


func _next() -> void:
	_index += 1
	if _index >= _steps.size():
		if DisplayServer.get_name() == "headless":
			print("PASS ui_preview cycled %d states" % _steps.size())
			get_tree().quit()
		return
	var step: Dictionary = _steps[_index]
	_hud.visible = not step.get("menu", false) and not step.get("pause", false)
	for child: Node in get_children():
		if child.name == "MainMenu":
			child.visible = step.get("menu", false)
		elif child.name == "PauseMenu":
			child.visible = step.get("pause", false)
	if step.has("run"):
		(step["run"] as Callable).call()
	_caption.text = "Step %d/%d: %s   (Right arrow / Space = next, Esc = quit)" % [_index + 1, _steps.size(), step["name"]]
	if DisplayServer.get_name() == "headless":
		print("step %d/%d: %s" % [_index + 1, _steps.size(), step["name"]])
