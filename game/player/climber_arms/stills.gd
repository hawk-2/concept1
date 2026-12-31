extends Node
## Side-camera pictures of the arms moving the body, on the film's climber, to ../shots/night (from game/: three up).
## godot --path game --resolution 1280x720 res://player/climber_arms/stills.tscn  (--film-map=cyber)

const FILM := preload("res://film/film.tscn")
const Player = preload("res://player/player.gd")

var film: Node3D
var up := 0
var out := ""


func _ready() -> void:
	film = FILM.instantiate()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--film-map="):
			film.map = arg.get_slice("=", 1)
	film.stills = ""
	add_child(film)
	out = ProjectSettings.globalize_path("res://").path_join("../../../shots/night/characters_").simplify_path()
	_run.call_deferred()


func _run() -> void:
	await film._until(func() -> bool: return Net.match_state.get("phase") == "playing", 5.0)
	up = film._climber_slot()
	for bot in film.bots:
		bot.scripted = true
		bot.armed = false
		bot.enter("hold")
	film._place(1 - up, Vector3(-18.0, 0.0, -18.0), 0.0)
	var spots: Dictionary = film.SPOTS.get(film.map, film.SPOTS.ruin)
	var climber = film.bots[up]
	film._picked = film.Cam.SIDE
	film._cut_to(film.Cam.SIDE)

	await film._take_wall(up, spots.climb)
	await film._wait(1.0)
	await _picture("hanging")
	Engine.time_scale = 0.1
	climber.enter("climb")
	var from: float = film.sims[up].global_position.y
	await film._until(func() -> bool: return film.sims[up].global_position.y > from + 3.5, 5.0)
	await _when(func() -> bool:
		var claws: Array = _machine().claws
		return claws.any(func(c) -> bool: return c.swinging and c.loud == false and c.age > c.time * 0.55))
	await _picture("mid_swing")
	var seen := [0]
	_driver().claw_planted.connect(func(_p: Vector3, _n: Vector3, _s: float) -> void: seen[0] += 1)
	await _when(func() -> bool: return seen[0] > 0)
	await _picture("claw_planted")

	Engine.time_scale = 1.0
	climber.enter("hold")
	await film._take_wall(up, spots.from)
	await film._wait(1.2)
	Engine.time_scale = 0.04
	climber.enter("transfer")
	climber.goal = spots.to[0]
	await _when(func() -> bool: return _copy().arm_phase == 1 and _machine()._age >= _machine()._reach_time * 0.85)
	await _picture("reach")
	await _wide("reach_wide", spots)
	await _when(func() -> bool: return _copy().arm_phase == 2)
	await _picture("bite")
	await _wide("bite_wide", spots)
	var start: Vector3 = _copy().global_position
	await _when(func() -> bool: return _copy().arm_phase == 3 and _copy().global_position.distance_to(start) > 2.4)
	await _picture("mid_pull")
	await _when(func() -> bool: return _copy().arm_phase == 4)
	await _picture("settle")

	Engine.time_scale = 1.0
	await film._take_wall(up, spots.mantle)
	await film._wait(0.5)
	Engine.time_scale = 0.08
	climber.enter("top")
	await _when(func() -> bool: return _machine().claws.all(func(c) -> bool: return c.held and c.hold.normal.y > 0.7))
	await _picture("mantle")
	get_tree().quit()


func _copy() -> Player:
	return film.copies[up]


func _driver() -> Node:
	return film.copies[up]._back_arms


func _machine() -> RefCounted:
	return _driver()._solver.machine


# Frame by frame, so a moment a couple of ticks long is not missed.
func _when(what: Callable) -> void:
	for i in 4000:
		if what.call():
			return
		await get_tree().process_frame
	print("never happened")


func _picture(label: String) -> void:
	var was := Engine.time_scale
	Engine.time_scale = 0.0001
	film._fresh_cut = true
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path := "%s%s_%s.png" % [out, film.map, label]
	get_viewport().get_texture().get_image().save_png(path)
	var copy := _copy()
	print("still %s: mode %d arm %d at %s" % [path.get_file(), copy.mode, copy.arm_phase, copy.global_position.snapped(Vector3.ONE * 0.1)])
	Engine.time_scale = was


# The same moment from along the street, far enough to show both walls.
func _wide(label: String, spots: Dictionary) -> void:
	var from: Vector3 = spots.from[0]
	var to: Vector3 = spots.to[0]
	var middle := from.lerp(to, 0.5) + Vector3.UP

	var eye: Vector3 = film._pull_in(middle, middle + Vector3(-2.5, 9.0, 0.5))
	film._script_pose = func() -> Array: return [eye, middle, 72.0]
	film._picked = film.Cam.SCRIPT
	film._cut_to(film.Cam.SCRIPT)
	await _picture(label)
	film._picked = film.Cam.SIDE
	film._cut_to(film.Cam.SIDE)
