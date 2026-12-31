extends RefCounted
## Decides when one of the owner's arms is in the way and should turn faint. Screen space only.

const Screen = preload("res://player/climber_arms/arm_screen.gd")
const Tuning = preload("res://core/tuning.gd")

const FAINT := 0.25
const FADE_RATE := 9.0 # solid to faint in about 0.08 s
const RETURN_RATE := 3.0
const CLEAR_TIME := 0.12 # clear for this long before coming back
# Around the crosshair, as screen half sizes; larger while climbing, which the owner wants clear.
const CROSSHAIR := Vector2(0.2, 0.3)
const CLIMB_ZONE := Vector2(0.55, 0.65)
const CLIMB_RIFLE := Rect2(-0.54, -1.0, 1.48, 0.76)
# Share of the screen one arm may cover.
const LARGE := 0.14
const CLIMB_LARGE := 0.08
# A reach or a landing grab: only the middle of the view, or a third of the screen, counts as in the way.
const REACH_ZONE := Vector2(0.12, 0.18)
const REACH_LARGE := 0.32
# An arm comes back only when clear by a margin, so it cannot flicker on the line.
const OFF_GROW := 1.3
const OFF_SHARE := 0.75
# An arm filling this much of the view is right at the camera and is not drawn at all.
const FILLS := 0.5
const COLUMNS := 24
const ROWS := 14

var alpha := 1.0
var faded := false
var fills := false
var cover := 0.0
var _clear := 0.0
var _reaching := false
var _cells := PackedByteArray()
var _since := 0.0 # seconds since the last judgement


func reset() -> void:
	alpha = 1.0
	faded = false
	fills = false
	_clear = 0.0


## `opponents` are screen rectangles of opponents this eye can really see.
func update(discs: PackedVector4Array, screen: Screen, opponents: Array[Rect2], climbing: bool, delta: float,
		reaching: bool = false) -> float:
	cover = share(discs)
	fills = cover > FILLS
	# A reach is over in a quarter second: the fade of the wall left behind does not carry into it.
	if reaching and not _reaching:
		faded = false
		alpha = 1.0
	_reaching = reaching
	var hit := _interferes(discs, screen, opponents, climbing, OFF_GROW if faded else 1.0,
		OFF_SHARE if faded else 1.0, reaching)
	if hit:
		faded = true
		_clear = 0.0
	elif faded:
		_clear += _since + delta
		faded = _clear < CLEAR_TIME
	_since = 0.0
	return ease_to(delta)


# Between judgements the fade keeps moving towards the last verdict.
func wait(delta: float) -> float:
	_since += delta
	return ease_to(delta)


func ease_to(delta: float) -> float:
	alpha = move_toward(alpha, FAINT if faded else 1.0, delta * (FADE_RATE if faded else RETURN_RATE))
	return alpha


func settled() -> bool:
	return alpha == (FAINT if faded else 1.0) and (not faded or _clear == 0.0)


func _interferes(discs: PackedVector4Array, screen: Screen, opponents: Array[Rect2], climbing: bool,
		grow: float, share: float, reaching: bool) -> bool:
	if discs.is_empty():
		return false
	if screen.ads:
		return true
	if cover > (REACH_LARGE if reaching else (CLIMB_LARGE if climbing else LARGE)) * share:
		return true
	var zone := (REACH_ZONE if reaching else (CLIMB_ZONE if climbing else CROSSHAIR)) * grow
	var rifle := CLIMB_RIFLE.grow(0.05 * (grow - 1.0))
	for disc in discs:
		var centre := Vector2(disc.x, disc.y)
		var half := Vector2(disc.z, disc.w)
		# The disc is an ellipse: compare in the space where the zone plus the disc is a circle.
		if (centre / (zone + half)).length_squared() < 1.0:
			return true
		var box := Rect2(centre - half * 0.85, half * 1.7)
		if climbing and box.intersects(rifle):
			return true
		for opponent in opponents:
			if box.intersects(opponent.grow(0.04 * (grow - 1.0))):
				return true
	return false


# Screen share of the discs, counted on a coarse grid so overlaps count once.
func share(discs: PackedVector4Array) -> float:
	if discs.is_empty():
		return 0.0
	_cells.resize(COLUMNS * ROWS)
	_cells.fill(0)
	var covered := 0
	var cell := Vector2(2.0 / COLUMNS, 2.0 / ROWS)
	for disc in discs:
		var left := clampi(floori((disc.x - disc.z + 1.0) / cell.x), 0, COLUMNS - 1)
		var right := clampi(floori((disc.x + disc.z + 1.0) / cell.x), 0, COLUMNS - 1)
		var low := clampi(floori((disc.y - disc.w + 1.0) / cell.y), 0, ROWS - 1)
		var high := clampi(floori((disc.y + disc.w + 1.0) / cell.y), 0, ROWS - 1)
		for y in range(low, high + 1):
			var dy := (-1.0 + (y + 0.5) * cell.y - disc.y) / maxf(disc.w, 0.001)
			for x in range(left, right + 1):
				var at := y * COLUMNS + x
				if _cells[at] == 0:
					var dx := (-1.0 + (x + 0.5) * cell.x - disc.x) / maxf(disc.z, 0.001)
					if dx * dx + dy * dy <= 1.0:
						_cells[at] = 1
						covered += 1
	return covered / float(COLUMNS * ROWS)


## Screen rectangles of the opponents the eye can see past the level. `feet` are their positions.
static func visible_opponents(space: PhysicsDirectSpaceState3D, screen: Screen, feet: PackedVector3Array) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var eye := screen.view.affine_inverse().origin
	var ray := PhysicsRayQueryParameters3D.new()
	ray.collision_mask = Tuning.LEVEL_MASK
	ray.from = eye
	for at in feet:
		var seen := false
		# Head, chest, hips and feet: any of them in sight counts, none of them leaks otherwise.
		for height: float in [1.7, 1.25, 0.85, 0.15]:
			var point := at + Vector3.UP * height
			if screen.project(point).z <= screen.near:
				continue
			ray.to = point
			if space.intersect_ray(ray).is_empty():
				seen = true
				break
		if not seen:
			continue
		var low := screen.project(at)
		var high := screen.project(at + Vector3.UP * Tuning.STAND_HEIGHT)
		if low.z <= screen.near or high.z <= screen.near:
			continue
		var width := 0.35 / (minf(low.z, high.z) * screen.tan_half.x)
		var rect := Rect2(Vector2(low.x, low.y), Vector2.ZERO).expand(Vector2(high.x, high.y)).grow_individual(width, 0.02, width, 0.02)
		if rect.intersects(Screen.SCREEN):
			rects.append(rect)
	return rects
