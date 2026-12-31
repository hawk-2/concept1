extends Node3D

signal message(peer: int, event: String, args: Array)
signal state_relay(peer: int, slot: int, match_id: int, life_id: int, state: Dictionary)

const Duel = preload("res://match/duel.gd")
const Maps = preload("res://arena/maps/maps.gd")
const Tuning = preload("res://core/tuning.gd")
const ClawHits = preload("res://combat/claw_hits.gd")
const ARENA := "res://arena/arena.tscn"
const SPAWNS := [Vector3(0, 6, 12), Vector3(0, 6, -12), Vector3(12, 9, 12)]
# With --near-spawns, which session.gd drops unless the server is bound to loopback, both players start
# in one street in sight of each other, so a scripted duel needs no route across the city.
const NEAR_SPAWNS := [Vector3(-6, 0, 30), Vector3(6, 0, 30)]
# A climber falling from the ceiling reaches about 44 m/s before landing.
const MAX_SPEED := 54.0
const MOVEMENT_SLACK := 6.0
# A body refused for this long is taken where it says it is, if it could have flown there.
const RESYNC_AFTER := 0.5
# A shot is judged against the other body where its shooter saw it, at most this long ago.
const MAX_REWIND_MS := 300
const HISTORY_MS := 600
# A shooter's states come every 33 ms. A longer quiet and then three in one frame means the line stalled;
# a shooter who merely paused resumes at the usual pace.
const STATE_GAP := 1.0 / 30.0
const STALL_AFTER := 0.1

# A climber's claw state: phase + sides * 8 + long * 32 + serial * 64 (wall_climber.gd).
const CLAW_BROKEN := 5
# After a break its owner needs a moment to hear of it. From then until the lock ends the body may gain on the
# spot the claw held only this fast, with this much to spare; a reel that goes on is refused like any wrong place.
const CLAW_GRACE := 0.35
const CLAW_CHASE_SPEED := 20.0
const CLAW_CHASE_SLACK := 2.0

enum Action { FIRE, RELOAD, VOTE, RIG, EQUIP }

var rules := Duel.new()
var players: Array[int] = [0, 0]
var rejected_shots: Dictionary[StringName, int] = {}
var _arena: Node3D
var _near_spawns := false
var _arena_bound: float = 30.0
var _arena_ceiling: float = 30.0
var _puppets: Dictionary[int, StaticBody3D] = {}
var _states: Dictionary[int, Dictionary] = {}
var _moves_at: Array[float] = [0.0, 0.0]
var _move_credit: Array[float] = [MOVEMENT_SLACK, MOVEMENT_SLACK]
var _state_seq: Array[int] = [-1, -1]
var _shot_seq: Array[Dictionary] = [{}, {}]
var _refused_at: Array[float] = [-1.0, -1.0] # since when its states have been refused
var _quiet: Array[float] = [0.0, 0.0] # the quiet before the states of this frame
var _quiet_frame: Array[int] = [-1, -1]
var _bunched: Array[int] = [0, 0]
var _history: Array[Array] = [[], []] # per player: [ms, pos, crouch, yaw, claw, claw tip], oldest first
var _claw_serial: Array[int] = [-1, -1] # the reach whose damage is being counted, -1 none
var _claw_damage: Array[int] = [0, 0]
var _claw_broken: Array[int] = [-1, -1] # the reach last broken
var _claw_broke_at: Array[float] = [-10.0, -10.0]
var _claw_anchor: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _claw_credit: Array[float] = [0.0, 0.0]
var _pending: Array[Array] = []
var _swings: Array[Array] = [] # heavy knife swings still winding up
var _now: float = 0.0


func configure(args: Dictionary) -> void:
	rules.configure(args)
	_near_spawns = args.has("near-spawns")
	rules.changed.connect(func(state: Dictionary) -> void: _broadcast("match", [state]))
	rules.spawned.connect(_spawn)
	rules.health_changed.connect(func(slot: int, hp: int) -> void:
		_broadcast("health", [slot, hp]))
	rules.eliminated.connect(func(victim: int, killer: int) -> void:
		_remove_puppet(victim)
		_broadcast("eliminated", [victim, killer]))
	rules.ammo_changed.connect(_report_ammo)


func _report_ammo(slot: int, ammo: int, weapon: int) -> void:
	if players[slot] != 0:
		message.emit(players[slot], "ammo", [ammo, weapon, _shot_seq[slot].get(weapon, 0)])


func _ready() -> void:
	if ResourceLoader.exists(ARENA):
		var scene := load(ARENA) as PackedScene
		if scene != null:
			var instance := scene.instantiate()
			if instance is Node3D and instance.has_method("get_spawn_transform") and instance.has_method("get_target_transform"):
				_arena = instance
				_arena.set("layout", Maps.layout(rules.state.map))
				var active_layout := _arena.get("layout") as Script
				_arena_bound = active_layout.BOUND
				_arena_ceiling = active_layout.CEILING
				add_child(_arena)
			else:
				instance.free()
	if _arena == null:
		var floor_body := StaticBody3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(_arena_bound * 2.0, 1.0, _arena_bound * 2.0)
		var collision := CollisionShape3D.new()
		collision.shape = shape
		floor_body.add_child(collision)
		floor_body.position.y = -0.5
		add_child(floor_body)


func admit(peer: int, announce := true, primary := -1) -> bool:
	var slot := players.find(0)
	if slot == -1 or (rules.state.practice and slot != 0):
		message.emit(peer, "refused", ["Room full"])
		return false
	players[slot] = peer
	if announce:
		message.emit(peer, "joined", [slot, rules.state.map])
	rules.add_player(slot, primary)
	return true


func set_primary(peer: int, primary: int) -> void:
	var slot := players.find(peer)
	if slot != -1:
		rules.choose_primary(slot, primary)


func drop(peer: int) -> void:
	var slot := players.find(peer)
	if slot == -1:
		return
	players[slot] = 0
	_remove_puppet(slot)
	_remove_puppet(Duel.TARGET_SLOT)
	_broadcast("notice", ["Opponent disconnected. Waiting for another player."])
	rules.remove_player(slot)


func _broadcast(event: String, args: Array) -> void:
	for peer in players:
		if peer != 0:
			message.emit(peer, event, args)


func _spawn(slot: int, rig: int, life_id: int) -> void:
	var xform := Transform3D(Basis.IDENTITY, SPAWNS[slot])
	if slot == 1:
		xform.basis = Basis(Vector3.UP, PI)
	if _arena != null:
		if slot == Duel.TARGET_SLOT:
			xform = _arena.call("get_target_transform")
		elif _near_spawns:
			xform = Transform3D(Basis.looking_at(Vector3.RIGHT if slot == 0 else Vector3.LEFT), NEAR_SPAWNS[slot])
		else:
			xform = _arena.call("get_spawn_transform", slot)
	var body: StaticBody3D
	if _puppets.has(slot):
		body = _puppets[slot]
	else:
		body = StaticBody3D.new()
		body.collision_layer = Tuning.PLAYER_LAYER
		body.collision_mask = Tuning.LEVEL_MASK
		var capsule := CapsuleShape3D.new()
		capsule.radius = Tuning.HIT_RADIUS
		capsule.height = Tuning.STAND_HEIGHT + Tuning.HIT_PADDING * 2.0
		var collision := CollisionShape3D.new()
		collision.shape = capsule
		collision.position.y = Tuning.STAND_HEIGHT * 0.5
		body.add_child(collision)
		_puppets[slot] = body
		add_child(body)
	body.global_transform = xform
	_set_crouch(body, false)
	var weapon := rules.lives[slot].held
	_states[slot] = {
		"pos": xform.origin, "vel": Vector3.ZERO, "yaw": xform.basis.get_euler().y,
		"pitch": 0.0, "mode": 0, "flags": 0, "wall_n": Vector3.ZERO,
		"arm_at": Vector3.ZERO, "arm": 0, "weapon": maxi(Tuning.Weapon.RIFLE, weapon),
	}
	if slot != Duel.TARGET_SLOT:
		_moves_at[slot] = _now
		_move_credit[slot] = MOVEMENT_SLACK
		_state_seq[slot] = -1
		_shot_seq[slot].clear()
		_refused_at[slot] = -1.0
		_history[slot] = [[Time.get_ticks_msec(), xform.origin, false, _states[slot].yaw, 0, Vector3.ZERO]]
		_claw_serial[slot] = -1
		_claw_broken[slot] = -1
		_claw_broke_at[slot] = -10.0
		var args := [slot, xform, rig, life_id]
		if weapon in Duel.PRIMARIES:
			args.append(weapon)
		_broadcast("spawn", args)


func _remove_puppet(slot: int) -> void:
	if _puppets.has(slot):
		var body := _puppets[slot]
		body.collision_layer = 0
		body.queue_free()
		_puppets.erase(slot)
		_states.erase(slot)


func _set_crouch(body: StaticBody3D, crouch: bool) -> void:
	var collision := body.get_child(0) as CollisionShape3D
	var height := Tuning.CROUCH_HEIGHT if crouch else Tuning.STAND_HEIGHT
	var capsule := collision.shape as CapsuleShape3D
	if capsule.height != height + Tuning.HIT_PADDING * 2.0:
		capsule.height = height + Tuning.HIT_PADDING * 2.0
		collision.position.y = height * 0.5


func receive_state(peer: int, match_id: int, life_id: int, seq: int, state: Dictionary) -> void:
	var slot := players.find(peer)
	if rules.state.phase != "playing" or not rules.accepts_life(slot, match_id, life_id):
		return
	if seq <= _state_seq[slot] or not _valid_state(state):
		return
	var pos: Vector3 = state.pos
	var last: Vector3 = _states[slot].pos
	var silence := _now - _moves_at[slot]
	_watch_for_stall(slot, silence)
	var credit := minf(MOVEMENT_SLACK, _move_credit[slot] + MAX_SPEED * silence)
	var distance := last.distance_to(pos)
	if distance > credit:
		# One stall must not leave this copy behind for good, refusing every shot from then on.
		if _refused_at[slot] < 0.0:
			_refused_at[slot] = _now
		if _now - _refused_at[slot] < RESYNC_AFTER or distance > MOVEMENT_SLACK + MAX_SPEED * silence:
			return
		credit = distance
	if not _claw_let_go(slot, last, pos, silence):
		return
	_refused_at[slot] = -1.0
	_moves_at[slot] = _now
	_move_credit[slot] = credit - distance
	_state_seq[slot] = seq
	var clean := {
		"pos": pos, "vel": state.vel, "yaw": wrapf(state.yaw, -PI, PI),
		"pitch": clampf(state.pitch, -PI / 2.0, PI / 2.0), "mode": state.mode,
		"flags": state.flags, "wall_n": (state.wall_n as Vector3).limit_length(),
		# The climb is predicted. The weapon comes from the ordered equip actions.
		"arm_at": _point(state.get("arm_at")), "arm": _small(state.get("arm"), 65535),
		"weapon": maxi(Tuning.Weapon.RIFLE, rules.lives[slot].held),
	}
	# The shooter sends this stamp back with a shot, to say which moment it was looking at.
	var now := Time.get_ticks_msec()
	clean["t"] = now
	_read_claw(slot, state, clean)
	_states[slot] = clean
	var history := _history[slot]
	history.append([now, pos, (int(clean.flags) & 1) != 0, clean.yaw, clean.get("claw", 0), clean.get("claw_at", Vector3.ZERO)])
	while history[0][0] < now - HISTORY_MS:
		history.pop_front()
	var body := _puppets[slot]
	body.global_position = pos
	_set_crouch(body, (int(clean.flags) & 1) != 0)
	var other := players[1 - slot]
	if other != 0:
		state_relay.emit(other, slot, match_id, life_id, clean)


func _watch_for_stall(slot: int, silence: float) -> void:
	var frame := Engine.get_process_frames()
	if silence > STALL_AFTER and _state_seq[slot] >= 0:
		_quiet[slot] = silence
		_quiet_frame[slot] = frame
		_bunched[slot] = 1
	elif frame == _quiet_frame[slot]:
		_bunched[slot] += 1
		if _bunched[slot] == 3:
			rules.stalled(slot, _quiet[slot] - STATE_GAP)
# A claw that is away from the body, checked and copied into the state the others get.
func _read_claw(slot: int, state: Dictionary, clean: Dictionary) -> void:
	var claw := _small(state.get("claw"), 16383)
	var phase := claw & 7
	if rules.state.rigs[slot] != 1 or phase == 0 or phase > CLAW_BROKEN or (claw >> 3) & 3 == 0:
		_claw_serial[slot] = -1
		return
	var serial := claw >> 6
	if serial != _claw_serial[slot]:
		_claw_serial[slot] = serial
		_claw_damage[slot] = 0
	if serial == _claw_broken[slot] or _claw_locked(slot):
		# That reach is over, whatever its owner says, and no other may begin yet.
		if _now - _claw_broke_at[slot] > Tuning.CLAW_BROKEN_TIME:
			return
		claw = claw & ~7 | CLAW_BROKEN
	var root := ClawHits.shoulder(clean.pos, clean.yaw, (int(clean.flags) & 1) != 0, 0)
	clean["claw"] = claw
	# A tip may lie a little under a floor or over the ceiling: only its distance is checked.
	var tip: Variant = state.get("claw_at")
	clean["claw_at"] = root + ((tip as Vector3) - root).limit_length(Tuning.LONG_REACH + 5.0) \
		if tip is Vector3 and tip.is_finite() else root
	clean["claw_ms"] = _small(state.get("claw_ms"), 60000)


func _claw_locked(slot: int) -> bool:
	return _now - _claw_broke_at[slot] < Tuning.CLAW_LOCK


# False for a body still being pulled along by a reach that was broken.
func _claw_let_go(slot: int, last: Vector3, pos: Vector3, silence: float) -> bool:
	if not _claw_locked(slot) or _now - _claw_broke_at[slot] < CLAW_GRACE:
		return true
	var moved := pos - last
	moved.y = maxf(moved.y, 0.0) # falling is free
	var gained := maxf(0.0, moved.dot(last.direction_to(_claw_anchor[slot])))
	var credit := minf(CLAW_CHASE_SLACK, _claw_credit[slot] + CLAW_CHASE_SPEED * silence)
	if gained > credit:
		return false
	_claw_credit[slot] = credit - gained
	return true


# Where the segment enters the hit capsule of someone standing at feet, or INF.
static func _body_entry(feet: Vector3, height: float, origin: Vector3, end: Vector3) -> Vector3:
	var middle := feet + Vector3.UP * (height * 0.5)
	var half := Vector3.UP * maxf(0.0, height * 0.5 + Tuning.HIT_PADDING - Tuning.HIT_RADIUS)
	var near := Geometry3D.get_closest_points_between_segments(origin, end, middle - half, middle + half)
	var apart := near[0].distance_to(near[1])
	if apart > Tuning.HIT_RADIUS:
		return Vector3.INF
	var back := sqrt(Tuning.HIT_RADIUS * Tuning.HIT_RADIUS - apart * apart)
	return near[0].move_toward(origin, back)


func _point(value: Variant) -> Vector3:
	if value is Vector3 and _inside_arena(value):
		return value
	return Vector3.ZERO


func _inside_arena(at: Vector3) -> bool:
	return (at.is_finite() and absf(at.x) <= _arena_bound and absf(at.z) <= _arena_bound
		and at.y >= 0.0 and at.y <= _arena_ceiling)


static func _small(value: Variant, limit: int) -> int:
	return clampi(value, 0, limit) if value is int else 0


func _valid_state(s: Dictionary) -> bool:
	if not (s.get("pos") is Vector3 and s.get("vel") is Vector3 and s.get("wall_n") is Vector3):
		return false
	if not (s.get("yaw") is float and s.get("pitch") is float):
		return false
	if not (s.get("mode") is int and s.get("flags") is int):
		return false
	var pos: Vector3 = s.pos
	var vel: Vector3 = s.vel
	var wall: Vector3 = s.wall_n
	return (
		_inside_arena(pos) and vel.is_finite() and wall.is_finite()
		and is_finite(s.yaw) and is_finite(s.pitch)
		and vel.length_squared() <= MAX_SPEED * MAX_SPEED
		and s.mode >= 0 and s.mode <= 4 and s.flags >= 0 and s.flags <= 15
	)


func queue_action(peer: int, match_id: int, life_id: int, action: int, args: Array) -> void:
	if players.has(peer):
		_pending.append([peer, match_id, life_id, action, args, Time.get_ticks_msec()])


func _physics_process(delta: float) -> void:
	_now += delta
	rules.tick(delta)
	while not _swings.is_empty() and _now >= _swings[0][0]:
		_land(_swings.pop_front())


# Actions are judged in the frame that received them, not at the next physics tick.
func _process(_delta: float) -> void:
	if _pending.is_empty():
		return
	var pending := _pending
	_pending = []
	for item in pending:
		_apply_action(item[0], item[1], item[2], item[3], item[4], item[5])


func _apply_action(peer: int, match_id: int, life_id: int, action: int, args: Array, arrived: int) -> void:
	var slot := players.find(peer)
	if slot == -1:
		return
	if action == Action.VOTE:
		rules.vote(slot, match_id, life_id)
		return
	if not rules.accepts_life(slot, match_id, life_id):
		if action == Action.FIRE:
			_count_rejection(&"life")
		return
	match action:
		Action.FIRE:
			if (args.size() != 5 or not args[0] is Vector3 or not args[1] is Vector3
					or not args[2] is int or not args[4] is int):
				_count_rejection(&"malformed")
				return
			var weapon: int = args[2]
			if not Tuning.WEAPONS.has(weapon):
				_count_rejection(&"weapon")
				return
			if Tuning.WEAPONS[weapon].magazine > 0:
				var seq: int = args[4]
				if seq != int(_shot_seq[slot].get(weapon, 0)) + 1:
					_count_rejection(&"sequence")
					_report_ammo(slot, rules.lives[slot].ammo[weapon], weapon)
					return
				_shot_seq[slot][weapon] = seq
			_fire(slot, args[0], args[1], weapon, _lag(args, arrived))
		Action.RELOAD:
			if args.size() == 1 and args[0] is int:
				rules.reload(slot, args[0])
		Action.RIG:
			if args.size() == 1 and args[0] is int:
				rules.choose_rig(slot, args[0])
		Action.EQUIP:
			if args.size() == 1 and args[0] is int and rules.equip(slot, args[0]):
				_states[slot].weapon = args[0]


# How far back the shooter's picture of the other player was when the shot arrived.
# A stamp that is missing or from the future earns nothing.
static func _lag(args: Array, arrived: int) -> int:
	if args.size() < 4 or not args[3] is int or args[3] <= 0 or args[3] > arrived:
		return 0
	return mini(arrived - args[3], MAX_REWIND_MS)


func _fire(slot: int, origin: Vector3, direction: Vector3, weapon: int = Tuning.Weapon.RIFLE, lag: int = 0) -> void:
	var state := _states[slot]
	var feet: Vector3 = state.pos
	var eye_height := Tuning.CROUCH_EYE if (int(state.flags) & 1) != 0 else Tuning.STAND_EYE
	var eye := feet + Vector3.UP * eye_height
	var length := direction.length()
	var valid := (origin.is_finite() and direction.is_finite() and length >= 0.5
		and length <= 2.0 and eye.distance_squared_to(origin) <= 4.0)
	if not valid:
		_reject_fire(slot, weapon, &"origin")
		return
	var result := rules.fire(slot, weapon)
	if result != Duel.Shot.ACCEPTED:
		_reject_fire(slot, weapon, StringName(str(Duel.Shot.find_key(result)).to_lower()))
		return

	if weapon == Tuning.Weapon.KNIFE_HEAVY:
		# One delay for all, so the list stays in order of landing.
		_swings.append([_now + Tuning.KNIFE_HEAVY_HIT_DELAY, slot, rules.state.match_id,
			rules.lives[slot].id, rules.lives[slot].equip_revision, origin, direction, feet, lag])
		var opponent := players[1 - slot]
		if opponent != 0:
			message.emit(opponent, "heavy_swing", [slot])
		return
	_strike(slot, origin, direction, weapon, lag)


# A swing keeps its starting aim and follows the body until holstered or killed.
func _land(swing: Array) -> void:
	var slot: int = swing[1]
	if (rules.state.phase != "playing" or not rules.accepts_life(slot, swing[2], swing[3])
			or rules.lives[slot].equip_revision != swing[4]):
		return
	var moved: Vector3 = (_states[slot].pos as Vector3) - (swing[7] as Vector3)
	_strike(slot, (swing[5] as Vector3) + moved, swing[6], Tuning.Weapon.KNIFE_HEAVY, swing[8])


func _count_rejection(reason: StringName) -> void:
	rejected_shots[reason] = rejected_shots.get(reason, 0) + 1


func _reject_fire(slot: int, weapon: int, reason: StringName) -> void:
	_count_rejection(reason)
	if Tuning.WEAPONS[weapon].magazine > 0:
		_report_ammo(slot, rules.lives[slot].ammo[weapon], weapon)


# Where a player stood at that moment: [pos, crouch, yaw, claw, claw tip].
func _past(slot: int, at: int) -> Array:
	var history := _history[slot]
	var i := history.size() - 1
	while i > 0 and history[i][0] > at:
		i -= 1
	var from: Array = history[i]
	if i == history.size() - 1 or at <= from[0]:
		return from.slice(1)
	var to: Array = history[i + 1]
	var share := float(at - from[0]) / float(to[0] - from[0])
	# One reach moves on between two states; a claw that is only coming out, or is home again, stays as it was.
	var same: bool = int(from[4]) & 7 != 0 and int(to[4]) & 7 != 0 and int(from[4]) >> 6 == int(to[4]) >> 6
	return [(from[1] as Vector3).lerp(to[1], share), to[2], lerp_angle(from[3], to[3], share), from[4],
		(from[5] as Vector3).lerp(to[5], share) if same else from[5]]


func _strike(slot: int, origin: Vector3, direction: Vector3, weapon: int, lag: int = 0) -> void:
	var reach: float = Tuning.WEAPONS[weapon].range
	var aim := direction.normalized()
	var far := origin + aim * reach
	var query := PhysicsRayQueryParameters3D.create(origin, far, Tuning.LEVEL_MASK)
	query.hit_from_inside = true
	var collision := get_world_3d().direct_space_state.intersect_ray(query)
	var end: Vector3 = far if collision.is_empty() else collision.position
	# The bodies are tested by sum, not by physics, so they can be put where the shooter saw them.
	var victim: int = -1
	var feet := Vector3.ZERO
	var height := Tuning.STAND_HEIGHT
	var yaw := 0.0
	var claw := 0 # of the reach struck, when a claw is in front of every body
	for candidate: int in _puppets:
		if candidate == slot:
			continue
		var at: Vector3 = _puppets[candidate].global_position
		var capsule := (_puppets[candidate].get_child(0) as CollisionShape3D).shape as CapsuleShape3D
		var tall := capsule.height - Tuning.HIT_PADDING * 2.0
		var facing: float = _states[candidate].yaw
		var out: int = _states[candidate].get("claw", 0)
		var tip: Vector3 = _states[candidate].get("claw_at", Vector3.ZERO)
		if lag > 0 and candidate != Duel.TARGET_SLOT:
			var past := _past(candidate, Time.get_ticks_msec() - lag)
			at = past[0]
			tall = Tuning.CROUCH_HEIGHT if past[1] else Tuning.STAND_HEIGHT
			facing = past[2]
			out = past[3]
			tip = past[4]
		if out & 7 != 0 and out & 7 != CLAW_BROKEN:
			var struck := ClawHits.entry(at, facing, tall < Tuning.STAND_HEIGHT, (out >> 3) & 3, tip, origin, end)
			if struck.is_finite():
				end = struck
				victim = candidate
				claw = out
		var entry := _body_entry(at, tall, origin, end)
		if entry.is_finite():
			end = entry
			victim = candidate
			claw = 0
			feet = at
			height = tall
			yaw = facing
	if claw != 0:
		_strike_claw(slot, victim, claw >> 6, weapon, origin, end)
		return
	var head := false
	if victim != -1:
		var at := Duel.head_point(feet, height, origin, far)
		if at.is_finite():
			# The body test reached the capsule's skin; a wall may still stand before the head.
			var wall := PhysicsRayQueryParameters3D.create(end, at, Tuning.LEVEL_MASK)
			head = end.distance_squared_to(at) < 0.0001 or get_world_3d().direct_space_state.intersect_ray(wall).is_empty()
			if head:
				end = at
	var reported_slot := Duel.TARGET_SLOT if victim == Duel.TARGET_SLOT else slot
	var back := victim != -1 and Duel.behind(_states[slot].pos,
		feet, yaw)
	# Known before the damage is applied, so the shot reaches clients ahead of its effects.
	var lethal := victim != -1 and rules.lives[victim].health <= Duel.damage_of(head, weapon, back)
	_broadcast("shot", [reported_slot, origin, end, victim != -1, head, weapon, lethal])
	if victim == -1:
		return
	var killed := rules.hit(victim, slot, head, weapon, back)
	message.emit(players[slot], "hit", [victim, killed, head])
	if victim == Duel.TARGET_SLOT:
		if killed:
			_remove_puppet(victim)
	else:
		message.emit(players[victim], "damaged", [origin, Duel.damage_of(head, weapon, back), head])


# A claw or its arm takes the shot, and the body behind it is not hurt. Enough of it breaks the reach.
func _strike_claw(slot: int, victim: int, serial: int, weapon: int, origin: Vector3, at: Vector3) -> void:
	_broadcast("shot", [slot, origin, at, false, false, weapon, false])
	var amount := Duel.damage_of(false, weapon)
	var total := amount
	var broken := false
	# A shot at the picture of a reach that has ended since counts for nothing more.
	if serial == _claw_serial[victim] and serial != _claw_broken[victim]:
		_claw_damage[victim] += amount
		total = _claw_damage[victim]
		broken = total >= Tuning.CLAW_BREAK
	if broken:
		_claw_broken[victim] = serial
		_claw_broke_at[victim] = _now
		_claw_anchor[victim] = _states[victim].get("claw_at", at)
		_claw_credit[victim] = CLAW_CHASE_SLACK
		if _states[victim].has("claw"):
			_states[victim].claw = int(_states[victim].claw) & ~7 | CLAW_BROKEN
	_broadcast("claw_hit", [victim, slot, amount, total, broken, at])
