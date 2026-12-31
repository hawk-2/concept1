extends CanvasLayer
## In-match HUD. Fed by integration; never calls Net or the player.

signal rematch_pressed
signal leave_pressed

enum Rig { JETPACK, CLIMBER }

const COL_TEXT := Color(1, 1, 1)
const COL_DIM := Color(0.8, 0.8, 0.8)
const COL_ACCENT := Color(0.45, 0.85, 1.0)
const COL_WARN := Color(1.0, 0.8, 0.25)
const COL_BAD := Color(1.0, 0.3, 0.3)
const COL_GOOD := Color(0.5, 1.0, 0.5)
const COL_BAR_BG := Color(0.05, 0.05, 0.08, 0.85)

const HIT_SHOW_TIME := 0.25
const DAMAGE_SHOW_TIME := 1.2
const LOW_HEALTH := 50

var health_label: Label
var ammo_label: Label
var score_label: Label
var timer_label: Label
var status_label: Label
var banner_label: Label
var jetpack_panel: VBoxContainer
var climber_panel: HBoxContainer
var fuel_bar: ProgressBar
var transfer_bar: ProgressBar
var grip_icon: GripIcon
var reticle: Control
var end_panel: PanelContainer
var result_label: Label
var final_label: Label
var rematch_label: Label
var rematch_button: Button
var leave_button: Button

var _rig: int = Rig.JETPACK
var _health: int = 150
var _ammo: int = 10
var _reloading: bool = false
var _phase: String = "waiting"
var _my_slot: int = -1
var _practice: bool = false
var _scores: Array = [0, 0]
var _winner: int = -1
var _rematch_votes: Array = [false, false]
var _rigs: Array = [Rig.JETPACK, Rig.CLIMBER]
var _banner_seconds: float = 0.0


class GripIcon:
	extends Control

	const STROKES := [
		[Vector2(1, 11), Vector2(4, 11)],
		[Vector2(18, 11), Vector2(21, 11)],
		[Vector2(7, 8), Vector2(7, 12), Vector2(5, 13), Vector2(3, 10), Vector2(5, 7), Vector2(8, 4), Vector2(13, 3), Vector2(17, 5), Vector2(18, 8), Vector2(18, 12), Vector2(15, 13), Vector2(15, 7)],
		[Vector2(15, 13), Vector2(12, 14), Vector2(12, 7)],
		[Vector2(12, 14), Vector2(9, 14), Vector2(9, 8)],
		[Vector2(9, 14), Vector2(7, 12)],
	]

	var available: bool = false:
		set(value):
			if available != value:
				available = value
				queue_redraw()

	func _draw() -> void:
		var color := COL_WARN if available else Color(0.75, 0.75, 0.75, 0.45)
		for stroke: Array in STROKES:
			draw_polyline(PackedVector2Array(stroke), Color(0, 0, 0, 0.65), 2.5, true)
		for stroke: Array in STROKES:
			draw_polyline(PackedVector2Array(stroke), color, 1.25, true)


class Reticle:
	extends Control
	## Crosshair, hit marker and damage direction arc, drawn around screen center.

	var ads: bool = false
	var hit_time: float = 0.0
	var hit_killed: bool = false
	var arcs: Array[Dictionary] = []
	var ring_radius: float = 120.0

	func _process(delta: float) -> void:
		if hit_time > 0.0:
			hit_time = maxf(0.0, hit_time - delta)
		for i in range(arcs.size() - 1, -1, -1):
			arcs[i]["time"] = float(arcs[i]["time"]) - delta
			if float(arcs[i]["time"]) <= 0.0:
				arcs.remove_at(i)
		queue_redraw()

	func flash_hit(killed: bool) -> void:
		hit_time = HIT_SHOW_TIME
		hit_killed = killed

	func show_damage_from(angle_rad: float) -> void:
		arcs.append({"angle": angle_rad, "time": DAMAGE_SHOW_TIME})

	func _line(a: Vector2, b: Vector2, color: Color, width: float) -> void:
		draw_line(a, b, Color(0, 0, 0, 0.9), width + 3.0, true)
		draw_line(a, b, color, width, true)

	func _draw() -> void:
		var center: Vector2 = size * 0.5
		for arc: Dictionary in arcs:
			var fraction: float = clampf(float(arc["time"]) / DAMAGE_SHOW_TIME, 0.0, 1.0)
			var color: Color = COL_BAD
			color.a = 0.35 + 0.65 * fraction
			var start: float = float(arc["angle"]) - PI * 0.5 - 0.42
			draw_arc(center, ring_radius, start, start + 0.84, 18, Color(0, 0, 0, 0.6 * color.a), 11.0, true)
			draw_arc(center, ring_radius, start, start + 0.84, 18, color, 7.0, true)
		# On the sights the rifle shows its own mark.
		if not ads:
			# Four 2 x 4 px bars, 2 px from center. Rects stay pixel sharp at this size.
			var bars: Array[Rect2] = [Rect2(-1, -6, 2, 4), Rect2(-1, 2, 2, 4), Rect2(-6, -1, 4, 2), Rect2(2, -1, 4, 2)]
			for bar: Rect2 in bars:
				draw_rect(Rect2(center + bar.position, bar.size).grow(1.0), Color(0, 0, 0, 0.9))
			for bar: Rect2 in bars:
				draw_rect(Rect2(center + bar.position, bar.size), COL_TEXT)
		if hit_time > 0.0:
			var color: Color = COL_BAD if hit_killed else COL_TEXT
			var gap: float = 11.0 if hit_killed else 8.0
			var length: float = 16.0 if hit_killed else 11.0
			for diagonal: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
				_line(center + diagonal.normalized() * gap, center + diagonal.normalized() * (gap + length), color, 3.0)


func _ready() -> void:
	_build()
	set_player_state({"rig": _rig})
	set_health(_health)
	set_match_state({"phase": _phase, "scores": _scores}, _my_slot)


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
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _place(control: Control, anchor: Vector2, pos: Vector2, box: Vector2 = Vector2.ZERO) -> void:
	control.anchor_left = anchor.x
	control.anchor_top = anchor.y
	control.anchor_right = anchor.x
	control.anchor_bottom = anchor.y
	control.offset_left = pos.x
	control.offset_top = pos.y
	control.offset_right = pos.x + maxf(box.x, 0.0)
	control.offset_bottom = pos.y + maxf(box.y, 0.0)
	if box.x > 0.0:
		control.grow_horizontal = Control.GROW_DIRECTION_END


func _centered(control: Control, pos_y: float, box: Vector2) -> void:
	control.anchor_left = 0.5
	control.anchor_top = 0.0
	control.anchor_right = 0.5
	control.anchor_bottom = 0.0
	control.offset_left = -box.x * 0.5
	control.offset_right = box.x * 0.5
	control.offset_top = pos_y
	control.offset_bottom = pos_y + box.y
	control.grow_horizontal = Control.GROW_DIRECTION_BOTH


func _bar_style(bar: ProgressBar, fill: Color) -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = COL_BAR_BG
	var fg := StyleBoxFlat.new()
	fg.bg_color = fill
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fg)


func _bar(parent: Node, node_name: String, fill: Color) -> ProgressBar:
	var bar: ProgressBar = ProgressBar.new()
	bar.name = node_name
	bar.min_value = 0
	bar.max_value = 100
	bar.value = 100
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(160, 4)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_style(bar, fill)
	parent.add_child(bar)
	return bar


func _build() -> void:
	var root: Control = Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(root)

	score_label = _label(root, "ScoreLabel", "", 20)
	_centered(score_label, 10, Vector2(600, 28))
	score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_label = _label(root, "TimerLabel", "", 17)
	_centered(timer_label, 36, Vector2(300, 24))
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	status_label = _label(root, "StatusLabel", "", 16)
	_centered(status_label, 96, Vector2(900, 24))
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	banner_label = _label(root, "BannerLabel", "", 22)
	_centered(banner_label, 230, Vector2(1000, 48))
	banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_label.visible = false

	reticle = Reticle.new()
	reticle.name = "Reticle"
	reticle.anchor_left = 0.5
	reticle.anchor_top = 0.5
	reticle.anchor_right = 0.5
	reticle.anchor_bottom = 0.5
	reticle.offset_left = -160
	reticle.offset_top = -160
	reticle.offset_right = 160
	reticle.offset_bottom = 160
	reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(reticle)

	health_label = _label(root, "HealthLabel", "150", 28)
	_place(health_label, Vector2(0, 1), Vector2(28, -58), Vector2(260, 40))
	ammo_label = _label(root, "AmmoLabel", "30", 28)
	_place(ammo_label, Vector2(1, 1), Vector2(-268, -58), Vector2(240, 40))
	ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	jetpack_panel = VBoxContainer.new()
	jetpack_panel.name = "JetpackPanel"
	jetpack_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(jetpack_panel, Vector2(0, 1), Vector2(28, -72), Vector2(160, 4))
	root.add_child(jetpack_panel)
	fuel_bar = _bar(jetpack_panel, "FuelBar", COL_ACCENT)

	climber_panel = HBoxContainer.new()
	climber_panel.name = "ClimberPanel"
	climber_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	climber_panel.add_theme_constant_override("separation", 8)
	_place(climber_panel, Vector2(0, 1), Vector2(28, -79))
	root.add_child(climber_panel)
	transfer_bar = _bar(climber_panel, "TransferBar", COL_WARN)
	transfer_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	grip_icon = GripIcon.new()
	grip_icon.name = "GripIcon"
	grip_icon.custom_minimum_size = Vector2(22, 18)
	grip_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	climber_panel.add_child(grip_icon)

	_build_end_panel(root)


func _build_end_panel(root: Control) -> void:
	var dim: ColorRect = ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dim)

	end_panel = PanelContainer.new()
	end_panel.name = "EndPanel"
	end_panel.anchor_left = 0.5
	end_panel.anchor_top = 0.5
	end_panel.anchor_right = 0.5
	end_panel.anchor_bottom = 0.5
	end_panel.offset_left = -300
	end_panel.offset_right = 300
	end_panel.offset_top = -170
	end_panel.offset_bottom = 170
	end_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	end_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.06, 0.1, 0.95)
	style.border_color = COL_TEXT
	style.set_border_width_all(2)
	style.set_content_margin_all(24)
	end_panel.add_theme_stylebox_override("panel", style)
	root.add_child(end_panel)
	dim.visible = false
	end_panel.set_meta("dim", dim)

	var box: VBoxContainer = VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", 14)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	end_panel.add_child(box)

	result_label = _label(box, "ResultLabel", "", 32)
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	final_label = _label(box, "FinalLabel", "", 16)
	final_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rematch_label = _label(box, "RematchLabel", "", 12, COL_DIM)
	rematch_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rematch_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rematch_label.custom_minimum_size = Vector2(540, 0)

	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.name = "Buttons"
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 24)
	box.add_child(buttons)
	rematch_button = Button.new()
	rematch_button.name = "RematchButton"
	rematch_button.text = "Rematch"
	rematch_button.custom_minimum_size = Vector2(200, 48)
	rematch_button.pressed.connect(_on_rematch_pressed)
	buttons.add_child(rematch_button)
	leave_button = Button.new()
	leave_button.name = "LeaveButton"
	leave_button.text = "Leave"
	leave_button.custom_minimum_size = Vector2(160, 48)
	leave_button.pressed.connect(func() -> void: leave_pressed.emit())
	buttons.add_child(leave_button)
	end_panel.visible = false


func _process(delta: float) -> void:
	if _banner_seconds > 0.0:
		_banner_seconds -= delta
		if _banner_seconds <= 0.0:
			banner_label.visible = false


func _on_rematch_pressed() -> void:
	if _my_slot == 0 or _my_slot == 1:
		_rematch_votes[_my_slot] = true
	_update_end_panel()
	rematch_pressed.emit()


func set_player_state(s: Dictionary) -> void:
	var rig: int = int(s.get("rig", _rig))
	_ammo = int(s.get("ammo", _ammo))
	_reloading = bool(s.get("reloading", _reloading))
	reticle.ads = bool(s.get("ads", reticle.ads))
	grip_icon.available = rig == Rig.CLIMBER and s.get("wall_ctx", "") in ["GRAB", "TRANSFER"]

	if _reloading:
		ammo_label.text = "–"
		ammo_label.label_settings.font_color = COL_WARN
	else:
		ammo_label.text = str(_ammo)
		ammo_label.label_settings.font_color = COL_BAD if _ammo <= 8 else COL_TEXT

	if rig != _rig or jetpack_panel.visible == climber_panel.visible:
		_rig = rig
		jetpack_panel.visible = rig == Rig.JETPACK
		climber_panel.visible = rig == Rig.CLIMBER

	if rig == Rig.JETPACK:
		var fuel: float = clampf(float(s.get("fuel", fuel_bar.value / 100.0)), 0.0, 1.0)
		fuel_bar.value = fuel * 100.0
	else:
		var ready: float = clampf(float(s.get("transfer_ready", transfer_bar.value / 100.0)), 0.0, 1.0)
		transfer_bar.value = ready * 100.0


func set_health(hp: int) -> void:
	_health = hp
	health_label.text = str(hp)
	health_label.label_settings.font_color = COL_BAD if hp <= LOW_HEALTH else COL_TEXT


func set_match_state(s: Dictionary, my_slot: int) -> void:
	var new_phase: String = str(s.get("phase", "waiting"))
	_my_slot = my_slot
	_practice = bool(s.get("practice", false))
	var rigs: Variant = s.get("rigs", _rigs)
	if rigs is Array and rigs.size() >= 2:
		_rigs = [int(rigs[0]), int(rigs[1])]
	var scores: Variant = s.get("scores", _scores)
	if scores is Array and scores.size() >= 2:
		_scores = [int(scores[0]), int(scores[1])]
	_winner = int(s.get("winner", -1))
	var votes: Variant = s.get("rematch_votes", [])
	if votes is Array and votes.size() >= 2:
		_rematch_votes = [bool(votes[0]), bool(votes[1])]
	if new_phase != _phase:
		_phase = new_phase
	_update_score()
	_update_timer(s)
	_update_status(s)
	_update_end_panel()


func _other_slot() -> int:
	return 1 - _my_slot if _my_slot == 0 or _my_slot == 1 else -1


func _update_score() -> void:
	var mine: int = maxi(_my_slot, 0)
	score_label.text = "" if _practice else "%d – %d" % [_scores[mine], _scores[1 - mine]]


static func format_time(seconds: float) -> String:
	var total: int = maxi(0, floori(seconds))
	return "%d:%02d" % [total / 60, total % 60]


func _update_timer(s: Dictionary) -> void:
	timer_label.label_settings.font_color = COL_TEXT
	match _phase:
		"waiting", "countdown", "ended":
			timer_label.text = ""
		_:
			if _practice:
				timer_label.text = ""
			elif bool(s.get("sudden_death", false)):
				timer_label.text = "SUDDEN DEATH"
				timer_label.label_settings.font_color = COL_WARN
			else:
				timer_label.text = format_time(float(s.get("time_left", 0.0)))


func _update_status(s: Dictionary) -> void:
	status_label.label_settings.font_color = COL_TEXT
	match _phase:
		"waiting":
			if s.get("opponent_left", false):
				status_label.text = "Opponent left"
				status_label.label_settings.font_color = COL_WARN
			else:
				status_label.text = "Waiting" if not _practice else ""
		"countdown":
			status_label.text = str(ceili(float(s.get("time_left", 0.0))))
		"playing":
			var present: Variant = s.get("present", [true, true])
			if not _practice and _other_slot() != -1 and present is Array and present.size() >= 2 and not bool(present[_other_slot()]):
				status_label.text = "Opponent left"
				status_label.label_settings.font_color = COL_WARN
			else:
				status_label.text = ""
		_:
			status_label.text = ""


func _update_end_panel() -> void:
	var show: bool = _phase == "ended"
	end_panel.visible = show
	(end_panel.get_meta("dim") as ColorRect).visible = show
	if not show:
		return
	var other: int = _other_slot()
	if _winner == -1 or other == -1:
		result_label.text = "OVER"
	elif _winner == _my_slot:
		result_label.text = "WIN"
	else:
		result_label.text = "LOSE"
	result_label.label_settings.font_color = COL_GOOD if _winner == _my_slot and _winner != -1 else COL_TEXT
	if other == -1:
		final_label.text = ""
	elif _practice:
		final_label.text = ""
	else:
		final_label.text = "%d – %d" % [_scores[_my_slot], _scores[other]]
	rematch_button.visible = not _practice
	if _practice:
		rematch_label.text = ""
	else:
		var count: int = int(bool(_rematch_votes[0])) + int(bool(_rematch_votes[1]))
		rematch_label.text = "%d / 2" % count if count > 0 else ""


func flash_hit(killed: bool) -> void:
	reticle.flash_hit(killed)


func show_damage_from(angle_rad: float) -> void:
	reticle.show_damage_from(angle_rad)


func show_banner(text: String, seconds: float) -> void:
	banner_label.text = text
	banner_label.visible = true
	_banner_seconds = maxf(seconds, 0.0)
