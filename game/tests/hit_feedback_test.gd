extends Node3D
## Headless checks for the hit feedback layer. With --capture-hits it draws the stage pictures
## over the ruin instead; with --bench-hits it alternates the layer on and off for a minute.

const SCENE := preload("res://ui/hit_feedback/hit_feedback.tscn")
const HitFeedback := preload("res://ui/hit_feedback/hit_feedback.gd")
const PlayerCommand := preload("res://player/player_command.gd")
const Player := preload("res://player/player.gd")
const PLAYER := preload("res://player/player.tscn")
const ARENA := preload("res://arena/arena.tscn")
const RUIN_LOOK := "res://arena/looks/ruin/ruin_look.gd"
const VISOR := preload("res://ui/visor/visor_hud.tscn")
const Tuning := preload("res://core/tuning.gd")
const VIEW := Vector2(1280, 720)
const AHEAD := Vector3(0, 0, -10)
const SIZE := Vector2i(1920, 1080)
const PUPPET_AT := Vector3(6.0, 0.0, 9.4)
const STAND_AT := Vector3(5.72, 0.0, 18.6)
const LATENCY := 2 # frames between the local shot and its confirmation

var _failures := 0
var _checks := 0
var _shot_dir := ProjectSettings.globalize_path("res://../../shots").simplify_path()
var _local: Player
var _puppet: Player
var _hud: CanvasLayer
var _hits: HitFeedback
var _fire := false
var _ads := false
var _feedback := true # the bench switches the layer's input off
var _frame := 0
var _first_hit := -1
var _pending: Array[Vector3] = [] # confirmed points, one per frame of latency
var _hit_count := 0 # every sixth confirmed hit is a kill, as against a full-health player


func _ready() -> void:
	if "--capture-hits" in OS.get_cmdline_user_args() or "--bench-hits" in OS.get_cmdline_user_args():
		await _stage()
		return
	await _test()


func _test() -> void:
	var camera := Camera3D.new()
	camera.fov = 80.0
	add_child(camera)
	camera.current = true
	var hits := SCENE.instantiate() as HitFeedback
	add_child(hits)
	await get_tree().process_frame
	hits.set_process(false)
	var nodes := find_children("*", "", true, false).size()
	_check(hits.mouse_filter == Control.MOUSE_FILTER_IGNORE, "The layer ignores the mouse")
	_check(hits.size == hits.get_viewport_rect().size and hits.size.x > 0.0,
		"The layer fills the viewport (%s)" % hits.size)

	_check(HitFeedback.screen_point(AHEAD, camera, VIEW).distance_to(VIEW * 0.5) < 0.01,
		"A point ahead projects to the centre")
	_check(HitFeedback.screen_point(Vector3(0, 0, 5), camera, VIEW) == Vector2.INF, "A point behind the camera is hidden")
	_check(HitFeedback.screen_point(Vector3(0, 0, 0), camera, VIEW) == Vector2.INF, "A point at the eye is hidden")
	var wide := HitFeedback.screen_point(Vector3(60, 0, -10), camera, VIEW)
	_check(wide.x > VIEW.x, "A point far to the side lands past the edge, ready to clamp (%.0f)" % wide.x)
	_check(absf(HitFeedback.screen_point(Vector3(0, tan(deg_to_rad(40.0)) * 10, -10), camera, VIEW).y) < 0.01,
		"The top of the view is the vertical field of view")

	# Every hit is its own number. Nothing adds up across hits.
	hits.hit(AHEAD, 13, false)
	hits.hit(AHEAD, 25, false)
	hits.hit(AHEAD, 50, false)
	hits.hit(AHEAD, 100, false)
	hits.hit(AHEAD, 75, false)
	_check(_values(hits) == [13, 25, 50, 100, 75], "Five hits show 13, 25, 50, 100 and 75, one number each")
	hits.hit(AHEAD + Vector3(0.4, 0.3, 0), 13, false)
	_check(_live(hits) == 6 and hits._numbers[5].value == 13, "A hit elsewhere on the same body is one more number")
	hits.hit(AHEAD + Vector3(6, 0, 0), 13, false)
	_check(_live(hits) == 7 and hits._numbers[6].value == 13, "A hit on another target is its own number too")
	var ready := true
	for number in hits._numbers:
		if number.active:
			ready = ready and number.text == str(number.value) and number.width > 0.0
	_check(ready and hits._measured.size() == 5, "Each damage value's digits are made once; a hit only looks them up")
	var lanes: PackedVector2Array = hits._lanes
	var alternate := lanes.size() == HitFeedback.NUMBER_COUNT
	for index in range(1, lanes.size()):
		alternate = alternate and signf(lanes[index].x) != signf(lanes[index - 1].x)
	_check(alternate, "Consecutive hits leave the target from opposite sides")
	hits._process(0.5)
	var aged := true
	for number in hits._numbers:
		if number.active:
			aged = aged and number.age > 0.49
	_check(aged, "Numbers age with the frame")
	hits.hit(AHEAD, 13, false)
	_check(hits._numbers[7].age == 0.0 and hits._numbers[7].value == 13 and hits._numbers[0].age > 0.49,
		"A new hit starts a fresh number and leaves the others aging")
	hits._process(0.26)
	_check(_live(hits) == 1 and hits._numbers[7].active, "Numbers trail off 0.75 s after their hit")
	hits._process(0.5)
	_check(_live(hits) == 0 and not hits.is_processing(), "With the last number gone the layer sleeps")

	hits.clear()
	_check(_live(hits) == 0 and not hits.is_processing(), "Clear retires every number")

	hits.hit(AHEAD, 25, false)
	_check(hits._mark_age == 0.0 and not hits._mark_kill and hits.is_processing(), "A hit starts the marker")
	hits._process(0.06)
	_check(absf(hits._mark_age - 0.06) < 1e-6, "The marker ages with the frame")
	hits.hit(AHEAD, 25, false)
	_check(hits._mark_age == 0.0 and _live(hits) == 2, "The next hit restarts the snap and adds a second number")
	hits._process(0.181)
	_check(hits._mark_age >= HitFeedback.MARK_TIME and hits.is_processing(),
		"The marker is over in 0.18 s while its numbers are still up")
	hits.hit(AHEAD, 25, true)
	_check(hits._mark_kill and hits._mark_age == 0.0 and hits._numbers[2].killed and hits._numbers[2].value == 25,
		"A kill shows the kill marker and a number of its own")
	hits.hit(AHEAD + Vector3(5, 0, 0), 25, false)
	_check(hits._mark_kill and hits._mark_age == 0.0 and _live(hits) == 4 and not hits._numbers[3].killed,
		"An ordinary hit right after a kill keeps the kill marker")
	hits._process(0.25)
	hits.hit(AHEAD + Vector3(5, 0, 0), 25, false)
	_check(not hits._mark_kill and hits._mark_age == 0.0, "Later hits show the ordinary marker again")
	hits._process(0.76)
	_check(_live(hits) == 1 and hits._numbers[2].active, "Only the kill's number is left once the others have trailed off")
	hits._process(0.3)
	_check(_live(hits) == 0, "A kill number goes 1.3 s after the hit")
	hits.clear()

	hits.hurt(0.5, 13)
	var arcs := _live_arcs(hits)
	_check(arcs == 1 and is_equal_approx(hits._arcs[0].weight, 1.0), "Damage shows one arc")
	hits._process(0.2)
	hits.hurt(0.6, 13)
	hits.hurt(0.7, 13)
	_check(_live_arcs(hits) == 1 and is_equal_approx(hits._arcs[0].weight, 3.0) and hits._arcs[0].age == 0.0
		and hits._arcs[0].angle > 0.5, "Nearby bearings refresh the same arc and thicken it")
	hits.hurt(2.6, 13)
	hits.hurt(-2.0, 25)
	hits.hurt(-1.0, 13)
	hits.hurt(3.1, 13)
	hits.hurt(1.6, 13)
	_check(_live_arcs(hits) == HitFeedback.ARC_COUNT, "At most four arcs are on screen")
	hits._process(1.01)
	_check(_live_arcs(hits) == 0 and not hits.is_processing(), "Arcs are over in a second")

	for index in 200:
		hits.hit(AHEAD + Vector3(index % 5, index % 3, -(index % 4)) * 1.5, 25, index % 7 == 6)
		hits.hurt(index * 0.37, 13)
		if index % 4 == 3:
			hits._process(0.1)
	_check(_live(hits) <= HitFeedback.NUMBER_COUNT and _live_arcs(hits) <= HitFeedback.ARC_COUNT
		and hits._numbers.size() == HitFeedback.NUMBER_COUNT and hits._arcs.size() == HitFeedback.ARC_COUNT,
		"Two hundred hits stay inside the pools")
	_check(hits.get_child_count() == 0 and find_children("*", "", true, false).size() == nodes,
		"Two hundred hits create no nodes")
	hits.clear()
	_check(_live(hits) == 0 and _live_arcs(hits) == 0 and not hits.is_processing()
		and hits._mark_age >= HitFeedback.KILL_TIME, "Clear empties everything")

	# Thirteen hits a fiftieth of a second apart fill the pool, so the first three numbers gave way.
	hits.clear()
	for index in 13:
		hits.hit(AHEAD, index, false)
		hits._process(0.05)
	_check(_values(hits) == [10, 11, 12, 3, 4, 5, 6, 7, 8, 9],
		"At most ten numbers are up; when all are taken the oldest gives way")
	hits.clear()
	hits.hit(AHEAD, 100, true)
	for index in 12:
		hits.hit(AHEAD, index, false)
		hits._process(0.05)
	_check(hits._numbers[0].active and hits._numbers[0].killed and _values(hits) == [100, 9, 10, 11, 3, 4, 5, 6, 7, 8],
		"A full pool gives up its oldest ordinary number before the kill")
	hits.clear()
	for index in HitFeedback.NUMBER_COUNT + 1:
		hits.hit(AHEAD, 150, true)
		hits._process(0.1)
	hits._process(1.15)
	_check(_live(hits) == 1 and hits._numbers[0].active, "Only a screen of kills gives up a kill, the oldest first")

	hits.clear()
	hits.forget()
	hits.hit(AHEAD, 50, false, 1, true)
	_check(hits._mark_head and hits._numbers[0].active and hits._numbers[0].head and hits._numbers[0].value == 50,
		"A headshot has its own marker and a red number of 50")
	hits.clear()
	# A target id groups nothing: however fast the target moves or how long the pause, each hit is its own number.
	hits.hit(AHEAD, 13, false, 1)
	hits.hit(AHEAD + Vector3(4, 0, 0), 25, false, 1)
	_check(_live(hits) == 2 and hits._numbers[0].value == 13 and hits._numbers[1].value == 25,
		"Two hits on a fast target are two numbers, 13 and 25")
	hits._process(3.0)
	hits.clear()
	hits.hit(AHEAD, 13, false, 1)
	_check(_live(hits) == 1 and hits._numbers[0].value == 13, "After a pause and a cleared screen the next hit is just 13")
	hits.hit(AHEAD, 25, false, 2)
	_check(_live(hits) == 2 and hits._numbers[1].value == 25, "Each target's hits are their own numbers")
	hits.hit(AHEAD, 25, true, 1)
	_check(_live(hits) == 3 and hits._numbers[2].killed and hits._numbers[2].value == 25, "A kill shows the killing hit alone")
	hits.hit(AHEAD, 13, false, 1)
	_check(_live(hits) == 4 and hits._numbers[3].value == 13, "The next life's first hit is its own number")
	hits.forget(2)
	hits.clear()
	hits.hit(AHEAD, 13, false, 2)
	_check(_live(hits) == 1 and hits._numbers[0].value == 13, "A respawned target's hit shows just that hit")
	hits.clear()

	# Where the numbers are drawn. A burst of rifle fire, ten hits a second on one spot.
	var aim := HitFeedback.screen_point(AHEAD, camera, VIEW)
	var tall := tan(deg_to_rad(camera.fov * 0.5))
	hits.hit(AHEAD, 13, false)
	var near := _middle(hits, hits._numbers[0], aim, tall)
	hits._process(0.3)
	var far := _middle(hits, hits._numbers[0], aim, tall)
	_check(near.distance_to(aim) < far.distance_to(aim) and hits._numbers[0].active,
		"A number rests beside the hit, then trails away from it")
	hits.clear()
	for _index in 10:
		hits.hit(AHEAD, 13, false)
		hits._process(0.1)
	# Each hit's number, oldest first.
	var ordered: Array = []
	for number in hits._numbers:
		if number.active:
			ordered.append([number.age, _middle(hits, number, aim, tall)])
	ordered.sort()
	ordered.reverse()
	var middles: Array[Vector2] = []
	for entry: Array in ordered:
		middles.append(entry[1])
	var apart := INF
	for a: int in middles.size():
		for b: int in range(a + 1, middles.size()):
			apart = minf(apart, middles[a].distance_to(middles[b]))
	# The digits are about 15 px tall at this size.
	_check(_live(hits) == 7 and apart >= 16.0,
		"Rifle fire on one spot keeps its numbers apart (%.0f px at least between 7)" % apart)
	var sides := true
	for index: int in range(1, middles.size()):
		sides = sides and signf(middles[index].x - aim.x) != signf(middles[index - 1].x - aim.x)
	_check(sides, "Each hit leaves from the other side of the target, hit after hit")
	hits.clear()
	var wide_hit := HitFeedback.screen_point(Vector3(60, 0, -10), camera, VIEW)
	hits.hit(Vector3(60, 0, -10), 100, false)
	var edge := hits._spot(hits._numbers[0], wide_hit, 10.0, tall, VIEW)
	_check(edge.x >= HitFeedback.MARGIN and edge.x + hits._numbers[0].width <= VIEW.x - HitFeedback.MARGIN
		and edge.y >= HitFeedback.MARGIN, "A number past the edge of the screen is kept inside the margins")
	hits.clear()

	print("%s Hit feedback: %d checks, %d failed" % ["FAIL" if _failures else "PASS", _checks, _failures])
	get_tree().quit(1 if _failures else 0)


func _live(hits: HitFeedback) -> int:
	return _values(hits).size()


func _values(hits: HitFeedback) -> Array:
	var values := []
	for number in hits._numbers:
		if number.active:
			values.append(number.value)
	return values


# The centre of a number's box, where the layer draws it. aim is the hit in canvas pixels.
func _middle(hits: HitFeedback, number, aim: Vector2, tall: float) -> Vector2:
	return hits._spot(number, aim, -AHEAD.z, tall, VIEW) + Vector2(number.width, hits._digits_tall) * 0.5


func _live_arcs(hits: HitFeedback) -> int:
	var count := 0
	for arc in hits._arcs:
		if arc.active:
			count += 1
	return count


func _check(condition: bool, what: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(what)


func _process(delta: float) -> void:
	if _local == null:
		return
	_frame += 1
	_hud.set_player_state(_local.get_hud_state())
	if _fire:
		var cmd := PlayerCommand.new()
		cmd.yaw = _local.yaw
		cmd.pitch = _local.pitch
		cmd.fire = true
		cmd.ads = _ads
		_local.carbine.step(_local, cmd, delta)
	elif _feedback:
		_local.carbine.ads = _ads
	# Confirmations land LATENCY frames after their shot, as they do from the server.
	if _fire and _pending.size() > LATENCY:
		var at: Vector3 = _pending.pop_front()
		if _first_hit < 0:
			_first_hit = _frame
		if _feedback:
			_hit_count += 1
			_hits.hit(at, 25, _hit_count % 6 == 0)
			if _frame % 9 == 0:
				_hits.hurt(0.55 + _frame * 0.013, 13)


func _on_fire(origin: Vector3, direction: Vector3) -> void:
	_pending.append(_ray_strike(origin, direction))


func _stage() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The hit feedback stage needs a window.")
		get_tree().quit(1)
		return
	var bench := "--bench-hits" in OS.get_cmdline_user_args()
	get_window().title = "Hit Feedback Stage"
	get_window().size = SIZE
	if bench:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if DirAccess.make_dir_recursive_absolute(_shot_dir) != OK:
		push_error("Could not create %s" % _shot_dir)
		get_tree().quit(1)
		return
	var arena: Node3D = ARENA.instantiate()
	add_child(arena)
	var look: RefCounted = (load(RUIN_LOOK) as Script).new()
	look.apply(arena)
	_puppet = PLAYER.instantiate() as Player
	_puppet.is_local = false
	add_child(_puppet)
	_puppet.respawn(Transform3D(Basis.IDENTITY, PUPPET_AT), Player.Rig.CLIMBER)
	_puppet.rotation.y = PI
	_local = PLAYER.instantiate() as Player
	_local.is_local = true
	add_child(_local)
	_local.respawn(Transform3D(Basis.IDENTITY, STAND_AT), Player.Rig.JETPACK)
	var to := PUPPET_AT + Vector3.UP * 1.15 - _local.get_eye_position()
	_local.yaw = atan2(-to.x, -to.z)
	_local.pitch = asin(to.normalized().y)
	_local._apply_look()
	_local.fire_requested.connect(_on_fire)
	_hud = VISOR.instantiate()
	add_child(_hud)
	_hud.set_match_state({"phase": "playing", "scores": [2, 1], "time_left": 103.0}, 0)
	_hud.set_health(150)
	_hits = SCENE.instantiate() as HitFeedback
	_hud.add_child(_hits)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await _settle(45)
	if bench:
		await _bench()
	else:
		await _pictures()
	get_tree().quit(1 if _failures else 0)


func _pictures() -> void:
	_ads = false
	await _settle(20)
	var sheet := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	var zooms: Array[Image] = []
	# Ordinary hit: just past the snap.
	_freeze(0.05, func() -> void: _hits.hit(_chest_strike(), 25, false))
	zooms.append(await _capture("hit_marker.png"))
	# Kill: the arrows are out.
	_hits.clear()
	_freeze(0.12, func() -> void: _hits.hit(_chest_strike(), 25, true))
	zooms.append(await _capture("hit_kill.png"))
	# Numbers: rifle fire on the target, each hit its own number fanning out from where it landed,
	# then a headshot and a headshot kill in red.
	_hits.clear()
	var at := _chest_strike()
	for _index in 5:
		_freeze(0.1, func() -> void: _hits.hit(at, 13, false))
	_freeze(0.1, func() -> void: _hits.hit(at, 25, false, 1, true))
	_freeze(0.1, func() -> void: _hits.hit(at, 25, true, 1, true))
	_freeze(0.06, func() -> void: pass)
	await _capture("hit_numbers.png")
	# Incoming fire: a fresh, repeated arc to the right and an older one behind left.
	_hits.clear()
	_freeze(0.0, func() -> void: _hits.hurt(-2.3, 13))
	_freeze(0.56, func() -> void:
		_hits.hurt(0.55, 13)
		_hits.hurt(0.6, 13))
	_freeze(0.06, func() -> void: pass)
	_hud.set_health(75)
	await _capture("hit_hurt.png")
	_hud.set_health(150)
	# The same marks on the sights, where the rifle's red ring sits.
	_hits.clear()
	_ads = true
	await _settle(50)
	_freeze(0.05, func() -> void: _hits.hit(_chest_strike(), 25, false))
	zooms.append(await _capture("hit_marker_ads.png"))
	_hits.clear()
	_freeze(0.12, func() -> void: _hits.hit(_chest_strike(), 25, true))
	zooms.append(await _capture("hit_kill_ads.png"))
	for index: int in zooms.size():
		var zoom := zooms[index].get_region(Rect2i(SIZE.x / 2 - 160, SIZE.y / 2 - 90, 320, 180))
		zoom.resize(SIZE.x / 2, SIZE.y / 2, Image.INTERPOLATE_NEAREST)
		sheet.blit_rect(zoom, Rect2i(Vector2i.ZERO, zoom.get_size()),
			Vector2i((index % 2) * SIZE.x / 2, (index / 2) * SIZE.y / 2))
	_save(sheet, "hit_zoom.png")
	_hits.clear()
	_ads = false
	await _settle(30)
	await _strip()
	# A wide window keeps everything centred and clamped. The number sits 62 degrees to the right, near the edge.
	get_window().size = Vector2i(2560, 1080)
	await _settle(12)
	var wide := Vector2i(get_viewport().get_texture().get_size())
	if float(wide.x) / float(wide.y) >= 2.3:
		var side := _local.get_eye_position() + _local.get_aim_direction().rotated(Vector3.UP, -deg_to_rad(62.0)) * 10.0
		_hits.clear()
		_freeze(0.0, func() -> void: _hits.hurt(-2.3, 13))
		_freeze(0.56, func() -> void: _hits.hurt(0.55, 13))
		_freeze(0.05, func() -> void:
			_hits.hit(_chest_strike(), 25, false)
			_hits.hit(side, 25, false))
		await _capture("hit_wide.png")
	else:
		print("Skipped the 21:9 picture: the window would be ", wide)


# Six frames 33 ms apart while firing: two snaps of the marker and the numbers spreading.
func _strip() -> void:
	_hits.clear()
	_fire = true
	var frames: Array[Image] = []
	for index: int in 6:
		var wanted := _first_hit + index * 2 - 1
		while _first_hit < 0 or _frame < wanted:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		frames.append(get_viewport().get_texture().get_image())
	_fire = false
	var tile := Vector2i(SIZE.x / 2, SIZE.y / 2)
	var strip := Image.create(tile.x * 3, tile.y * 2, false, Image.FORMAT_RGBA8)
	for index: int in frames.size():
		# Crop the middle first: resizing an Image resizes it in place.
		var zoom := frames[index].get_region(Rect2i(SIZE.x / 2 - 160, SIZE.y / 2 - 90, 320, 180))
		var full := frames[index].duplicate()
		full.resize(tile.x, tile.y, Image.INTERPOLATE_LANCZOS)
		# A 2x look at the middle, in the corner of each tile.
		zoom.resize(400, 225, Image.INTERPOLATE_LANCZOS)
		full.blend_rect(zoom, Rect2i(Vector2i.ZERO, zoom.get_size()), Vector2i(16, 16))
		strip.blit_rect(full, Rect2i(Vector2i.ZERO, tile), Vector2i((index % 3) * tile.x, (index / 3) * tile.y))
	_save(strip, "hit_strip.png")


# Drive the layer to a fixed age, then stop its clock so the picture is exact.
func _freeze(advance: float, stage: Callable) -> void:
	stage.call()
	_hits.set_process(false)
	_hits._process(advance)


func _bench() -> void:
	var view := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	var cpu: Array[float] = []
	var gpu: Array[float] = []
	var wall: Array[float] = []
	_fire = true
	for pass_index: int in 12:
		_feedback = pass_index % 2 == 1
		if not _feedback:
			_hits.clear()
		var cpu_sum := 0.0
		var gpu_sum := 0.0
		var wall_sum := 0.0
		for frame: int in 200:
			var started := Time.get_ticks_usec()
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			if frame >= 40:
				wall_sum += (Time.get_ticks_usec() - started) / 1000.0
				cpu_sum += RenderingServer.viewport_get_measured_render_time_cpu(view)
				gpu_sum += RenderingServer.viewport_get_measured_render_time_gpu(view)
		cpu.append(cpu_sum / 160.0)
		gpu.append(gpu_sum / 160.0)
		wall.append(wall_sum / 160.0)
	_fire = false
	var size := Vector2i(get_viewport().get_texture().get_size())
	print("Hit feedback bench %s, vsync %d, %s: passes alternate off/on" %
		[size, DisplayServer.window_get_vsync_mode(), RenderingServer.get_video_adapter_name()])
	print("render CPU ms %s" % [cpu])
	print("render GPU ms %s" % [gpu])
	print("frame ms %s" % [wall])
	print("Hit feedback bench means off/on: CPU %.2f/%.2f ms, GPU %.2f/%.2f ms, frame %.2f/%.2f ms" %
		[_mean(cpu, false), _mean(cpu, true), _mean(gpu, false), _mean(gpu, true), _mean(wall, false), _mean(wall, true)])
	if size != SIZE:
		push_error("The bench needs a %s window, got %s" % [SIZE, size])
		_failures += 1


func _mean(values: Array[float], on: bool) -> float:
	var sum := 0.0
	var count := 0
	for index: int in values.size():
		if index % 2 == int(on):
			sum += values[index]
			count += 1
	return sum / count


# Where the aim meets the puppet, as the server's trace would report it.
func _chest_strike() -> Vector3:
	return _ray_strike(_local.get_eye_position(), _local.get_aim_direction())


func _ray_strike(origin: Vector3, direction: Vector3) -> Vector3:
	var ray := PhysicsRayQueryParameters3D.create(origin, origin + direction * 60.0,
		Tuning.SHOT_MASK, [_local.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty():
		return PUPPET_AT + Vector3.UP * 1.15
	return hit["position"]


func _settle(frames: int) -> void:
	for _index in frames:
		await get_tree().process_frame


func _capture(file: String) -> Image:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var picture := get_viewport().get_texture().get_image()
	_save(picture, file)
	return picture


func _save(picture: Image, file: String) -> void:
	var path := _shot_dir.path_join(file)
	var error := picture.save_png(path)
	if error != OK:
		_failures += 1
		push_error("Could not save %s (error %d)" % [path, error])
	else:
		print("Saved ", path, " at ", picture.get_size())
