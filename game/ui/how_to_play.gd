extends Control
## How to play: both rigs' keys from MenuStyle.CONTROL_ROWS and how to win with each. Esc or Close shuts it.

signal closed

const MenuStyle := preload("res://ui/menu_style.gd")
const GROUP := &"how_to_play"

const TIPS := [
	["Fly to get above them.", "Land to refill your fuel.", "Hit them from above."],
	["Stay on walls and under cover.", "Grapple across the streets.", "Ambush them."],
]
const BOTH := "Both: the knife is fastest on foot. A heavy stab in the back kills."

var close_button: Button


func _init() -> void:
	name = "HowToPlay"
	visible = false
	add_to_group(GROUP)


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
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	_line(box, "Title", "HOW TO PLAY  -  1 v 1 duel. Online, rigs swap between matches.", 24)

	var grid := GridContainer.new()
	grid.name = "Table"
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 32)
	grid.add_theme_constant_override("v_separation", 2)
	box.add_child(grid)
	for heading: String in ["", "Jetpack", "Climber"]:
		MenuStyle.label(grid, "Heading", heading, 26, MenuStyle.COL_ACCENT)
	for row: Array in MenuStyle.CONTROL_ROWS:
		for i: int in 3:
			MenuStyle.label(grid, "Cell", row[i] if row[i] != "" else "-", 18, MenuStyle.COL_DIM if i == 0 else MenuStyle.COL_TEXT)
	MenuStyle.label(grid, "Win", "To win", 20, MenuStyle.BRASS)
	for tips: Array in TIPS:
		MenuStyle.label(grid, "Tips", "\n".join(tips), 20, MenuStyle.BRASS)

	_line(box, "Both", BOTH, 20)
	close_button = Button.new()
	close_button.name = "CloseButton"
	close_button.text = "Close  (Esc)"
	close_button.custom_minimum_size = Vector2(240, 48)
	close_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_button.add_theme_font_size_override("font_size", 20)
	close_button.pressed.connect(close)
	box.add_child(close_button)
	# The arrow keys and Tab stay here while the menu lies behind.
	for side: String in ["left", "right", "top", "bottom"]:
		close_button.set("focus_neighbor_" + side, NodePath("."))
	close_button.focus_next = NodePath(".")
	close_button.focus_previous = NodePath(".")


func _line(parent: Node, node_name: String, text: String, font_size: int) -> void:
	MenuStyle.label(parent, node_name, text, font_size).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


# The column of the chosen rig is lit and named; the other is dimmed.
func _mark_rig() -> void:
	var cells := get_node("Centre/Panel/Box/Table").get_children()
	for i: int in cells.size():
		var rig := i % 3 - 1
		if rig < 0:
			continue
		var cell := cells[i] as Label
		var mine: bool = rig == Settings.rig
		cell.modulate.a = 1.0 if mine else 0.45
		if i < 3:
			cell.text = ["Jetpack", "Climber"][rig] + ("  (your rig)" if mine else "")


func open() -> void:
	_mark_rig()
	visible = true
	if is_visible_in_tree():
		close_button.grab_focus()


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and (event.is_action_pressed("ui_cancel") or (InputMap.has_action("pause") and event.is_action_pressed("pause"))):
		close()
		get_viewport().set_input_as_handled()


## True while a panel is on screen, so the pause menu leaves Esc to it.
static func showing(tree: SceneTree) -> bool:
	return tree.get_nodes_in_group(GROUP).any(func(node: Node) -> bool: return (node as Control).is_visible_in_tree())
