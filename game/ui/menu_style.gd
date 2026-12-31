extends RefCounted
## Angular steel plates, and the choices, settings, controls table and version shared by the main and pause menus.

const Icons := preload("res://ui/visor/visor_icons.gd")
const SensSlider := preload("res://ui/sens_slider.gd")
const FullscreenCheck := preload("res://ui/fullscreen_check.gd")

const STEEL := Color("#e4ebef")
const BRASS := Color("#d9b26f")
const CUT := 10 # The clipped corners of a plate.

const COL_TEXT := Color(1, 1, 1)
const COL_DIM := Color(0.8, 0.8, 0.8)
const COL_ACCENT := Color(0.45, 0.85, 1.0)

const Maps = preload("res://arena/maps/maps.gd")

## Key, Jetpack, Climber.
const CONTROL_ROWS := [
	["W A S D", "Fly", "Climb where you look"],
	["Space", "Rise", "Leap"],
	["Shift", "Descend", "Grab or grapple"],
	["Ctrl / C", "Crouch", ""],
	["Left / right mouse", "Fire / aim", "Fire / aim"],
	["Right mouse (knife)", "Heavy swing", "Heavy swing"],
	["R", "Reload", "Reload"],
	["1 2 3 Q Wheel", "Weapon", "Weapon"],
	["F1 F2", "Practice rig", "Practice rig"],
]

## Settings property, then one [value, node name, icon] for each choice; no icon writes the name.
const PRIMARY := ["primary", [[0, "Rifle", &"rifle"], [1, "Sniper", &"sniper"]]]
const MAP := ["map", [[Maps.IDS[0], "Concrete", &"concrete"], [Maps.IDS[1], "Neon", &"grid"]]]
const ARMOUR := ["armour", [["black", "Black", &""], ["white", "White", &""]]]
const RIG := ["rig", [[0, "Jetpack", &"jetpack"], [1, "Climber", &"climber"]]]
const OPPONENT := ["practice_opponent", [[0, "Target", &"target"], [1, "Easy bot", &"bot_easy"], [2, "Hard bot", &"bot_hard"]]]

static var _theme: Theme
static var _dim_lit: StyleBoxFlat


## A plate with two clipped corners and a lit top edge.
static func plate(face: Color, edge: Color, margin: int = 6, bottom: int = 0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = face
	box.border_color = edge
	box.border_width_top = 2
	box.border_width_bottom = bottom
	box.corner_radius_top_left = CUT
	box.corner_radius_bottom_right = CUT
	box.corner_detail = 1
	box.set_content_margin_all(margin)
	return box


static func theme() -> Theme:
	if _theme != null:
		return _theme
	_theme = Theme.new()
	_theme.set_stylebox("normal", "Button", plate(Color("#2a3035"), Color("#8d979e")))
	_theme.set_stylebox("hover", "Button", plate(Color("#3b444b"), STEEL))
	# Held down, or the choice in force: a brass edge above and below.
	_theme.set_stylebox("pressed", "Button", plate(Color("#4a3e28"), BRASS, 6, 3))
	_theme.set_stylebox("hover_pressed", "Button", plate(Color("#57492f"), BRASS, 6, 3))
	# Out of reach for now: a dark plate and a dim icon.
	_theme.set_stylebox("disabled", "Button", plate(Color("#1a1f22"), Color("#3f474d")))
	_theme.set_color("icon_disabled_color", "Button", Color(STEEL, 0.32))
	var focus := plate(Color.TRANSPARENT, STEEL, 6, 2)
	focus.draw_center = false
	_theme.set_stylebox("focus", "Button", focus)
	# A checkbox is a Button too, but keeps to its box and label.
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var bare := StyleBoxEmpty.new()
		bare.set_content_margin_all(4)
		_theme.set_stylebox(state, "CheckBox", bare)
	_theme.set_color("icon_normal_color", "Button", Color(STEEL, 0.5))
	_theme.set_color("icon_focus_color", "Button", Color(STEEL, 0.75))
	_theme.set_color("icon_hover_color", "Button", STEEL)
	_theme.set_color("icon_pressed_color", "Button", Color.WHITE)
	_theme.set_color("icon_hover_pressed_color", "Button", Color.WHITE)
	_theme.set_stylebox("panel", "PanelContainer", plate(Color(0.075, 0.087, 0.097, 0.96), Color("#59636a"), 14))
	return _theme


static func icon_button(parent: Node, node_name: String, icon: StringName, size: Vector2) -> Button:
	var button := Button.new()
	button.name = node_name
	button.tooltip_text = node_name
	button.accessibility_name = node_name
	if icon.is_empty():
		button.text = node_name
	else:
		button.icon = Icons.texture(icon)
	button.expand_icon = true
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.custom_minimum_size = size
	parent.add_child(button)
	return button


## A row of icon plates, one of them lit, that reads and writes one setting.
static func choice(parent: Node, node_name: String, spec: Array, size: Vector2) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = node_name
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	var property: String = spec[0]
	var group := ButtonGroup.new()
	var buttons: Array[Button] = []
	var values: Array = []
	for option: Array in spec[1]:
		var button := icon_button(row, option[1], option[2], size)
		button.toggle_mode = true
		button.button_group = group
		button.pressed.connect(func() -> void:
			Settings.set(property, option[0])
			Settings.save())
		buttons.append(button)
		values.append(option[0])
	var show := func() -> void:
		var stored: Variant = Settings.get(property)
		var at := 0
		for index: int in values.size():
			if typeof(stored) == typeof(values[index]) and stored == values[index]:
				at = index
		buttons[at].set_pressed_no_signal(true)
		for index: int in buttons.size():
			if index != at:
				buttons[index].set_pressed_no_signal(false)
			_shade(buttons[index], index == at)
	show.call()
	# The other menu may have changed the setting while this one was hidden.
	row.visibility_changed.connect(show)
	return row


## A row that cannot change now: greyed and out of the focus order, the choice in force still shown.
## lock(row, false) brings it back.
static func lock(row: HBoxContainer, locked: bool = true) -> void:
	for child: Node in row.get_children():
		var button := child as Button
		button.disabled = locked
		# Godot leaves a disabled button focusable, so take it out of the order by hand.
		button.focus_mode = Control.FOCUS_NONE if locked else Control.FOCUS_ALL


# The plate a locked row draws: dim everywhere but the choice in force, which keeps a muted brass so
# it still reads. It only shows while the button is disabled.
static func _shade(button: Button, lit: bool) -> void:
	if lit:
		if _dim_lit == null:
			_dim_lit = plate(Color("#332b1d"), Color("#8f7a50"), 6, 3)
		button.add_theme_stylebox_override("disabled", _dim_lit)
		button.add_theme_color_override("icon_disabled_color", Color(STEEL, 0.8))
	else:
		button.remove_theme_stylebox_override("disabled")
		button.remove_theme_color_override("icon_disabled_color")


## Primary weapon on the left, arena in the middle, armour colour on the right.
static func loadout(parent: Node, size: Vector2) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "Loadout"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	parent.add_child(row)
	choice(row, "Primary", PRIMARY, size)
	choice(row, "Map", MAP, size)
	choice(row, "Armour", ARMOUR, size)
	return row


static func label(parent: Node, node_name: String, text: String, font_size: int, color: Color = COL_TEXT) -> Label:
	var made := Label.new()
	made.name = node_name
	made.text = text
	var look := LabelSettings.new()
	look.font_size = font_size
	look.font_color = color
	look.outline_size = 4
	look.outline_color = Color(0, 0, 0, 0.9)
	made.label_settings = look
	parent.add_child(made)
	return made


## Every player setting. A new one goes here so both menus get it.
static func settings(parent: Node, node_name: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.name = node_name
	box.add_theme_constant_override("separation", 6)
	parent.add_child(box)
	for row: Array in [["Sensitivity", "mouse_sens", 0.01, 2.0, 0.001, "%.3f"], ["ADS", "ads_sens_mult", 0.2, 1.2, 0.05, "%.2f"]]:
		var slider := SensSlider.new()
		box.add_child(slider)
		slider.setup(row[0], row[1], row[2], row[3], row[4], row[5])
	box.add_child(FullscreenCheck.new())
	return box


static func controls(parent: Node) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "ControlsPanel"
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(panel)
	var grid := GridContainer.new()
	grid.name = "ControlsTable"
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 8)
	panel.add_child(grid)
	for heading: String in ["", "Jetpack", "Climber"]:
		label(grid, "Heading", heading, 12, COL_ACCENT)
	for row: Array in CONTROL_ROWS:
		for i: int in 3:
			label(grid, "Cell", row[i], 12, COL_DIM if i == 0 else COL_TEXT)
	return panel


## The build's name, bottom right. Set in project.godot, config/version.
static func version(parent: Node) -> Label:
	var made := label(parent, "Version", "Build " + str(ProjectSettings.get_setting("application/config/version", "")), 18, COL_TEXT)
	made.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	made.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	made.grow_vertical = Control.GROW_DIRECTION_BEGIN
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made
