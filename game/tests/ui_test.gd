extends Node
## Headless check of the UI lane: res://tests/ui_test.tscn. Prints PASS/FAIL lines, exits 1 on any failure.

const JETPACK := 0
const CLIMBER := 1
const MenuStyle := preload("res://ui/menu_style.gd")
const FilmView := preload("res://film/film_view.gd")

var _checks: int = 0
var _fails: int = 0


func _ready() -> void:
	await _run()
	print("%d checks, %d failed" % [_checks, _fails])
	if _fails == 0:
		print("PASS all ui checks")
	get_tree().quit(1 if _fails > 0 else 0)


func check(condition: bool, what: String) -> void:
	_checks += 1
	if condition:
		print("PASS " + what)
	else:
		_fails += 1
		print("FAIL " + what)


func _spawn(path: String) -> Node:
	var node: Node = (load(path) as PackedScene).instantiate()
	add_child(node)
	await get_tree().process_frame
	await get_tree().process_frame
	return node


func _on_screen(control: Control, what: String) -> void:
	var screen: Rect2 = get_viewport().get_visible_rect()
	var rect: Rect2 = control.get_global_rect()
	check(control.is_visible_in_tree() and rect.size.x > 1.0 and rect.size.y > 1.0, what + " is visible and has a size (%s)" % rect)
	check(screen.encloses(rect), what + " lies inside the screen (%s in %s)" % [rect, screen])


func _find(node: Node, path: String) -> Node:
	var found: Node = node.get_node_or_null(path)
	check(found != null, "node exists: " + path)
	return found


func _text(node: Node, path: String) -> String:
	return str((node.get_node(path) as Label).text)


static func player_state(rig: int) -> Dictionary:
	if rig == JETPACK:
		return {"rig": rig, "fuel": 0.4, "ammo": 7, "mag": 10, "reloading": false, "ads": false, "wall_ctx": "", "transfer_ready": 1.0, "speed": 13.0}
	return {"rig": rig, "fuel": 1.0, "ammo": 10, "mag": 10, "reloading": false, "ads": false, "wall_ctx": "TRANSFER", "transfer_ready": 0.5, "speed": 8.0}


static func match_state(phase: String, my_slot: int, scores: Array, time_left: float, extra: Dictionary = {}) -> Dictionary:
	var s: Dictionary = {
		"phase": phase, "match_id": 1, "time_left": time_left, "sudden_death": false,
		"scores": scores, "rigs": [JETPACK, CLIMBER], "health": [150, 150], "present": [true, true],
		"winner": -1, "rematch_votes": [false, false], "practice": false,
	}
	s.merge(extra, true)
	return s


func _run() -> void:
	await _test_hud()
	await _test_main_menu()
	await _test_pause_menu()
	await _test_how_to()
	await _test_intro()
	_test_boost_wind()


func _test_hud() -> void:
	print("--- duel_hud ---")
	var hud: Node = await _spawn("res://ui/duel_hud.tscn")
	check(hud is CanvasLayer, "duel_hud root is CanvasLayer")
	check(hud.has_signal("rematch_pressed") and hud.has_signal("leave_pressed"), "duel_hud declares rematch_pressed and leave_pressed")
	for method: String in ["set_player_state", "set_match_state", "set_health", "flash_hit", "show_damage_from", "show_banner"]:
		check(hud.has_method(method), "duel_hud has method " + method)
	var rematch_count: Array = [0]
	var leave_count: Array = [0]
	hud.rematch_pressed.connect(func() -> void: rematch_count[0] += 1)
	hud.leave_pressed.connect(func() -> void: leave_count[0] += 1)

	# Jetpack, playing.
	hud.set_player_state(player_state(JETPACK))
	hud.set_match_state(match_state("playing", 0, [2, 1], 183.4), 0)
	hud.set_health(150)
	await get_tree().process_frame
	check(_text(hud, "Root/HealthLabel") == "150", "jetpack playing: health shows 150")
	check(_text(hud, "Root/AmmoLabel") == "7", "jetpack playing: ammo shows 7")
	check(_text(hud, "Root/ScoreLabel") == "2 – 1", "slot 0: score reads from my side")
	check(_text(hud, "Root/TimerLabel") == "3:03", "timer formats 183 s as 3:03")
	var fuel_bar: ProgressBar = hud.get_node("Root/JetpackPanel/FuelBar")
	check(is_equal_approx(fuel_bar.value, 40.0), "jetpack: fuel bar at 40")
	check(hud.get_node("Root/JetpackPanel").visible and not hud.get_node("Root/ClimberPanel").visible, "jetpack: fuel panel shown, wall panel hidden")
	check(not hud.get_node("Root/EndPanel").visible, "playing: end panel hidden")
	check(not (hud.get_node("Root/Reticle") as Control).ads, "hip fire: crosshair not in ADS shape")
	_on_screen(hud.get_node("Root/HealthLabel"), "health label")
	_on_screen(hud.get_node("Root/AmmoLabel"), "ammo label")
	_on_screen(hud.get_node("Root/ScoreLabel"), "score label")
	_on_screen(hud.get_node("Root/TimerLabel"), "timer label")
	_on_screen(fuel_bar, "fuel bar")

	# Climber, slot 1, ADS, reload, low health.
	hud.set_player_state(player_state(CLIMBER))
	hud.set_match_state(match_state("playing", 1, [2, 4], 20.0), 1)
	hud.set_health(25)
	hud.set_player_state({"reloading": true, "ads": true})
	await get_tree().process_frame
	check(_text(hud, "Root/ScoreLabel") == "4 – 2", "slot 1: score reads from my side")
	check(_text(hud, "Root/AmmoLabel") == "–", "reloading: ammo shows a dash")
	check(_text(hud, "Root/HealthLabel") == "25", "health label follows set_health")
	check((hud.get_node("Root/HealthLabel") as Label).label_settings.font_color == hud.COL_BAD, "low health turns red")
	check(is_equal_approx((hud.get_node("Root/ClimberPanel/TransferBar") as ProgressBar).value, 50.0), "climber: transfer bar at 50")
	check(hud.get_node("Root/ClimberPanel").visible and not hud.get_node("Root/JetpackPanel").visible, "climber: wall panel shown, fuel panel hidden")
	check((hud.get_node("Root/Reticle") as Control).ads, "ADS: the crosshair gives way to the rifle's sight")
	check(_text(hud, "Root/TimerLabel") == "0:20", "timer formats 20 s as 0:20")

	var grip_icon: Control = hud.get_node("Root/ClimberPanel/GripIcon")
	var charge_rect: Rect2 = (hud.get_node("Root/ClimberPanel/TransferBar") as Control).get_global_rect()
	var grip_rect: Rect2 = grip_icon.get_global_rect()
	_on_screen(grip_icon, "climber grip icon")
	check(is_equal_approx(grip_rect.position.x - charge_rect.end.x, 8.0) and is_equal_approx(grip_rect.get_center().y, charge_rect.get_center().y), "grip icon sits beside the charge bar")
	var grip_states: Array[bool] = []
	var grip_visible: Array[bool] = []
	for grip_case: Array in [[1, "GRAB"], [1, "TRANSFER"], [1, "LAUNCH"], [1, ""], [0, "GRAB"]]:
		hud.set_player_state({"rig": grip_case[0], "wall_ctx": grip_case[1]})
		grip_states.append(grip_icon.available)
		grip_visible.append(grip_icon.is_visible_in_tree())
		check(grip_icon.get_global_rect() == grip_rect, "grip icon keeps its position and size")
	check(grip_states == [true, true, false, false, false], "grip outline lights up when the climber can take a wall")
	check(grip_visible == [true, true, true, true, false], "grip outline stays visible on the climber HUD")
	hud.set_player_state({"rig": 1})

	# Waiting and countdown.
	hud.set_match_state(match_state("waiting", 0, [0, 0], 0.0), 0)
	check(_text(hud, "Root/ScoreLabel") == "0 – 0", "waiting: score 0 - 0")
	check(_text(hud, "Root/TimerLabel") == "" and _text(hud, "Root/StatusLabel") == "Waiting", "waiting: no timer, waiting text")
	check(not hud.get_node("Root/EndPanel").visible, "waiting: end panel hidden")
	hud.set_match_state(match_state("countdown", 1, [0, 0], 2.2), 1)
	check(_text(hud, "Root/TimerLabel") == "" and _text(hud, "Root/StatusLabel") == "3", "countdown: only the number")
	check(not hud.get_node("Root/EndPanel").visible, "countdown: end panel hidden")

	# Sudden death, both slots.
	hud.set_match_state(match_state("playing", 0, [3, 3], 0.0, {"sudden_death": true}), 0)
	check(_text(hud, "Root/TimerLabel") == "SUDDEN DEATH", "sudden death label")
	check(not hud.get_node("Root/EndPanel").visible, "sudden death: end panel hidden")

	# Opponent gone mid-match.
	hud.set_match_state(match_state("playing", 0, [1, 1], 100.0, {"present": [true, false]}), 0)
	check(_text(hud, "Root/StatusLabel") == "Opponent left", "opponent drop shows a notice")

	# Ended: win, loss, no winner, votes.
	hud.set_match_state(match_state("ended", 0, [5, 3], 0.0, {"winner": 0}), 0)
	check(hud.get_node("Root/EndPanel").visible, "ended: end panel shown")
	check(_text(hud, "Root/EndPanel/Box/ResultLabel") == "WIN", "ended: winner == me shows YOU WIN")
	check(_text(hud, "Root/EndPanel/Box/FinalLabel") == "5 – 3", "ended: final score from my side")
	_on_screen(hud.get_node("Root/EndPanel"), "end panel")
	_on_screen(hud.get_node("Root/EndPanel/Box/Buttons/RematchButton"), "rematch button")
	_on_screen(hud.get_node("Root/EndPanel/Box/Buttons/LeaveButton"), "leave button")
	hud.set_match_state(match_state("ended", 0, [2, 5], 0.0, {"winner": 1}), 0)
	check(_text(hud, "Root/EndPanel/Box/ResultLabel") == "LOSE", "ended: winner == other shows YOU LOSE")
	hud.set_match_state(match_state("ended", 1, [2, 5], 0.0, {"winner": 1}), 1)
	check(_text(hud, "Root/EndPanel/Box/ResultLabel") == "WIN" and _text(hud, "Root/EndPanel/Box/FinalLabel") == "5 – 2", "ended as slot 1: result and score from slot 1")
	hud.set_match_state(match_state("ended", 1, [2, 5], 0.0, {"winner": -1}), 1)
	check(_text(hud, "Root/EndPanel/Box/ResultLabel") == "OVER", "ended: no winner shows MATCH OVER")
	hud.set_match_state(match_state("ended", 0, [5, 3], 0.0, {"winner": 0}), 0)
	check(_text(hud, "Root/EndPanel/Box/RematchLabel").is_empty(), "ended: no vote yet")
	(hud.get_node("Root/EndPanel/Box/Buttons/RematchButton") as Button).pressed.emit()
	check(rematch_count[0] == 1, "rematch button emits rematch_pressed")
	check(_text(hud, "Root/EndPanel/Box/RematchLabel") == "1 / 2", "my vote is counted")
	hud.set_match_state(match_state("ended", 0, [5, 3], 0.0, {"winner": 0, "rematch_votes": [true, true]}), 0)
	check(_text(hud, "Root/EndPanel/Box/RematchLabel") == "2 / 2", "both votes counted")
	hud.set_match_state(match_state("ended", 1, [5, 3], 0.0, {"winner": 0, "rematch_votes": [true, false]}), 1)
	check(_text(hud, "Root/EndPanel/Box/RematchLabel") == "1 / 2", "the other player's vote is counted")
	(hud.get_node("Root/EndPanel/Box/Buttons/LeaveButton") as Button).pressed.emit()
	check(leave_count[0] == 1, "leave button emits leave_pressed")
	hud.set_match_state(match_state("playing", 0, [0, 0], 240.0), 0)
	check(not hud.get_node("Root/EndPanel").visible, "next match: end panel hidden")

	# Practice.
	hud.set_player_state(player_state(JETPACK))
	hud.set_match_state(match_state("playing", 0, [0, 0], 0.0, {"practice": true}), 0)
	await get_tree().process_frame
	check(_text(hud, "Root/ScoreLabel") == "", "practice: no score")
	check(_text(hud, "Root/TimerLabel") == "", "practice: no timer")
	check(_text(hud, "Root/StatusLabel") == "", "practice: no status text")
	check(not hud.get_node("Root/EndPanel").visible, "practice: end panel hidden")
	hud.set_match_state(match_state("ended", 0, [0, 0], 0.0, {"practice": true}), 0)
	check(not hud.get_node("Root/EndPanel/Box/Buttons/RematchButton").visible and hud.get_node("Root/EndPanel/Box/Buttons/LeaveButton").visible, "practice ended: no rematch button, leave still there")

	# Hit marker, damage arc, banner.
	var reticle: Control = hud.get_node("Root/Reticle")
	check(reticle.hit_time == 0.0, "no hit marker at rest")
	hud.flash_hit(false)
	check(reticle.hit_time > 0.0 and not reticle.hit_killed, "flash_hit(false) shows a hit marker")
	hud.flash_hit(true)
	check(reticle.hit_killed, "flash_hit(true) shows a kill marker")
	check(reticle.arcs.is_empty(), "no damage arc at rest")
	hud.show_damage_from(1.5708)
	check(reticle.arcs.size() == 1 and is_equal_approx(float(reticle.arcs[0]["angle"]), 1.5708), "show_damage_from records the attacker angle")
	hud.show_banner("Opponent eliminated", 0.05)
	check(hud.get_node("Root/BannerLabel").visible and _text(hud, "Root/BannerLabel") == "Opponent eliminated", "banner shows its text")
	_on_screen(hud.get_node("Root/BannerLabel"), "banner")
	var timer: SceneTreeTimer = get_tree().create_timer(0.3)
	await timer.timeout
	check(not hud.get_node("Root/BannerLabel").visible, "banner hides after its seconds")
	hud.set_player_state({"ads": false})
	hud.set_player_state(player_state(CLIMBER))
	hud.set_player_state(player_state(JETPACK))
	hud.set_match_state(match_state("playing", 0, [0, 0], 240.0), 0)
	await get_tree().process_frame
	check(_text(hud, "Root/ScoreLabel") == "0 – 0", "back to a duel after practice")

	hud.free()
	await get_tree().process_frame


func _test_main_menu() -> void:
	print("--- main_menu ---")
	var menu: Node = await _spawn("res://ui/main_menu.tscn")
	check(menu is Control, "main_menu root is Control")
	check(menu.has_signal("play_pressed") and menu.has_signal("practice_pressed") and menu.has_signal("cancel_pressed"), "main_menu declares its three signals")
	for method: String in ["set_state", "show_error"]:
		check(menu.has_method(method), "main_menu has method " + method)
	var plays: Array = [0]
	var practices: Array = [0]
	var cancels: Array = [0]
	menu.play_pressed.connect(func() -> void: plays[0] += 1)
	menu.practice_pressed.connect(func() -> void: practices[0] += 1)
	menu.cancel_pressed.connect(func() -> void: cancels[0] += 1)

	var box := "Columns/MenuColumn/PlayPanel/Box/"
	var play: Button = _find(menu, box + "Buttons/PlayButton")
	var practice: Button = _find(menu, box + "Buttons/PracticeButton")
	var buttons: Control = _find(menu, box + "Buttons")
	var state: Control = _find(menu, box + "State")
	var headline: Label = _find(menu, box + "State/Headline")
	var detail: Label = _find(menu, box + "State/Detail")
	var cancel: Button = _find(menu, box + "State/CancelButton")
	var error_label: Label = _find(menu, box + "ErrorLabel")
	check(play.text == "Play" and practice.text == "Practice", "Play and Practice buttons present")
	check(menu.find_children("*", "LineEdit", true, false).all(func(edit: Node) -> bool: return edit.name == "Value"),
		"no address or invite box: the only text fields are the sensitivity values")
	check(not Settings.server_url.is_empty() and Settings.server_url.begins_with("wss://"), "the default server comes from Settings (%s)" % Settings.server_url)
	var stored := ConfigFile.new()
	stored.load("user://settings.cfg")
	var had: Variant = stored.get_value("network", "server_url", null)
	var default_url: String = Settings.server_url
	stored.set_value("network", "server_url", "wss://old.example")
	stored.save("user://settings.cfg")
	Settings.load()
	check(Settings.server_url == default_url, "an old saved address does not override the default")
	if had == null:
		stored.erase_section_key("network", "server_url")
	else:
		stored.set_value("network", "server_url", had)
	stored.save("user://settings.cfg")

	var table: GridContainer = _find(menu, "Columns/ControlsPanel/ControlsTable")
	check(table.columns == 3 and table.get_child_count() == (MenuStyle.CONTROL_ROWS.size() + 1) * 3, "controls table has 3 columns")
	_test_controls(table)
	_on_screen(menu.get_node("Columns/ControlsPanel"), "controls panel")
	_on_screen(play, "play button")
	_on_screen(menu.get_node("Columns/MenuColumn/QuitButton"), "quit button")

	play.pressed.emit()
	practice.pressed.emit()
	check(plays[0] == 1 and practices[0] == 1, "Play and Practice emit their signals")
	check(buttons.visible and not state.visible, "idle: buttons shown, no waiting card")
	menu.set_state("Waking the server", "It can take about 30 s.")
	await get_tree().process_frame
	check(state.visible and not buttons.visible and headline.text == "Waking the server" and detail.visible,
		"a waiting state replaces the buttons")
	_on_screen(cancel, "cancel button")
	cancel.pressed.emit()
	check(cancels[0] == 1, "Cancel emits cancel_pressed")
	menu.set_state("Connecting")
	check(headline.text == "Connecting" and not detail.visible, "a state without detail hides the detail line")
	menu.set_state("")
	check(buttons.visible and not state.visible, "set_state('') brings Play back")
	menu.show_error("Update the game")
	check(error_label.visible and error_label.text == "Update the game", "show_error shows the text")
	menu.show_error("")
	check(not error_label.visible, "show_error('') hides the error")

	# Weapon, arena, opponent and film.
	check(menu.has_signal("film_pressed"), "main_menu declares film_pressed")
	var films: Array = [0]
	menu.film_pressed.connect(func() -> void: films[0] += 1)
	var film: Button = _find(menu, box + "Buttons/FilmButton")
	_on_screen(film, "film button")
	film.pressed.emit()
	_test_film_menu(menu.film_menu, films)
	_test_choices(menu, box + "Buttons/")
	_test_rig_row(menu, box + "Buttons/")

	# Sensitivity sliders read and write Settings.
	var mouse: HSlider = _find(menu, "Columns/MenuColumn/SettingsPanel/Box/MouseSensSlider/Slider")
	var ads: HSlider = _find(menu, "Columns/MenuColumn/SettingsPanel/Box/AdsSensMultSlider/Slider")
	var old_mouse: float = Settings.mouse_sens
	var old_ads: float = Settings.ads_sens_mult
	check(is_equal_approx(mouse.value, old_mouse) and is_equal_approx(ads.value, old_ads), "sliders start from Settings values")
	mouse.value = 0.314
	ads.value = 0.9
	check(is_equal_approx(Settings.mouse_sens, 0.314) and is_equal_approx(Settings.ads_sens_mult, 0.9), "moving the sliders writes Settings")
	var saved: ConfigFile = ConfigFile.new()
	var saved_ok: bool = saved.load("user://settings.cfg") == OK and is_equal_approx(float(saved.get_value("look", "valorant_sens", 0.0)), 0.314)
	check(saved_ok, "slider change was saved to user://settings.cfg")
	check(is_equal_approx(rad_to_deg(Settings.look_scale(false)) * 1000.0, 0.314 * 70.0), "sensitivity matches Valorant: 0.07 degrees per count at 1.0")
	var typed: LineEdit = mouse.get_parent().get_node("Value")
	typed.text = "2.75"
	typed.focus_exited.emit()
	check(is_equal_approx(Settings.mouse_sens, 2.75), "typing a sensitivity past the slider's end writes Settings")
	typed.text = "abc"
	typed.focus_exited.emit()
	check(is_equal_approx(Settings.mouse_sens, 2.75) and typed.text == "2.750", "invalid typed sensitivity restores the current value")
	Settings.mouse_sens = old_mouse
	Settings.ads_sens_mult = old_ads
	Settings.save()

	menu.free()
	await get_tree().process_frame


## The rig row: default, hint, and the saved choice read again as after a restart.
func _test_rig_row(menu: Node, path: String) -> void:
	check(Settings.rig == JETPACK, "the rig is Jetpack by default")
	_on_screen(menu.get_node(path + "RigHint"), "rig hint")
	check(_text(menu, path + "RigHint").contains("Practice"), "the hint says the rig is for Practice")
	var reads: bool = Settings.reads_play
	for rig: int in [CLIMBER, JETPACK]:
		var button: Button = menu.get_node(path + "Rig/" + ("Climber" if rig == CLIMBER else "Jetpack"))
		button.pressed.emit()
		Settings.rig = 1 - rig
		Settings.reads_play = true
		Settings.load()
		Settings.reads_play = reads
		check(Settings.rig == rig, "rig %d survives a restart" % rig)
	for rig: int in [CLIMBER, JETPACK]:
		Settings.rig = rig
		menu.how_to.open()
		var cells: Array = menu.how_to.get_node("Centre/Panel/Box/Table").get_children()
		check((cells[1 + rig] as Label).text.contains("your rig") and not (cells[2 - rig] as Label).text.contains("your rig")
			and (cells[4 + rig] as Label).modulate.a > (cells[5 - rig] as Label).modulate.a, "how to play marks rig %d" % rig)
		menu.how_to.visible = false
	Settings.save()


## Every view can be picked; each sets the film's view, shuts the panel and starts the film once.
func _test_film_menu(film_menu: Control, films: Array) -> void:
	check(film_menu.visible and films[0] == 0, "Film opens the choice of view and starts nothing yet")
	var rows := {"Bot1Button": [FilmView.BOT_1, "Jetpack"], "Bot2Button": [FilmView.BOT_2, "Climber"],
		"OverviewButton": [FilmView.OVERVIEW, "side"], "TopButton": [FilmView.TOP, "map"],
		"DirectorButton": [FilmView.DIRECTOR, "Director"]}
	for button_name: String in rows:
		film_menu.open()
		var button: Button = _find(film_menu, "Centre/Panel/Box/" + button_name)
		_on_screen(button, button_name)
		var before: int = films[0]
		button.pressed.emit()
		check(FilmView.chosen == rows[button_name][0] and button.text.contains(rows[button_name][1])
			and films[0] == before + 1 and not film_menu.visible, "%s picks its view and starts the film" % button_name)
	film_menu.open()
	(film_menu.get_node("Centre/Panel/Box/BackButton") as Button).pressed.emit()
	check(not film_menu.visible and films[0] == rows.size(), "Back starts nothing")


func _test_pause_menu() -> void:
	print("--- pause_menu ---")
	var pause: Node = await _spawn("res://ui/pause_menu.tscn")
	check(pause is Control, "pause_menu root is Control")
	check(pause.has_signal("leave_pressed"), "pause_menu declares leave_pressed")
	var leaves: Array = [0]
	pause.leave_pressed.connect(func() -> void: leaves[0] += 1)
	var resume: Button = _find(pause, "Columns/Panel/Box/ResumeButton")
	var leave: Button = _find(pause, "Columns/Panel/Box/LeaveButton")
	_find(pause, "Columns/Panel/Box/QuitButton")
	_find(pause, "Columns/Panel/Box/Settings/MouseSensSlider/Slider")
	_find(pause, "Columns/Panel/Box/Settings/AdsSensMultSlider/Slider")
	check(not pause.visible and not pause.is_paused(), "pause menu starts hidden")
	check(pause.process_mode == Node.PROCESS_MODE_ALWAYS, "pause menu keeps processing while the tree is paused")
	check(resume.text == "Resume" and leave.text == "Leave", "Resume and Leave buttons present")

	check(InputMap.has_action("pause"), "pause action is bound")
	pause.toggle()
	check(pause.visible and pause.is_paused(), "toggle opens the pause menu")
	await get_tree().process_frame
	check(pause.has_signal("film_pressed"), "pause menu declares film_pressed")
	var films: Array = [0]
	pause.film_pressed.connect(func() -> void: films[0] += 1)
	(_find(pause, "Columns/Panel/Box/FilmButton") as Button).pressed.emit()
	check(pause.film_menu.visible and films[0] == 0, "pause menu Film asks what to watch first")
	pause.get_viewport().push_input(_escape())
	check(not pause.film_menu.visible and pause.is_paused(), "Esc shuts the choice and leaves the game paused")
	(_find(pause, "Columns/Panel/Box/FilmButton") as Button).pressed.emit()
	_test_film_menu(pause.film_menu, films)
	_test_choices(pause, "Columns/Panel/Box/", ["Opponent/"])
	var kept_opponent: int = Settings.practice_opponent
	pause.set_paused(false)
	Settings.practice_opponent = 2
	pause.set_paused(true)
	var hard: Button = _find(pause, "Columns/Panel/Box/Opponent/Hard bot")
	check(hard.button_pressed and hard.disabled and hard.is_visible_in_tree(),
		"the opponent the main menu chose still shows on the locked row")
	var next := (pause.get_node("Columns/Panel/Box/Loadout/Armour/White") as Button).find_next_valid_focus()
	check(next == pause.get_node("Columns/Panel/Box/Rig/Jetpack") or next == pause.get_node("Columns/Panel/Box/Rig/Climber")
		or next == pause.get_node("Columns/Panel/Box/FilmButton"), "keyboard focus passes over the locked opponent row")
	MenuStyle.lock(pause.rig_row)
	_test_locked_choice(pause, "Columns/Panel/Box/Rig", "rig", Settings.rig)
	MenuStyle.lock(pause.rig_row, false)
	Settings.practice_opponent = kept_opponent
	pause.set_paused(false)
	pause.set_paused(true)
	# A choice made in the other menu shows when this one opens again.
	var kept: int = Settings.primary
	pause.set_paused(false)
	Settings.primary = 1
	pause.set_paused(true)
	check((pause.get_node("Columns/Panel/Box/Loadout/Primary/Sniper") as Button).button_pressed, "choices are read again when the menu opens")
	Settings.primary = kept
	_on_screen(pause.get_node("Columns/Panel"), "pause panel")
	_on_screen(resume, "resume button")
	_on_screen(leave, "leave button")
	pause.get_viewport().push_input(_escape())
	await get_tree().process_frame
	check(not pause.visible and not pause.is_paused(), "Esc closes the open pause menu")
	pause.get_viewport().push_input(_escape())
	await get_tree().process_frame
	check(pause.visible and pause.is_paused(), "Esc opens the closed pause menu")

	get_tree().paused = true
	resume.pressed.emit()
	get_tree().paused = false
	check(not pause.visible, "Resume button closes the pause menu while the tree is paused")
	pause.set_paused(true)
	leave.pressed.emit()
	check(leaves[0] == 1, "Leave match emits leave_pressed")
	await _test_pause_extras(pause)
	pause.free()
	await get_tree().process_frame


## First launch, the button, Esc and the fit on a 720 px screen, in both menus. The player's settings file is put back.
func _test_how_to() -> void:
	print("--- how to play ---")
	var path: String = Settings.CONFIG_PATH
	var kept := FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()
	DirAccess.remove_absolute(path)
	var menu: Node = await _spawn("res://ui/main_menu.tscn")
	var how: Control = menu.how_to
	check(how.visible, "first launch: How to play is open")
	_on_screen(how.get_node("Centre/Panel"), "how to play panel")
	var need: Vector2 = (how.get_node("Centre/Panel") as Control).get_combined_minimum_size()
	check(need.x <= 1280.0 and need.y <= 720.0, "how to play fits one 1280 x 720 screen (%s)" % need)
	var table: GridContainer = how.get_node("Centre/Panel/Box/Table")
	_test_controls(table)
	check(table.get_child_count() == (MenuStyle.CONTROL_ROWS.size() + 2) * 3, "how to play lists every control row and the tips")
	menu.get_viewport().push_input(_escape())
	check(not how.visible and FileAccess.file_exists(path), "Esc closes it and writes the settings file")
	(menu.how_to_button as Button).pressed.emit()
	check(how.visible, "the menu button opens it again")
	(how.close_button as Button).pressed.emit()
	check(not how.visible, "Close shuts it")
	var column: Control = menu.get_node("Columns/MenuColumn")
	check(column.get_combined_minimum_size().y <= 680.0, "menu column fits 720 px (%s)" % column.get_combined_minimum_size())
	menu.free()
	menu = await _spawn("res://ui/main_menu.tscn")
	check(not menu.how_to.visible, "with a settings file it stays closed")
	menu.free()
	if kept.is_empty():
		DirAccess.remove_absolute(path)
	else:
		FileAccess.open(path, FileAccess.WRITE).store_buffer(kept)
	var pause: Node = await _spawn("res://ui/pause_menu.tscn")
	pause.set_paused(true)
	(pause.how_to_button as Button).pressed.emit()
	check(pause.how_to.visible, "pause menu opens How to play")
	pause.get_viewport().push_input(_escape())
	check(not pause.how_to.visible and pause.is_paused(), "Esc closes the panel and leaves the game paused")
	(pause.how_to_button as Button).pressed.emit()
	pause.set_paused(false)
	check(not pause.how_to.visible, "closing the pause menu closes the panel")
	pause.free()
	await get_tree().process_frame


func _test_intro() -> void:
	print("--- intro banner ---")
	var path := "user://intro.cfg"
	var kept := FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()
	DirAccess.remove_absolute(path)
	var field := "intro_matches" in Settings
	var had: Variant = Settings.get("intro_matches")
	if field:
		Settings.set("intro_matches", 0)
	var hud: Node = await _spawn("res://ui/visor/visor_hud.tscn")
	var banner: Label = hud._intro
	for number: int in 4:
		hud.set_match_state(match_state("countdown", 0, [0, 0], 3.0), 0)
		hud.set_match_state(match_state("playing", 0, [0, 0], 240.0), 0)
		check(banner.visible == (number < 3), "match %d: intro banner %s" % [number + 1, "shown" if number < 3 else "not shown"])
		if number == 0:
			check(banner.text.contains("JETPACK") and banner.text.contains("Space: Rise") and banner.text.contains("Shift: Descend"), "jetpack intro names rig and keys")
			_on_screen(banner, "intro banner")
			check(banner.get_global_rect().end.y < get_viewport().get_visible_rect().size.y * 0.4, "intro banner stays above the crosshair")
			hud.set_match_state(match_state("playing", 0, [0, 0], 240.0, {"rigs": [CLIMBER, JETPACK]}), 0)
			check(banner.text.contains("CLIMBER"), "intro banner follows a rig changed while it shows")
			banner._process(5.5)
			check(banner.visible and banner.modulate.a < 1.0, "intro banner fades")
			banner._process(1.0)
			check(not banner.visible, "intro banner is gone after 6 s")
	check(banner.words(1).contains("CLIMBER") and banner.words(1).contains("Shift: Grab or grapple"), "climber intro names rig and keys")
	hud.free()
	if field:
		Settings.set("intro_matches", had)
		Settings.save()
	if kept.is_empty():
		DirAccess.remove_absolute(path)
	else:
		FileAccess.open(path, FileAccess.WRITE).store_buffer(kept)
	await get_tree().process_frame


func _test_controls(table: GridContainer) -> void:
	var cells: Array = table.get_children().map(func(cell: Node) -> String: return (cell as Label).text)
	var said := " | ".join(cells)
	check(said.contains("Space | Rise | Leap") and said.contains("Shift | Descend | Grab"), "controls: Space rises, Shift descends")
	check(said.contains("Right mouse (knife) | Heavy swing"), "controls: the knife's heavy swing is listed")
	check(not said.to_lower().contains("boost"), "controls: no boost")


## The settings, controls table and version the pause menu shares with the main menu.
func _test_pause_extras(pause: Node) -> void:
	pause.set_paused(true)
	await get_tree().process_frame
	var settings := "Columns/Panel/Box/Settings/"
	var mouse: HSlider = _find(pause, settings + "MouseSensSlider/Slider")
	var ads: HSlider = _find(pause, settings + "AdsSensMultSlider/Slider")
	var full: Array[Node] = pause.get_node("Columns/Panel/Box/Settings").find_children("*", "CheckBox", true, false)
	check(full.size() == 1 and (full[0] as CheckBox).text == "Fullscreen", "pause menu has the fullscreen box")
	_on_screen(mouse, "pause sensitivity slider")
	_on_screen(ads, "pause ADS slider")
	_on_screen(full[0], "pause fullscreen box")
	var old_mouse: float = Settings.mouse_sens
	var old_ads: float = Settings.ads_sens_mult
	mouse.value = 0.42
	ads.value = 0.8
	check(is_equal_approx(Settings.mouse_sens, 0.42) and is_equal_approx(Settings.ads_sens_mult, 0.8), "pause sliders write Settings at once")
	var saved := ConfigFile.new()
	check(saved.load("user://settings.cfg") == OK and is_equal_approx(float(saved.get_value("look", "valorant_sens", 0.0)), 0.42), "pause slider change is saved")
	pause.set_paused(false)
	Settings.mouse_sens = 0.5
	pause.set_paused(true)
	check(is_equal_approx(mouse.value, 0.5), "pause sliders are read again when the menu opens")
	Settings.mouse_sens = old_mouse
	Settings.ads_sens_mult = old_ads
	Settings.save()
	var table: GridContainer = _find(pause, "Columns/ControlsPanel/ControlsTable")
	_test_controls(table)
	_on_screen(pause.get_node("Columns/ControlsPanel"), "pause controls panel")
	check(not (pause.get_node("Columns/ControlsPanel") as Control).get_global_rect().intersects((pause.get_node("Columns/Panel") as Control).get_global_rect()), "pause controls sit beside the menu")
	var version: Label = _find(pause, "Version")
	check(version.text == "Build " + str(ProjectSettings.get_setting("application/config/version", "")), "pause menu shows the version")
	_on_screen(version, "pause version")
	_on_screen(pause.get_node("Columns/Panel"), "pause panel with settings")
	_on_screen(pause.get_node("Columns/Panel/Box/QuitButton"), "pause quit button")
	# The headless window is taller than the game's, so check the height it is designed for.
	var height: float = ProjectSettings.get_setting("display/window/size/viewport_height")
	check((pause.get_node("Columns/Panel") as Control).size.y <= height, "pause menu fits a %d px tall screen" % int(height))
	pause.set_paused(false)


## Every choice row under path. The rows in locked cannot change in this menu.
func _test_choices(menu: Node, path: String, locked: Array = []) -> void:
	var rows := {
		"Loadout/Primary/": ["primary", {"Sniper": 1, "Rifle": 0}],
		"Loadout/Map/": ["map", {"Neon": "neon", "Concrete": "concrete"}],
		"Loadout/Armour/": ["armour", {"White": "white", "Black": "black"}],
		"Rig/": ["rig", {"Climber": 1, "Jetpack": 0}],
		"Opponent/": ["practice_opponent", {"Easy bot": 1, "Hard bot": 2, "Target": 0}],
	}
	for row: String in rows:
		var property: String = rows[row][0]
		var before: Variant = Settings.get(property)
		if row in locked:
			_test_locked_choice(menu, path + row, property, before)
			continue
		for button_name: String in rows[row][1]:
			var button: Button = _find(menu, path + row + button_name)
			_on_screen(button, button_name + " choice")
			if property == "armour":
				check(button.text == button_name, button_name + " is named on the button")
			else:
				check(button.text.is_empty() and button.icon != null, button_name + " is an icon")
			check(not button.disabled and button.focus_mode == Control.FOCUS_ALL, button_name + " can be chosen here")
			button.button_pressed = true
			button.pressed.emit()
			check(before == null or Settings.get(property) == rows[row][1][button_name], "%s sets %s" % [button_name, property])
		if before != null:
			Settings.set(property, before)
	Settings.save()


## A row that cannot change in this menu. Disabled is what turns a click away and FOCUS_NONE what keeps
## keyboard focus off; the choice in force is still shown, as a dimmed version of its live look.
func _test_locked_choice(menu: Node, path: String, property: String, before: Variant) -> void:
	var row: HBoxContainer = menu.get_node(path)
	var lit := 0
	for child: Node in row.get_children():
		var button := child as Button
		_on_screen(button, "%s locked choice" % button.name)
		check(button.disabled and button.focus_mode == Control.FOCUS_NONE and not button.has_focus(),
			"%s is greyed and out of the focus order" % button.name)
		var locked_plate := button.get_theme_stylebox("disabled") as StyleBoxFlat
		var icon := button.get_theme_color("icon_disabled_color").a
		if button.button_pressed:
			lit += 1
			check(locked_plate != button.get_theme_stylebox("pressed") and locked_plate.border_width_bottom == 3
				and icon < button.get_theme_color("icon_pressed_color").a,
				"%s shows the choice in force as a dimmed brass plate" % button.name)
		else:
			check(locked_plate != button.get_theme_stylebox("normal") and locked_plate.border_width_bottom == 0
				and icon < button.get_theme_color("icon_normal_color").a,
				"%s draws dim while locked" % button.name)
	check(lit == 1 and Settings.get(property) == before,
		"%s stays %s, and the choice in force still shows" % [property, before])


func _test_boost_wind() -> void:
	var wind: ColorRect = load("res://ui/boost_wind.gd").new()
	add_child(wind)
	var centre := Vector2(0.5, 0.5)
	check(not wind.visible, "boost wind is hidden at rest")
	check(wind.mouse_filter == Control.MOUSE_FILTER_IGNORE, "boost wind never takes the mouse")
	for tick in range(12):
		wind.set_wind(1.0, centre, 1.0 / 60.0)
	check(wind.visible and is_equal_approx(wind._strength, 1.0), "boost wind reaches full strength within 0.2 s")
	var phase: float = wind._phase
	wind.set_wind(1.0, centre, 1.0 / 60.0, -1.0)
	check(wind._phase < phase, "boost wind runs inward when flying backward")
	for tick in range(24):
		wind.set_wind(0.0, Vector2.INF, 1.0 / 60.0)
	check(not wind.visible, "boost wind hides again within 0.4 s")
	wind.queue_free()


func _escape() -> InputEventKey:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.physical_keycode = KEY_ESCAPE
	event.pressed = true
	return event
