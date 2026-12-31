extends CanvasLayer
## Over the film in every view: both bots' rig, health and score, and the keys. The wide views also get
## a marker over a bot that is small or hidden, and each shot as a line in its shooter's colour.

const FilmView = preload("res://film/film_view.gd")
const MenuStyle = preload("res://ui/menu_style.gd")
const COLOURS: Array[Color] = [Color(0.35, 0.85, 1.0), Color(1.0, 0.62, 0.2)]
const SHOTS := 24
const SHOT_SECONDS := 0.35
## A body drawn shorter than this, in pixels, gets a marker.
const SMALL := 48.0

var markers_shown: Array[bool] = [false, false]
var view := FilmView.DIRECTOR

var _plates: Array[Label] = []
var _score: Label
var _keys: Label
var _note: Label
var _marks := Control.new()
var _camera: Camera3D
var _feet: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _hidden: Array[bool] = [false, false]
var _alive: Array[bool] = [false, false]
var _rigs: Array[int] = [-1, -1]
var _shown := [-1, -1, -1, -1, -1, -1, -1] # what the text last said
var _from := PackedVector3Array()
var _to := PackedVector3Array()
var _left := PackedFloat32Array()
var _who := PackedInt32Array()
var _next := 0


func _ready() -> void:
	layer = 50
	_from.resize(SHOTS)
	_to.resize(SHOTS)
	_left.resize(SHOTS)
	_who.resize(SHOTS)
	_marks.name = "Marks"
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_marks.draw.connect(_draw_marks)
	add_child(_marks)
	var top := HBoxContainer.new()
	top.name = "Top"
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_theme_constant_override("separation", 40)
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_top = 14
	add_child(top)
	for slot in 2:
		_plates.append(MenuStyle.label(top, "Bot%d" % (slot + 1), "", 20, COLOURS[slot]))
		if slot == 0:
			_score = MenuStyle.label(top, "Score", "", 30)
	_keys = _bottom_line("Keys", -36.0, 18, MenuStyle.COL_TEXT)
	_note = _bottom_line("Note", -64.0, 16, MenuStyle.COL_DIM)


func _bottom_line(node_name: String, from_bottom: float, size: int, colour: Color) -> Label:
	var made := MenuStyle.label(self, node_name, "", size, colour)
	made.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	made.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	made.offset_top = from_bottom
	made.offset_bottom = from_bottom + 28.0
	return made


func shot(origin: Vector3, end: Vector3, slot: int) -> void:
	_from[_next] = origin
	_to[_next] = end
	_left[_next] = SHOT_SECONDS
	_who[_next] = slot
	_next = (_next + 1) % SHOTS


## Once a frame. rigs, health, scores and alive are per bot.
func refresh(camera: Camera3D, delta: float, next_view: int, rigs: Array, health: Array, scores: Array,
		feet: Array[Vector3], alive: Array[bool], hidden: Array[bool]) -> void:
	_camera = camera
	view = next_view
	for slot in 2:
		_feet[slot] = feet[slot]
		_alive[slot] = alive[slot]
		_hidden[slot] = hidden[slot]
		_rigs[slot] = rigs[slot]
	for i in SHOTS:
		_left[i] = maxf(0.0, _left[i] - delta)
	var now := [view, rigs[0], rigs[1], health[0], health[1], scores[0], scores[1]]
	if now != _shown:
		_shown = now
		_write(health, scores)
	_marks.queue_redraw()


func _rig_name(slot: int) -> String:
	return "Jetpack" if _rigs[slot] == 0 else "Climber"


func _write(health: Array, scores: Array) -> void:
	for slot in 2:
		_plates[slot].text = "BOT %d  %s   %d HP" % [slot + 1, _rig_name(slot), health[slot]]
	_score.text = "%d : %d" % [scores[0], scores[1]]
	var keys := PackedStringArray()
	for i: int in [FilmView.BOT_1, FilmView.BOT_2, FilmView.OVERVIEW, FilmView.TOP, FilmView.DIRECTOR]:
		var said: String = FilmView.NAMES[i]
		if i in [FilmView.BOT_1, FilmView.BOT_2]:
			said = "%s eyes" % _rig_name(i - FilmView.BOT_1)
		keys.append(("[ %s  %s ]" if i == view else "%s  %s") % [FilmView.KEYS[i], said])
	keys.append("T  Slow motion")
	keys.append("Esc  Leave")
	_keys.text = "      ".join(keys)
	_note.text = "W A S D  move      Q E or wheel  zoom" if view == FilmView.TOP else ""


func _draw_marks() -> void:
	markers_shown = [false, false]
	if _camera == null:
		return
	if view in [FilmView.BOT_1, FilmView.BOT_2]:
		var middle := _marks.size * 0.5
		_marks.draw_circle(middle, 2.0, Color.WHITE)
		return
	if not view in [FilmView.OVERVIEW, FilmView.TOP]:
		return
	for i in SHOTS:
		if _left[i] > 0.0 and not _camera.is_position_behind(_from[i]) and not _camera.is_position_behind(_to[i]):
			_marks.draw_line(_camera.unproject_position(_from[i]), _camera.unproject_position(_to[i]),
				Color(COLOURS[_who[i]], _left[i] / SHOT_SECONDS), 2.0, true)
	for slot in 2:
		var head := _feet[slot] + Vector3.UP * 1.9
		if not _alive[slot] or _camera.is_position_behind(head):
			continue
		var at := _camera.unproject_position(head)
		var tall := at.distance_to(_camera.unproject_position(_feet[slot]))
		if view == FilmView.OVERVIEW and tall >= SMALL and not _hidden[slot]:
			continue
		markers_shown[slot] = true
		var tip := at + Vector2(0, -4)
		_marks.draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-8, -14), tip + Vector2(8, -14)]), COLOURS[slot])
		_marks.draw_string_outline(_marks.get_theme_default_font(), tip + Vector2(-40, -20), _rig_name(slot),
			HORIZONTAL_ALIGNMENT_CENTER, 80, 15, 4, Color.BLACK)
		_marks.draw_string(_marks.get_theme_default_font(), tip + Vector2(-40, -20), _rig_name(slot),
			HORIZONTAL_ALIGNMENT_CENTER, 80, 15, COLOURS[slot])
