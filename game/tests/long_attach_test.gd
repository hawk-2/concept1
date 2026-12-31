extends Node3D
## Fires long reaches at 200 spots over both maps, lets the key go as soon as the claw has latched, and expects
## the climber to end up holding that spot every time.
## Args after "--": hold keeps the key down instead; verbose prints every miss's path; seed=N picks other spots.

const Player = preload("res://player/player.gd")
const PlayerCommand = preload("res://player/player_command.gd")
const Tuning = preload("res://core/tuning.gd")
const Maps = preload("res://arena/maps/maps.gd")
const DELTA := 1.0 / 60.0
const NEAR := 5.0
const FAR := 34.5
const WALL := 0
const EDGE := 1
const FLOOR := 2
const UNDER := 3
const RAMP := 4
const KINDS: Array[String] = ["wall", "edge", "floor", "underside", "ramp"]
const STARTS: Array[String] = ["ground", "wall", "air"]
const QUOTA := {"concrete": [30, 25, 20, 15, 10], "neon": [35, 30, 20, 15, 0]} # a hundred each; neon has no ramps
# Middle of the body to the latched spot: at most what hanging below a lip or standing at a wall's foot gives.
const HELD_WITHIN := 1.6
# A body at the reel's top speed, and one tick of a glide onto a face, move less than this.
const STEP_LIMIT := 0.55

var _player: Player
var _rng := RandomNumberGenerator.new()
var _hold := false
var _verbose := false
var _boxes: Array[CollisionShape3D] = []
var _ray := PhysicsRayQueryParameters3D.new()
var _failures := 0


func _ready() -> void:
	_hold = OS.get_cmdline_user_args().has("hold")
	_verbose = OS.get_cmdline_user_args().has("verbose")
	var start_seed := 20
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("seed="):
			start_seed = int(arg.get_slice("=", 1))
	_ray.collision_mask = Tuning.LEVEL_MASK
	_ray.hit_from_inside = true
	_player = (load("res://player/player.tscn") as PackedScene).instantiate()
	add_child(_player)
	var held := 0
	var fired := 0
	for map: String in Maps.IDS:
		var arena := (load("res://arena/arena.tscn") as PackedScene).instantiate()
		arena.layout = Maps.layout(map)
		add_child(arena)
		_rng.seed = start_seed
		_boxes.clear()
		for body: Node in arena.get_node("Level").get_children():
			if body is StaticBody3D and body.collision_layer & Tuning.LEVEL_MASK == Tuning.CLIMBABLE_LAYER:
				for shape: Node in body.get_children():
					if shape is CollisionShape3D and shape.shape is BoxShape3D:
						_boxes.append(shape)
		await get_tree().physics_frame
		await get_tree().physics_frame
		for kind in range(KINDS.size()):
			var good := 0
			var shots := 0
			var quota: int = QUOTA[map][kind]
			for i in range(quota):
				var case := _pick(kind, i % STARTS.size())
				if case.is_empty():
					continue
				shots += 1
				var fault := _shoot(case)
				if fault.is_empty():
					good += 1
				else:
					print("  miss %s %s from %s %.1f m, at %s n %s %s: %s" % [map, KINDS[kind], STARTS[i % STARTS.size()],
						(case.at as Vector3).distance_to(case.eye), case.at, case.normal, case.name, fault])
			if quota == 0:
				continue
			_expect(shots == quota, "%s has %d %s targets (%d)" % [map, quota, KINDS[kind], shots])
			_expect(good == shots, "%s: %d of %d reaches at a %s end holding it" % [map, good, shots, KINDS[kind]])
			held += good
			fired += shots
		arena.free()
		await get_tree().physics_frame
	print("held %d of %d" % [held, fired])
	print("long_attach_test failures %d" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _expect(good: bool, what: String) -> void:
	print(("PASS " if good else "FAIL ") + what)
	_failures += 0 if good else 1


# A spot of that kind seen from a start of that kind: where to begin, and what to aim at.
func _pick(kind: int, start: int) -> Dictionary:
	for attempt in range(40000):
		var shape := _boxes[_rng.randi_range(0, _boxes.size() - 1)]
		var half: Vector3 = (shape.shape as BoxShape3D).size * 0.5
		var axis := _rng.randi_range(0, 2)
		if kind == FLOOR or kind == UNDER or kind == RAMP:
			axis = 1
		elif axis == 1:
			continue
		var out := Vector3.ZERO
		out[axis] = -1.0 if kind == UNDER or kind != FLOOR and kind != RAMP and _rng.randf() < 0.5 else 1.0
		var normal := (shape.global_basis.orthonormalized() * out).normalized()
		var tilted := absf(normal.y) > 0.01 and absf(normal.y) < 0.99
		if (kind == RAMP) != (tilted and normal.y >= 0.72) or kind == UNDER and normal.y > -0.99:
			continue
		if (kind == WALL or kind == EDGE) and absf(normal.y) > Tuning.WALL_MAX_NORMAL_Y:
			continue
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		# Slivers no claw can hold are another test's business.
		if minf(half[u], half[v]) < 0.25:
			continue
		var local := out * half
		local[u] = _rng.randf_range(-1.0, 1.0) * maxf(half[u] - 0.5, 0.02)
		local[v] = _rng.randf_range(-1.0, 1.0) * maxf(half[v] - 0.5, 0.02)
		if kind == EDGE:
			var side := u if _rng.randf() < 0.5 else v
			local[side] = (half[side] - _rng.randf_range(0.02, 0.2)) * (1.0 if _rng.randf() < 0.5 else -1.0)
		var at := shape.global_transform.orthonormalized() * local
		if at.y < 0.02 and kind != FLOOR:
			continue
		var way := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)).normalized()
		if way.dot(normal) < 0.0:
			way = way.bounce(normal)
		if way.dot(normal) < 0.15:
			continue
		var feet := at + way * _rng.randf_range(NEAR, FAR) - Vector3.UP * Tuning.STAND_EYE
		if feet.y < 0.05 or not _place(start, feet):
			continue
		var eye := _player.get_eye_position()
		var length := eye.distance_to(at)
		if length < NEAR or length > FAR:
			continue
		var seen := _look(eye, eye.lerp(at, 1.0 + 0.1 / length))
		if seen.is_empty() or (seen.position as Vector3).distance_to(at) > 0.03 or (seen.normal as Vector3).dot(normal) < 0.99:
			continue
		return {"at": at, "eye": eye, "normal": normal, "name": shape.get_parent().name}
	return {}


func _look(from: Vector3, to: Vector3) -> Dictionary:
	_ray.from = from
	_ray.to = to
	return get_world_3d().direct_space_state.intersect_ray(_ray)


# Puts the climber on the ground, on a wall or in the air at about these feet.
func _place(start: int, feet: Vector3) -> bool:
	if not _look(feet + Vector3.UP * 0.9, feet + Vector3.UP).is_empty():
		return false
	if start == 0:
		var floor_hit := _look(feet + Vector3.UP * 0.9, feet + Vector3.DOWN * 40.0)
		if floor_hit.is_empty() or (floor_hit.normal as Vector3).y < 0.99:
			return false
		feet = floor_hit.position + Vector3.UP * 0.03
	elif start == 1:
		var way := Vector3.RIGHT.rotated(Vector3.UP, _rng.randi_range(0, 3) * PI * 0.5)
		var from := feet + Vector3.UP * 0.9
		var wall := _look(from, from + way * 12.0)
		if wall.is_empty() or absf((wall.normal as Vector3).y) > 0.01 or (wall.normal as Vector3).dot(way) > -0.99:
			return false
		feet = (wall.position as Vector3) - way * Tuning.WALL_STANDOFF - Vector3.UP * 0.9
	_player.respawn(Transform3D(Basis.IDENTITY, feet), Player.Rig.CLIMBER)
	if _player.test_move(_player.global_transform, Vector3.UP * 0.001):
		return false
	if start == 0:
		for i in range(4):
			_player.step(_keys(false, false), DELTA)
		return _player.mode == Player.Mode.GROUND
	if start == 1:
		_player.step(_keys(false, true), DELTA)
		for i in range(12):
			_player.step(_keys(false, false), DELTA)
		return _player.mode == Player.Mode.WALL
	return true


func _keys(grab: bool, pressed: bool) -> PlayerCommand:
	var cmd := PlayerCommand.new()
	cmd.yaw = _player.yaw
	cmd.pitch = _player.pitch
	cmd.grab = grab
	cmd.grab_pressed = pressed
	return cmd


# Aims, holds the key till the claw bites, lets go, and says what went wrong, if anything.
func _shoot(case: Dictionary) -> String:
	var climber := _player.wall_climber
	var latched := false
	var latch := Vector3.ZERO
	var rest := 0
	var trail: Array[String] = []
	var fault := ""
	for tick in range(300):
		var cmd := _keys(_hold or not latched, tick == 0)
		if not latched:
			var to := _player.get_eye_position().direction_to(case.at)
			cmd.yaw = atan2(-to.x, -to.z)
			cmd.pitch = asin(clampf(to.y, -1.0, 1.0))
		var before := _player.global_position
		_player.step(cmd, DELTA)
		var stride := before.distance_to(_player.global_position)
		if stride > STEP_LIMIT and latched:
			fault = "jumped %.2f m in a tick" % stride
		var side := 0 if climber.claw_out(0) else 1
		var phase: StringName = climber.claw_phase(side)
		if _verbose:
			trail.append("%d %s %s v %.1f m%d" % [tick, phase, _player.global_position, _player.velocity.length(), _player.mode])
		if not latched and phase == &"retracting":
			fault = "refused, claw at %s" % climber.claw_tip(side)
			break
		if not latched and phase == &"latched":
			latched = true
			latch = climber.claw_tip(side)
		elif latched and phase == &"idle":
			rest += 1
			if rest >= 30:
				break
	if fault.is_empty():
		var middle := _player.global_position + Vector3.UP * 0.9
		var holds := _player.mode == Player.Mode.WALL or _player.mode == Player.Mode.GROUND and climber.floor_climbing
		if not latched:
			fault = "never latched"
		elif rest < 30:
			fault = "still out after 5 s"
		elif not holds:
			fault = "holds nothing (mode %d), %.1f m off" % [_player.mode, middle.distance_to(latch)]
		elif middle.distance_to(latch) > HELD_WITHIN:
			fault = "holds something %.1f m off, mode %d" % [middle.distance_to(latch), _player.mode]
	if _verbose and not fault.is_empty():
		print("\n".join(trail))
	return fault
