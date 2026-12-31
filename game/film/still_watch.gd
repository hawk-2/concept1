extends RefCounted
## The rule that a living bot never stops moving, as a check: any second in which one stays within a metre is a
## breach. Only a mantle, the start of a claw's pull and a spawn are let off.

const Player = preload("res://player/player.gd")
const WINDOW := 1.0
const DISTANCE := 1.0
const CLAW_START := 0.5 # seconds a claw on its way or biting is let off

var breaches := 0 # separate stretches, not ticks
var longest := 0.0 # seconds within a metre of one place
var where := {} # what it was doing -> stretches

var _places := PackedVector3Array()
var _broken := false
var _root := Vector3.INF
var _rooted := 0.0
var _claw_time := 0.0


## A new life, or something the rule allows.
func clear() -> void:
	_places.clear()
	_broken = false
	_root = Vector3.INF


func watch(player: Player, doing: String, delta: float) -> void:
	if not player.alive:
		clear()
		return
	if player.rig == Player.Rig.CLIMBER:
		var climber := player.wall_climber
		var starting := player.claw_phase(0) in [&"flying", &"latched"] or player.claw_phase(1) in [&"flying", &"latched"]
		_claw_time = _claw_time + delta if starting else 0.0
		if not climber._mantle_path.is_empty() or starting and _claw_time <= CLAW_START:
			clear()
	var at := player.global_position
	if not _root.is_finite() or at.distance_squared_to(_root) >= DISTANCE * DISTANCE:
		_root = at
		_rooted = 0.0
	_rooted += delta
	longest = maxf(longest, _rooted)
	_places.append(at)
	if _places.size() <= roundi(WINDOW / delta):
		return
	var from := _places[0]
	_places.remove_at(0)
	for place in _places:
		if place.distance_squared_to(from) >= DISTANCE * DISTANCE:
			_broken = false
			return
	if not _broken:
		_broken = true
		breaches += 1
		var key := "%s mode %d" % [doing, player.mode]
		where[key] = int(where.get(key, 0)) + 1
