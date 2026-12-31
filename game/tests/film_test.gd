extends Node
## Ninety simulated seconds of free fight at the usual tick length, then movement and weapon drills.

const Film = preload("res://film/film.gd")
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
	_check(stats.stuck[0] <= 3.0 and stats.stuck[1] <= 3.0, "nobody stuck over 3 s")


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
