extends RefCounted
## Sends local simulation commands through the same ordered actions as a duel client.

const DuelServer = preload("res://server/duel_server.gd")
const Duel = preload("res://match/duel.gd")
const Tuning = preload("res://core/tuning.gd")

var server: DuelServer
var peer: int
var life: int
var match_id: int
var _held := -1
var _shots: Dictionary[int, int] = {}


func spawn(new_life: int) -> void:
	life = new_life
	_held = -1
	_shots.clear()


func state(seq: int, snapshot: Dictionary) -> void:
	_equip(snapshot.weapon)
	server.receive_state(peer, match_id, life, seq, snapshot)


func fire(origin: Vector3, direction: Vector3, weapon: int) -> void:
	if _held == -1 and weapon in Duel.PRIMARIES:
		_equip(weapon)
	var sequence := 0
	if Tuning.WEAPONS[weapon].magazine > 0:
		sequence = _shots.get(weapon, 0) + 1
		_shots[weapon] = sequence
	server.queue_action(peer, match_id, life, DuelServer.Action.FIRE, [origin, direction, weapon, 0, sequence])


func reload(weapon: int) -> void:
	server.queue_action(peer, match_id, life, DuelServer.Action.RELOAD, [weapon])


func _equip(weapon: int) -> void:
	if weapon != _held:
		_held = weapon
		server.queue_action(peer, match_id, life, DuelServer.Action.EQUIP, [weapon])
