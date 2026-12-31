extends Node3D
## Drives the climber over every surface of the cyber map and counts glitches per kind of surface.

const Player = preload("res://player/player.gd")
const PlayerCommand = preload("res://player/player_command.gd")
const Tuning = preload("res://core/tuning.gd")
const CyberLayout = preload("res://arena/maps/cyber_layout.gd")
const DELTA := 1.0 / 60.0
const STEP_LIMIT := 0.36 # the fastest move is 18 m/s, 0.3 m a tick
const STAND := Tuning.STAND_HEIGHT * 0.5
# What the sampled sweep still finds: one-tick dips on landing, snug spots between two boxes.
const TOTAL_ALLOWED := 220
const SHAKING_ALLOWED := 4

var _player: Player
var _bodies: Array[StaticBody3D] = []
var _capsule := CapsuleShape3D.new()
var _shape_query := PhysicsShapeQueryParameters3D.new()
var _counts := {} # kind -> glitch -> count
var _cases := {} # kind -> cases driven
var _first := {} # "kind/glitch" -> where it first happened
var _kind: String
var _part: String
var _note: String
var _seen := {} # glitches already counted in this case
var _ticks := 0
var _speed := 0.0 # before the last step
var _off := 0 # ticks in a row away from the standoff
var _buried := 0 # and inside something
var _still := 0 # ticks in a row the keys have moved nothing
var _stalls := {} # cause -> times
var _history: Array = [] # [position, mode, wall_n, keys and look]
var _states: Array[String] = []


func _ready() -> void:
	var arena := (load("res://arena/arena.tscn") as PackedScene).instantiate()
	arena.layout = load("res://arena/maps/ruin_layout.gd") if OS.get_environment("SURFACE_MAP") == "ruin" else CyberLayout
	add_child(arena)
	_player = (load("res://player/player.tscn") as PackedScene).instantiate()
	add_child(_player)
	_capsule.radius = Tuning.BODY_RADIUS - 0.02
	_capsule.height = Tuning.STAND_HEIGHT - 0.04
	_shape_query.shape = _capsule
	_shape_query.collision_mask = Tuning.LEVEL_MASK
	for body: Node in arena.get_node("Level").get_children():
		if body is StaticBody3D and body.collision_layer == Tuning.CLIMBABLE_LAYER and body.name != "Ground":
			_bodies.append(body)
	await get_tree().physics_frame
	await get_tree().physics_frame

	var only := OS.get_environment("SURFACE_ONLY")
	var sampled := {}
	for body in _bodies:
		# The south half is the north half turned round.
		var at := body.position
		if OS.get_environment("SURFACE_FULL").is_empty() and (at.z > 0.01 or (at.z > -0.01 and at.x > 0.01)):
			continue
		_part = body.name
		_kind = _kind_of(body)
		if not only.is_empty() and not _part.begins_with(only):
			continue
		# The buildings repeat one shape; a few of each stand for all.
		if only.is_empty() and OS.get_environment("SURFACE_FULL").is_empty() and (_kind == "Building" or _kind == "CutCorner"):
			sampled[_kind] = sampled.get(_kind, 0) + 1
			if sampled[_kind] > 3:
				continue
		_drive_faces(body)
		_drive_under(body)
		_drive_transfers(body)
		_drive_top(body)
		print("done %s %d ticks %.0f s %s" % [_part, _ticks, Time.get_ticks_msec() / 1000.0, _counts.get(_kind, {})])
	_report()


func _kind_of(body: StaticBody3D) -> String:
	var label := String(body.name)
	for start: String in ["Parapet", "Brace", "Perch", "Diamond", "SkyrailDeck", "BankBlade", "SpireBlade", "Dock", "Spire"]:
		if label.begins_with(start):
			return start
	if label.begins_with("Corner"):
		return "CutCorner" if absf(body.rotation.y) > 0.01 else "Building"
	if label.begins_with("Strip") or label.length() == 2:
		return "Building"
	return "Extra"


func _size(body: StaticBody3D) -> Vector3:
	return ((body.get_child(0) as CollisionShape3D).shape as BoxShape3D).size


# The four sides of a box: [centre, normal, across, width, height].
func _faces(body: StaticBody3D) -> Array:
	var half := _size(body) * 0.5
	var frame := body.global_transform
	var result := []
	for axis: Array in [[frame.basis.x, frame.basis.z, half.x, half.z], [frame.basis.z, frame.basis.x, half.z, half.x]]:
		for sign: float in [-1.0, 1.0]:
			var normal: Vector3 = axis[0] * sign
			result.append([frame.origin + normal * axis[2], normal, axis[1], axis[3] * 2.0, half.y * 2.0])
	return result


# Feet for a body holding the face at this spot, or INF where no body fits or the face is hidden.
func _hold_spot(face: Array, along: float, height: float) -> Vector3:
	var normal: Vector3 = face[1]
	var flat := Vector3(normal.x, 0, normal.z).normalized()
	var point: Vector3 = face[0] + face[2] * along + Vector3.UP * height
	var feet := point + flat * Tuning.WALL_STANDOFF - Vector3.UP * STAND
	feet.y = maxf(feet.y, 0.03)
	if _inside(feet):
		return Vector3.INF
	var centre := feet + Vector3.UP * STAND
	var hit := _ray(centre, centre - flat * Tuning.WALL_TRACK_REACH)
	if hit.is_empty() or (hit["normal"] as Vector3).dot(normal) < 0.95:
		return Vector3.INF
	return feet


func _drive_faces(body: StaticBody3D) -> void:
	for face: Array in _faces(body):
		var normal: Vector3 = face[1]
		var width: float = face[3]
		var height: float = face[4]
		var flat := Vector3(normal.x, 0, normal.z).normalized()
		var end := maxf(width * 0.5 - 0.1, 0.0)
		var spots := [[0.0, 0.0], [-end, 0.0], [end, height * 0.5 - 0.1], [0.0, -height * 0.5 + 0.15]]
		for spot: Array in spots:
			var feet := _hold_spot(face, spot[0], spot[1])
			if not feet.is_finite():
				continue
			# Facing the wall, along it each way, and away from it.
			for look: Vector3 in [-flat, face[2], -(face[2] as Vector3), flat]:
				for keys: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT,
						Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
					if look != -flat and keys.x * keys.y != 0.0:
						continue
					_note = "face %s at %.1f,%.1f look %s keys %s" % [_round(normal), spot[0], spot[1], _round(look), keys]
					if not _grab(feet, -flat):
						continue
					_drive(look, keys.normalized())
		# Random keys and looks from the middle.
		var feet := _hold_spot(face, 0.0, 0.0)
		if feet.is_finite():
			var random := RandomNumberGenerator.new()
			random.seed = hash(_part) + int(normal.x * 10.0) + int(normal.z * 100.0)
			for run in range(2):
				_note = "face %s random %d" % [_round(normal), run]
				if not _grab(feet, -flat):
					continue
				var cmd := _look(-flat)
				for i in range(200):
					if i % 14 == 0:
						var facing := -_player.wall_n if not _player.wall_n.is_zero_approx() else -flat
						cmd = _look(facing)
						cmd.yaw += random.randf_range(-1.7, 1.7)
						cmd.pitch = random.randf_range(-1.2, 1.2)
						cmd.move = Vector2(random.randi_range(-1, 1), random.randi_range(-1, 1)).normalized()
					_step(cmd)
					if _player.mode != Player.Mode.WALL and _player.mode != Player.Mode.TRANSFER:
						break


func _grab(feet: Vector3, look: Vector3) -> bool:
	_place(feet)
	var cmd := _look(look)
	cmd.grab_pressed = true
	_step(cmd)
	cmd.grab_pressed = false
	for _i in range(40):
		if _player.mode != Player.Mode.TRANSFER and _player.wall_climber._glide.is_empty():
			break
		_step(cmd)
	if _player.mode != Player.Mode.WALL:
		return false
	_cases[_kind] = _cases.get(_kind, 0) + 1
	return true


# Holds the keys, lets go, then presses the other way.
func _drive(look: Vector3, keys: Vector2) -> void:
	var cmd := _look(look)
	cmd.move = keys
	var still := 0
	for _i in range(50):
		var before := _player.global_position
		_step(cmd)
		if _player.mode != Player.Mode.WALL:
			return
		still = still + 1 if _player.global_position.distance_to(before) < 0.001 else 0
	cmd.move = Vector2.ZERO
	for _i in range(12):
		_step(cmd)
	if _player.mode != Player.Mode.WALL or still < 20:
		return
	# Stopped with the keys held: some other key must still move the body.
	var from := _player.global_position
	for other: Vector2 in [-keys, Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		cmd.move = other.normalized()
		for _i in range(20):
			_step(cmd)
			if _player.mode != Player.Mode.WALL or _player.global_position.distance_to(from) > 0.05:
				return
	_glitch("stuck")


# Transfers onto each face from across the way, and off it again.
func _drive_transfers(body: StaticBody3D) -> void:
	for face: Array in _faces(body):
		var normal: Vector3 = face[1]
		var flat := Vector3(normal.x, 0, normal.z).normalized()
		var width: float = face[3]
		var height: float = face[4]
		for along: float in [0.0, width * 0.5 - 0.08]:
			for up: float in [0.0, height * 0.5 - 0.07]:
				for from: Vector3 in [flat * 4.0, flat * 6.0 + Vector3.UP * 2.0, flat * 3.0 - Vector3.UP * 2.5,
						flat * 4.0 + (face[2] as Vector3) * 3.0]:
					var point: Vector3 = face[0] + face[2] * along + Vector3.UP * up
					var feet := point + from - Vector3.UP * Tuning.STAND_EYE
					feet.y = maxf(feet.y, 0.03)
					if _inside(feet):
						continue
					_note = "onto face %s at %.1f,%.1f from %s" % [_round(normal), along, up, _round(from)]
					_place(feet)
					var cmd := _look(point - _player.get_eye_position())
					cmd.grab_pressed = true
					_step(cmd)
					if _player.arm_phase == Player.ArmPhase.NONE and _player.mode != Player.Mode.WALL:
						continue
					_cases[_kind] = _cases.get(_kind, 0) + 1
					cmd.grab_pressed = false
					for _i in range(90):
						_step(cmd)
					if _player.mode == Player.Mode.WALL:
						for keys: Vector2 in [Vector2.UP, Vector2.LEFT]:
							if _player.wall_n.is_zero_approx():
								break
							cmd = _look(-_player.wall_n)
							cmd.move = keys
							for _i in range(12):
								_step(cmd)
						cmd = _look(flat)
						cmd.jump_pressed = true
						_step(cmd)
						cmd.jump_pressed = false
						for _i in range(40):
							_step(cmd)


# Grapples up onto the underside, then every key with four views, random keys, and a drop.
func _drive_under(body: StaticBody3D) -> void:
	var half := _size(body) * 0.5
	var frame := body.global_transform
	if frame.basis.y.y < 0.99:
		return
	var bottom := frame.origin - Vector3.UP * half.y
	if bottom.y < 2.5:
		return
	var ends := Vector2(maxf(half.x - 0.1, 0.0), maxf(half.z - 0.1, 0.0))
	var random := RandomNumberGenerator.new()
	random.seed = hash(_part)
	for spot: Vector2 in [Vector2.ZERO, ends, -ends, Vector2(ends.x, -ends.y), Vector2(-ends.x, ends.y)]:
		var point := bottom + frame.basis.x * spot.x + frame.basis.z * spot.y
		var feet := Vector3(point.x, maxf(0.03, bottom.y - 5.0), point.z)
		if _inside(feet):
			continue
		for look: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]:
			for keys: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT, Vector2(1, -1)]:
				_note = "under at %s look %s keys %s" % [spot, look, keys]
				if not _hang(feet, point):
					continue
				_drive(look, keys.normalized())
		_note = "under at %s random" % spot
		if not _hang(feet, point):
			continue
		var cmd := _look(Vector3.FORWARD)
		for i in range(300):
			if i % 20 == 0:
				cmd = _look(Vector3.FORWARD)
				cmd.yaw = random.randf_range(-PI, PI)
				cmd.pitch = random.randf_range(-1.2, 1.2)
				cmd.move = Vector2(random.randi_range(-1, 1), random.randi_range(-1, 1)).normalized()
			cmd.jump_pressed = i % 45 == 30 and not cmd.move.is_zero_approx() and _player.wall_n.y < -0.99
			_step(cmd)
			cmd.jump_pressed = false
			if _player.mode != Player.Mode.WALL and _player.mode != Player.Mode.TRANSFER:
				break


func _hang(feet: Vector3, point: Vector3) -> bool:
	_place(feet)
	var cmd := _look(point - _player.get_eye_position())
	cmd.grab_pressed = true
	_step(cmd)
	cmd.grab_pressed = false
	for _i in range(60):
		_step(cmd)
	if _player.mode != Player.Mode.WALL or _player.wall_n.y > -0.99:
		return false
	_cases[_kind + " under"] = _cases.get(_kind + " under", 0) + 1
	return true


# Floor grapples onto the top, from around it, then a walk off it.
func _drive_top(body: StaticBody3D) -> void:
	var half := _size(body) * 0.5
	var frame := body.global_transform
	if frame.basis.y.y < 0.99:
		return
	var top := frame.origin + Vector3.UP * half.y
	for x: float in [0.0, -half.x + 0.08, half.x - 0.08]:
		for z: float in [0.0, -half.z + 0.08, half.z - 0.08]:
			var point := top + frame.basis.x * x + frame.basis.z * z
			for way: Vector3 in [Vector3(3, 3, 0), Vector3(-3, 3, 0), Vector3(0, 3, 3), Vector3(0, 3, -3)]:
				var feet := point + way - Vector3.UP * Tuning.STAND_EYE
				if feet.y < 0.03 or _inside(feet):
					continue
				_note = "grapple to top at %.1f,%.1f from %s" % [x, z, way]
				_place(feet)
				var cmd := _look(point - _player.get_eye_position())
				cmd.grab_pressed = true
				_step(cmd)
				if _player.arm_phase == Player.ArmPhase.NONE and _player.mode != Player.Mode.WALL:
					continue
				_cases[_kind] = _cases.get(_kind, 0) + 1
				cmd.grab_pressed = false
				for _i in range(60):
					_step(cmd)
				if _player.mode == Player.Mode.GROUND:
					cmd = _look(Vector3(-way.x, 0, -way.z))
					cmd.move = Vector2.UP
					for _i in range(60):
						_step(cmd)


func _place(feet: Vector3) -> void:
	_player.respawn(Transform3D(Basis.IDENTITY, feet), Player.Rig.CLIMBER)
	_history.clear()
	_still = 0
	_states.clear()
	_seen.clear()


func _step(cmd: PlayerCommand) -> void:
	var before := _player.global_position
	_speed = _player.velocity.length()
	_player.step(cmd, DELTA)
	_ticks += 1
	var climber := _player.wall_climber
	_states.append("was %s now %s m%d n%s peek%d u%.2f g%d mantle%d arm%d keys %s look %.2f,%.2f" % [_round(before), _round(_player.global_position), _player.mode, _round(_player.wall_n), climber._peek_side, climber._edge_u, climber._glide.size(), climber._mantle_path.size(), _player.arm_phase, cmd.move, cmd.yaw, cmd.pitch])
	if _states.size() > 12:
		_states.pop_front()
	_check(cmd, before)
	_count_stall(cmd, before)


func _check(cmd: PlayerCommand, before: Vector3) -> void:
	var at := _player.global_position
	var climber := _player.wall_climber
	if not at.is_finite() or not _player.velocity.is_finite() or not _player.wall_n.is_finite():
		_glitch("nan")
		return
	# A free fall may be faster than anything the arms do.
	var fastest := STEP_LIMIT
	if _player.mode == Player.Mode.AIR or _player.mode == Player.Mode.GROUND:
		fastest = maxf(STEP_LIMIT, maxf(_player.velocity.length(), _speed) * DELTA + 0.05)
	if at.distance_to(before) > fastest:
		_glitch("jump")
	# A hard landing sinks for one tick in ordinary air movement; anything longer, or on a wall, counts.
	_buried = _buried + 1 if _touches(at) else 0
	if _buried >= (2 if _player.mode == Player.Mode.AIR or _player.mode == Player.Mode.GROUND else 1):
		_glitch("inside")
	var on_wall := _player.mode == Player.Mode.WALL
	if on_wall and climber._glide.is_empty() and climber._mantle_path.is_empty() and climber._swing.is_empty() \
			and _player.arm_phase != Player.ArmPhase.PULL and _player.arm_phase != Player.ArmPhase.SETTLE:
		var near := _distance(at + Vector3.UP * STAND)
		var off := not _holds() if is_zero_approx(climber._peek_side) else near < 0.55 or near > Tuning.WALL_STANDOFF + 0.05
		# A face coming out in front of the body is eased back over a couple of ticks.
		_off = _off + 1 if off else 0
		if _off >= 3:
			_glitch("standoff")
	if (_player.arm_phase == Player.ArmPhase.BITE or _player.arm_phase == Player.ArmPhase.PULL) \
			and _distance(_player.arm_target) > 0.05:
		_glitch("armair")
	# Back and forth with the same keys and look.
	var keys := [cmd.move, cmd.yaw, cmd.pitch]
	var state := "p%s m%d n%s peek%d u%.2f a%.2f g%d" % [_round(at), _player.mode, _round(_player.wall_n), climber._peek_side, climber._edge_u, climber._edge_angle, climber._glide.size()]
	if OS.get_environment("SURFACE_TRACE") == "%s %s" % [_part, _note]:
		print("  ", state, " keys ", cmd.move)
	_history.append([at, _player.mode, _player.wall_n, keys])
	if _history.size() > 12:
		_history.pop_front()
	if _history.size() < 12 or cmd.jump_pressed or cmd.grab_pressed or _history[0][3] != keys:
		return
	var turns := 0
	var normals := 0
	var modes := 0
	for i in range(2, _history.size()):
		if _history[i][3] != keys or _history[i - 1][3] != keys or _history[i - 2][3] != keys:
			return
		var a: Vector3 = _history[i - 1][0] - _history[i - 2][0]
		var b: Vector3 = _history[i][0] - _history[i - 1][0]
		if a.length() > 0.01 and b.length() > 0.01 and a.normalized().dot(b.normalized()) < -0.5:
			turns += 1
		if _history[i][2].distance_to(_history[i - 2][2]) < 0.01 and _history[i][2].distance_to(_history[i - 1][2]) > 0.3:
			normals += 1
		if _history[i][1] == _history[i - 2][1] and _history[i][1] != _history[i - 1][1]:
			modes += 1
	if turns >= 3:
		_glitch("jitter")
	if normals >= 2:
		_glitch("nflip")
	if modes >= 2:
		_glitch("mflip")


# Held keys that move nothing for more than 0.15 s, sorted by what stands in the way.
func _count_stall(cmd: PlayerCommand, before: Vector3) -> void:
	if cmd.move.is_zero_approx() or _player.mode == Player.Mode.AIR or _player.global_position.distance_to(before) > 0.002:
		_still = 0
		return
	_still += 1
	if _still != 10:
		return
	var climber := _player.wall_climber
	var cause := "on foot"
	if _player.arm_phase != Player.ArmPhase.NONE:
		cause = "arms out"
	elif _player.mode == Player.Mode.WALL:
		var wish: Vector3 = climber._wall_motion(_player, cmd.move, _player.wall_n, Vector3.UP)
		if not is_zero_approx(climber._peek_side):
			cause = "leaning"
		elif wish.is_zero_approx():
			cause = "no way asked"
		elif wish.y < -0.5:
			cause = "down, on floor" if _player.test_move(_player.global_transform, Vector3.DOWN * Tuning.WALL_CLEARANCE) else "down, face ends"
		elif wish.y > 0.5:
			cause = "up, face ends"
		else:
			cause = "sideways" if absf(wish.y) < 0.2 else "diagonal"
	_stalls[cause] = _stalls.get(cause, 0) + 1
	if not OS.get_environment("SURFACE_WHY").is_empty() and cause == "sideways" and _stalls[cause] % 40 == 1:
		print("STALL %s %s at %s n %s move %s yaw %.2f" % [_part, _note, _round(_player.global_position), _round(_player.wall_n), cmd.move, cmd.yaw])


# The same test the climber makes: a face behind the middle or the feet, one standoff away.
func _holds() -> bool:
	var normal := _player.wall_n
	if normal.y < -0.99:
		var top := _player.global_position + Vector3.UP * STAND
		var above := _ray(top, top + Vector3.UP * (STAND * 2.0))
		return not above.is_empty() and absf((above["position"] as Vector3).y - _player.global_position.y \
			- Tuning.STAND_HEIGHT - (Tuning.WALL_STANDOFF - Tuning.BODY_RADIUS)) < 0.02
	var inward := -Vector3(normal.x, 0, normal.z).normalized()
	for height: float in [STAND, Tuning.BODY_RADIUS]:
		var from := _player.global_position + Vector3.UP * height
		var hit := _ray(from, from + inward * Tuning.WALL_TRACK_REACH)
		if not hit.is_empty() and (hit["normal"] as Vector3).dot(normal) > 0.97: # a lean off a tilted face reads flat
			if absf((from - (hit["position"] as Vector3)).dot(normal) - Tuning.WALL_STANDOFF) < 0.02:
				return true
	return false


# To the nearest level box.
func _distance(point: Vector3) -> float:
	var best := maxf(point.y, 0.0)
	for body in _bodies:
		var local := body.global_transform.affine_inverse() * point
		var half := _size(body) * 0.5
		best = minf(best, local.distance_to(local.clamp(-half, half)))
	return best


func _touches(feet: Vector3) -> bool:
	_shape_query.transform.origin = feet + Vector3.UP * STAND
	return not get_world_3d().direct_space_state.intersect_shape(_shape_query, 1).is_empty()


# Nowhere to put a body.
func _inside(feet: Vector3) -> bool:
	# Past the barriers is off the map.
	if absf(feet.x) > CyberLayout.BOUND - 0.4 or absf(feet.z) > CyberLayout.BOUND - 0.4:
		return true
	return _touches(feet)


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, Tuning.LEVEL_MASK))


# Each glitch counts once in a case.
func _glitch(what: String) -> void:
	if _seen.has(what):
		return
	_seen[what] = true
	if not _counts.has(_kind):
		_counts[_kind] = {}
	_counts[_kind][what] = _counts[_kind].get(what, 0) + 1
	var key := _kind + "/" + what
	if not _first.has(key):
		_first[key] = "%s %s; at %s mode %d n %s near %.2f peek %d" % [_part, _note, _round(_player.global_position), _player.mode, _round(_player.wall_n), _distance(_player.global_position + Vector3.UP * STAND), _player.wall_climber._peek_side]
		if not OS.get_environment("SURFACE_WHY").is_empty():
			_first[key] += "\n      " + "\n      ".join(_states)
			_shape_query.transform.origin = _player.global_position + Vector3.UP * STAND
			for found: Dictionary in get_world_3d().direct_space_state.intersect_shape(_shape_query, 4):
				_first[key] += "\n      touching " + String((found["collider"] as Node).name)


func _round(v: Vector3) -> Vector3:
	return v.snapped(Vector3.ONE * 0.01)


func _look(direction: Vector3) -> PlayerCommand:
	var cmd := PlayerCommand.new()
	var look := Basis.looking_at(direction.normalized()).get_euler()
	cmd.yaw = look.y
	cmd.pitch = look.x
	return cmd


func _report() -> void:
	var total := 0
	for kind: String in _cases:
		print("%-12s %6d cases  %s" % [kind, _cases[kind], _counts.get(kind, {})])
	print("Stalls: ", _stalls)
	for key: String in _first:
		print("  first ", key, ": ", _first[key])
	var shaking := 0
	for kind: String in _counts:
		for what: String in _counts[kind]:
			total += _counts[kind][what]
			# Walking down a ramp leaves the floor between steps; that is not the climber.
			if what in ["nan", "jitter", "nflip", "mflip", "stuck", "armair"] and not (kind == "Dock" and what == "mflip"):
				shaking += _counts[kind][what]
	var failed := shaking > SHAKING_ALLOWED or total > TOTAL_ALLOWED
	print("Surface checks: %d glitch(es), %d of them shaking or stuck (allowed %d and %d). %s. %d ticks in %.1f s."
		% [total, shaking, TOTAL_ALLOWED, SHAKING_ALLOWED, "FAILED" if failed else "Passed", _ticks, Time.get_ticks_msec() / 1000.0])
	get_tree().quit(1 if failed else 0)
