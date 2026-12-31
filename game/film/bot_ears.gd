extends RefCounted
## What a fight bot hears of its opponent. The same cues, ranges and levels move_audio.gd plays for a player
## standing where the bot stands: a quiet or far or walled-off sound gives a rough place, a loud near one a
## good one, and what a player could not hear says nothing.

const Player = preload("res://player/player.gd")
const Tuning = preload("res://core/tuning.gd")
const MoveAudio = preload("res://audio/feedback/move_audio.gd")
const Cue = MoveAudio.Cue

const Spatial = preload("res://audio/spatial.gd")

const THRESHOLD := -36.0 # the quietest that stands out from the place
const OWN_ENGINE_DB := 8.0 # what one's own engine and gun drown
const OWN_GUN_DB := 12.0
const CLEAR_DB := 32.0 # this far over the threshold a sound is as plain as it gets
const LOOP_EVERY := 0.25
const QUIET_SPEED := 3.2 # a crouched or slow walk

## The best sound of the last listen(): where it seemed to come from, how far off that may be, and what it was.
var place := Vector3.INF
var error := 0.0
var cue := -1

var _best := 0.0
var _own_db := 0.0
var _mode := -1
var _fall := 0.0
var _at := Vector3.ZERO
var _steps := 0.0
var _climbed := 0.0
var _claws: Array[StringName] = [&"idle", &"idle"]
var _loop := 0.0
var _reloading := false
var _query := PhysicsRayQueryParameters3D.new()


func reset() -> void:
	_mode = -1
	_claws = [&"idle", &"idle"]
	place = Vector3.INF


## One tick of listening. rough widens the error of a poor listener.
func listen(me: Player, foe: Player, since_shot: float, rough: float, rng: RandomNumberGenerator, delta: float) -> void:
	place = Vector3.INF
	cue = -1
	_best = 0.0
	if foe == null or not foe.alive:
		_mode = -1
		return
	var at := foe.global_position
	var mode := foe.mode
	if _mode < 0 or at.distance_squared_to(_at) > 64.0:
		_mode = mode
		_at = at
		return
	_own_db = (OWN_ENGINE_DB if me.mode == Player.Mode.FLY else 0.0) + (OWN_GUN_DB if since_shot < 0.4 else 0.0)
	var travel := at.distance_to(_at)
	var speed := foe.velocity.length()
	_loop -= delta
	var beat := _loop <= 0.0
	if beat:
		_loop = LOOP_EVERY
	if mode == Player.Mode.GROUND:
		if _mode != Player.Mode.GROUND and _fall >= 3.0:
			var weight := clampf(inverse_lerp(3.0, 13.0, _fall), 0.0, 1.0)
			_cue(me, Cue.THUD if foe.rig == Player.Rig.JETPACK else Cue.LAND, at, lerpf(-14.0, 0.0, weight))
		elif speed > MoveAudio.MIN_STEP_SPEED:
			_steps += travel
			if _steps >= MoveAudio.STEP_SPACING:
				_steps = 0.0
				_cue(me, Cue.STEP, at, -14.0 if speed < QUIET_SPEED else 0.0)
	elif _mode == Player.Mode.GROUND and mode == Player.Mode.AIR and foe.velocity.y > 1.0:
		_cue(me, Cue.JUMP, at)
	if foe.rig == Player.Rig.JETPACK:
		if mode == Player.Mode.FLY:
			if _mode != Player.Mode.FLY:
				_cue(me, Cue.START, at)
			elif beat and foe.jetpack.get(&"coasting") != true:
				# The engine works as hard as the body moves.
				var thrust := clampf(speed / sqrt(MoveAudio.TOP_SPEED_SQUARED), 0.0, 1.0)
				_hear(me, Cue.START, at, MoveAudio.BURN_REMOTE_DB + lerpf(MoveAudio.BURN_REMOTE_SLOW_DB, MoveAudio.BURN_FAST_DB, thrust),
					MoveAudio.ENGINE_RANGE)
		elif _mode == Player.Mode.FLY:
			_cue(me, Cue.CUTOUT, at)
	else:
		_climber(me, foe, at, mode, travel, beat)
	# Its hands, as the match plays them.
	if beat:
		var reloading := (int(foe.get_net_state()["flags"]) & Player.FLAG_RELOAD) != 0
		if reloading and not _reloading:
			_cue(me, Cue.RELOAD, at)
		_reloading = reloading
	_mode = mode
	_at = at
	_fall = maxf(0.0, -foe.velocity.y) if mode != Player.Mode.GROUND else 0.0
	if place != Vector3.INF:
		_blur(me, rough, rng)


func _climber(me: Player, foe: Player, at: Vector3, mode: int, travel: float, beat: bool) -> void:
	if mode == Player.Mode.WALL:
		if _mode != Player.Mode.WALL:
			_cue(me, Cue.CATCH, at)
			_climbed = 0.0
		else:
			_climbed += travel
			if _climbed >= MoveAudio.STRIKE_STRIDE:
				_climbed = 0.0
				_cue(me, Cue.CLAW, at)
	elif _mode == Player.Mode.WALL:
		_cue(me, Cue.LEAP if mode == Player.Mode.TRANSFER else Cue.RELEASE, at)
	for side in 2:
		var phase := foe.claw_phase(side)
		var tip := foe.claw_tip(side)
		if phase != _claws[side]:
			match phase:
				&"flying":
					_cue(me, Cue.CLAW_FIRE, at)
				&"latched":
					_cue(me, Cue.CLAW_LATCH, tip)
				&"broken":
					_cue(me, Cue.CABLE_BREAK, tip)
			_claws[side] = phase
		elif beat and phase in [&"flying", &"reeling"]:
			_hear(me, Cue.CLAW_LATCH, tip, MoveAudio.CABLE_REMOTE_DB, MoveAudio.CABLE_RANGE)


func _cue(me: Player, kind: int, at: Vector3, more := 0.0) -> void:
	_hear(me, kind, at, float(MoveAudio.REMOTE_GAINS[kind]) + more, float(MoveAudio.RANGES[kind]))


func _hear(me: Player, kind: int, at: Vector3, level: float, far: float) -> void:
	var eye := me.get_eye_position()
	var distance := eye.distance_to(at)
	if distance > far:
		return
	var over := level - 20.0 * log(maxf(distance / MoveAudio.REMOTE_NEAR, 1.0)) / log(10.0) - THRESHOLD - _own_db
	if over <= _best:
		return
	_query.from = eye
	_query.to = at + Vector3.UP * 0.9
	_query.collision_mask = Tuning.LEVEL_MASK
	if not me.get_world_3d().direct_space_state.intersect_ray(_query).is_empty():
		over += Spatial.BLOCKED_DB
	if over > _best:
		_best = over
		place = at
		cue = kind


# A bearing and a rough distance: what two ears give.
func _blur(me: Player, rough: float, rng: RandomNumberGenerator) -> void:
	var plain := clampf(_best / CLEAR_DB, 0.0, 1.0)
	var to := place - me.global_position
	var distance := to.length()
	var turn := lerpf(0.30, 0.05, plain) * rough
	var reach := lerpf(0.40, 0.10, plain) * rough
	place = me.global_position + to.rotated(Vector3.UP, rng.randfn() * turn) * clampf(1.0 + rng.randfn() * reach, 0.4, 1.8)
	place.y = maxf(place.y, 0.0)
	error = distance * maxf(turn, reach) + 0.5
