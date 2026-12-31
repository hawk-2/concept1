extends Control
## Asks what to watch the bots through, then says go. Esc or Back shuts it.

signal picked

const MenuStyle := preload("res://ui/menu_style.gd")
const HowToPlay := preload("res://ui/how_to_play.gd")
const FilmView := preload("res://film/film_view.gd")

## Button name and text, in the order shown. The film starts Bot 1 in the jetpack and Bot 2 climbing.
const CHOICES := [
	[FilmView.BOT_1, "Bot1Button", "Bot 1 eyes  -  Jetpack"],
	[FilmView.BOT_2, "Bot2Button", "Bot 2 eyes  -  Climber"],
	[FilmView.OVERVIEW, "OverviewButton", "Overview  -  the whole fight from the side"],
	[FilmView.TOP, "TopButton", "Top-down  -  the whole map"],
	[FilmView.DIRECTOR, "DirectorButton", "Director  -  cuts by itself"],
]

var first_button: Button


func _init() -> void:
	name = "FilmMenu"
	visible = false
	# The pause menu leaves Esc to whatever is in this group.
	add_to_group(HowToPlay.GROUP)


func _ready() -> void:
	theme = MenuStyle.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0, 0, 0, 0.85)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var centre := CenterContainer.new()
	centre.name = "Centre"
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var panel := PanelContainer.new()
	panel.name = "Panel"
	centre.add_child(panel)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	MenuStyle.label(box, "Title", "WATCH THE BOTS", 24).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for choice: Array in CHOICES:
		var button := _button(box, choice[1], choice[2])
		button.pressed.connect(_pick.bind(choice[0]))
		if first_button == null:
			first_button = button
	MenuStyle.label(box, "Hint", "Switch while watching with the number keys 1 2 3 4 0.", 14,
		MenuStyle.COL_DIM).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button(box, "BackButton", "Back  (Esc)").pressed.connect(close)


func _button(parent: Node, node_name: String, text: String) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = text
	button.custom_minimum_size = Vector2(480, 48)
	button.add_theme_font_size_override("font_size", 18)
	parent.add_child(button)
	return button


func open() -> void:
	visible = true
	if is_visible_in_tree():
		first_button.grab_focus()


func close() -> void:
	visible = false


func _pick(view: int) -> void:
	FilmView.chosen = view
	close()
	picked.emit()


func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and (event.is_action_pressed("ui_cancel") or (InputMap.has_action("pause") and event.is_action_pressed("pause"))):
		close()
		get_viewport().set_input_as_handled()
