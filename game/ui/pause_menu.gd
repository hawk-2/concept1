extends Control
## Esc opens and closes this menu. It only reports Leave; integration decides what pausing means.

signal leave_pressed
signal film_pressed

const MenuStyle := preload("res://ui/menu_style.gd")
const HowToPlay := preload("res://ui/how_to_play.gd")
const FilmMenu := preload("res://ui/film_menu.gd")

const COL_TEXT := Color(1, 1, 1)

var resume_button: Button
var leave_button: Button
var film_button: Button
var quit_button: Button
var how_to_button: Button
var how_to: HowToPlay
var film_menu: FilmMenu
var mouse_sens_slider: HBoxContainer
var ads_sens_slider: HBoxContainer
var rig_row: HBoxContainer
var paused: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	visible = false


func _build() -> void:
	theme = MenuStyle.theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var dim: ColorRect = ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	MenuStyle.version(self)

	var columns := HBoxContainer.new()
	columns.name = "Columns"
	columns.alignment = BoxContainer.ALIGNMENT_CENTER
	columns.set_anchors_preset(Control.PRESET_FULL_RECT)
	columns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	columns.add_theme_constant_override("separation", 28)
	add_child(columns)

	var panel: PanelContainer = PanelContainer.new()
	panel.name = "Panel"
	panel.custom_minimum_size = Vector2(460, 0)
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	columns.add_child(panel)

	var box: VBoxContainer = VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	var title: Label = Label.new()
	title.name = "Title"
	title.text = "PAUSED"
	var title_settings := LabelSettings.new()
	title_settings.font_size = 26
	title_settings.font_color = COL_TEXT
	title.label_settings = title_settings
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	resume_button = _button(box, "ResumeButton", "Resume", set_paused.bind(false))

	var settings_box := MenuStyle.settings(box, "Settings")
	mouse_sens_slider = settings_box.get_node("MouseSensSlider")
	ads_sens_slider = settings_box.get_node("AdsSensMultSlider")

	MenuStyle.loadout(box, Vector2(64, 44))
	# Changeable in practice only; the match scene locks it online.
	rig_row = MenuStyle.choice(box, "Rig", MenuStyle.RIG, Vector2(64, 40))
	# The opponent is read when practice starts, and this menu only exists inside a match: the row shows
	# the choice in force and cannot change it. The main menu chooses it.
	MenuStyle.lock(MenuStyle.choice(box, "Opponent", MenuStyle.OPPONENT, Vector2(64, 40)))
	film_button = MenuStyle.icon_button(box, "FilmButton", &"film", Vector2(0, 44))
	film_button.add_theme_color_override("icon_normal_color", MenuStyle.STEEL)
	film_button.pressed.connect(func() -> void: film_menu.open())
	how_to_button = _button(box, "HowToButton", "How to play", func() -> void: how_to.open())
	leave_button = _button(box, "LeaveButton", "Leave", func() -> void: leave_pressed.emit())
	quit_button = _button(box, "QuitButton", "Quit", func() -> void: get_tree().quit())
	MenuStyle.controls(columns)
	how_to = HowToPlay.new()
	add_child(how_to)
	how_to.closed.connect(func() -> void: how_to_button.grab_focus())
	film_menu = FilmMenu.new()
	add_child(film_menu)
	film_menu.picked.connect(func() -> void: film_pressed.emit())


func _button(parent: Node, node_name: String, text: String, handler: Callable) -> Button:
	var button: Button = Button.new()
	button.name = node_name
	button.text = text
	button.custom_minimum_size = Vector2(0, 48)
	button.add_theme_font_size_override("font_size", 14)
	button.pressed.connect(handler)
	parent.add_child(button)
	return button


func _input(event: InputEvent) -> void:
	if not InputMap.has_action("pause") or not event.is_action_pressed("pause") or HowToPlay.showing(get_tree()):
		return
	toggle()
	get_viewport().set_input_as_handled()


func toggle() -> void:
	set_paused(not paused)


func set_paused(value: bool) -> void:
	paused = value
	visible = value
	how_to.visible = false
	film_menu.close()
	if value:
		resume_button.grab_focus()


func is_paused() -> bool:
	return paused
