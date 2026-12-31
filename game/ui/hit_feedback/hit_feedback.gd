extends Control
## Hit marker, damage numbers and incoming-fire arcs for the local player.
## Everything is drawn here from fixed pools: hit(), hurt() and clear() never add nodes or make anything.
## Every hit shows its own damage as its own number. It starts beside the body where the hit landed and
## trails out along its lane, so a burst spreads instead of piling up. Nothing adds up across hits.
## Sizes are 720p canvas pixels, so 1080p shows them half again as large.

const Tuning = preload("res://core/tuning.gd")

const BONE := Color("#dedbd0")
const RUST := Color("#f09b83")
const HEAD_RED := Color("#ff2a2a") # headshots only: a hard red, well apart from the pale kill colour
const CLAW_BLUE := Color("#6fd0ff") # a claw was hit: no health lost
const EDGE := Color(0.022, 0.026, 0.027) # keyline that holds on bright brick and dark sky

const MARK_TIME := 0.18 # ordinary marker: snap out, settle, gone
const MARK_FADE := 0.07
const KILL_TIME := 0.5
const KILL_FADE := 0.18
const KILL_KEEP := 0.22 # an ordinary hit in this window leaves the kill marker alone
# Strokes start outside the rifle's red sight ring (about 14 px) and the hip crosshair (8 px).
const MARK_GAP := 17.5
const MARK_START := 2.0
const MARK_LENGTH := 6.5
const KILL_GAP := 18.5
const KILL_LENGTH := 11.5
const KILL_BARB := 5.5
const BARB_ANGLE := deg_to_rad(38.0)

const HEAD_EXTRA := 3.0
const HEAD_DIAMOND := 5.5
const HEAD_DIAMOND_AT := 32.0

const NUMBER_COUNT := 10 # the rifle lands ten hits a second; when all are taken the oldest gives way
const NUMBER_SIZE := 20 # about 22 px tall on a 1080p screen
const HOLD := 0.1 # an ordinary number rests at the hit this long, then trails off
const FADE := 0.65 # trailing along its lane while it fades
const DRIFT := 72.0 # how far an ordinary number trails from the hit
const KILL_HOLD := 0.8 # a kill lands hard and rests larger, then floats off
const KILL_FADE_TOTAL := 0.5
const FLOAT := 34.0
const MARGIN := 18.0
# Where a number trails from the hit: degrees from straight up, clockwise. Each hit takes the next lane,
# so a burst alternates sides and fans out however long it lasts.
const LANES := [20.0, -20.0, 65.0, -65.0, 110.0, -110.0, 45.0, -45.0, 90.0, -90.0]

const ARC_COUNT := 4
const ARC_RADIUS := 100.0
const ARC_HALF := 0.27
const ARC_TIME := 1.0
const ARC_JOIN := 0.3 # bearings closer than this refresh the same arc


class Number:
	var at := Vector3.INF # where the hit landed
	var value := 0
	var text := ""
	var width := 0.0
	var age := 0.0
	var lane := 0
	var killed := false
	var head := false
	var claw := false
	var active := false


class Arc:
	var angle := 0.0
	var age := 0.0
	var weight := 0.0 # grows with each hit, so repeats draw thicker
	var active := false


var _numbers: Array[Number] = []
var _arcs: Array[Arc] = []
var _lanes := PackedVector2Array()
var _lane := 0 # the lane the next number takes: one per hit whatever slot is free, so a burst fans out
var _measured := {} # damage value -> [its digits, their width], made once per value so a hit makes nothing
var _digits_tall := 0.0
var _digits_base := 0.0
var _mark_age := 1.0
var _mark_kill := false
var _mark_head := false
var _mark_claw := false
var _warm := false
var _font: Font = ThemeDB.fallback_font


func _ready() -> void:
	for _index in range(NUMBER_COUNT):
		_numbers.append(Number.new())
		_lanes.append(Vector2.from_angle(deg_to_rad(LANES[_index]) - PI * 0.5))
	for _index in range(ARC_COUNT):
		_arcs.append(Arc.new())
	_font = get_theme_default_font()
	_digits_tall = _font.get_string_size("0123456789", HORIZONTAL_ALIGNMENT_LEFT, -1, NUMBER_SIZE).y
	_digits_base = _font.get_ascent(NUMBER_SIZE)
	set_process(false)
	get_viewport().size_changed.connect(queue_redraw)


## The shooter's confirmation. The world position is the victim's body; target is its slot, which the
## match scene passes. It groups nothing: every hit is its own number.
func hit(world_position: Vector3, amount: int, killed: bool, _target: int = -1, head := false, claw := false) -> void:
	if not (_mark_kill and not killed and _mark_age < KILL_KEEP):
		_mark_kill = killed
		_mark_head = head
		_mark_claw = claw
		_mark_age = 0.0
	if world_position.is_finite():
		_show(world_position, amount, killed, head, claw)
	_wake()


## The match scene calls this at a new life. Nothing adds up now, so there is nothing to forget.
func forget(_target: int = -1) -> void:
	pass


## The local player was hit from this bearing (clockwise from forward).
func hurt(angle_rad: float, amount: int) -> void:
	var arc := _arc_near(angle_rad)
	if arc == null:
		arc = _arc_free()
	if arc == null:
		return
	if arc.active:
		arc.angle += angle_difference(arc.angle, angle_rad) * 0.3
	else:
		arc.angle = angle_rad
	arc.age = 0.0
	arc.weight = minf(arc.weight + amount / 13.0, 3.0)
	arc.active = true
	_wake()


## Draws every kind of mark once, fully transparent, so the glyphs and canvas shaders are ready.
func warm_up() -> void:
	_warm = true
	queue_redraw()


## Takes everything off the screen.
func clear() -> void:
	for number in _numbers:
		number.active = false
	for arc in _arcs:
		arc.active = false
	_mark_age = KILL_TIME + 1.0
	set_process(false)
	queue_redraw()


## A world point in canvas pixels, or INF when it is behind the camera.
static func screen_point(world: Vector3, camera: Camera3D, view: Vector2) -> Vector2:
	var local := camera.get_global_transform_interpolated().affine_inverse() * world
	# Unprojecting a point behind the camera mirrors it, so hide it instead.
	if local.z > -camera.near:
		return Vector2.INF
	return _screen(local, tan(deg_to_rad(camera.fov * 0.5)), view)


# local is the point in the camera's own space, ahead of it; tall is tan of half the vertical field of view.
static func _screen(local: Vector3, tall: float, view: Vector2) -> Vector2:
	return Vector2(0.5 + local.x / (-local.z * tall * view.x / view.y) * 0.5,
		0.5 - local.y / (-local.z * tall) * 0.5) * view


func _process(delta: float) -> void:
	_mark_age = minf(_mark_age + delta, KILL_TIME + 1.0)
	var busy := _mark_age < _mark_time()
	for number in _numbers:
		if not number.active:
			continue
		number.age += delta
		if number.age < _life(number):
			busy = true
		else:
			number.active = false
	for arc in _arcs:
		if not arc.active:
			continue
		arc.age += delta
		if arc.age < ARC_TIME:
			busy = true
		else:
			arc.active = false
	queue_redraw()
	if not busy:
		set_process(false)


func _wake() -> void:
	set_process(true)
	queue_redraw()


func _mark_time() -> float:
	return KILL_TIME if _mark_kill else MARK_TIME


func _life(number: Number) -> float:
	return (KILL_HOLD + KILL_FADE_TOTAL) if number.killed else (HOLD + FADE)


func _hold(number: Number) -> float:
	return KILL_HOLD if number.killed else HOLD


func _show(at: Vector3, amount: int, killed: bool, head: bool, claw := false) -> void:
	if not _measured.has(amount):
		var digits := str(amount)
		_measured[amount] = [digits, _font.get_string_size(digits, HORIZONTAL_ALIGNMENT_LEFT, -1, NUMBER_SIZE).x]
	var slot := _free_slot()
	var number := _numbers[slot]
	var made: Array = _measured[amount]
	number.at = at
	number.value = amount
	number.text = made[0]
	number.width = made[1]
	number.lane = _lane
	_lane = (_lane + 1) % NUMBER_COUNT
	number.age = 0.0
	number.killed = killed
	number.head = head
	number.claw = claw
	number.active = true


# A resting number. When all are taken the ordinary one that has shown longest gives way; only a screen
# of kills gives up a kill, the oldest first.
func _free_slot() -> int:
	var oldest := -1
	for index in range(NUMBER_COUNT):
		if not _numbers[index].active:
			return index
		if not _numbers[index].killed and (oldest < 0 or _numbers[index].age > _numbers[oldest].age):
			oldest = index
	if oldest >= 0:
		return oldest
	oldest = 0
	for index in range(1, NUMBER_COUNT):
		if _numbers[index].age > _numbers[oldest].age:
			oldest = index
	return oldest


func _arc_near(angle: float) -> Arc:
	for arc in _arcs:
		if arc.active and absf(angle_difference(arc.angle, angle)) < ARC_JOIN:
			return arc
	return null


# A resting arc, retiring the one that has shown longest when all are taken.
func _arc_free() -> Arc:
	for arc in _arcs:
		if not arc.active:
			return arc
	var oldest: Arc = null
	for arc in _arcs:
		if oldest == null or arc.age > oldest.age:
			oldest = arc
	if oldest != null:
		oldest.active = false
		oldest.weight = 0.0
	return oldest


func _ink(color: Color, opacity: float) -> Color:
	return Color(color, color.a * opacity)


## 0 at the hit, snapping past 1 and settling on 1.
static func _snap(t: float, rate: float, period: float) -> float:
	return 1.0 - exp(-t / rate) * cos(TAU * t / period)


func _draw() -> void:
	var view := size
	if view.x <= 0.0 or view.y <= 0.0:
		view = get_viewport_rect().size
	var center := view * 0.5
	if _warm:
		_warm = false
		_draw_warm_up(center)
	for arc in _arcs:
		if arc.active:
			_draw_arc(arc, center)
	if _mark_age < _mark_time():
		_draw_mark(center)
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := camera.get_global_transform_interpolated().affine_inverse()
	var tall := tan(deg_to_rad(camera.fov * 0.5))
	for number in _numbers:
		if not number.active:
			continue
		var local := eye * number.at
		# A hit behind the camera would mirror; it stays hidden until it is in view again.
		if local.z <= -camera.near:
			_draw_number(number, _screen(local, tall, view), maxf(-local.z, 0.5), tall, view)


func _draw_warm_up(center: Vector2) -> void:
	var none := Color(BONE, 0.0)
	var digits := "0123456789"
	draw_string_outline(_font, center, digits, HORIZONTAL_ALIGNMENT_LEFT, -1, NUMBER_SIZE, 3, none)
	draw_string_outline(_font, center, digits, HORIZONTAL_ALIGNMENT_LEFT, -1, NUMBER_SIZE, 2, none)
	draw_string(_font, center, digits, HORIZONTAL_ALIGNMENT_LEFT, -1, NUMBER_SIZE, none)
	draw_line(center, center + Vector2.ONE * 4.0, none, 2.0, true)
	draw_polyline(PackedVector2Array([center, center + Vector2.RIGHT * 4.0, center + Vector2.ONE * 4.0]), none, 2.0, true)
	draw_arc(center, ARC_RADIUS, 0.0, 0.5, 20, none, 3.0, true)


# Four diagonal strokes. Their inner ends stay put; the outer ends shoot out and settle.
func _draw_mark(center: Vector2) -> void:
	var t := _mark_age
	var fade := KILL_FADE if _mark_kill else MARK_FADE
	var opacity := clampf((_mark_time() - t) / fade, 0.0, 1.0)
	var color := _ink(HEAD_RED if _mark_head else CLAW_BLUE if _mark_claw else RUST if _mark_kill else BONE, opacity)
	var edge := _ink(EDGE, opacity)
	var width := 2.4 + 1.4 * exp(-t / 0.035)
	if _mark_head:
		width += 1.0
	for index in 4:
		var direction := Vector2.from_angle(PI * 0.25 + index * PI * 0.5)
		if _mark_kill:
			# An arrow bursting outward, so a kill never reads as another tick.
			var reach := _snap(t, 0.06, 0.17)
			var tip := center + direction * (KILL_GAP + KILL_LENGTH * reach)
			var head := PackedVector2Array([tip - direction.rotated(BARB_ANGLE) * KILL_BARB * reach, tip,
				tip - direction.rotated(-BARB_ANGLE) * KILL_BARB * reach])
			_stroke(center + direction * KILL_GAP, tip, edge, color, width + 0.4)
			draw_polyline(head, edge, width + 2.4, true)
			draw_polyline(head, color, width + 0.4, true)
		else:
			var reach := _snap(t, 0.05, 0.115)
			var end := center + direction * (MARK_GAP + MARK_START + (MARK_LENGTH - MARK_START) * reach)
			if not _mark_head:
				_stroke(center + direction * MARK_GAP, end, edge, color, width)
				continue
			# A headshot: longer strokes ending in diamonds.
			end += direction * HEAD_EXTRA * reach
			_stroke(center + direction * MARK_GAP, end, edge, color, width)
		if _mark_head:
			_diamond(center + direction * (HEAD_DIAMOND_AT + (KILL_LENGTH if _mark_kill else 0.0)), edge, color)


func _diamond(at: Vector2, edge: Color, color: Color) -> void:
	for layer: Array in [[HEAD_DIAMOND + 1.8, edge], [HEAD_DIAMOND, color]]:
		var r: float = layer[0]
		draw_colored_polygon(PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, 0),
			at + Vector2(0, r), at + Vector2(-r, 0)]), layer[1])


func _stroke(from: Vector2, to: Vector2, edge: Color, color: Color, width: float) -> void:
	var along := (to - from).normalized() * 0.7
	draw_line(from - along, to + along, edge, width + 2.0, true)
	draw_line(from, to, color, width, true)


func _draw_arc(arc: Arc, center: Vector2) -> void:
	var fresh := exp(-arc.age / 0.14)
	var width := minf(2.2 + 1.5 * fresh + 0.7 * (arc.weight - 1.0), 6.0)
	var opacity := 1.0 - smoothstep(ARC_TIME - 0.35, ARC_TIME, arc.age)
	var angle := arc.angle - PI * 0.5
	var half := ARC_HALF + 0.08 * fresh
	draw_arc(center, ARC_RADIUS, angle - half, angle + half, 20, _ink(EDGE, opacity), width + 2.0, true)
	draw_arc(center, ARC_RADIUS, angle - half, angle + half, 20, _ink(RUST, opacity), width, true)


# The top left of a number's box: beside the body where the hit landed, on its lane's side, then out along
# the lane. A kill floats straight up instead. at is the hit in canvas pixels.
func _spot(number: Number, at: Vector2, depth: float, tall: float, view: Vector2) -> Vector2:
	var lane := _lanes[number.lane]
	# A body is HIT_RADIUS wide; at range that is only a few pixels.
	var standoff := clampf(Tuning.HIT_RADIUS / (depth * 2.0 * tall) * view.y, 14.0, 96.0) + 12.0
	var left := at.x + standoff if lane.x >= 0.0 else at.x - standoff - number.width
	if lane.x >= 0.0 and left + number.width > view.x - MARGIN:
		left = at.x - standoff - number.width
	var hold := _hold(number)
	var gone := clampf((number.age - hold) / (_life(number) - hold), 0.0, 1.0)
	var run := 1.0 - (1.0 - gone) * (1.0 - gone)
	# Fast at first, settling: an older number is well clear before the next one lands.
	var step := lane * (DRIFT * run)
	if number.killed:
		step = Vector2(0.0, 5.0 * minf(number.age, hold) + FLOAT * run)
	return Vector2(clampf(left + step.x, MARGIN, view.x - MARGIN - number.width),
		clampf(at.y + step.y - _digits_tall * 0.5, MARGIN, view.y - MARGIN - _digits_tall))


# One number for one hit, standing off to its side so it never covers the target.
func _draw_number(number: Number, at: Vector2, depth: float, tall: float, view: Vector2) -> void:
	var corner := _spot(number, at, depth, tall, view)
	var hold := _hold(number)
	var opacity := 1.0 - smoothstep(hold, _life(number), number.age)
	var color := _ink(HEAD_RED if number.head else CLAW_BLUE if number.claw else RUST if number.killed else BONE, opacity)
	# Each hit pops its number out; a kill lands hard and rests larger.
	var pop := (1.15 + 0.45 * exp(-number.age / 0.05) * cos(TAU * number.age / 0.2)) if number.killed \
		else 1.0 + 0.3 * exp(-number.age / 0.04)
	draw_set_transform(corner + Vector2(number.width, _digits_tall) * 0.5, 0.0, Vector2.ONE * pop)
	var origin := Vector2(-number.width * 0.5, -_digits_tall * 0.5 + _digits_base)
	draw_string_outline(_font, origin, number.text, HORIZONTAL_ALIGNMENT_LEFT, -1, NUMBER_SIZE, 3, _ink(EDGE, opacity))
	if number.killed:
		# A second, same-colour outline makes the digits heavier.
		draw_string_outline(_font, origin, number.text, HORIZONTAL_ALIGNMENT_LEFT, -1, NUMBER_SIZE, 2, color)
	draw_string(_font, origin, number.text, HORIZONTAL_ALIGNMENT_LEFT, -1, NUMBER_SIZE, color)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
