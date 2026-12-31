extends Node
## Bot against bot over the real duel rules, with nothing drawn. Jetpack is slot 0, climber slot 1.
## godot --headless --fixed-fps 60 --path game res://film/bot_duel.tscn -- --duel-map=neon --duel-rounds=40 --duel-skill=0.5
## --duel-skill=a,b gives jetpack and climber their own. Also --duel-seed=N, --duel-log, --duel-sniper=jet|climb.

const FightBot = preload("res://film/fight_bot.gd")
const DuelCommands = preload("res://film/duel_commands.gd")
const Player = preload("res://player/player.gd")
const PlayerCommand = preload("res://player/player_command.gd")
const Tuning = preload("res://core/tuning.gd")
const DuelServer = preload("res://server/duel_server.gd")
const Maps = preload("res://arena/maps/maps.gd")
const PLAYER := preload("res://player/player.tscn")
const ARENA := preload("res://arena/arena.tscn")
const PEERS: Array[int] = [1, 2]
const NAMES: Array[String] = ["jetpack", "climber"]
const ROUND_LIMIT := 120.0
const OPENING_SECONDS := 10
const OPENING_ROUNDS := 20
const ROUTE_RADIUS := 7.0

var map := Maps.DEFAULT
var rounds := 40
var skills: Array[float] = [0.5, 0.5]
var seed_number := 0
var log_rounds := false
var sniper := ""

var _server: DuelServer
var _sims: Array[Player] = []
var _bots: Array[FightBot] = []
var _commands: Array[DuelCommands] = [DuelCommands.new(), DuelCommands.new()]
var _wins: Array[int] = [0, 0]
var _draws := 0
var _played := 0
var _length := 0.0
var _time := 0.0
var _seq := 0
var _winner := -1
var _state: Dictionary = {}
var _last_weapon := 0
var _kills := {} # "jetpack rifle" -> count
var _shots: Array[int] = [0, 0]
var _hits: Array[int] = [0, 0]
var _claw_hits := 0
var _claw_breaks := 0
var _still: Array[float] = [0.0, 0.0] # seconds in one place, now and at worst
var _still_worst: Array[float] = [0.0, 0.0]
var _still_at: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _cost := 0 # microseconds inside the bots
var _worst := 0
var _calls := 0
var _first := 0
var _search: Array[float] = [0.0, 0.0]
var _street: Array[float] = [0.0, 0.0]
var _exposed: Array[float] = [0.0, 0.0]
var _trace: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var _routes: Array[Array] = [[], []]
var _route_counts: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		var value := arg.get_slice("=", 1)
		if arg.begins_with("--duel-map="):
			map = Maps.id(value)
		elif arg.begins_with("--duel-rounds="):
			rounds = value.to_int()
		elif arg.begins_with("--duel-skill="):
			skills[0] = value.get_slice(",", 0).to_float()
			skills[1] = value.get_slice(",", 1).to_float() if "," in value else skills[0]
		elif arg.begins_with("--duel-seed="):
			seed_number = value.to_int()
		elif arg.begins_with("--duel-sniper="):
			sniper = value
		elif arg == "--duel-log":
			log_rounds = true
	seed(11 + seed_number)
	Engine.physics_jitter_fix = 0.0
	Net.my_slot = -1
	var layout := Maps.layout(map)
	var arena := ARENA.instantiate()
	arena.set("layout", layout)
	add_child(arena)
	for slot in 2:
		_bots.append(FightBot.new(41 + slot + 100 * seed_number, skills[slot]))
		if sniper == NAMES[slot].substr(0, sniper.length()) and sniper != "":
			_bots[slot].primary = Tuning.Weapon.SNIPER
		var player := PLAYER.instantiate() as Player
		player.slot = slot
		player.flight_ceiling = layout.JET_CEILING
		add_child(player)
		_sims.append(player)
		player.carbine.shot.connect(_on_fire.bind(slot))
		player.reload_started.connect(_on_reload.bind(slot))
	var world := SubViewport.new()
	world.own_world_3d = true
	world.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(world)
	_server = DuelServer.new()
	_server.configure({"countdown": "0.1", "match-time": "100000", "respawn": "1000", "map": map})
	_server.message.connect(_on_message)
	world.add_child(_server)
	for slot in 2:
		_commands[slot].server = _server
		_commands[slot].peer = PEERS[slot]
		_server.admit(PEERS[slot])


func _on_message(peer: int, event: String, args: Array) -> void:
	var slot := PEERS.find(peer)
	match event:
		"ammo":
			_sims[slot].carbine.set_weapon_ammo(args[1], args[0])
		"damaged":
			_sims[slot].carbine.flinch(args[2])
	if peer != PEERS[0]:
		return # the rest goes to both alike
	match event:
		"match":
			_state = args[0]
			for commands in _commands:
				commands.match_id = _state.match_id
		"spawn":
			var who: int = args[0]
			_commands[who].spawn(args[3])
			_sims[who].respawn(args[1], args[2])
			_bots[who].reset(args[2])
		"health":
			if args[0] in [0, 1]:
				_bots[args[0]].on_health(args[1])
		"shot":
			_last_weapon = args[5]
			_shots[args[0]] += 1
			_hits[args[0]] += int(args[3])
			Net.shot_fired.emit(args[0], args[1], args[2], args[3], args[4], args[5], args[6])
		"claw_hit":
			_claw_hits += 1
			_claw_breaks += int(args[4])
			Net.claw_hit.emit(args[0], args[1], args[2], args[3], args[4], args[5])
		"eliminated":
			_sims[args[0]].set_alive(false)
			_winner = 1 - int(args[0])
			var how: String = "%s %s" % [NAMES[_winner], Tuning.WEAPONS[_last_weapon].name]
			_kills[how] = int(_kills.get(how, 0)) + 1


func _on_fire(origin: Vector3, direction: Vector3, weapon: int, slot: int) -> void:
	_commands[slot].fire(origin, direction, weapon)


func _on_reload(slot: int) -> void:
	_commands[slot].reload(_sims[slot].carbine.weapon)


func _physics_process(delta: float) -> void:
	var playing: bool = _state.get("phase") == "playing"
	for slot in 2:
		var sim := _sims[slot]
		if not sim.alive:
			continue
		var cmd := PlayerCommand.new()
		_seq += 1
		cmd.seq = _seq
		cmd.yaw = sim.yaw
		cmd.pitch = sim.pitch
		if playing:
			var from := Time.get_ticks_usec()
			_bots[slot].drive(cmd, sim, _sims[1 - slot], delta)
			var spent := Time.get_ticks_usec() - from
			_cost += spent
			# The first tick builds the shared route graph and roofs; keep it apart.
			if _calls == 0:
				_first = spent
			else:
				_worst = maxi(_worst, spent)
			_calls += 1
		sim.step(cmd, delta)
		if playing:
			_commands[slot].state(_seq, sim.get_net_state())
	if not playing:
		return
	_time += delta
	_measure(delta)
	if _winner >= 0 or _time >= ROUND_LIMIT:
		_end_round()


func _measure(delta: float) -> void:
	for slot in 2:
		if not _sims[slot].alive:
			continue
		if _sims[slot].global_position.distance_squared_to(_still_at[slot]) > 0.36:
			_still_at[slot] = _sims[slot].global_position
			_still[slot] = 0.0
		_still[slot] += delta
		_still_worst[slot] = maxf(_still_worst[slot], _still[slot])
		if _bots[slot]._known_age >= FightBot.STALE:
			_search[slot] += delta
			if _sims[slot].is_on_floor() and _sims[slot].global_position.y < 1.5:
				_street[slot] += delta
		if _sims[1 - slot].alive and _bots[1 - slot].sees and not _bots[slot].sees:
			_exposed[slot] += delta
		if _played < OPENING_ROUNDS and _trace[slot].size() < OPENING_SECONDS and _time + 0.0001 >= _trace[slot].size() + 1:
			_trace[slot].append(_sims[slot].global_position)


func _record_routes() -> void:
	for slot in 2:
		var trace := _trace[slot].duplicate()
		_trace[slot].clear()
		if trace.size() != OPENING_SECONDS:
			continue
		var best := -1
		var distance := ROUTE_RADIUS * ROUTE_RADIUS * OPENING_SECONDS
		for index in _routes[slot].size():
			var example: PackedVector3Array = _routes[slot][index]
			var sum := 0.0
			for sample in OPENING_SECONDS:
				sum += example[sample].distance_squared_to(trace[sample])
			if sum < distance:
				best = index
				distance = sum
		if best < 0:
			_routes[slot].append(trace)
			_route_counts[slot].append(1)
		else:
			_route_counts[slot][best] += 1


func _end_round() -> void:
	_record_routes()
	if _winner >= 0:
		_wins[_winner] += 1
	else:
		_draws += 1
	if log_rounds:
		print("round %d: %s after %.1f s" % [_played, NAMES[_winner] if _winner >= 0 else "draw", _time])
	_length += _time
	_played += 1
	_time = 0.0
	_winner = -1
	if _played < rounds:
		_server.rules._start(false)
		return
	set_physics_process(false)
	var decided := maxi(_wins[0] + _wins[1], 1)
	print("duel %s skill %.2f/%.2f seed %d: jetpack %d climber %d draws %d (jetpack %.1f%%), average round %.1f s" % [
		map, skills[0], skills[1], seed_number, _wins[0], _wins[1], _draws, 100.0 * _wins[0] / decided, _length / _played])
	print("  kills by %s, shots/hits jetpack %d/%d climber %d/%d" % [_kills, _shots[0], _hits[0], _shots[1], _hits[1]])
	print("  long reaches %d, claw hits %d in %d bursts, breaks %d, longest stand still jetpack %.1f s climber %.1f s" % [
		_bots[1].long_reaches, _claw_hits, _bots[0].claw_bursts, _claw_breaks, _still_worst[0], _still_worst[1]])
	print("  bot cost %.1f us a tick, first %d us, worst after it %d us" % [float(_cost) / maxi(_calls, 1), _first, _worst])
	for slot in 2:
		var counts := _route_counts[slot]
		var total := 0
		var largest := 0
		for count in counts:
			total += count
			largest = maxi(largest, count)
		print("  %s street %.2f/%.2f search s (%.1f%%), exposed %.2f s (%.1f%%), routes %d/%d, largest %.1f%% %s" % [
			NAMES[slot], _street[slot], _search[slot], 100.0 * _street[slot] / maxf(_search[slot], 0.001),
			_exposed[slot], 100.0 * _exposed[slot] / _length, counts.size(), total,
			100.0 * largest / maxi(total, 1), counts])
	get_tree().quit()
