extends Node

signal message(peer: int, event: String, args: Array)
signal state_relay(peer: int, slot: int, match_id: int, life_id: int, state: Dictionary)

const Server = preload("res://server/duel_server.gd")
const Duel = preload("res://match/duel.gd")
const MAX_ROOMS := 8
const BUSY := "Servers are busy. Try again in a minute."
const SLOT_ARRAYS := [&"scores", &"rigs", &"health", &"present", &"rematch_votes"]

var _args: Dictionary
var _room_count: int = 0
var _by_peer: Dictionary[int, Server] = {}
# Two waiting players are paired immediately, so at most one room has a vacancy.
var _waiting: Server
var _mirrored: Dictionary[int, bool] = {}


func configure(args: Dictionary) -> void:
	_args = args.duplicate()
	_args["map"] = Duel.DEFAULT_MAP


static func create_room(parent: Node, args: Dictionary) -> Server:
	var world := SubViewport.new()
	world.own_world_3d = true
	world.render_target_update_mode = SubViewport.UPDATE_DISABLED
	parent.add_child(world)
	var room := Server.new()
	room.configure(args)
	world.add_child(room)
	return room


func room_for(peer: int) -> Server:
	return _by_peer.get(peer)


func admit(peer: int, primary := -1) -> bool:
	if _waiting == null:
		if _room_count >= MAX_ROOMS:
			message.emit(peer, "refused", [BUSY])
			return false
		_waiting = create_room(self, _args)
		_waiting.message.connect(_send_event)
		_waiting.state_relay.connect(_relay_state)
		_room_count += 1
		_by_peer[peer] = _waiting
		return _waiting.admit(peer, true, primary)
	var room := _waiting
	_waiting = null
	_by_peer[peer] = room
	return room.admit(peer, true, primary)


func drop(peer: int) -> void:
	var room := room_for(peer)
	if room == null:
		return
	_by_peer.erase(peer)
	_mirrored.erase(peer)
	room.drop(peer)
	if room.players == [0, 0]:
		_waiting = null
		_free_room(room)
	elif _waiting == null:
		_waiting = room
	else:
		_pair_survivors(room)


func _pair_survivors(source: Server) -> void:
	var destination := _waiting
	_waiting = null
	var from_slot := 1 - source.players.find(0)
	var to_slot := destination.players.find(0)
	var peer := source.players[from_slot]
	var client_slot := _client_slot(peer, from_slot)
	var primary := source.rules.primaries[from_slot]
	source.drop(peer)
	# The next match must have a new ID for both clients, including the one who moved.
	destination.rules.state.match_id = maxi(destination.rules.state.match_id, source.rules.state.match_id)
	_by_peer[peer] = destination
	if client_slot != to_slot:
		_mirrored[peer] = true
	else:
		_mirrored.erase(peer)
	destination.admit(peer, false, primary)
	_free_room(source)


func _free_room(room: Server) -> void:
	room.get_parent().queue_free()
	_room_count -= 1


func _client_slot(peer: int, slot: int) -> int:
	return 1 - slot if _mirrored.has(peer) else slot


func _relay_state(peer: int, slot: int, match_id: int, life_id: int, state: Dictionary) -> void:
	state_relay.emit(peer, _client_slot(peer, slot), match_id, life_id, state)


func _send_event(peer: int, event: String, args: Array) -> void:
	# Protocol 6 clients keep their slot for the whole connection.
	if _mirrored.has(peer):
		match event:
			"match":
				var state: Dictionary = args[0].duplicate()
				for key in SLOT_ARRAYS:
					var values: Array = state[key]
					state[key] = [values[1], values[0]]
				if state.winner >= 0:
					state.winner = 1 - state.winner
				args = [state]
			"spawn", "health", "shot", "hit", "heavy_swing":
				args = args.duplicate()
				args[0] = 1 - args[0]
			"eliminated":
				args = [1 - args[0], 1 - args[1]]
	message.emit(peer, event, args)
