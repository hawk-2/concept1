extends Node
## Ninety simulated seconds of free fight at the usual tick length, then movement and weapon drills.

const Film = preload("res://film/film.gd")
const FilmView = preload("res://film/film_view.gd")
const BackArms = preload("res://player/body/back_arms.gd")
const SIM_SECONDS := 90.0
const SPEED := 4.0
const JET_MOVES: Array[String] = ["take off", "fly", "rise", "dive", "land"]
const CLIMB_MOVES: Array[String] = ["grab", "climb", "corner", "wall jump", "side dash", "transfer", "mantle"]


class Errors extends Logger:
	var seen: Array[String] = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_WARNING:
			seen.append("%s:%d %s %s %s" % [file, line, function, code, rationale])


var _errors := Errors.new()
var _film: Film
var _time := 0.0
var _failed := 0
var _wall_drills_running := false


func _ready() -> void:
	OS.add_logger(_errors)
	Engine.physics_ticks_per_second = roundi(60 * SPEED)
	Engine.max_physics_steps_per_frame = 64
	Engine.time_scale = SPEED
	_film = Film.new()
	_film.quiet = true
	add_child(_film)


# After the fight: face to face, within a knife's reach and then with the primaries run dry.
const DRILLS := [[1.8, false, "knife"], [7.0, true, "pistol"]]
const DRILL_SECONDS := 4.0

var _drill := -1
var _before := {}


func _physics_process(delta: float) -> void:
	# The film resets the time scale only when it leaves; the test owns it meanwhile.
	_time += delta
	if _drill < 0 and not _wall_drills_running and _time >= SIM_SECONDS:
		_wall_drills_running = true
		_report()
		await _film.wall_drills()
		for move in CLIMB_MOVES:
			_check(_film.stats.moves[1].has(move), "bot 1 (climber) uses " + move)
		_next_drill()
	elif _drill >= 0 and _time >= DRILL_SECONDS:
		var kind: String = DRILLS[_drill][2]
		for slot in 2:
			_check(_fired(slot, kind) > _before[slot], "bot %d uses the %s" % [slot, kind])
		_next_drill()


func _fired(slot: int, kind: String) -> int:
	return (_film.stats.weapons[slot].get(kind, [0]) as Array)[0]


func _next_drill() -> void:
	_drill += 1
	_time = 0.0
	if _drill >= DRILLS.size():
		set_physics_process(false)
		await _views()
		_finish()
		return
	for slot in 2:
		_before[slot] = _fired(slot, DRILLS[_drill][2])
	_film.drill(DRILLS[_drill][0], DRILLS[_drill][1])


func _report() -> void:
	var stats: Dictionary = _film.stats
	for slot in 2:
		var moves: Dictionary = stats.moves[slot]
		print("slot %d moves %s" % [slot, moves])
		print("  shots %d hits %d, alive %.1f s, reloading %.1f s (%.0f%%), in contact %.1f s of which reloading %.0f%%, longest still %.1f s" % [
			stats.shots[slot], stats.hits[slot], stats.alive[slot], stats.reloading[slot],
			100.0 * stats.reloading[slot] / maxf(stats.alive[slot], 0.001), stats.contact[slot],
			100.0 * stats.contact_reloading[slot] / maxf(stats.contact[slot], 0.001), stats.stuck[slot]])
	print("map %s seed %d" % [_film.map, _film.seed_number])
	for slot in 2:
		print("slot %d primary %s, weapons [shots, hits, kills] %s" % [slot, "sniper" if _film.bots[slot].primary == 1 else "rifle",
			stats.weapons[slot]])
	print("kills %d, spawns %d, outside ticks %d" % [stats.kills, stats.respawns, stats.outside])
	for event: String in stats.events:
		print("  event ", event)
	# Slot 0 starts with the jetpack and slot 1 climbs. A rematch swaps them, which only adds moves.
	for move in JET_MOVES:
		_check(stats.moves[0].has(move), "bot 0 (jetpack) uses " + move)
	_check(stats.kills >= 1, "at least one kill")
	_check(stats.dry_flight == 0, "no dry tanks in flight")
	_check(stats.outside == 0, "nobody leaves the arena")
	for slot in 2:
		var still: RefCounted = _film.still_watch[slot]
		_check(still.breaches == 0, "bot %d never stays within a metre for a second (longest %.2f s, %s)" % [slot, still.longest, still.where])


# Every view, on a live fight: which camera is current, what is drawn, what is in frame.
func _views() -> void:
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	await _film.drill(30.0, false)
	await _seconds(0.5)
	_film.quiet = false
	# Headless makes no owner arms; hang them so first person is checked with them.
	for sim in _film.sims:
		if sim._back_arms == null:
			sim._back_arms = BackArms.attach(sim)
	for slot in 2:
		_film.set_view(FilmView.BOT_1 + slot)
		await _frames(10)
		var sim: Node3D = _film.sims[slot]
		_check(get_viewport().get_camera_3d() == _film.sims[slot].camera and _film.current_view() == FilmView.BOT_1 + slot,
			"bot %d eyes: its own camera" % (slot + 1))
		_check(sim.visible and _film.sims[slot].carbine.visible and not _film.copies[slot].visible
			and _film.copies[1 - slot].visible and not _film.sims[1 - slot].visible,
			"bot %d eyes: its gun is drawn, its body is not, the other is" % (slot + 1))
		_check(_film.sims[slot]._back_arms.process_mode != Node.PROCESS_MODE_DISABLED
			and _film.sims[1 - slot]._back_arms.process_mode == Node.PROCESS_MODE_DISABLED,
			"bot %d eyes: only its own arms are awake" % (slot + 1))
	for view: int in [FilmView.OVERVIEW, FilmView.TOP]:
		var label: String = FilmView.NAMES[view]
		for apart: float in [4.0, 30.0, 60.0]:
			# Set the view first, so the move to the marks is eased or cut as it is while watching.
			_film.set_view(view)
			await _film.drill(apart, false)
			await _seconds(1.5)
			var camera := get_viewport().get_camera_3d()
			var framed := 0
			for copy in _film.copies:
				framed += int(camera.is_position_in_frustum(copy.global_position + Vector3.UP))
			_check(camera == _film._camera and framed == 2, "%s %.0f m apart: both bots in frame (%s)" % [label, apart, camera.global_position])
			_check(camera.global_position.y > _film._wide_view.roof, "%s: the eye is above every roof" % label)
			_check(_film.copies[0].visible == _film.copies[0].alive and _film.copies[1].visible == _film.copies[1].alive and not _film.sims[0].visible and not _film.sims[1].visible,
				"%s: both bots drawn" % label)
		if view == FilmView.TOP:
			_check(_film._hud.markers_shown[0] and _film._hud.markers_shown[1],
				"top-down marks both bots")
	for view: int in [FilmView.OVERVIEW, FilmView.BOT_1, FilmView.DIRECTOR]:
		_key(KEY_0 if view == FilmView.DIRECTOR else KEY_1 if view == FilmView.BOT_1 else KEY_3)
		await _frames(3)
		_check(_film.current_view() == view, "key switches to %s" % FilmView.NAMES[view])
	_check(get_viewport().get_camera_3d() == _film._camera, "director takes the film camera back")
	var keys: String = _film._hud.get_node("Keys").text
	for said: String in ["1  ", "2  ", "3  Overview", "4  Top-down", "0  Director", "Esc"]:
		_check(keys.contains(said), "keys on screen: " + said)
	for slot in 2:
		var plate: String = _film._hud.get_node("Top/Bot%d" % (slot + 1)).text
		_check(plate.contains("HP") and (plate.contains("Jetpack") or plate.contains("Climber")), "health plate: " + plate)
	_check(_film._hud.get_node("Top/Score").text.contains(":"), "score on screen")


func _seconds(time: float) -> void:
	await get_tree().create_timer(time).timeout


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	_film._unhandled_key_input(event)


func _finish() -> void:
	_check(_errors.seen.is_empty(), "no errors")
	for line in _errors.seen.slice(0, 10):
		print("  ", line)
	OS.remove_logger(_errors)
	print("film_test: %s" % ("PASS" if _failed == 0 else "FAIL (%d)" % _failed))
	Engine.time_scale = 1.0
	get_tree().quit(1 if _failed > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
	print("%s %s" % ["ok  " if ok else "FAIL", what])
