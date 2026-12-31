extends Control

const MenuStyle := preload("res://ui/menu_style.gd")
const HowToPlay := preload("res://ui/how_to_play.gd")
const FilmMenu := preload("res://ui/film_menu.gd")
## Main menu. Emits intents; integration wires them to Net. Never calls Net itself.

signal play_pressed()
signal practice_pressed()
signal cancel_pressed()
signal film_pressed()

const COL_TEXT := Color(1, 1, 1)
const COL_DIM := Color(0.8, 0.8, 0.8)
const COL_ACCENT := Color(0.45, 0.85, 1.0)
const COL_BAD := Color(1.0, 0.35, 0.35)

var play_button: Button
var practice_button: Button
var film_button: Button
var quit_button: Button
var how_to_button: Button
var how_to: HowToPlay
var film_menu: FilmMenu
var cancel_button: Button
var error_label: Label
var buttons_box: VBoxContainer
var state_box: VBoxContainer
var headline_label: Label
var detail_label: Label
var spinner: Spinner
var mouse_sens_slider: HBoxContainer
var ads_sens_slider: HBoxContainer


## A turning arc and the seconds waited, so a long wait never looks frozen.
class Spinner:
	extends Control

	var seconds: float = 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(0, 56)

	func _process(delta: float) -> void:
		if is_visible_in_tree():
			seconds += delta
			queue_redraw()

	func _draw() -> void:
		var centre := size * 0.5
		var turn := fmod(seconds * 4.0, TAU)
		draw_arc(centre, 22.0, 0.0, TAU, 40, Color(1, 1, 1, 0.12), 4.0, true)
		draw_arc(centre, 22.0, turn, turn + PI * 0.6, 20, COL_ACCENT, 4.0, true)
		draw_string(get_theme_default_font(), centre + Vector2(-20, 4), "%d s" % int(seconds),
			HORIZONTAL_ALIGNMENT_CENTER, 40, 12, COL_DIM)


func _ready() -> void:
	_build()
	# No settings file yet: a first launch.
	if not FileAccess.file_exists(Settings.CONFIG_PATH):
		how_to.open()


func _label(parent: Node, node_name: String, text: String, font_size: int, color: Color = COL_TEXT) -> Label:
	var label: Label = Label.new()
	label.name = node_name
	label.text = text
	var settings := LabelSettings.new()
	settings.font_size = font_size
	settings.font_color = color
	settings.outline_size = 4
	settings.outline_color = Color(0, 0, 0, 0.9)
	label.label_settings = settings
	parent.add_child(label)
	return label


func _panel(parent: Node, node_name: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = node_name
	parent.add_child(panel)
	return panel


func _button(parent: Node, node_name: String, text: String, handler: Callable) -> Button:
	var button: Button = Button.new()
	button.name = node_name
	button.text = text
	button.custom_minimum_size = Vector2(0, 44)
	button.add_theme_font_size_override("font_size", 14)
	button.pressed.connect(handler)
	parent.add_child(button)
	return button


func _build() -> void:
	theme = MenuStyle.theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var background: ColorRect = ColorRect.new()
	background.name = "Background"
	background.color = Color(0.09, 0.1, 0.13)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	# Also on screen while a match loads.
	MenuStyle.version(self)

	var columns: HBoxContainer = HBoxContainer.new()
	columns.name = "Columns"
	columns.alignment = BoxContainer.ALIGNMENT_CENTER
	columns.set_anchors_preset(Control.PRESET_FULL_RECT)
	columns.offset_left = 32
	columns.offset_top = 20
	columns.offset_right = -32
	columns.offset_bottom = -20
	columns.add_theme_constant_override("separation", 28)
	add_child(columns)

	var left: VBoxContainer = VBoxContainer.new()
	left.name = "MenuColumn"
	left.custom_minimum_size = Vector2(420, 0)
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 10)
	columns.add_child(left)

	var title: Label = _label(left, "Title", str(ProjectSettings.get_setting("application/config/name")).to_upper(), 28)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var play: PanelContainer = _panel(left, "PlayPanel")
	var play_box: VBoxContainer = VBoxContainer.new()
	play_box.name = "Box"
	play_box.add_theme_constant_override("separation", 8)
	play.add_child(play_box)

	buttons_box = VBoxContainer.new()
	buttons_box.name = "Buttons"
	buttons_box.add_theme_constant_override("separation", 8)
	play_box.add_child(buttons_box)
	MenuStyle.loadout(buttons_box, Vector2(64, 44))
	MenuStyle.choice(buttons_box, "Rig", MenuStyle.RIG, Vector2(64, 40))
	_label(buttons_box, "RigHint", "Rig is for Practice. Online the server deals it.", 12, COL_DIM).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	play_button = _button(buttons_box, "PlayButton", "Play", func() -> void: play_pressed.emit())
	play_button.custom_minimum_size = Vector2(0, 72)
	play_button.add_theme_font_size_override("font_size", 28)
	# The one button that matters stands out: a polished plate.
	for look: Array in [["normal", Color("#d5dde2")], ["hover", Color("#f2f6f8")], ["pressed", Color("#9aa5ac")]]:
		play_button.add_theme_stylebox_override(look[0], MenuStyle.plate(look[1], Color.WHITE, 6, 3))
	for colour_name: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		play_button.add_theme_color_override(colour_name, Color(0.03, 0.07, 0.1))
	practice_button = _button(buttons_box, "PracticeButton", "Practice", func() -> void: practice_pressed.emit())
	MenuStyle.choice(buttons_box, "Opponent", MenuStyle.OPPONENT, Vector2(64, 40))
	film_button = MenuStyle.icon_button(buttons_box, "FilmButton", &"film", Vector2(0, 44))
	film_button.add_theme_color_override("icon_normal_color", MenuStyle.STEEL)
	film_button.pressed.connect(func() -> void: film_menu.open())

	state_box = VBoxContainer.new()
	state_box.name = "State"
	state_box.add_theme_constant_override("separation", 8)
	state_box.visible = false
	play_box.add_child(state_box)
	headline_label = _label(state_box, "Headline", "", 18)
	headline_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	headline_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	spinner = Spinner.new()
	spinner.name = "Spinner"
	state_box.add_child(spinner)
	detail_label = _label(state_box, "Detail", "", 12, COL_DIM)
	detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cancel_button = _button(state_box, "CancelButton", "Cancel", func() -> void: cancel_pressed.emit())

	error_label = _label(play_box, "ErrorLabel", "", 14, COL_BAD)
	error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	error_label.visible = false

	var settings: PanelContainer = _panel(left, "SettingsPanel")
	var settings_box := MenuStyle.settings(settings, "Box")
	mouse_sens_slider = settings_box.get_node("MouseSensSlider")
	ads_sens_slider = settings_box.get_node("AdsSensMultSlider")

	how_to_button = _button(left, "HowToButton", "How to play", func() -> void: how_to.open())
	quit_button = _button(left, "QuitButton", "Quit", _on_quit)

	MenuStyle.controls(columns)

	how_to = HowToPlay.new()
	add_child(how_to)
	how_to.closed.connect(_on_how_to_closed)
	film_menu = FilmMenu.new()
	add_child(film_menu)
	film_menu.picked.connect(func() -> void: film_pressed.emit())


func _on_how_to_closed() -> void:
	# Written on the way out, so a first launch cut short shows the panel again.
	if not FileAccess.file_exists(Settings.CONFIG_PATH):
		Settings.save()
	how_to_button.grab_focus()


func _on_quit() -> void:
	get_tree().quit()


## An empty headline brings the Play button back; anything else waits with Cancel.
func set_state(headline: String, detail: String = "") -> void:
	var waiting := not headline.is_empty()
	if waiting:
		how_to.visible = false
		film_menu.close()
	if waiting and not state_box.visible:
		spinner.seconds = 0.0
	buttons_box.visible = not waiting
	state_box.visible = waiting
	headline_label.text = headline
	detail_label.text = detail
	detail_label.visible = not detail.is_empty()


func show_error(text: String) -> void:
	error_label.text = text
	error_label.visible = not text.is_empty()
