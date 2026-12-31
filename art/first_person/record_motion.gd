extends SceneTree
## Plays every first-person sequence on the real player and writes each frame's joints, for check_motion.py.
## godot --headless --path game -s ../art/first_person/record_motion.gd -- <out.json>

const STEP := 1.0 / 120.0

var _player: CharacterBody3D
var _view: Node3D
var _out := {}
var _frames: Array = []
var _command: GDScript


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_command = load("res://player/player_command.gd")
	_player = (load("res://player/player.tscn") as PackedScene).instantiate()
	root.add_child(_player)
	_player.set_process(false)
	_player.set_physics_process(false)
	_view = _player.carbine.view
	seed(4)
	_fresh("spawn", 0)
	_play(0.6)
	for start: Array in [["reload from part full", 9, false], ["reload from empty", 0, false], ["reload while aiming", 9, true]]:
		_fresh(start[0], 0, start[1])
		_play(0.5, {"ads": start[2], "quiet": true})
		_play(1.9, {"ads": start[2], "reload": true})
	_fresh("aim in and out", 0)
	for hold: float in [0.4, 0.4, 0.06, 0.05, 0.1, 0.3]:
		_play(hold, {"ads": true})
		_play(hold, {"ads": false})
	_fresh("fire at the hip", 0)
	_play(1.0, {"fire": true})
	_play(0.3)
	_fresh("fire in aim", 0)
	_play(0.3, {"ads": true})
	_play(1.0, {"ads": true, "fire": true})
	_play(0.3)
	_fresh("fire, then reload", 0)
	_play(0.35, {"fire": true})
	_play(1.8, {"reload": true})
	_fresh("run and look about", 0)
	for way: Vector3 in [Vector3.FORWARD, Vector3.RIGHT, Vector3.BACK, Vector3.LEFT]:
		_play(0.5, {"velocity": way * 5.5, "turn": 6.0 * way.x + 3.0})
	_play(0.4, {"turn": -9.0})
	_fresh("boost", 0)
	for way: Vector3 in [Vector3.FORWARD, Vector3.RIGHT, Vector3.UP, Vector3.LEFT, Vector3.DOWN]:
		_play(0.4, {"velocity": way * 19.5, "mode": 2, "boost": true, "turn": 4.0 * way.x})
	_play(0.4, {"velocity": Vector3.FORWARD * 19.5, "mode": 2, "boost": true, "reload": true, "ammo": 5})
	_play(1.4, {"velocity": Vector3.FORWARD * 19.5, "mode": 2, "boost": true})
	_fresh("jump and landing", 0)
	_play(0.24, {"velocity": Vector3(0, 7, -3), "mode": 1})
	_play(0.5, {"velocity": Vector3(0, -16, -3), "mode": 1})
	_play(0.6, {"velocity": Vector3(0, 0, -3)})
	_fresh("wall grab, climb and release", 1)
	_play(0.3)
	var wall := {"mode": 3, "wall": Vector3.BACK}
	_play(0.4, wall)
	_play(0.8, wall.merged({"velocity": Vector3.UP * 12.0}))
	_play(0.6, wall.merged({"velocity": Vector3.RIGHT * 12.0, "turn": 1.5}))
	_play(0.4, {"mode": 1, "velocity": Vector3(0, -4, 2)})
	_fresh("wall dash", 1)
	_play(0.4, wall)
	_play(0.45, {"mode": 4, "velocity": Vector3(18, 0, 3)})
	_play(0.4, wall)
	_play(0.4, wall.merged({"ads": true}))
	_play(0.4, wall)
	_fresh("reload on the wall", 1)
	_play(0.4, wall)
	_play(1.9, wall.merged({"reload": true, "ammo": 4}))
	_fresh("wall grab in a reload", 1)
	_play(0.5, {"reload": true, "ammo": 4})
	_play(1.5, wall)
	_play(0.3)
	_keep()
	var file := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	file.store_string(JSON.stringify(_out))
	file.close()
	print("recorded ", _out.size(), " sequences")
	quit()


var _label := ""
func _keep() -> void:
	if not _label.is_empty():
		_out[_label] = _frames
	_frames = []


func _fresh(label: String, rig: int, ammo := 30) -> void:
	_keep()
	_label = label
	_player.respawn(Transform3D(Basis.IDENTITY, Vector3(0, 1, 0.375)), rig)
	_player.carbine.ammo = ammo
	if label != "spawn":
		_label = ""
		_play(0.6, {"quiet": true})
		_label = label


func _play(time: float, how := {}) -> void:
	var p := _player
	if how.has("ammo"):
		p.carbine.ammo = how["ammo"]
	for i in roundi(time / STEP):
		p.mode = how.get("mode", 0)
		p.velocity = how.get("velocity", Vector3.ZERO)
		p.wall_n = how.get("wall", Vector3.ZERO)
		p.jetpack.boosting = how.get("boost", false)
		p.yaw = wrapf(p.yaw + how.get("turn", 0.0) * STEP, -PI, PI)
		if p.mode == 3 or p.mode == 4:
			p.global_position += p.velocity.slide(Vector3.BACK) * STEP
		p._apply_look()
		var command: RefCounted = _command.new()
		command.ads = how.get("ads", false)
		command.fire = how.get("fire", false)
		command.reload_pressed = how.get("reload", false) and i == 0
		if not how.get("quiet", false):
			p.carbine.step(p, command, STEP)
		else:
			p.carbine.ads = command.ads
		p.camera.update(p, STEP)
		_view.update(p, STEP)
		if not _label.is_empty():
			_frames.append(_frame())


func _frame() -> Dictionary:
	var joints := {}
	for arm: Array in [["R", _view._right], ["L", _view._left]]:
		var skeleton: Skeleton3D = arm[1].skeleton
		for bone in skeleton.get_bone_count():
			joints[arm[0] + skeleton.get_bone_name(bone)] = _row(skeleton.get_bone_global_pose(bone))
	return {"joints": joints, "view": _row(_view.transform), "magazine": _row(_view._magazine.transform), "loaded": _view._magazine.visible,
		"bolt": _view._bolt.position.z, "handle": _view._handle.position.z}


func _row(t: Transform3D) -> Array:
	var b := t.basis
	return [b.x.x, b.y.x, b.z.x, t.origin.x, b.x.y, b.y.y, b.z.y, t.origin.y, b.x.z, b.y.z, b.z.z, t.origin.z]
