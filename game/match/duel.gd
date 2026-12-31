extends RefCounted

signal changed(state: Dictionary)
signal spawned(slot: int, rig: int, life_id: int)
signal health_changed(slot: int, hp: int)
signal eliminated(victim: int, killer: int)
signal ammo_changed(slot: int, ammo: int, weapon: int)

const Tuning = preload("res://core/tuning.gd")
const Maps = preload("res://arena/maps/maps.gd")
const MAX_HEALTH := 150
const Weapon = Tuning.Weapon
const DAMAGE: int = Tuning.WEAPONS[Weapon.RIFLE].damage
const HEAD_DAMAGE: int = Tuning.WEAPONS[Weapon.RIFLE].head
const PRIMARIES := [Weapon.RIFLE, Weapon.SNIPER]
# One knife, two attacks: they share the draw and the cooldown.
const KNIVES := [Weapon.KNIFE, Weapon.KNIFE_HEAVY]
# Automatic fire arrives unevenly over the internet, so allow most of one shot interval.
const SHOT_TOLERANCE := 0.08
# A stalled line delivers held shots together; this much of the stall is forgiven.
const MAX_LATE := 0.3
const SCORE_LIMIT := 5
const TARGET_SLOT := 2
const DEFAULT_MAP := Maps.DEFAULT

enum Shot { ACCEPTED, PHASE, WEAPON, DRAW, RELOAD, EMPTY, INTERVAL }

class Life:
	var id: int = 0
	var health: int = MAX_HEALTH
	# Indexed by Weapon.
	var ammo: Array[int] = []
	var next_shot: Array[float] = []
	var held: int = -1
	var equip_revision: int = 0
	var draw_at: float = 0.0
	var reload_at: float = INF
	var respawn_at: float = INF # the practice target only
	var late: float = 0.0 # how much early a shot may seem, after a stall
	var late_at: float = -INF
	var shot_at: float = -INF

	func _init() -> void:
		for weapon: int in Tuning.WEAPONS:
			ammo.append(Tuning.WEAPONS[weapon].magazine)
			next_shot.append(0.0)

var state: Dictionary = {
	"phase": "waiting", "match_id": 0, "time_left": 0.0, "sudden_death": false,
	"scores": [0, 0], "rigs": [0, 1], "health": [MAX_HEALTH, MAX_HEALTH],
	"present": [false, false], "winner": -1, "rematch_votes": [false, false],
	"practice": false, "map": DEFAULT_MAP,
}
var lives: Array[Life] = [Life.new(), Life.new(), Life.new()]
var primaries: Array[int] = [-1, -1] # -1: an older client, which equips its own
var _private: bool # a loopback server: its host, slot 0, may pick a rig
var _picked: int = -1 # the host's pick; it holds through rematches
var _serial: int = 0
var _now: float = 0.0
var _countdown: float = 3.0
var _match_time: float = 0.0 # seconds; 0 means no limit: the match runs until a score of five
var _respawn: float = 3.0
var _target_reset: float = 2.0
var _deadline: float = INF
var _round_at: float = INF # both players return to their spawns
var _next_update: float = 0.0


func configure(args: Dictionary) -> void:
	state.practice = args.has("practice")
	state.map = Maps.id(args.get("map", DEFAULT_MAP))
	_private = args.get("bind", "") == "127.0.0.1"
	_countdown = _duration(args, "countdown", 3.0)
	_match_time = _duration(args, "match-time", 0.0)
	_respawn = _duration(args, "respawn", 3.0)
	_target_reset = _duration(args, "target-reset", 2.0)


func _duration(args: Dictionary, key: String, fallback: float) -> float:
	var value: String = args.get(key, "")
	if value.is_valid_float() and is_finite(value.to_float()):
		return maxf(0.0, value.to_float())
	return fallback


func add_player(slot: int, primary: int = -1) -> void:
	primaries[slot] = primary
	state.present[slot] = true
	if state.practice or (state.present[0] and state.present[1]):
		_start(false)
	else:
		_publish()
		_spawn(slot)


# The next spawn carries it. Nothing can fire in a countdown, so there it changes hands at once.
func choose_primary(slot: int, primary: int) -> void:
	primaries[slot] = primary
	if state.phase == "countdown" and lives[slot].held in PRIMARIES:
		lives[slot].held = primary


func remove_player(slot: int) -> void:
	state.present[slot] = false
	state.match_id += 1
	state.phase = "waiting"
	state.time_left = 0.0
	state.sudden_death = false
	state.winner = -1
	state.scores = [0, 0]
	state.rigs = [0, 1] if _picked < 0 else [_picked, 1 - _picked]
	state.health = [MAX_HEALTH, MAX_HEALTH]
	state.rematch_votes = [false, false]
	lives = [Life.new(), Life.new(), Life.new()]
	_deadline = INF
	_round_at = INF
	_publish()
	for survivor in range(2):
		if state.present[survivor]:
			_spawn(survivor)


func _start(swap_rigs: bool) -> void:
	state.match_id += 1
	if swap_rigs and _picked < 0:
		state.rigs = [state.rigs[1], state.rigs[0]]
	state.scores = [0, 0]
	state.health = [MAX_HEALTH, MAX_HEALTH]
	state.winner = -1
	state.rematch_votes = [false, false]
	state.sudden_death = false
	state.phase = "playing" if state.practice else "countdown"
	state.time_left = 0.0 if state.practice else _countdown
	_deadline = INF if state.practice else _now + _countdown
	_round_at = INF
	_publish()
	for slot in range(2):
		if state.present[slot]:
			_spawn(slot)
	if state.practice:
		_spawn(TARGET_SLOT)


func _spawn(slot: int) -> void:
	_serial += 1
	var life := Life.new()
	life.id = _serial
	lives[slot] = life
	if slot == TARGET_SLOT:
		spawned.emit(slot, 0, life.id)
	else:
		life.held = primaries[slot]
		state.health[slot] = MAX_HEALTH
		spawned.emit(slot, state.rigs[slot], life.id)
		# The rifle goes last, for listeners that ignore the weapon.
		for weapon: int in [Weapon.PISTOL, Weapon.SNIPER, Weapon.RIFLE]:
			ammo_changed.emit(slot, life.ammo[weapon], weapon)
	health_changed.emit(slot, MAX_HEALTH)


func tick(delta: float) -> void:
	_now += delta
	if state.phase == "countdown" and _now >= _deadline:
		state.phase = "playing"
		state.time_left = _match_time
		_deadline = _now + _match_time if _match_time > 0.0 else INF
		_publish()
	elif state.phase == "playing" and _now >= _deadline:
		_deadline = INF
		state.time_left = 0.0
		if state.scores[0] == state.scores[1]:
			state.sudden_death = true
			_publish()
		else:
			_finish(0 if state.scores[0] > state.scores[1] else 1)

	if state.phase == "playing" and _now >= _round_at:
		_round_at = INF
		for slot in range(2):
			if state.present[slot]:
				_spawn(slot)

	if state.phase == "playing":
		for slot in range(lives.size()):
			var life := lives[slot]
			if _now >= life.respawn_at:
				_spawn(slot)
			elif _now >= life.reload_at:
				_finish_reload(slot)

	if _deadline < INF and _now >= _next_update:
		state.time_left = maxf(0.0, _deadline - _now)
		_publish()


func accepts_life(slot: int, match_id: int, life_id: int) -> bool:
	return (
		slot in [0, 1] and state.present[slot] and match_id == state.match_id
		and lives[slot].id == life_id and lives[slot].health > 0
	)


func equip(slot: int, weapon: int) -> bool:
	var life := lives[slot]
	if state.phase != "playing" or not Tuning.WEAPONS.has(weapon) or weapon == Weapon.KNIFE_HEAVY:
		return false
	if life.held == weapon:
		return true
	# A client that named no primary chooses it by its first equip.
	var initial_primary := life.held == -1 and weapon in PRIMARIES
	life.held = weapon
	life.equip_revision += 1
	life.draw_at = _now if initial_primary else _now + float(Tuning.WEAPONS[weapon].draw)
	life.reload_at = INF
	return true


func fire(slot: int, weapon: int = Weapon.RIFLE) -> Shot:
	var life := lives[slot]
	if state.phase != "playing":
		return Shot.PHASE
	if not Tuning.WEAPONS.has(weapon) or life.held != held_weapon(weapon):
		return Shot.WEAPON
	# It lasts while the trigger is worked. The interval still adds up, so the rate cannot rise.
	if _now - life.shot_at > 0.5 and _now - life.late_at > 0.5:
		life.late = 0.0
	life.shot_at = _now
	var slack := SHOT_TOLERANCE + life.late
	if _now + slack < life.draw_at:
		return Shot.DRAW
	if life.reload_at < INF:
		if _now + slack < life.reload_at:
			return Shot.RELOAD
		_finish_reload(slot, false)
	var spec: Dictionary = Tuning.WEAPONS[weapon]
	var needs_ammo: bool = spec.magazine > 0
	if needs_ammo and life.ammo[weapon] == 0:
		return Shot.EMPTY
	var next := life.next_shot[weapon]
	if _now + slack < next:
		return Shot.INTERVAL
	var ready_at: float = maxf(_now, next) + spec.interval
	life.next_shot[weapon] = ready_at
	if weapon in KNIVES:
		for knife: int in KNIVES:
			life.next_shot[knife] = ready_at
	if needs_ammo:
		life.ammo[weapon] -= 1
		ammo_changed.emit(slot, life.ammo[weapon], weapon)
	return Shot.ACCEPTED


func stalled(slot: int, quiet: float) -> void:
	var life := lives[slot]
	life.late = maxf(life.late, minf(quiet, MAX_LATE))
	life.late_at = _now


func reload(slot: int, weapon: int = Weapon.RIFLE) -> void:
	var life := lives[slot]
	if state.phase != "playing" or not Tuning.WEAPONS.has(weapon) or life.held != weapon or life.reload_at < INF:
		return
	if _now + SHOT_TOLERANCE < life.draw_at:
		return
	if weapon == Weapon.SNIPER and _now + SHOT_TOLERANCE < life.next_shot[weapon]:
		return
	var spec: Dictionary = Tuning.WEAPONS[weapon]
	if life.ammo[weapon] >= spec.magazine:
		return
	life.reload_at = _now + spec.reload


func _finish_reload(slot: int, report := true) -> void:
	var life := lives[slot]
	var weapon := life.held
	life.reload_at = INF
	life.ammo[weapon] = Tuning.WEAPONS[weapon].magazine
	if report:
		ammo_changed.emit(slot, life.ammo[weapon], weapon)


static func held_weapon(weapon: int) -> int:
	return Weapon.KNIFE if weapon == Weapon.KNIFE_HEAVY else weapon


## back only matters to a weapon with its own damage for it.
static func damage_of(head: bool, weapon: int = Weapon.RIFLE, back := false) -> int:
	var spec: Dictionary = Tuning.WEAPONS[weapon]
	if back and spec.has("back"):
		return spec.back
	return spec["head" if head else "damage"]


## Whether from stands within KNIFE_BACK_ANGLE of straight behind someone at feet facing yaw.
static func behind(from: Vector3, feet: Vector3, yaw: float) -> bool:
	var away := Vector3(from.x - feet.x, 0.0, from.z - feet.z)
	return away.length_squared() > 0.0001 and away.angle_to(Vector3.BACK.rotated(Vector3.UP, yaw)) <= Tuning.KNIFE_BACK_ANGLE


## Where a shot passes through the head of someone standing at feet, or INF.
static func head_point(feet: Vector3, height: float, origin: Vector3, end: Vector3) -> Vector3:
	var low := feet + Vector3.UP * (height - Tuning.HEAD_LOW)
	var high := feet + Vector3.UP * (height + Tuning.HEAD_HIGH)
	var near := Geometry3D.get_closest_points_between_segments(origin, end, low, high)
	return near[0] if near[0].distance_to(near[1]) <= Tuning.HEAD_RADIUS else Vector3.INF


func hit(victim: int, killer: int, head := false, weapon: int = Weapon.RIFLE, back := false) -> bool:
	var life := lives[victim]
	life.health = maxi(0, life.health - damage_of(head, weapon, back))
	if victim != TARGET_SLOT:
		state.health[victim] = life.health
	health_changed.emit(victim, life.health)
	if life.health > 0:
		return false
	if victim == TARGET_SLOT:
		life.respawn_at = _now + _target_reset
		return true
	life.reload_at = INF
	_round_at = _now + _respawn # an elimination ends the round
	state.scores[killer] += 1
	eliminated.emit(victim, killer)
	if state.scores[killer] >= SCORE_LIMIT or state.sudden_death:
		_finish(killer)
	else:
		_publish()
	return true


func vote(slot: int, match_id: int, life_id: int) -> void:
	if state.phase != "ended" or match_id != state.match_id or lives[slot].id != life_id:
		return
	state.rematch_votes[slot] = true
	if state.rematch_votes[0] and state.rematch_votes[1]:
		_start(true)
	else:
		_publish()


func choose_rig(slot: int, rig: int) -> void:
	if state.practice and rig in [0, 1]:
		state.rigs[slot] = rig
		_publish()
		_spawn(slot)
	elif _private and slot == 0 and rig in [0, 1]:
		# A practice duel: the bot takes the other rig, and both start again.
		_picked = rig
		state.rigs = [rig, 1 - rig]
		_round_at = INF
		_publish()
		for other in range(2):
			if state.present[other]:
				_spawn(other)


func _finish(winner: int) -> void:
	state.phase = "ended"
	state.winner = winner
	if _deadline < INF:
		state.time_left = maxf(0.0, _deadline - _now)
	_deadline = INF
	_publish()


func _publish() -> void:
	_next_update = _now + 0.1
	changed.emit(state.duplicate(true))
