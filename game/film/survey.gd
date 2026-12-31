extends Node3D
## Climbs every wall face of a map with the real climber and lists what goes wrong. No bot, no drawing.
## godot --headless --path game res://film/survey.tscn -- --film-map=<name>

const Player = preload("res://player/player.gd")
const PlayerCommand = preload("res://player/player_command.gd")
const PLAYER := preload("res://player/player.tscn")
const ARENA := preload("res://arena/arena.tscn")
const Tuning = preload("res://core/tuning.gd")
const Maps = preload("res://arena/maps/maps.gd")
const DELTA := 1.0 / 60.0
const SPACING := 2.0 # between starting places along a face

var map := Maps.DEFAULT
var _layout: Script
var _player: Player
var _frames := 0
var _found: Dictionary = {} # "kind|lot|part|face" -> [count, first position]
var _tries := 0
var _outcomes := {}
var _faces := {} # "lot part face" -> [heights with somewhere to transfer to, heights without]
var dashes := [0, 0] # tried, went nowhere


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--film-map="):
			map = Maps.id(arg.get_slice("=", 1))
	_layout = Maps.layout(map)
	var arena := ARENA.instantiate()
	arena.set("layout", _layout)
	add_child(arena)
	_player = PLAYER.instantiate() as Player
	_player.is_local = true
	add_child(_player)


func _physics_process(_delta: float) -> void:
	_frames += 1
	if _frames != 3:
		return
	var level := get_child(0).get_node("Level")
	for body in level.get_children():
		if body is StaticBody3D and (body as StaticBody3D).collision_layer == Tuning.CLIMBABLE_LAYER and body.name != "Ground":
			for child in body.get_children():
				if child is CollisionShape3D and (child as CollisionShape3D).shape is BoxShape3D:
					_box(body, child)
	_report()
	get_tree().quit()


func _box(body: Node3D, shape: CollisionShape3D) -> void:
	var half: Vector3 = (shape.shape as BoxShape3D).size * 0.5
	var frame := shape.global_transform
	for side: Array in [[frame.basis.x, half.x, frame.basis.z, half.z], [-frame.basis.x, half.x, frame.basis.z, half.z],
			[frame.basis.z, half.z, frame.basis.x, half.x], [-frame.basis.z, half.z, frame.basis.x, half.x]]:
		var normal: Vector3 = (side[0] as Vector3).normalized()
		if absf(normal.y) > Tuning.WALL_MAX_NORMAL_Y or half.y < 0.6:
			continue
		var across: Vector3 = (side[2] as Vector3).normalized()
		var width: float = side[3]
		var middle := frame.origin + normal * float(side[1])
		var count := maxi(1, int(width * 2.0 / SPACING))
		for i in count:
			var at := middle + across * (-width + width * 2.0 * (i + 0.5) / count)
			var low := at.y - half.y
			var top := at.y + half.y
			_climb(body, normal, Vector3(at.x, maxf(low, 0.0) + 0.05, at.z), top)
			_sideways(body, normal, Vector3(at.x, maxf(low, 0.0) + 0.05, at.z), top)
			# Where a transfer could go from here, every 3 m up the face.
			var height := maxf(low, 0.0) + 1.0
			while height < top:
				_reachable(body, normal, Vector3(at.x, height, at.z) + normal * Tuning.WALL_STANDOFF)
				height += 3.0


func _key(body: Node3D, normal: Vector3) -> String:
	var facing := "%s%s" % ["south" if normal.z > 0.5 else ("north" if normal.z < -0.5 else ""),
		"east" if normal.x > 0.5 else ("west" if normal.x < -0.5 else "")]
	return "%s %s %s face" % [_lot(body.global_position), body.name, facing]


func _lot(at: Vector3) -> String:
	var best := ""
	var near := INF
	for r in range(1, _layout.ROW_NAMES.size() + 1):
		for c in range(1, _layout.COLUMNS + 1):
			var center: Vector3 = _layout.cell_center(Vector2i(c, r))
			var distance := Vector2(at.x - center.x, at.z - center.z).length()
			if distance < near:
				near = distance
				best = _layout.ROW_NAMES[r - 1] + str(c)
	return best


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	return get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(from, to, Tuning.LEVEL_MASK))


func _fits(feet: Vector3) -> bool:
	var capsule := CapsuleShape3D.new()
	capsule.radius = Tuning.BODY_RADIUS
	capsule.height = Tuning.STAND_HEIGHT
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.transform = Transform3D(Basis.IDENTITY, feet + Vector3.UP * (Tuning.STAND_HEIGHT * 0.5 + 0.02))
	query.collision_mask = Tuning.LEVEL_MASK
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _backed(feet: Vector3, normal: Vector3) -> bool:
	for height: float in [Tuning.STAND_HEIGHT * 0.5, Tuning.BODY_RADIUS]:
		var from := feet + Vector3.UP * height
		if not _ray(from, from - normal * (Tuning.WALL_TRACK_REACH + 0.05)).is_empty():
			return true
	return false


func _note(kind: String, where: String, at: Vector3) -> void:
	var key := "%s | %s" % [kind, where]
	if not _found.has(key):
		_found[key] = [0, at]
	_found[key][0] += 1


func _step(move: Vector2, yaw: float, grab := false) -> void:
	var cmd := PlayerCommand.new()
	cmd.yaw = yaw
	cmd.move = move
	cmd.grab_pressed = grab
	_player.step(cmd, DELTA)


# Stand against the face, take hold and hold forward until over the top or stopped.
func _climb(body: Node3D, normal: Vector3, base: Vector3, top: float) -> void:
	var out := Vector3(normal.x, 0.0, normal.z).normalized()
	var feet := base + out * 0.8
	if not _fits(feet):
		return
	# Something else in front of this face: that one is surveyed on its own.
	var chest := feet + Vector3.UP * 0.9
	var seen := _ray(chest, chest - out * 1.2)
	if seen.is_empty() or seen["collider"] != body:
		return
	_tries += 1
	var where := _key(body, normal)
	var yaw := atan2(out.x, out.z)
	_player.respawn(Transform3D(Basis(Vector3.UP, yaw), feet), Player.Rig.CLIMBER)
	_step(Vector2.ZERO, yaw)
	_step(Vector2.ZERO, yaw, true)
	var held := false
	for tick in 60:
		if _player.mode == Player.Mode.WALL:
			held = true
			break
		_step(Vector2.ZERO, yaw)
	if not held:
		_outcome("no grab")
		_note("cannot grab", where, feet)
		return
	var best := _player.global_position.y
	var since := 0
	var floating := 0
	for tick in 480:
		_step(Vector2(0.0, -1.0), yaw)
		var at := _player.global_position
		if absf(at.x) > _layout.BOUND or absf(at.z) > _layout.BOUND or at.y < -0.5:
			_outcome("left the arena")
			_note("leaves the arena", where, at)
			return
		if _player.mode == Player.Mode.GROUND:
			if at.y > base.y + 0.5:
				_outcome("over the top")
			else:
				_outcome("back on the ground")
				_note("falls off while climbing", where, at)
			return
		if _player.mode == Player.Mode.AIR:
			since += 1
			if since > 45:
				_outcome("fell")
				_note("falls off while climbing", where, at)
				return
			continue
		floating = floating + 1 if not _backed(at, _player.wall_n) else 0
		if floating == 20:
			_note("hangs with no wall behind", where, at)
		if at.y > best + 0.05:
			best = at.y
			since = 0
		else:
			since += 1
		if since > 60:
			var short := top - at.y
			_outcome("stopped")
			_note("stops under the top, %s" % ("at the ceiling" if at.y > _layout.CEILING - 3.0 else
				("%d m short" % ceili(short) if short > 0.0 else "at the lip")), where, at)
			return
	_outcome("still climbing after 8 s")
	_note("never gets over (8 s)", where, _player.global_position)


func _outcome(what: String) -> void:
	_outcomes[what] = int(_outcomes.get(what, 0)) + 1


# Any other climbable wall within a transfer of a body hanging here, looking away from its own.
func _reachable(body: Node3D, normal: Vector3, feet: Vector3) -> void:
	if not _fits(feet) or not _backed(feet, normal):
		return
	var eye := feet + Vector3.UP * 1.62
	var out := atan2(normal.x, normal.z)
	var found := false
	for turn in range(-8, 9):
		for pitch in range(-2, 5):
			var way := Vector3(0, 0, 1).rotated(Vector3.RIGHT, -pitch * 0.26).rotated(Vector3.UP, out + turn * 0.18)
			var hit := _ray(eye, eye + way * Tuning.TRANSFER_REACH)
			if hit.is_empty() or hit["collider"] == body:
				continue
			var other := hit["collider"] as CollisionObject3D
			if other.collision_layer == Tuning.CLIMBABLE_LAYER and absf((hit["normal"] as Vector3).y) <= Tuning.WALL_MAX_NORMAL_Y:
				found = true
				break
		if found:
			break
	var key := _key(body, normal)
	if not _faces.has(key):
		_faces[key] = [[], [], feet]
	_faces[key][0 if found else 1].append(snappedf(feet.y, 0.5))


func _report() -> void:
	print("survey %s: %d climbs %s" % [map, _tries, _outcomes])
	print("side dashes %d, under 1 m %d" % dashes)
	var keys := _found.keys()
	keys.sort()
	for key: String in keys:
		print("  %s  x%d  first at %s" % [key, _found[key][0], (_found[key][1] as Vector3).snapped(Vector3.ONE * 0.1)])
	print("faces with a height where no wall is within %d m (heights of the feet):" % int(Tuning.TRANSFER_REACH))
	keys = _faces.keys()
	keys.sort()
	for key: String in keys:
		var without: Array = _faces[key][1]
		if without.is_empty():
			continue
		var heights := {}
		for height: float in without:
			heights[height] = int(heights.get(height, 0)) + 1
		var list := heights.keys()
		list.sort()
		print("  %s: %s%s  near %s" % [key, list, "  (no height has one)" if (_faces[key][0] as Array).is_empty() else "",
			(_faces[key][2] as Vector3).snapped(Vector3.ONE * 0.1)])


# Partway up: a dash to each side, and a lean past the face's end that is then let go.
func _sideways(body: Node3D, normal: Vector3, base: Vector3, top: float) -> void:
	if top - base.y < 3.0:
		return
	var out := Vector3(normal.x, 0.0, normal.z).normalized()
	var feet := Vector3(base.x, base.y + minf(2.0, top - base.y - 2.0), base.z) + out * 0.8
	var chest := feet + Vector3.UP * 0.9
	if not _fits(feet) or _ray(chest, chest - out * 1.2).get("collider") != body:
		return
	var where := _key(body, normal)
	var yaw := atan2(out.x, out.z)
	for way: float in [-1.0, 1.0]:
		if not _grip(feet, yaw):
			return
		var from := _player.global_position
		var cmd := PlayerCommand.new()
		cmd.yaw = yaw
		cmd.move = Vector2(way, 0.0)
		cmd.jump_pressed = true
		_player.step(cmd, DELTA)
		for tick in 45:
			_step(Vector2.ZERO, yaw)
		dashes[0] += 1
		if _player.global_position.distance_to(from) < 1.0:
			dashes[1] += 1
			_note("side dash goes under 1 m", where, from)

		if not _grip(feet, yaw):
			return
		for tick in 90:
			_step(Vector2(way, 0.0), yaw)
		for tick in 60:
			_step(Vector2.ZERO, yaw)
		if _player.mode == Player.Mode.WALL and not _backed(_player.global_position, _player.wall_n):
			_note("still hangs with no wall behind, keys released", where, _player.global_position)
		elif _player.mode != Player.Mode.WALL and _player.global_position.y < from.y - 0.5:
			_note("drops off going sideways", where, _player.global_position)


func _grip(feet: Vector3, yaw: float) -> bool:
	_player.respawn(Transform3D(Basis(Vector3.UP, yaw), feet), Player.Rig.CLIMBER)
	_step(Vector2.ZERO, yaw)
	_step(Vector2.ZERO, yaw, true)
	for tick in 60:
		if _player.mode == Player.Mode.WALL:
			return true
		_step(Vector2.ZERO, yaw)
	return false
