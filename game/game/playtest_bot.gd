extends RefCounted

const Player = preload("res://player/player.gd")
const PlayerCommand = preload("res://player/player_command.gd")
const Tuning = preload("res://core/tuning.gd")

var _tree: SceneTree
var _slot: int
var _practice: bool
var _spawn_pos: Vector3
var _initial_rig: int = -1
var _match_id: int = -1
var _current_rig: int = -1
var _life: int = -1
var _first_life: int = -1
var _first_remote: Vector3
var _saw_remote: bool
var _remote_moved: bool
var _moved: bool
var _damage: bool
var _hit: bool
var _elimination: bool
var _ended: bool
var _voted: bool
var _finished: bool
var _switch_requested: bool
var _time: float


func configure(slot: int, practice: bool, tree: SceneTree) -> void:
	_slot = slot
	_practice = practice
	_tree = tree


func tick(delta: float, state: Dictionary) -> void:
	if _finished:
		return
	_time += delta
	if _time > 35.0 or (_life >= 0 and state.practice != _practice):
		_fail("timed out or joined the wrong session type")
		return
	if _practice:
		if _hit and not _switch_requested:
			_switch_requested = true
			var event := InputEventKey.new()
			event.physical_keycode = KEY_F2 if _initial_rig == 0 else KEY_F1
			event.pressed = true
			Input.parse_input_event(event)
			var released := event.duplicate() as InputEventKey
			released.pressed = false
			Input.parse_input_event(released)
		elif _switch_requested and _life != _first_life and _current_rig == 1 - _initial_rig:
			if _moved:
				_pass("practice player spawned, moved, hit the target, and switched rig")
			else:
				_fail("practice rig switched without observing player movement")
		return
	if state.phase == "ended" and not _voted:
		_ended = state.winner in [0, 1]
		_voted = true
		Net.vote_rematch()
	if _voted and state.match_id > _match_id and state.phase == "playing":
		if (_life != _first_life and _current_rig == 1 - _initial_rig and _remote_moved
				and _moved and _damage and _hit and _elimination and _ended):
			_pass("duel bot %d saw spawn, movement relay, damage, elimination, match end, and swapped rig" % _slot)
		else:
			_fail("rematch arrived without all duel checkpoints")


func on_spawn(player: Player, life_id: int) -> void:
	if _initial_rig == -1 or (_match_id == 0 and Net.match_state.match_id > 0):
		_initial_rig = player.rig
		_first_life = life_id
		_match_id = Net.match_state.match_id
	_spawn_pos = player.global_position
	_current_rig = player.rig
	_life = life_id


func on_remote(pos: Vector3) -> void:
	if not _saw_remote:
		_saw_remote = true
		_first_remote = pos
	_remote_moved = _remote_moved or pos.distance_to(_first_remote) > 0.5


func on_damage() -> void:
	_damage = true


func on_hit(victim: int) -> void:
	_hit = _hit or victim == (2 if _practice else 1 - _slot)


func on_elimination() -> void:
	_elimination = true


func drive(cmd: PlayerCommand, player: Player, opponent: Player, target: StaticBody3D) -> void:
	if _finished:
		return
	_moved = _moved or player.global_position.distance_to(_spawn_pos) > 0.8
	var goal_x := 3.2 if _practice else 6.0
	var offset := goal_x - player.global_position.x
	var movement := Vector3.RIGHT * clampf(offset * 8.0, -1.0, 1.0)
	var aim := movement
	var victim: CollisionObject3D = target if _practice else opponent
	if is_instance_valid(victim):
		var origin := player.get_eye_position()
		aim = origin.direction_to(victim.global_position + Vector3.UP * 0.9)
		var at_goal := absf(offset) < 0.23 and (_practice or player.is_on_floor())
		var allowed := (not _hit) if _practice or _slot == 1 else _damage
		if at_goal and allowed:
			var ray := PhysicsRayQueryParameters3D.create(origin, origin + aim * Tuning.SHOT_RANGE,
				Tuning.SHOT_MASK, [player.get_rid()])
			var result := player.get_world_3d().direct_space_state.intersect_ray(ray)
			cmd.fire = result.get("collider") == victim
			if _practice and not cmd.fire and player.is_on_floor():
				cmd.jump_pressed = true
		if player.carbine.ammo <= 0:
			cmd.reload_pressed = true
	if not aim.is_zero_approx():
		cmd.yaw = atan2(-aim.x, -aim.z)
		cmd.pitch = asin(clampf(aim.y, -1.0, 1.0))
	# A climber that walks off a roof grabs the wall, so jump to reach the street.
	if not _practice and player.rig == Player.Rig.CLIMBER and player.is_on_floor() and player.global_position.y > 3.0 and offset < 2.6:
		cmd.jump_pressed = true
	var relative := movement.rotated(Vector3.UP, -cmd.yaw)
	cmd.move = Vector2(relative.x, relative.z)


func _pass(message: String) -> void:
	_finished = true
	print("PASS " + message)
	# Let the other client consume the same rematch transition before disconnecting.
	_tree.create_timer(0.45).timeout.connect(_tree.quit.bind(0))


func _fail(reason: String) -> void:
	_finished = true
	print("FAIL bot %d: %s (life=%d rig=%d moved=%s remote=%s damage=%s hit=%s elimination=%s end=%s)" %
		[_slot, reason, _life, _current_rig, _moved, _remote_moved, _damage, _hit, _elimination, _ended])
	_tree.quit(1)
