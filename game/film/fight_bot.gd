extends RefCounted
## A fighter that plays through normal player commands. Used by the film and as a practice opponent.
## It only fills in a PlayerCommand. It steers by what the player reports (mode, wall, place) and by
## ray casts, which stand in for its eyes, never by the lengths of the moves.
## Unless the film scripts it, the bot only knows what it saw in its view cone, or a rough place it
## heard or was shot from. Aim, weapons and routes all work from that belief.

const Player = preload("res://player/player.gd")
const PlayerCommand = preload("res://player/player_command.gd")
const Tuning = preload("res://core/tuning.gd")
const Arena = preload("res://arena/arena.gd")
const BotStreets = preload("res://film/bot_streets.gd")

# What a climber does on walls, in turn. It finds a wall again whenever it is off one.
const WALL_PLAN: Array[String] = ["climb", "corner", "dash", "transfer", "hang", "leap", "top"]
# Searching, it stays on the walls: the moves that drop it are left out.
const SEARCH_PLAN: Array[String] = ["climb", "corner", "dash", "transfer", "top", "transfer"]
## Longest each phase may take before the bot gives up on it.
const LIMITS := {
	"route": 1.0, "approach": 3.0, "climb": 0.5, "hang": 1.5, "corner": 1.6, "dash": 1.2,
	"leap": 1.2, "transfer": 2.4, "top": 1.8, "roof": 1.8, "reel": 3.2,
}
const HURT_HEALTH := 60
const KNIFE_REACH := 2.4
const PISTOL_RANGE := 15.0
# Knowledge.
const VIEW_HALF := deg_to_rad(50.0)
const DRIFT_TIME := 1.5 # the guess moves on with the last velocity this long
const STALE := 2.0 # seconds without news
const HEAR_RANGE := 30.0
# The climber's ambush.
const POST_TRIES := 48 # roofs weighed when picking the next one
const SCAN_PER_TICK := 4 # wall candidates looked at each tick, two rays each
# The jetpack's ways to fight a round: the range and height of its runs, seconds a burn, looks from one
# roof, seconds it stays there, and how much it likes their back.
const JET_PLANS := [
	{"name": "raid", "range": 12.0, "height": 5.0, "burn": 2.4, "peeks": 1, "stay": 0.6, "behind": 2.0},
	{"name": "flank", "range": 14.0, "height": 3.5, "burn": 2.0, "peeks": 1, "stay": 0.9, "behind": 7.0},
	{"name": "stalk", "range": 19.0, "height": 5.0, "burn": 1.4, "peeks": 2, "stay": 1.6, "behind": 3.0},
	{"name": "swoop", "range": 9.0, "height": 7.5, "burn": 2.6, "peeks": 1, "stay": 0.6, "behind": 2.0},
]
const DROP_DRIFT := 6.0 # level speed a falling body keeps, about
const LANDING_HIDDEN := 6.0 # what being out of sight is worth in a landing place
const CLAW_WORTH := 6.0 # metres of reel left for a claw to be worth breaking
const AIM_SAMPLE := 0.09
const TRAVEL_PHASES := ["route", "takeoff", "cruise"]
# The climber's long claw: only for a way worth it, and not again at once.
const REEL_NEAR := 13.0
const REEL_FAR := Tuning.LONG_REACH - 2.0
const REEL_YAWS := [0.0, 0.22, -0.22, 0.5, -0.5]
const REEL_PITCHES := [0.12, 0.34]
const FLIGHT_HEADINGS := [0.0, 0.65, -0.65, 1.25, -1.25, 1.9, -1.9]
const OPENING_ANGLES := [-1.28, -0.86, -0.43, 0.24, 0.80, 1.30]

var skill := 0.6 # 0 to 1: reaction and aim
var armed := true
var primary := Tuning.Weapon.RIFLE # or SNIPER
# The film's own hand on the bot for a set piece.
var force_weapon := -1 # a weapon slot to hold
var steady := false # no aiming error
var aim_head := -1 # 1 head, 0 body, -1 the bot's choice
var scripted := false # the film sets the phase itself
var rng := RandomNumberGenerator.new()

var phase := ""
var phase_time := 0.0
var done := false # a scripted phase has finished
var health := 150
var sees := false
var since_seen := 99.0

# Scripted phases read these.
var goal := Vector3.ZERO # a point to reach, or a wall point to grab or transfer to
var side := 1.0 # which way to round a corner, dash or shimmy

var _step := -1
var _seen_for := 0.0
var _last_known := Vector3.ZERO
var _error := Vector2.ZERO
var _error_goal := Vector2.ZERO
var _error_time := 0.0
var _burst := 0.0
var _pause := 0.0
var _head := false
var _descend_at := -9.0
var _descending := false
var _time := 0.0
var _anchor := Vector3.ZERO
var _anchor_time := 0.0
var _start := Vector3.ZERO
var _start_wall := Vector3.ZERO
var _has_target := false
var _pressed := false
var _fresh := true
var _was_hurt := false
var _layout: Script
var _transfers: Array
var _bounds: float
var _ceiling: float
var _streets: BotStreets
var _street_path := PackedVector3Array()
var _street_at := 0
var _street_until := 0.0
var _street_goal := Vector3.INF
var _patrol := Vector3.ZERO
var _nav_timer := 0.0
var _flight_way := Vector3.ZERO
var _cut_stage := 0
var _sample_at := 0.0
var _sighted := 0.0
var _escape_until := 0.0
var _escape_way := Vector3.ZERO

var _known_age := 99.0 # since any news of the foe
var _last_velocity := Vector3.ZERO
var _placed := false
var _foe_slot := -1
var _listening := false
var _heard_at := Vector3.INF
var _hit := false # health dropped since the last tick
var _under_fire := 99.0 # seconds since it did
var _spotted := 0.0 # how long the foe has been seen aiming this way
var _hold_fire := false
var _opening := false
var _strikes_hp := 150
var _tricks := 0
var _wait_for := 4.0
var _still_since := 0.0
var _rooted := Vector3.ZERO # the climber's place, whatever it is doing there
var _rooted_since := 0.0
var _breaks := 0
var _query := PhysicsRayQueryParameters3D.new()
var _scan := -1
var _scan_leaving := false
var _scan_best := Vector3.ZERO
var _scan_score := -INF
var _target_until := 0.0
var _post := Vector3.INF # the roof or deck the jetpack is making for or holding
var _post_since := 0.0
var _post_until := 0.0
var _peek := false
var _peek_until := 0.0
var _peek_at := Vector3.ZERO
var _hide_at := Vector3.ZERO
var _hide_other := Vector3.ZERO # the other end of the cover
var _bare := false # nothing on this roof hides it
var _fled := false # shot at on this roof
var _survey_at := 0.0
var _rest_until := 0.0
var _bursts_here := 0
var _peeks_left := 1
var _plan := 0 # into JET_PLANS
var _last_plan := -1
var _lost_plan := -1
var _range_bias := 0.0 # nearer or farther than the plan, by what killed it
var _died_flying := -1 # 1 in the air, 0 on foot, -1 not yet
var _was_flying := false
var _raid_hp := 150
var _my_slot := -1
var _foe_health := 150 # by its own hits
var _raid_time := 2.0
var _raid_after := 0.0
var _weave_at := 0.0
var _bob := 0.0
var _lean := 0.0
var _refuge := Vector3.ZERO # where a run would land now
var _refuge_at := 0.0
var _foe_facing := Vector3.ZERO # level, when last seen
var _claw_roll := -1.0
var _claw_picked := false # it stays with the claw for the rest of the reach
var _claw_width := Tuning.CLAW_HEAD_RADIUS
var _recent_posts := PackedVector3Array()
var _strike_time := 2.0
var _opening_index := -1
var _opening_until := 0.0
var _opening_way := Vector3.ZERO
var _recent_openings: Array[int] = []
var _lost_opening := -1
var _death_place := Vector3.INF
var _last_feet := Vector3.ZERO
var _rig := 0
var _reel_after := 0.0 # when the long claw is next thought of
var _reel_scan := 0
var _claw_seen := 0.0 # how long the foe's claw has been in view
var reel_often := false # the benchmark's climber reels whenever it can
var long_reaches := 0 # for the duel report
var claw_bursts := 0
var claw_view := 0.0 # seconds a pulling claw was in view, and was the one to shoot
var claw_worth := 0.0

# What the current phase asks for.
var _look := Vector3.ZERO # a direction that overrides aiming
var _move := Vector3.ZERO # over the ground or through the air
var _along := Vector3.ZERO # over a held wall


func _init(seed_value: int = -1, how_good: float = 0.6) -> void:
	if seed_value < 0:
		rng.randomize()
		seed_value = rng.randi() ^ Time.get_ticks_usec()
	rng.seed = seed_value
	skill = how_good


## Clear sight and movement state, keeping only our own route history over lives.
func reset(rig: int) -> void:
	_rig = rig
	health = 150
	sees = false
	since_seen = 99.0
	_seen_for = 0.0
	_was_hurt = false
	_burst = 0.0
	_pause = 0.0
	_anchor_time = 0.0
	_rooted_since = _time
	_known_age = 99.0
	_last_velocity = Vector3.ZERO
	_last_known = Vector3.ZERO
	_placed = false
	_heard_at = Vector3.INF
	_hit = false
	_under_fire = 99.0
	_spotted = 0.0
	_hold_fire = false
	_tricks = 0
	_scan = -1
	_sample_at = 0.0
	_sighted = 0.0
	_descend_at = -9.0
	_descending = false
	_cut_stage = 0
	_nav_timer = 0.0
	_street_until = 0.0
	_patrol = Vector3.ZERO
	_escape_until = 0.0
	_opening_index = -1
	_post = Vector3.INF
	_post_until = 0.0
	_peek_until = 0.0
	_opening_until = 0.0
	_opening = false
	goal = Vector3.ZERO
	_reel_after = _time + rng.randf_range(0.5, 2.5)
	_reel_scan = 0
	_claw_seen = 0.0
	_claw_roll = -1.0
	_fled = false
	_bare = false
	_raid_after = 0.0
	_foe_health = 150
	_foe_facing = Vector3.ZERO
	_was_flying = false
	if rig == Player.Rig.JETPACK:
		_pick_plan()
	if not scripted:
		enter("takeoff" if rig == Player.Rig.JETPACK else "approach")


func on_health(hp: int) -> void:
	if hp < health:
		_hit = true
		if hp <= 0 and not scripted and _opening_index >= 0:
			_lost_opening = _rig * OPENING_ANGLES.size() + _opening_index
			_death_place = _last_feet
			if _rig == Player.Rig.JETPACK:
				_lost_plan = _plan
				_died_flying = int(_was_flying)
				var gap := _flat(_last_known - _last_feet).length()
				_range_bias = 4.0 if gap < 9.0 else (-4.0 if gap > 20.0 else 0.0)
	health = hp


# Another plan than last time, hardly ever the one that lost, and away from what it died doing.
func _pick_plan() -> void:
	var weights := PackedFloat32Array()
	for i in JET_PLANS.size():
		var weight := 1.0
		if i == _last_plan:
			weight *= 0.3
		if i == _lost_plan:
			weight *= 0.2
		if _died_flying == 1:
			weight *= 1.8 if float(JET_PLANS[i].burn) <= 2.0 else 0.7
		elif _died_flying == 0:
			weight *= 1.8 if float(JET_PLANS[i].burn) > 2.0 else 0.7
		weights.append(weight)
	_plan = rng.rand_weighted(weights)
	_last_plan = _plan


# Gunfire carries: it gives the shooter's place away, roughly.
func _on_shot_heard(shooter: int, origin: Vector3, _end: Vector3, struck: bool, head_hit: bool,
		weapon: int, _killed: bool) -> void:
	if struck and shooter == _my_slot:
		# Its own hit marks, counted as a player counts them.
		_foe_health -= int(Tuning.WEAPONS[weapon].head if head_hit else Tuning.WEAPONS[weapon].damage)
	if not scripted and shooter == _foe_slot and weapon != Tuning.Weapon.KNIFE and weapon != Tuning.Weapon.KNIFE_HEAVY:
		_heard_at = origin + Vector3.DOWN * Tuning.STAND_EYE


func enter(next: String) -> void:
	_fresh = true
	phase = next
	phase_time = 0.0
	done = false
	_has_target = false
	_pressed = false
	_scan = -1
	side = 1.0 if rng.randf() < 0.5 else -1.0


func drive(cmd: PlayerCommand, me: Player, foe: Player, delta: float) -> void:
	cmd.yaw = me.yaw
	cmd.pitch = me.pitch
	if not me.alive:
		return
	_last_feet = me.global_position
	_was_flying = me.mode == Player.Mode.FLY
	_time += delta
	phase_time += delta
	if _layout == null:
		_read_layout(me)
		if _layout == null:
			return
	if not _listening and foe != null:
		_listening = true
		Net.shot_fired.connect(_on_shot_heard)
	_my_slot = me.color_slot()
	_foe_slot = foe.color_slot() if foe != null else -1
	_perceive(me, foe, delta)
	_look = Vector3.ZERO
	_move = Vector3.ZERO
	_along = Vector3.ZERO
	_hold_fire = false
	if phase.is_empty():
		reset(me.rig)
	if not scripted and _opening_index < 0:
		_pick_opening(me)
	if me.rig == Player.Rig.JETPACK:
		_jet(cmd, me, foe)
	else:
		_climber(cmd, me, foe)
	_choose_weapon(cmd, me, foe)
	# With the knife out, close the last steps.
	if me.carbine.weapon == Tuning.Weapon.KNIFE and me.mode == Player.Mode.GROUND and sees and _seen_for >= reaction():
		var close := _last_known - me.global_position
		if close.length_squared() < 12.0:
			_move = close if close.length_squared() > 1.44 else Vector3.ZERO
	_aim(cmd, me, foe, delta)
	_steer(cmd, me)
	_descending = cmd.descend
	if not scripted and me.rig == Player.Rig.CLIMBER:
		# Lying in wait is meant to be still.
		if me.global_position.distance_squared_to(_rooted) > 0.36:
			_rooted = me.global_position
			_rooted_since = _time
		if _time - _rooted_since > 1.8:
			# One wait after another in the same place: that is long enough.
			_rooted_since = _time - 1.0
			_break_loose(cmd, me)
		elif phase in ["wait", "strike"] and phase_time < 0.7:
			_anchor_time = 0.0
		else:
			_unstick(cmd, me, delta)


# One of several ways to start a life: seldom the last ones, hardly ever the one that got it killed.
func _pick_opening(me: Player) -> void:
	var weights := PackedFloat32Array()
	for i in OPENING_ANGLES.size():
		var key := _rig * OPENING_ANGLES.size() + i
		var weight := 1.0
		var back := _recent_openings.rfind(key)
		if back >= 0:
			weight = [0.0, 0.25, 0.6][mini(_recent_openings.size() - 1 - back, 2)]
		if key == _lost_opening:
			weight *= 0.1
		weights.append(weight)
	_opening_index = rng.rand_weighted(weights)
	_recent_openings.append(_rig * OPENING_ANGLES.size() + _opening_index)
	if _recent_openings.size() > 3:
		_recent_openings.pop_front()
	var feet := me.global_position
	var ahead := _flat(_last_known - feet).normalized()
	var way := ahead.rotated(Vector3.UP, OPENING_ANGLES[_opening_index])
	_opening_way = _within(Vector3(feet.x, 0.0, feet.z) + way * rng.randf_range(0.3, 0.55) * _bounds)
	_opening_until = _time + rng.randf_range(2.5, 6.0)
	_post_until = _time + rng.randf_range(0.0, 0.9)
	if me.rig == Player.Rig.CLIMBER:
		_patrol = _opening_way
		_street_until = 0.0
		enter("route")


func _read_layout(me: Player) -> void:
	# The live opponent, the film and the benchmark each play beside the arena in their own world.
	for sibling in me.get_parent().get_children():
		if sibling is Arena:
			_layout = sibling.layout
			_transfers = _layout.get_script_constant_map().get("TRANSFERS", [])
			_bounds = _layout.BOUND
			_ceiling = minf(_layout.CEILING, _layout.JET_CEILING)
			me.flight_ceiling = _ceiling
			if not sibling.has_meta(&"bot_streets"):
				sibling.set_meta(&"bot_streets", BotStreets.new(_layout, me.get_world_3d().direct_space_state))
			_streets = sibling.get_meta(&"bot_streets")
			return


# ---- eyes and hands

func _perceive(me: Player, foe: Player, delta: float) -> void:
	if not scripted:
		_perceive_fairly(me, foe, delta)
		return
	sees = false
	if foe != null and foe.alive:
		var eye := me.get_eye_position()
		for height: float in [1.55, 1.0, 0.4]:
			if _clear(me, eye, foe.global_position + Vector3.UP * height):
				sees = true
				break
	if sees:
		_seen_for += delta
		since_seen = 0.0
		_known_age = 0.0
		_last_known = foe.global_position
	else:
		_seen_for = 0.0
		since_seen += delta
		_known_age = since_seen
		if _last_known == Vector3.ZERO or since_seen > 4.0:
			# Lost them: a fight has noise enough to know roughly where.
			if foe != null:
				_last_known = foe.global_position.snapped(Vector3(6.0, 3.0, 6.0))


# A line of sight inside the view cone.
func _can_see(me: Player, foe: Player) -> bool:
	var eye := me.get_eye_position()
	var to := foe.global_position + Vector3.UP * 1.1 - eye
	if me.get_aim_direction().angle_to(to) > VIEW_HALF:
		return false
	return (_clear(me, eye, foe.global_position + Vector3.UP * 1.1)
		or _clear(me, eye, foe.global_position + Vector3.UP * 1.55))


func _perceive_fairly(me: Player, foe: Player, delta: float) -> void:
	if not _placed:
		# The familiar spawn is the first place to search.
		_placed = true
		var feet := me.global_position
		var spawns: Array[Vector3] = _layout.SPAWNS
		_last_known = spawns[1] if feet.distance_squared_to(spawns[0]) < feet.distance_squared_to(spawns[1]) else spawns[0]
		_known_age = STALE
	sees = foe != null and foe.alive and _can_see(me, foe)
	_under_fire += delta
	if _hit:
		_under_fire = 0.0
		_hit = false
	if sees:
		_seen_for += delta
		_sighted += delta
		since_seen = 0.0
	else:
		_seen_for = maxf(0.0, _seen_for - 3.0 * delta)
		_sighted = 0.0
		_spotted = 0.0
		since_seen += delta
	if sees and _seen_for >= reaction():
		if _time >= _sample_at:
			_sample_at = _time + AIM_SAMPLE
			_known_age = 0.0
			_last_known = foe.global_position
			_last_velocity = foe.velocity
			_foe_facing = _flat(foe.get_aim_direction()).normalized()
		var at_me := me.global_position - _last_known
		_spotted = _spotted + delta if foe.get_aim_direction().angle_to(at_me) < 0.35 else 0.0
	else:
		_known_age += delta
		if _heard_at != Vector3.INF and _heard_at.distance_to(me.global_position) < HEAR_RANGE:
			var off := lerpf(4.0, 1.5, skill)
			_last_known = _heard_at + Vector3(rng.randf_range(-off, off), 0.0, rng.randf_range(-off, off))
			_last_velocity = Vector3.ZERO
			_known_age = 0.0
		elif _known_age < DRIFT_TIME and _last_velocity != Vector3.ZERO:
			var next := _last_known + _last_velocity * delta
			next.y = maxf(next.y, 0.0)
			if _clear(me, _last_known + Vector3.UP, next + Vector3.UP):
				_last_known = next
				_last_velocity *= 1.0 - delta
			else:
				_last_velocity = Vector3.ZERO
		# Nothing there, or nothing for too long: guess somewhere else and go and look.
		var flat := Vector2(_last_known.x - me.global_position.x, _last_known.z - me.global_position.z)
		if _known_age > 9.0 or (_known_age > 4.0 and flat.length() < 7.0):
			# The middle is where a fight is likeliest.
			_last_known = _lane_point()
			for n in 2:
				var other := _lane_point()
				if other.length_squared() < _last_known.length_squared():
					_last_known = other
			_last_velocity = Vector3.ZERO
			_known_age = STALE
	_heard_at = Vector3.INF


func reaction() -> float:
	return lerpf(0.46, 0.20, skill)


func _aim(cmd: PlayerCommand, me: Player, foe: Player, delta: float) -> void:
	var direction := _look
	var rate := 9.0
	var shooting := false
	var claw := _claw_target(me, foe, delta)
	var target := claw if claw != Vector3.INF else _last_known
	_error_time -= delta
	_pause -= delta
	if direction == Vector3.ZERO:
		var tracking := scripted or (_seen_for >= reaction() and _sighted >= reaction() * 0.4)
		if claw != Vector3.INF:
			shooting = true
			rate = lerpf(3.5, 7.5, skill)
			_steady_error(me, delta, true)
			direction = me.get_eye_position().direction_to(claw)
		elif armed and foe != null and foe.alive and since_seen < 0.35 and (tracking or not sees and _known_age < 0.35):
			shooting = sees and tracking
			rate = lerpf(3.5, 7.5, skill)
			if aim_head >= 0:
				_head = aim_head == 1
			var at := _last_known
			at += Vector3.UP * (Tuning.STAND_HEIGHT - 0.2 if _head else 1.1)
			if not sees:
				shooting = false
			_steady_error(me, delta)
			direction = me.get_eye_position().direction_to(at)
		elif _move != Vector3.ZERO:
			direction = Vector3(_move.x, 0.0, _move.z)
			if foe != null and _known_age < 3.0:
				direction = me.get_eye_position().direction_to(_last_known + Vector3.UP)
			elif not scripted:
				direction = direction.rotated(Vector3.UP, sin(_time * 2.2) * 0.9)
				if me.mode == Player.Mode.FLY:
					direction = direction.normalized() + Vector3.DOWN * 0.3 # the climber is below
		elif not scripted and _known_age > STALE:
			# No news: look about, mostly towards where they were.
			direction = me.get_eye_position().direction_to(_last_known + Vector3.UP).rotated(Vector3.UP,
				sin(_time * 1.7) * 1.3)
		else:
			direction = me.get_eye_position().direction_to(_last_known + Vector3.UP)
	if direction.length_squared() < 0.001:
		return
	direction = direction.normalized()
	var yaw := atan2(-direction.x, -direction.z)
	var pitch := asin(clampf(direction.y, -1.0, 1.0))
	if _look == Vector3.ZERO and shooting:
		yaw += _error.x
		pitch += _error.y
	var turn := rate * delta
	var off_yaw := angle_difference(me.yaw, yaw)
	var off_pitch := pitch - me.pitch
	# Eases in over the last degrees, as a hand does.
	cmd.yaw = me.yaw + clampf(off_yaw, -turn, turn) * (1.0 if absf(off_yaw) > turn else 0.6)
	cmd.pitch = clampf(me.pitch + clampf(off_pitch, -turn, turn), -Tuning.PITCH_LIMIT, Tuning.PITCH_LIMIT)

	var carbine := me.carbine
	if not armed:
		return
	var held: int = carbine.weapon
	var magazine: int = carbine.magazine_size()
	if not sees and magazine > 0 and carbine.ammo < magazine * 0.4 and not carbine.is_reloading() and since_seen > 0.8:
		cmd.reload_pressed = true
	# A sniper goes to the scope as soon as the foe is there; it is no use from the hip.
	shooting = shooting and not _hold_fire
	cmd.ads = held == Tuning.Weapon.SNIPER and shooting
	if not shooting or carbine.is_reloading() or carbine.is_switching() or (not scripted and cmd.weapon >= 0):
		_burst = 0.0
		return
	var distance := me.global_position.distance_to(target)
	var width := atan2((Tuning.HIT_RADIUS if claw == Vector3.INF else _claw_width) * 1.6, maxf(distance, 1.0))
	if held == Tuning.Weapon.KNIFE:
		if _pause <= 0.0 and distance < KNIFE_REACH and absf(off_yaw) < 0.35 and absf(off_pitch) < 0.5:
			cmd.fire = true
			# From behind and unnoticed, the heavy swing.
			var heavy := not scripted and _behind_of(me, foe)
			cmd.ads = heavy
			_pause = float(Tuning.WEAPONS[Tuning.Weapon.KNIFE_HEAVY if heavy else held].interval) + rng.randf_range(0.0, 0.15)
		return
	if _pause > 0.0:
		_burst = 0.0
		return
	if absf(off_yaw) > width + 0.02 or absf(off_pitch) > width * 1.6 + 0.02:
		return
	if not scripted and me.mode == Player.Mode.FLY and _flight_turning(me) and absf(off_yaw) > 0.012:
		return
	if held == Tuning.Weapon.RIFLE:
		if _burst <= 0.0:
			_burst = rng.randf_range(0.35, 1.0)
			if claw != Vector3.INF:
				claw_bursts += 1
				_burst = 1.0 # it takes most of a second to break
			_head = rng.randf() < skill * 0.3
			if _opening:
				# Braced and unnoticed: the first burst goes to the head.
				_opening = false
				_head = true
				_burst = 0.6
		cmd.fire = true
		cmd.ads = distance > 18.0
		_burst -= delta
		if _burst <= 0.0:
			_bursts_here += 1
			_pause = rng.randf_range(0.15, 0.45)
	elif held == Tuning.Weapon.PISTOL or carbine.is_scoped():
		# One pull of the trigger at a time.
		cmd.fire = true
		_head = rng.randf() < skill * 0.3
		_pause = float(Tuning.WEAPONS[held].interval) + rng.randf_range(0.05, 0.25)


# The hand's wander, larger on the move and against a fast foe.
func _steady_error(me: Player, delta: float, still := false) -> void:
	if _error_time <= 0.0:
		_error_time = 0.18
		# Steady flight carries the gun smoothly; feet, pulls and turns shake it more.
		var smooth: bool = not scripted and me.mode == Player.Mode.FLY and not _flight_turning(me)
		var spread := lerpf(0.058, 0.012, skill) * (1.0 + me.velocity.length() / (26.0 if smooth else 14.0)
			+ (0.0 if still else _last_velocity.length() / 15.0))
		if not scripted and me.mode == Player.Mode.FLY and _flight_turning(me):
			spread += 0.025
		_error_goal = Vector2(rng.randfn(), rng.randfn()) * spread
	_error = _error.lerp(_error_goal, 1.0 - exp(-12.0 * delta))
	if steady:
		_error = Vector2.ZERO


# The claw of a long reach, when it is the better thing to shoot: the body is out of sight, or it is being
# reeled this way or into cover and is harder to hit than the claw. Seen for a reaction's time first.
# INF otherwise.
func _claw_target(me: Player, foe: Player, delta: float) -> Vector3:
	if scripted or not armed or foe == null or not foe.alive or foe.rig != Player.Rig.CLIMBER \
			or not foe.wall_climber.is_long_reach():
		_claw_seen = 0.0
		_claw_roll = -1.0
		_claw_picked = false
		return Vector3.INF
	if _claw_roll < 0.0:
		# Whether it thinks of the claw this time.
		_claw_roll = rng.randf()
	var arm := 0 if foe.claw_out(0) else 1
	var held := foe.claw_phase(arm) in [&"latched", &"reeling"]
	var tip := foe.claw_tip(arm)
	var eye := me.get_eye_position()
	var chest := foe.global_position + Vector3.UP * 1.1
	var at := tip
	_claw_width = Tuning.CLAW_HEAD_RADIUS
	if not _claw_in_view(me, eye, at):
		# The head is behind something: the arm just short of it.
		at = tip.lerp(chest, 0.3)
		_claw_width = Tuning.CLAW_ARM_RADIUS
		if not _claw_in_view(me, eye, at):
			_claw_seen = 0.0
			return Vector3.INF
	_claw_seen += delta
	# In flight it is too quick to hit, but it can be watched.
	if not held or _claw_seen < reaction():
		return Vector3.INF
	claw_view += delta
	if not sees or _claw_picked:
		_pick_claw(delta)
		return at
	if _claw_roll > lerpf(0.1, 0.9, skill) or tip.distance_to(chest) < CLAW_WORTH:
		return Vector3.INF
	var body_far := eye.distance_to(chest)
	var claw_far := eye.distance_to(at)
	# The body's size in the sights shrinks with its speed, as the hand's error grows.
	var easier := _claw_width / claw_far > Tuning.HIT_RADIUS / (body_far * (1.0 + _last_velocity.length() / 15.0))
	if easier and (claw_far < body_far - 3.0 or _cover_beside(me, eye, tip)):
		_pick_claw(delta)
		return at
	return Vector3.INF


func _pick_claw(delta: float) -> void:
	claw_worth += delta
	if not _claw_picked:
		_claw_picked = true
		_burst = 0.0
		_pause = 0.0


func _claw_in_view(me: Player, eye: Vector3, at: Vector3) -> bool:
	var to := at - eye
	return me.get_aim_direction().angle_to(to) <= VIEW_HALF and _clear(me, eye, at - to.normalized() * 0.45)


# Whether a body landing there is a few steps from being out of sight.
func _cover_beside(me: Player, eye: Vector3, at: Vector3) -> bool:
	var across := Vector3.UP.cross(_flat(at - eye)).normalized() * 3.0
	var near := at + (eye - at).normalized() * 0.5
	return not _clear(me, eye, near + across) or not _clear(me, eye, near - across)


# Knife within arm's reach, pistol when the primary has run dry up close, else the primary.
func _choose_weapon(cmd: PlayerCommand, me: Player, foe: Player) -> void:
	cmd.primary = primary
	if force_weapon >= 0:
		cmd.weapon = force_weapon
		return
	if not armed:
		return
	var carbine := me.carbine
	var held: int = carbine.weapon
	var near := INF
	if foe != null and foe.alive and since_seen < 0.5:
		near = me.global_position.distance_to(foe.global_position if scripted else _last_known)
	var want := 0
	if near < (KNIFE_REACH + 1.0 if held == Tuning.Weapon.KNIFE else KNIFE_REACH):
		want = 2
	elif carbine.weapon_ammo(primary) == 0:
		# Already in hand, the pistol stays until the fight moves off; then the primary is reloaded.
		var close := near < PISTOL_RANGE or (held == Tuning.Weapon.PISTOL and since_seen < 1.2)
		if close and carbine.weapon_ammo(Tuning.Weapon.PISTOL) > 0:
			want = 1
	if not scripted and _seen_for < reaction() and _known_age > STALE and _under_fire > 3.0 and _travel_pays(me):
		want = 2
	var wanted := primary
	if want == 1:
		wanted = Tuning.Weapon.PISTOL
	elif want == 2:
		wanted = Tuning.Weapon.KNIFE
	if held != wanted:
		cmd.weapon = want


func _travel_pays(me: Player) -> bool:
	if phase not in TRAVEL_PHASES or _patrol == Vector3.ZERO:
		return false
	if me.carbine.weapon == Tuning.Weapon.KNIFE:
		return _flat(_patrol - me.global_position).length() > (Tuning.CLIMB_SPEED if me.rig == Player.Rig.CLIMBER
			else Tuning.GROUND_SPEED) * Tuning.WEAPONS[primary].draw
	var knife: Dictionary = Tuning.WEAPONS[Tuning.Weapon.KNIFE]
	var gun: Dictionary = Tuning.WEAPONS[primary]
	var length := _flat(_patrol - me.global_position).length()
	var speed := Tuning.FLIGHT_SPEED if me.mode == Player.Mode.FLY else Tuning.GROUND_SPEED
	if me.rig == Player.Rig.CLIMBER:
		speed = Tuning.CLIMB_SPEED
	var saved := length / speed * (1.0 / float(gun.speed) - 1.0 / float(knife.speed))
	return saved > float(knife.draw) + float(gun.draw)


# Sideways over the held surface: along a wall, or across the line to the enemy under a deck.
func _across(me: Player) -> Vector3:
	var from := me.wall_n if absf(me.wall_n.y) < 0.9 else _flat(me.global_position - _last_known)
	return Vector3.UP.cross(from).normalized()


# The keys that carry the body the asked way, whatever it is looking at.
func _steer(cmd: PlayerCommand, me: Player) -> void:
	if me.mode == Player.Mode.WALL and _along != Vector3.ZERO:
		var normal := me.wall_n
		var up := normal.cross(Vector3.UP.cross(normal)).normalized()
		var look := Basis.from_euler(Vector3(cmd.pitch, cmd.yaw, 0.0)) * Vector3.FORWARD
		var right := Vector3.RIGHT.rotated(Vector3.UP, cmd.yaw)
		var best := 0.3
		for x: float in [-1.0, 0.0, 1.0]:
			for y: float in [-1.0, 0.0, 1.0]:
				var wish := (look * -y + right * x).slide(normal) + up * maxf(0.0, -look.dot(normal)) * -y
				if absf(normal.y) > 0.9: # under a deck the keys go by the view laid flat
					wish = Vector3(x, 0.0, y).rotated(Vector3.UP, cmd.yaw)
				if wish.length() < Tuning.WALL_INPUT_MIN:
					continue
				var fit := wish.normalized().dot(_along.normalized())
				if fit > best:
					best = fit
					cmd.move = Vector2(x, y)
	elif _move != Vector3.ZERO:
		var local := Vector3(_move.x, 0.0, _move.z).normalized().rotated(Vector3.UP, -cmd.yaw)
		cmd.move = Vector2(local.x, local.z)


# ---- the jetpack

func _jet(cmd: PlayerCommand, me: Player, foe: Player) -> void:
	if not scripted:
		_fly_route(cmd, me, foe)
		return
	var feet := me.global_position
	var flying := me.mode == Player.Mode.FLY
	# Keep enough to land if a reel shot runs longer than planned.
	if flying and me.jetpack.fuel < 0.2 and phase not in ["land", "dive"]:
		enter("land")
		goal = feet
	var to := goal - feet
	var flat := Vector3(to.x, 0.0, to.z)
	match phase:
		"takeoff":
			if flying:
				done = true
			elif me.jetpack.fuel < 0.9:
				_pressed = false
			elif not _pressed:
				# Once to jump, once more in the air to start the engine.
				cmd.jump_pressed = true
				cmd.jump = true
				_pressed = true
			else:
				_pressed = false
		"rise":
			cmd.ascend = true
			done = feet.y >= goal.y
		"cruise", "retreat":
			_move = _braked_wish(me, flat)
			cmd.ascend = to.y > 0.5
			_set_descend(cmd, to.y < -2.0)
			done = flat.length() < 2.0 and absf(to.y) < 2.0
		"hover":
			var across := Vector3.UP.cross(flat).normalized()
			_move = across * side
			if fposmod(phase_time, 0.9) < 0.3:
				_move = Vector3.ZERO
			elif fposmod(phase_time, 1.8) > 0.9:
				_move = -_move
			cmd.ascend = fposmod(phase_time, 1.2) < 0.25
		"dive":
			_move = _braked_wish(me, flat)
			_set_descend(cmd, true)
			done = not flying or to.y > -1.0
		"land":
			_move = _braked_wish(me, flat)
			_set_descend(cmd, true)
			done = not flying
		"hold":
			_look = me.get_aim_direction()
		"walk":
			_move = _walk(me, goal)
			if phase_time < 0.05 and me.mode == Player.Mode.GROUND and rng.randf() < 0.5:
				cmd.jump_pressed = true
	if flying and phase != "dive" and phase != "land" and _move != Vector3.ZERO:
		# A wall in the way: go over it.
		var chest := feet + Vector3.UP
		if not _clear(me, chest, chest + _move.normalized() * 4.0) and feet.y < me.flight_ceiling - 1.0:
			cmd.ascend = true
			cmd.descend = false
			_move *= 0.3


# Two presses of descend close together cut the engine, so they are kept well apart.
func _set_descend(cmd: PlayerCommand, wanted: bool) -> void:
	if wanted and not _descending:
		if _time - _descend_at < Tuning.DOUBLE_TAP_WINDOW + 0.1:
			return
		_descend_at = _time
	cmd.descend = wanted


func _fly_route(cmd: PlayerCommand, me: Player, foe: Player) -> void:
	var feet := me.global_position
	var fuel := me.jetpack.fuel
	if _post == Vector3.INF:
		_next_post(me, _time < _opening_until)
	if _should_break(foe) and health <= _foe_health:
		_take_cover(me)
	if not me.jetpack.flying:
		_cut_stage = 0
		if me.mode == Player.Mode.GROUND:
			_on_foot(cmd, me)
			return
		# Falling: steer for the post, and start the engine to leave or when the fall would miss.
		_move = _flat(_post - feet)
		var off := _move.length_squared()
		var leaving := phase == "takeoff" and off > 6.0
		if fuel >= 0.3 and off > 1.0 and (leaving and me.velocity.y < 3.0 or me.velocity.y < 0.0 and feet.y < _post.y + 1.0):
			cmd.jump = true
			cmd.jump_pressed = true
		return
	if phase == "takeoff" or phase == "perch":
		enter("cruise")
		_nav_timer = 0.0
		_flight_way = Vector3.ZERO
	if fuel < 0.16:
		# Nearly dry: engine off and fall.
		_cut_engine(cmd)
		return
	if phase == "cruise" and _may_raid(me, foe):
		_start_raid()
	if phase == "raid":
		_raid(cmd, me, foe)
		return
	if phase != "land" and fuel < maxf(_fuel_to(feet, _post) + 0.08, 0.26):
		_post = _landing(me)
		_post_since = _time
		enter("land")
	elif _time - _post_since > 4.0 and phase != "land":
		# No way there: somewhere else.
		_next_post(me, false)
	_travel(cmd, me)


# On a roof or the street with the engine off.
func _on_foot(cmd: PlayerCommand, me: Player) -> void:
	var feet := me.global_position
	var fuel := me.jetpack.fuel
	if _flat(_post - feet).length_squared() < 16.0 and absf(feet.y - _post.y) < 1.2 and feet.y > 2.0:
		_perch(cmd, me)
		return
	if phase != "takeoff":
		enter("takeoff")
		_anchor = feet
		_still_since = _time
	if feet.distance_squared_to(_anchor) > 0.5:
		_anchor = feet
		_still_since = _time
	var stuck := _time - _still_since > 1.6
	if stuck or not _clear(me, me.get_eye_position(), me.get_eye_position() + Vector3.UP * 2.5):
		# Under something, or going nowhere: walk out, hopping, and think again.
		if stuck:
			_still_since = _time - 1.0
			side = -side
			_next_post(me, false)
			cmd.jump_pressed = true
		_move = _street_walk(me, _post) if feet.y < 1.5 else _walk(me, _post)
		return
	if fuel < maxf(_fuel_to(feet, _post) + 0.08, 0.4):
		if feet.y > 2.0:
			_post = feet # not enough to go on: this roof will do
			_perch(cmd, me)
		else:
			_move = _street_walk(me, _cover_point(me) if _patrol == Vector3.ZERO else _patrol)
		return
	cmd.jump = true
	cmd.jump_pressed = true
	_post_since = _time


# On the engine to the post, over what is in the way, and down onto it.
func _travel(cmd: PlayerCommand, me: Player) -> void:
	var feet := me.global_position
	var to := _post - feet
	var flat := _flat(to)
	var over := flat.length_squared() < 2.6
	if phase == "land" and to.y < -0.8 and _cut_stage == 0 and flat.length() < sqrt(-2.0 * to.y / Tuning.GRAVITY) * DROP_DRIFT + 0.6 \
			and _clear(me, feet + Vector3.UP * 0.3, _post + Vector3.UP * 0.4):
		# Getting out: cut the engine short of it and fall in on the last of the speed.
		_move = flat
		_cut_engine(cmd)
		return
	if _cut_stage > 0 and phase == "land":
		_move = flat
		_cut_engine(cmd)
		return
	if over and to.y < -0.4:
		# Above it: set down on the engine, or in a fight drop with it off.
		_move = _braked_wish(me, flat)
		if flat.length_squared() < 1.0 and to.y > -5.0 and _known_age < STALE or _cut_stage > 0:
			_cut_engine(cmd)
		else:
			_set_descend(cmd, true)
		return
	if over and to.y < 0.6:
		_move = _braked_wish(me, flat)
		_set_descend(cmd, true)
		return
	var climb_room := _climb_to(cmd, me, minf(_post.y + 1.8, _ceiling - 0.8))
	if _time >= _nav_timer:
		_nav_timer = _time + 0.16
		var blocked_ahead := not _flight_clear(me, feet, feet + flat.limit_length(4.0))
		# Use the clear stretch while climbing; under a lip, wait before building level speed.
		_flight_way = Vector3.ZERO if blocked_ahead and cmd.ascend else _open_heading(me, flat)
		if blocked_ahead and feet.y < _ceiling - 1.5:
			cmd.ascend = climb_room
	_move = _braked_wish(me, _flight_way)
	if phase != "land":
		return
	# Leaving under their eyes: weave, and come down on the way where nothing is below.
	if sees and flat.length_squared() > 25.0 and _move != Vector3.ZERO:
		if _time >= _weave_at:
			_weave_at = _time + rng.randf_range(0.5, 0.9)
			side = -side
		var way := flat.normalized().rotated(Vector3.UP, 0.6 * side) * 4.0
		if _within(feet + way).is_equal_approx(feet + way) and _flight_clear(me, feet, feet + way):
			_move = way
	if not cmd.ascend and feet.y > _post.y + 2.5 and _clear(me, feet, feet + _move.limit_length(3.0) + Vector3.DOWN * 2.5):
		_set_descend(cmd, true)


# Holds ascend until the rise will carry to that height. Returns whether there is room overhead.
func _climb_to(cmd: PlayerCommand, me: Player, height: float) -> bool:
	var rise_stop := pow(maxf(me.velocity.y, 0.0), 2) / (2.0 * Tuning.FLIGHT_VERTICAL_DECELERATION)
	var room := _clear(me, me.get_eye_position(), me.get_eye_position() + Vector3.UP * 1.5)
	cmd.ascend = room and me.global_position.y + rise_stop < height
	return room


# The share of a tank a flight between two places takes, on the safe side.
func _fuel_to(from: Vector3, to: Vector3) -> float:
	return (_flat(to - from).length() / (Tuning.FLIGHT_SPEED * 0.8)
		+ maxf(0.0, to.y - from.y) / Tuning.FLIGHT_RISE_SPEED + 0.4) / Tuning.FLIGHT_FUEL_TIME


# ---- the attack run: round the climber from above, firing, never the same way for long

func _plan_range() -> float:
	return float(JET_PLANS[_plan].range) + _range_bias


func _may_raid(me: Player, foe: Player) -> bool:
	if foe == null or not sees or _seen_for < reaction() or _time < _raid_after:
		return false
	if _flat(_last_known - me.global_position).length_squared() > 32.0 * 32.0 or me.carbine.weapon == Tuning.Weapon.KNIFE:
		return false
	if health < 90 and health < _foe_health and _spotted > 0.3 and rng.randf() < skill:
		# Worn down and looked straight at: not now.
		_raid_after = _time + 1.0
		return false
	_refuge = _landing(me)
	_refuge_at = _time + 0.35
	return me.jetpack.fuel > _fuel_to(me.global_position, _refuge) + 0.25


func _start_raid() -> void:
	enter("raid")
	_raid_hp = health
	_raid_time = float(JET_PLANS[_plan].burn) * lerpf(0.55, 1.0, skill) * rng.randf_range(0.8, 1.2)
	if health < HURT_HEALTH:
		_raid_time *= 0.6
	_weave_at = 0.0
	_nav_timer = 0.0


# A climber on its way out, quicker than it can be hit from here.
func _fleeing(me: Player) -> bool:
	var to := _flat(_last_known - me.global_position)
	return _known_age < 0.8 and _last_velocity.length_squared() > 81.0 and to.length() > _plan_range() \
		and _last_velocity.dot(to) > 0.0


func _raid(cmd: PlayerCommand, me: Player, foe: Player) -> void:
	var feet := me.global_position
	if _time >= _refuge_at:
		_refuge_at = _time + 0.35
		_refuge = _landing(me)
	var chasing := _fleeing(me)
	var low := me.jetpack.fuel < _fuel_to(feet, _refuge) + 0.12
	var beaten := _raid_hp - health >= lerpf(90.0, 32.0, skill) and health < _foe_health
	var finishing := sees and _foe_health < minf(health, 80.0)
	if low or beaten or since_seen > 1.2 or (phase_time > _raid_time and not chasing and not finishing):
		_raid_after = _time + rng.randf_range(0.6, 1.4) * lerpf(4.0, 1.0, skill)
		_nav_timer = 0.0
		if since_seen > 1.2 and not low and not beaten and me.jetpack.fuel > 0.5:
			_next_post(me, false) # lost it: on to where it went
			enter("cruise")
		else:
			_post = _refuge
			_post_since = _time
			enter("land")
		_travel(cmd, me)
		return
	if _time >= _weave_at:
		_weave_at = _time + rng.randf_range(0.8, 1.7) * lerpf(2.0, 1.0, skill)
		_bob = rng.randf_range(-2.5, 2.5)
		_lean = rng.randf_range(-0.35, 0.35)
		side = -side
		if _known_age < 0.5 and rng.randf() < skill * 0.6:
			# Round towards its back, when it is not already looking this way.
			var away := _flat(feet - _last_known)
			var off := _foe_facing.signed_angle_to(away, Vector3.UP)
			if absf(off) > 0.5:
				side = -signf(off)
	if _time >= _nav_timer:
		_nav_timer = _time + 0.12
		_flight_way = _raid_heading(me, chasing)
	_move = _flight_way
	var height := minf(maxf(_last_known.y, 0.0) + float(JET_PLANS[_plan].height) + _bob, _ceiling - 0.8)
	_climb_to(cmd, me, height if _flight_way != Vector3.ZERO else _ceiling - 0.8)
	if not cmd.ascend and feet.y > height + 1.0 and _clear(me, feet, feet + Vector3.DOWN * 3.0):
		_set_descend(cmd, true)


# Sideways to the climber, in or out to the range of the plan, where there is room and it stays in sight.
func _raid_heading(me: Player, chasing: bool) -> Vector3:
	var feet := me.global_position
	var centre := _last_known + _flat(_last_velocity) * 0.4
	var to := _flat(centre - feet)
	var ahead := to.normalized()
	var pull := clampf((to.length() - _plan_range()) / 6.0 + _lean, -1.0, 1.6 if chasing else 1.0)
	var speed := _flat(me.velocity).length()
	var length := speed * speed / (2.0 * Tuning.FLIGHT_TURN_BRAKE) + 2.5
	var spare := Vector3.ZERO
	for turn: float in [side, -side]:
		# With the view on the climber, UP x ahead is to the left.
		var way := (Vector3.UP.cross(ahead) * turn * (0.5 if chasing else 1.0) + ahead * pull).normalized()
		var next := feet + way * length
		if not _within(next).is_equal_approx(next) or not _flight_clear(me, feet, next):
			continue
		if _clear(me, next + Vector3.UP * Tuning.STAND_EYE, _last_known + Vector3.UP * 1.1):
			side = turn
			return way * length
		if spare == Vector3.ZERO:
			spare = way * length
	return spare if spare != Vector3.ZERO else _open_heading(me, ahead * signf(pull) * 4.0)


# ---- the jetpack on a roof: refuel behind cover, look out, fire, be gone

func _takeoff_fuel(me: Player) -> float:
	if _fled or _known_age < 1.0 and me.global_position.distance_squared_to(_last_known) < 49.0:
		return 0.4
	if _bare:
		return 0.5
	return 0.65 if sees else lerpf(0.95, 0.8, skill)


func _perch(cmd: PlayerCommand, me: Player) -> void:
	var feet := me.global_position
	var plan: Dictionary = JET_PLANS[_plan]
	if phase != "perch":
		enter("perch")
		_peek = false
		_fled = false
		_bursts_here = 0
		_peeks_left = plan.peeks
		_peek_until = _time + rng.randf_range(0.7, 1.4) * lerpf(1.0, 0.4, skill)
		_post_until = _time + float(plan.stay) * rng.randf_range(0.7, 1.4) + (1.0 - skill) * 3.0
		_anchor = feet
		_still_since = _time
		_survey_roof(me)
	elif _time >= _survey_at:
		_survey_roof(me)
	if feet.distance_squared_to(_anchor) > 0.5:
		_anchor = feet
		_still_since = _time
	if _under_fire < 0.2 and not _fled:
		# Shot at: out of it, and the better the bot the sooner it is off this roof.
		_fled = true
		_peek = false
		_peek_until = _time + rng.randf_range(0.8, 1.4)
		_post_until = minf(_post_until, _time + lerpf(1.4, 0.0, skill))
	elif _peek and _bursts_here > 0:
		# Said its piece: the next look is from another place, or another roof.
		_bursts_here = 0
		_peek = false
		_peeks_left -= 1
		_peek_until = _time + rng.randf_range(0.4, 0.9)
		_survey_roof(me)
		if _peeks_left <= 0:
			_post_until = minf(_post_until, _time)
	if _time >= _peek_until:
		_peek = not _peek
		_peek_until = _time + (rng.randf_range(0.7, 1.1) * lerpf(1.8, 1.1, skill) if _peek else rng.randf_range(0.5, 1.1))
	if (_time >= _post_until or _bare or _time - _still_since > 1.6) and me.jetpack.fuel >= _takeoff_fuel(me):
		_next_post(me, _time < _opening_until)
	if _bare:
		_move = _dodge(cmd, me)
	else:
		var to := _flat((_peek_at if _peek else _hide_at) - feet)
		if to.length_squared() > 0.12:
			_move = to.normalized()
			_rest_until = _time + rng.randf_range(0.15, 0.5)
		elif _peek:
			_move = _dodge(cmd, me)
		elif _time >= _rest_until:
			# Along the cover to its other end.
			var other := _hide_other
			_hide_other = _hide_at
			_hide_at = other
			if _flat(_hide_at - feet).length_squared() < 0.3:
				_move = _pace(cmd, me)
	if not sees and _known_age > 0.35:
		# Sweep the way they are likely to come.
		_look = me.get_eye_position().direction_to(_last_known + Vector3.UP).rotated(Vector3.UP,
			sin(_time * 1.7) * 0.9)


# Sorts the footing about it into what the climber can see and what it cannot, from where it is thought to be.
func _survey_roof(me: Player) -> void:
	_survey_at = _time + 1.2
	var feet := me.global_position
	var theirs := _last_known + Vector3.UP * Tuning.STAND_EYE
	var turn := rng.randf() * TAU
	var near := INF
	var wide := -1.0
	var look := -INF
	_hide_at = Vector3.INF
	_peek_at = Vector3.INF
	for i in 9:
		var at := feet if i == 8 else _footing(me, Vector3.FORWARD.rotated(Vector3.UP, turn + TAU * i / 8.0), 3.0)
		var away := at.distance_squared_to(feet)
		if i < 8 and away < 0.5:
			continue
		if _clear(me, theirs, at + Vector3.UP * 1.1):
			var score := rng.randf() * 4.0 - sqrt(away)
			if score > look:
				look = score
				_peek_at = at
		elif away < near:
			near = away
			_hide_at = at
	_bare = _hide_at == Vector3.INF
	if _bare:
		return
	_hide_other = _hide_at
	for i in 8:
		var at := _footing(me, Vector3.FORWARD.rotated(Vector3.UP, turn + TAU * i / 8.0), 2.0)
		var gap := at.distance_squared_to(_hide_at)
		if gap > wide and not _clear(me, theirs, at + Vector3.UP * 1.1):
			wide = gap
			_hide_other = at
	if _peek_at == Vector3.INF:
		# Nothing to see from here: the edge towards them.
		_peek_at = _footing(me, _flat(_last_known - feet).normalized(), 3.5)


# In the open on a roof: across their line, one way and the other.
func _dodge(cmd: PlayerCommand, me: Player) -> Vector3:
	var across := Vector3.UP.cross(_flat(_last_known - me.global_position)).normalized()
	if _time >= _weave_at:
		_weave_at = _time + rng.randf_range(0.35, 0.9)
		side = -side
	for turn: float in [side, -side]:
		if _flat(_footing(me, across * turn, 1.0) - me.global_position).length_squared() > 0.8:
			side = turn
			return across * turn
	return _pace(cmd, me)


# Shifting about on a roof; where there is no room to, a hop.
func _pace(cmd: PlayerCommand, me: Player) -> Vector3:
	var turn := floorf(_time / 0.8) * 2.4
	for i in 4:
		var way := Vector3.FORWARD.rotated(Vector3.UP, turn + PI * 0.5 * i)
		if _flat(_footing(me, way, 1.5) - me.global_position).length_squared() > 0.6:
			return way
	cmd.jump_pressed = me.mode == Player.Mode.GROUND
	return Vector3.ZERO


# The farthest point that way still on the same roof.
func _footing(me: Player, way: Vector3, reach: float) -> Vector3:
	var feet := me.global_position
	var best := feet
	var at := 0.5
	while at <= reach:
		var next := feet + way * at
		var lip := next + way * 0.45
		if not _clear(me, feet + Vector3.UP * 0.5, next + way * 0.5 + Vector3.UP * 0.5) \
				or _clear(me, lip + Vector3.UP * 0.4, lip + Vector3.DOWN * 0.4):
			break
		best = next
		at += 0.5
	return best


# Weighs a few roofs: a look at where they are thought to be, height, cover, their blind side, and not
# where it has just been.
func _next_post(me: Player, opening: bool) -> void:
	var feet := me.global_position
	var posts := _streets.posts
	var theirs := _last_known + Vector3.UP * 1.1
	var ahead := _flat(_last_known - feet).normalized()
	var fuel := me.jetpack.fuel - 0.1
	var hurt := health < HURT_HEALTH
	var want := _plan_range() + (4.0 if hurt else 0.0)
	var behind := float(JET_PLANS[_plan].behind) * skill if _known_age < 3.0 else 0.0
	var noise := lerpf(10.0, 3.0, skill)
	var best := Vector3.INF
	var best_score := -INF
	for n in POST_TRIES:
		var index := rng.randi_range(0, posts.size() - 1)
		var at := posts[index]
		var away := _flat(at - feet).length()
		if away < 6.0 or _fuel_to(feet, at) > fuel:
			continue
		var range_to := _flat(at - _last_known).length()
		var score := rng.randf() * noise + mini(_streets.cover[index], 4) * (2.0 if hurt else 1.2) \
			+ minf(at.y - _last_known.y, 8.0) * 0.45 - absf(range_to - want) * 0.35 - away * 0.06
		if range_to < 7.0:
			score -= 8.0
		if behind > 0.0:
			score -= _foe_facing.dot(_flat(at - _last_known).normalized()) * behind
		for used in _recent_posts:
			if at.distance_squared_to(used) < 100.0:
				score -= 4.0
		if _death_place != Vector3.INF and at.distance_squared_to(_death_place) < 144.0:
			score -= 6.0
		if opening:
			var off := absf(ahead.signed_angle_to(_flat(at - feet), Vector3.UP) - OPENING_ANGLES[_opening_index])
			score += 16.0 - off * 24.0 - absf(away - 18.0) * 0.3
		if score <= best_score - 4.0:
			continue
		if _clear(me, at + Vector3.UP * Tuning.STAND_EYE, theirs) != hurt:
			score += 4.0
		if score > best_score:
			best_score = score
			best = at
	_post = best if best != Vector3.INF else _landing(me)
	_post_since = _time
	_recent_posts.append(_post)
	if _recent_posts.size() > 4:
		_recent_posts.remove_at(0)
	if phase == "perch":
		enter("takeoff")


# Hurt: out of their sight, by the nearest way.
func _take_cover(me: Player) -> void:
	_raid_after = _time + rng.randf_range(2.0, 4.0)
	if me.jetpack.flying:
		_post = _landing(me)
		_post_since = _time
		_nav_timer = 0.0
		enter("land")
	elif me.jetpack.fuel >= 0.4:
		_next_post(me, false)


func _cut_engine(cmd: PlayerCommand) -> void:
	# A normal double tap, including a release tick. Preserve the window if we were diving.
	if _cut_stage == 0:
		cmd.descend = not _descending
		_cut_stage = 2 if cmd.descend else 1
	elif _cut_stage == 1:
		cmd.descend = true
		_cut_stage = 2
	else:
		cmd.descend = not _descending


func _flight_turning(me: Player) -> bool:
	var momentum := _flat(me.velocity)
	return momentum.length_squared() > Tuning.FLIGHT_TURN_SPEED * Tuning.FLIGHT_TURN_SPEED \
		and (_move.is_zero_approx() or momentum.angle_to(_move) > Tuning.FLIGHT_TURN_ANGLE * 0.6)


func _braked_wish(me: Player, to: Vector3) -> Vector3:
	var speed := _flat(me.velocity).length()
	var stop := speed * speed / (2.0 * Tuning.FLIGHT_GLIDE_DECELERATION)
	if to.length() <= maxf(0.65, stop + speed * get_physics_step()):
		return Vector3.ZERO
	return to


func _open_heading(me: Player, to: Vector3) -> Vector3:
	var feet := me.global_position
	var momentum := _flat(me.velocity)
	var speed := momentum.length()
	var braking := speed * speed / (2.0 * Tuning.FLIGHT_TURN_BRAKE) + 1.2
	if speed > Tuning.FLIGHT_TURN_SPEED and not _flight_clear(me, feet, feet + momentum.normalized() * braking):
		return Vector3.ZERO
	for turn: float in FLIGHT_HEADINGS:
		var way := to.rotated(Vector3.UP, turn * side).limit_length(braking + 3.0)
		if _flight_clear(me, feet, feet + way):
			return way
	return Vector3.ZERO


func _flight_clear(me: Player, from: Vector3, to: Vector3) -> bool:
	var margin := _flat(to - from).normalized().cross(Vector3.UP) * (Tuning.BODY_RADIUS + 0.12)
	return _clear(me, from + margin + Vector3.UP * 0.25, to + margin + Vector3.UP * 0.25) \
		and _clear(me, from - margin + Vector3.UP * 1.4, to - margin + Vector3.UP * 1.4)


# ---- the climber

func _climber(cmd: PlayerCommand, me: Player, foe: Player) -> void:
	var feet := me.global_position
	var mode := me.mode
	var on_wall := mode == Player.Mode.WALL
	var normal := me.wall_n
	if not scripted:
		if _time < _escape_until:
			_move = _escape_way
			return
		if phase == "reel":
			_reel_in(cmd, me)
			return
		_ambush(me, foe)
		if phase not in ["wait", "strike"] and _plan_reel(me):
			_reel_in(cmd, me)
			return
		if phase in ["wait", "strike"]:
			_lie(cmd, me)
			return
		var over := phase_time > float(LIMITS.get(phase, 2.0))
		var trick := phase in WALL_PLAN
		var opening := phase == "route" and _time < _opening_until and _known_age >= STALE
		if phase == "route" and (over and not opening or _flat(_patrol - feet).length_squared() < 4.0):
			enter("approach")
			goal = Vector3.ZERO
		if phase == "approach":
			if on_wall:
				enter(_next_trick(me))
				goal = Vector3.ZERO
			elif phase_time > float(LIMITS.approach):
				# Its own clock: a route that just timed out must not restart at once.
				_start_route()
		elif phase == "roof":
			if over or done:
				_start_route()
		elif trick:
			# Whatever a trick came to, the next one is due: at once on a wall, else after finding one.
			var move := phase in ["dash", "leap", "transfer"]
			var off := not on_wall and mode != Player.Mode.TRANSFER
			var ended := over or done
			ended = ended or (move and _pressed and mode != Player.Mode.TRANSFER and phase_time > 0.25)
			ended = ended or (off and phase_time > (0.1 if move else 0.3))
			var roofed := off and mode == Player.Mode.GROUND and feet.y > 2.0 and phase_time > 0.1
			if ended and on_wall:
				_tricks += 1
				if _tricks >= 2 and _hidden_here(me):
					_lie_in_wait()
					return
			if ended or roofed:
				if roofed:
					enter("roof")
				elif on_wall:
					enter(_next_trick(me))
				else:
					enter("approach")
				goal = Vector3.ZERO
	if _fresh:
		_fresh = false
		_start = feet
		_start_wall = normal
		if not scripted and phase == "corner" and on_wall:
			side = _near_corner(me)
	on_wall = mode == Player.Mode.WALL
	var across := Vector3.UP.cross(normal).normalized() * side
	match phase:
		"route":
			if feet.y < 1.5:
				_move = _street_walk(me, _patrol)
			else:
				# The street graph means nothing up here: straight off, hopping what catches the feet.
				_move = _walk(me, _patrol)
				if mode == Player.Mode.GROUND and phase_time > 0.3 and _flat(me.velocity).length_squared() < 1.0:
					cmd.jump_pressed = true
					side = -side
		"approach":
			_approach(cmd, me, foe)
		"climb", "top":
			if on_wall:
				_look = -normal
				cmd.move = Vector2(0.0, -1.0)
				done = phase == "climb" and feet.y - _start.y > 3.0
		"hang":
			if on_wall and fposmod(phase_time, 0.7) > 0.5:
				_along = across if fposmod(phase_time, 1.4) < 0.7 else -across
		"corner":
			if on_wall:
				# Looking along the wall and pressing ahead and inward leads round the edge.
				var way := Vector3.UP.cross(_start_wall).normalized() * side
				_look = way
				var facing := Vector3(me.get_aim_direction().x, 0.0, me.get_aim_direction().z).normalized()
				if facing.dot(way) > 0.9:
					_move = way if is_zero_approx(me.wall_climber._peek_side) else way - _start_wall
				if not scripted and phase_time > 0.65 and feet.distance_squared_to(_start) < 0.25 and not _pressed:
					side = -side
					_pressed = true
				done = normal.dot(_start_wall) < 0.5 and not me.wall_climber._rounding_corner
				# A corner that goes nowhere is dropped for the next trick.
				done = done or (not scripted and phase_time > 1.0 and feet.distance_squared_to(_start) < 0.25)
		"dash":
			if on_wall and not _pressed and is_equal_approx(me.transfer_ready, 1.0):
				_look = -normal
				if me.get_aim_direction().dot(-normal) > 0.96 and phase_time > 0.15:
					# Dash the way the wall goes on; off a narrow face it only catches the next one.
					if not _wall_beside(me, side):
						side = -side
					if _wall_beside(me, side):
						cmd.move = Vector2(side, 0.0)
						cmd.jump_pressed = true
						_pressed = true
					else:
						done = true
		"leap":
			if on_wall and not _pressed:
				_look = (normal * 0.35 + Vector3.UP).normalized()
				if me.pitch > 1.0 and phase_time > 0.2:
					cmd.jump_pressed = true
					_pressed = true
		"transfer":
			if on_wall and not _pressed:
				if not _has_target:
					if scripted:
						_has_target = goal != Vector3.ZERO
						done = not _has_target
					else:
						if _scan < 0:
							_start_scan(true)
							_scan_transfers(me)
						if _step_scan(me):
							goal = _scan_best
							_has_target = goal != Vector3.ZERO
							_target_until = _time + 0.65
							done = not _has_target
				if _has_target:
					_look = me.get_eye_position().direction_to(goal)
					if me.wall_ctx == "TRANSFER" and me.get_aim_direction().dot(_look) > 0.995 and phase_time > 0.2:
						cmd.grab_pressed = true
						_pressed = true
					elif not scripted and me.wall_ctx != "TRANSFER" and _time > _target_until:
						_has_target = false # no way to it from here: look for another
		"hold":
			_look = me.get_aim_direction()
		"face":
			_look = goal
		"roof":
			_move = _street_walk(me, _last_known)


# A far wall well on the way to where it wants to be, the higher the better: one look at it a tick.
func _plan_reel(me: Player) -> bool:
	if _time < _reel_after or me.wall_climber.long_ready() < 1.0 or me.mode == Player.Mode.TRANSFER \
			or me.arm_phase != Player.ArmPhase.NONE:
		return false
	var feet := me.global_position
	var to := _flat((_patrol if phase == "route" and _patrol != Vector3.ZERO else _last_known) - feet)
	if to.length() < REEL_NEAR + 2.0:
		_reel_after = _time + 0.5
		return false
	if _reel_scan == 0:
		_scan_score = -INF
	var yaw: float = REEL_YAWS[_reel_scan % REEL_YAWS.size()]
	var pitch: float = REEL_PITCHES[_reel_scan / REEL_YAWS.size()]
	_reel_scan += 1
	var eye := me.get_eye_position()
	var way := (to.normalized().rotated(Vector3.UP, yaw) + Vector3.UP * tan(pitch)).normalized()
	var hit := _ray(me, eye, eye + way * REEL_FAR)
	if not hit.is_empty() and (hit["collider"] as CollisionObject3D).collision_layer & Tuning.CLIMBABLE_LAYER != 0:
		var at: Vector3 = hit["position"]
		var gain := to.length() - _flat(feet + to - at).length()
		var score := gain + minf(at.y, 12.0) * 0.6 + rng.randf() * 3.0
		if eye.distance_to(at) >= REEL_NEAR and gain > 7.0 and absf((hit["normal"] as Vector3).y) < 0.1 and score > _scan_score:
			_scan_score = score
			goal = at
	if _reel_scan < REEL_YAWS.size() * REEL_PITCHES.size():
		return false
	_reel_scan = 0
	if _scan_score == -INF:
		_reel_after = _time + 1.0
		return false
	var at := goal
	enter("reel")
	goal = at
	_reel_after = _time + (0.2 if reel_often else rng.randf_range(4.0, 7.0))
	return true


# Aims the claw, holds the key while it flies and pulls, and fights on during the ride.
func _reel_in(cmd: PlayerCommand, me: Player) -> void:
	var climber := me.wall_climber
	var riding := climber.is_long_reach() and climber.claw_phase(0) != &"broken" and climber.claw_phase(1) != &"broken"
	if riding:
		if not _has_target:
			_has_target = true
			long_reaches += 1
		cmd.grab = true
	elif _has_target or phase_time > (0.9 if not _pressed else float(LIMITS.reel)) or climber.long_ready() < 1.0:
		# There, broken, or never got away. From a wall it goes on up to the roof more often than not.
		var climbs := me.mode == Player.Mode.WALL
		enter(("top" if rng.randf() < 0.6 else _next_trick(me)) if climbs else "approach")
		goal = Vector3.ZERO
		return
	else:
		_look = me.get_eye_position().direction_to(goal)
		if _pressed or me.get_aim_direction().dot(_look) > 0.9985:
			cmd.grab = true
			cmd.grab_pressed = not _pressed
			_pressed = true
	if me.mode == Player.Mode.GROUND:
		_move = _walk(me, goal)


# Without news it keeps to the walls; in a fight it takes its moves in turn.
func _next_trick(me: Player) -> String:
	if _known_age >= STALE:
		if me.global_position.y < 3.5 and rng.randf() < 0.6:
			return "climb"
		return SEARCH_PLAN[rng.randi_range(0, SEARCH_PLAN.size() - 1)]
	_step = (_step + (2 if rng.randf() < 0.3 else 1)) % WALL_PLAN.size()
	return WALL_PLAN[_step]


# Whether the held wall goes on for a couple of metres to that side.
func _wall_beside(me: Player, way: float, distance := 2.0) -> bool:
	var from := me.global_position + Vector3.UP * 0.9 + Vector3.UP.cross(me.wall_n).normalized() * way * distance
	return not _clear(me, from, from - me.wall_n * (Tuning.WALL_TRACK_REACH + 0.2))


func _near_corner(me: Player) -> float:
	for distance: float in [1.0, 2.5, 4.0, 6.0]:
		if not _wall_beside(me, side, distance):
			return side
		if not _wall_beside(me, -side, distance):
			return -side
	return side


func _approach(cmd: PlayerCommand, me: Player, _foe: Player) -> void:
	if me.mode == Player.Mode.WALL or me.mode == Player.Mode.TRANSFER:
		return
	if not scripted:
		if _scan < 0 and (not _has_target or fposmod(phase_time, 0.8) < get_physics_step()):
			_start_scan(false)
		if _scan >= 0 and _step_scan(me):
			goal = _scan_best
			_has_target = goal != Vector3.ZERO
	if goal == Vector3.ZERO:
		_move = _walk(me, _last_known)
		return
	_look = me.get_eye_position().direction_to(goal)
	if me.wall_ctx == "GRAB" and me.get_aim_direction().dot(_look) > 0.99:
		cmd.grab_pressed = true
	elif me.mode == Player.Mode.GROUND:
		_move = _walk(me, goal)


func _start_scan(leaving: bool) -> void:
	_scan = 0
	_scan_leaving = leaving
	_scan_best = Vector3.ZERO
	_scan_score = -INF


func _scan_transfers(me: Player) -> void:
	var eye := me.get_eye_position()
	for pair: Array in _transfers:
		for end: int in [0, 2]:
			var at: Vector3 = pair[end]
			var normal: Vector3 = pair[end + 1]
			if eye.distance_squared_to(at) < pow(Tuning.TRANSFER_REACH - 0.2, 2) \
					and me.wall_n.dot(normal) < 0.5 and (eye - at).dot(normal) > 0.5 \
					and _clear(me, eye, at + normal * 0.1):
				_scan_best = at
				_scan_score = 8.0
				return


## Looks round for a climbable face, a few candidates a tick: hidden from where the foe was, at a
## good range from it. True once all have been seen and _scan_best holds the choice.
func _step_scan(me: Player) -> bool:
	var eye := me.get_eye_position()
	# The wall being held is no place to transfer to, round whichever side of it.
	var held := RID()
	if _scan_leaving and me.wall_n != Vector3.ZERO:
		var chest := me.global_position + Vector3.UP * 0.9
		held = _ray(me, chest, chest - me.wall_n * (Tuning.WALL_TRACK_REACH + 0.1)).get("rid", RID())
	var theirs := _last_known + Vector3.UP * Tuning.STAND_EYE
	for n in SCAN_PER_TICK:
		var pitch: float = [-0.3, 0.05, 0.4][_scan % 3]
		var yaw := TAU * floorf(_scan / 3.0) / 20.0
		_scan += 1
		var direction := Basis.from_euler(Vector3(pitch, yaw, 0.0)) * Vector3.FORWARD
		var hit := _ray(me, eye, eye + direction * (Tuning.TRANSFER_REACH - 0.5))
		if not hit.is_empty():
			var normal: Vector3 = hit["normal"]
			var at: Vector3 = hit["position"]
			var collider := hit["collider"] as CollisionObject3D
			var usable: bool = absf(normal.y) <= 0.1 and collider.collision_layer & Tuning.CLIMBABLE_LAYER != 0 \
				and at.y >= 1.5 and hit["rid"] != held
			if usable and _scan_leaving:
				usable = eye.distance_to(at) >= 2.5 and (me.wall_n == Vector3.ZERO or normal.dot(me.wall_n) <= 0.9)
			if usable:
				var score := rng.randf() * 3.0 + minf(at.y, 8.0) * 0.3
				if not _clear(me, theirs, at + normal * Tuning.WALL_STANDOFF):
					score += 12.0 if health < HURT_HEALTH else 8.0
				score -= absf(at.distance_to(_last_known) - 13.0) * 0.35
				# Below them, and behind the way they were going.
				score += clampf(_last_known.y + 1.0 - at.y, -4.0, 2.0)
				if _last_velocity.length_squared() > 4.0:
					score -= _last_velocity.normalized().dot(_flat(at - _last_known).normalized()) * 3.0
				if _known_age >= STALE:
					# Hunting: each wall should be nearer to them than the last.
					score += clampf(_flat(_last_known - eye).length() - _flat(_last_known - at).length(), -12.0, 12.0) * 0.5
				if not _scan_leaving:
					score -= eye.distance_to(at) * 0.45
				if _time < _opening_until + 4.0:
					# Still on the opening: walls along its way.
					score -= _flat(at - _opening_way).length() * 0.3
				if _death_place != Vector3.INF and at.distance_squared_to(_death_place) < 100.0:
					score -= 5.0
				if score > _scan_score:
					_scan_score = score
					_scan_best = at
		if _scan >= 60:
			_scan = -1
			return true
	return false


# ---- the climber's ambush

func _hidden_here(me: Player) -> bool:
	return not sees and not _clear(me, _last_known + Vector3.UP * Tuning.STAND_EYE, me.global_position + Vector3.UP * 1.1)


func _lie_in_wait() -> void:
	enter("wait")
	_tricks = 0
	_wait_for = rng.randf_range(1.5, 4.5)
	_scan = -1


# Out of sight again: round a corner or over to another face, in turn.
func _break_off(me: Player) -> void:
	var next := "route"
	if me.mode == Player.Mode.WALL:
		_breaks += 1
		next = "corner" if _breaks % 2 == 1 else "transfer"
	enter(next)
	goal = Vector3.ZERO
	_tricks = 0
	if next == "route":
		_patrol = _cover_point(me)


func _behind_of(me: Player, foe: Player) -> bool:
	var facing := foe.get_aim_direction()
	var to := me.global_position - foe.global_position
	return Vector2(facing.x, facing.z).normalized().dot(Vector2(to.x, to.z).normalized()) < -cos(Tuning.KNIFE_BACK_ANGLE)


# Whether the foe is in no state to answer: landed, coming down, facing elsewhere, or on top of us.
func _committed(me: Player, foe: Player) -> bool:
	var away := me.global_position - foe.global_position
	var distance := away.length()
	if distance < 8.0:
		return true
	if distance > 28.0:
		return false
	return (foe.mode == Player.Mode.GROUND or foe.velocity.y < -3.0
		or foe.get_aim_direction().angle_to(away) > deg_to_rad(65.0))


# When to open fire and when to break off.
func _ambush(me: Player, foe: Player) -> void:
	var ready := foe != null and sees and _seen_for >= reaction()
	# Found out, or shot: no point in lying still.
	var found := _spotted > 0.35 or _under_fire < 0.6
	if phase == "strike":
		var broken := _strikes_hp - health >= 50 or since_seen > 0.8
		# The better the bot, the sooner it is gone again.
		if broken or phase_time > _strike_time or _under_fire < 0.2 and skill > 0.65 and phase_time > 0.4:
			_break_off(me)
		return
	if _should_break(foe):
		_break_off(me)
		return
	if ready and (found or _committed(me, foe)):
		_opening = phase == "wait" and not found
		_strikes_hp = health
		_strike_time = rng.randf_range(0.8, 1.3) * lerpf(3.0, 1.6, skill)
		enter("strike")
		goal = me.global_position + Vector3.UP.cross(_flat(_last_known - me.global_position)).normalized() * side * 4.0
		_scan = -1
		return
	_hold_fire = true


# Braced on the wall (or crouched where it stands) with the weapon up.
func _lie(cmd: PlayerCommand, me: Player) -> void:
	if me.mode != Player.Mode.WALL:
		if me.mode == Player.Mode.TRANSFER:
			return
		# On a roof or the street: a strike may go on, but waiting is for walls.
		if phase == "wait" or (phase_time > 0.65 and not sees):
			_start_route()
		elif phase_time > 0.65 and me.mode == Player.Mode.GROUND:
			_move = _walk(me, goal)
		return
	# A hanging body shifts along the wall before long, the other way if that one is closed.
	if me.global_position.distance_to(_anchor) > 0.7:
		_anchor = me.global_position
		_still_since = _time
	elif _time - _still_since > 0.8:
		var across := _across(me) * side
		var turn := int((_time - _still_since) / 0.35) % 3
		# A narrow face may close both sides: then down, or back from the enemy under a deck.
		var last := Vector3.DOWN if absf(me.wall_n.y) < 0.9 else _flat(me.global_position - _last_known)
		_along = across if turn == 0 else (-across if turn == 1 else last)
	# Nothing comes: lie in wait somewhere else.
	if phase == "wait" and phase_time > _wait_for and not sees:
		_break_off(me)
	cmd.move = Vector2.ZERO


# ---- the jetpack's caution

# The nearest covered roof the tank still reaches, out of their sight if there is one, the ground only if
# there is none.
func _landing(me: Player) -> Vector3:
	var feet := me.global_position
	var theirs := _last_known + Vector3.UP * Tuning.STAND_EYE
	var fuel := me.jetpack.fuel - 0.04
	var best := Vector3(feet.x, 0.0, feet.z)
	var best_score := -INF
	for i in _streets.posts.size():
		var at := _streets.posts[i]
		if at.y > feet.y + 2.5:
			continue
		var away := _flat(at - feet).length()
		var score := mini(_streets.cover[i], 4) * 1.2 - away * 0.5 + at.y * 0.2
		if score + LANDING_HIDDEN <= best_score or _fuel_to(feet, at) > fuel:
			continue
		if not _clear(me, theirs, at + Vector3.UP * 1.1):
			score += LANDING_HIDDEN
		if score > best_score and _flight_clear(me, feet, Vector3(at.x, maxf(feet.y, at.y + 0.5), at.z)):
			best_score = score
			best = at
	return best


# ---- where to go
func _should_break(foe: Player) -> bool:
	if health >= HURT_HEALTH:
		_was_hurt = false
		return false
	if _was_hurt or foe == null:
		return false
	_was_hurt = true
	return true


func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


func _within(at: Vector3) -> Vector3:
	var limit := _bounds - Tuning.BODY_RADIUS - 0.4
	return Vector3(clampf(at.x, -limit, limit), at.y, clampf(at.z, -limit, limit))


func _lane_point() -> Vector3:
	var lanes: Array = _layout.LANES
	var lane: Array = lanes[rng.randi_range(0, lanes.size() - 1)]
	var at: Vector2 = (lane[0] as Vector2).lerp(lane[1], rng.randf())
	return Vector3(at.x, 0.0, at.y)


func _start_route() -> void:
	enter("route")
	goal = Vector3.ZERO
	_patrol = _last_known if _known_age < STALE else _lane_point()
	_street_until = 0.0


# A lane place with something overhead, and hidden from where they were.
func _cover_point(me: Player) -> Vector3:
	var best := _lane_point()
	var best_score := -INF
	for n in 8:
		var at := _lane_point()
		var chest := at + Vector3.UP * 1.1
		var score := rng.randf() * 2.0 - at.distance_to(me.global_position) * 0.08
		if not _clear(me, chest, chest + Vector3.UP * 8.0):
			score += 3.0
		if not _clear(me, chest, _last_known + Vector3.UP * Tuning.STAND_EYE):
			score += 3.0
		if score > best_score:
			best_score = score
			best = at
	return best


func _street_walk(me: Player, to: Vector3) -> Vector3:
	var feet := me.global_position
	if _time >= _street_until or _flat(_street_goal - to).length_squared() > 9.0:
		_street_until = _time + 1.0
		_street_goal = to
		_street_path = _streets.path(me.get_world_3d().direct_space_state, feet, to)
		_street_at = 0
	while _street_at < _street_path.size() and _flat(_street_path[_street_at] - feet).length_squared() < 1.6:
		_street_at += 1
	if _street_at < _street_path.size():
		return _walk(me, _street_path[_street_at])
	return _walk(me, to)

# Walks to a point, turning aside from what is in the way.
func _walk(me: Player, to: Vector3) -> Vector3:
	var flat := to - me.global_position
	flat.y = 0.0
	if flat.length_squared() < 1.0:
		flat = flat.rotated(Vector3.UP, PI * 0.5 * side)
	var way := flat.normalized()
	var knee := me.global_position + Vector3.UP * 0.6
	for turn: float in [0.0, 0.8, -0.8, 1.6, -1.6, 2.4]:
		var tried := way.rotated(Vector3.UP, turn * side)
		if _clear(me, knee, knee + tried * 1.5):
			return tried
	return -way


# Standing still too long: give up on whatever this was.
func _unstick(cmd: PlayerCommand, me: Player, delta: float) -> void:
	_anchor_time += delta
	if me.global_position.distance_squared_to(_anchor) > 0.36:
		_anchor = me.global_position
		_anchor_time = 0.0
	elif _anchor_time > 1.2:
		_break_loose(cmd, me)


func _break_loose(cmd: PlayerCommand, me: Player) -> void:
	_anchor_time = 0.0
	_start_route()
	_escape_until = _time + 0.55
	_escape_way = me.wall_n if me.mode == Player.Mode.WALL else _open_footing(me)
	if me.mode == Player.Mode.GROUND:
		cmd.jump_pressed = true
	elif me.mode == Player.Mode.WALL:
		cmd.jump_pressed = true
		cmd.move = Vector2.ZERO


func _open_footing(me: Player) -> Vector3:
	var feet := me.global_position
	var away := -_flat(me.get_aim_direction()).normalized()
	for turn: float in [0.0, 0.8, -0.8, 1.6, -1.6, PI]:
		var way := away.rotated(Vector3.UP, turn)
		if _flight_clear(me, feet, feet + way * 3.0):
			return way
	return away


func get_physics_step() -> float:
	return 1.5 / Engine.physics_ticks_per_second * maxf(Engine.time_scale, 0.01)


func _ray(me: Player, from: Vector3, to: Vector3) -> Dictionary:
	_query.from = from
	_query.to = to
	_query.collision_mask = Tuning.LEVEL_MASK
	return me.get_world_3d().direct_space_state.intersect_ray(_query)


func _clear(me: Player, from: Vector3, to: Vector3) -> bool:
	return _ray(me, from, to).is_empty()
