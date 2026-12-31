extends Node
## Bot against bot over the real duel rules, with nothing drawn. Jetpack is slot 0, climber slot 1;
## --duel-reels keeps the climber on its long claw;
## with --duel-swap the two bots trade rigs every round. All numbers are kept by rig.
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
const STILL_SPEED := 0.6
const SHIFT_TIME := 2.0 # how far a bot has got this long after a hit
const DOING: Array[String] = ["flying", "falling", "roof still", "roof moving", "street still", "street moving", "wall or pull"]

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
var _swap := false
var _reels := false
var _phases: Array[Dictionary] = [{}, {}] # by rig: phase -> seconds, seconds with the other in sight, shots, hits, hits taken, deaths
var _rigs: Array[int] = [0, 1] # by slot
var _doing: Array[PackedFloat32Array] = [] # seconds, by rig
var _shots_doing: Array[PackedInt32Array] = []
var _hits_doing: Array[PackedInt32Array] = []
var _alive: Array[float] = [0.0, 0.0]
var _open_still: Array[float] = [0.0, 0.0] # standing still where the other could shoot it
var _open_landed := 0.0 # jetpack off its engine in the other's clear line
var _landed := 0.0
var _hit_at: Array[Vector3] = [Vector3.INF, Vector3.INF]
var _hit_time: Array[float] = [0.0, 0.0]
var _hits_taken: Array[int] = [0, 0]
var _shifted: Array[int] = [0, 0]
var _moved: Array[float] = [0.0, 0.0]
var _hp: Array[int] = [150, 150]
var _fuel := 1.0
var _fuel_used := 0.0
var _starts := 0
var _dry := 0
var _street_drops := 0 # falls that ended on the street with no fuel to start again
var _low_fall := false
var _above := 0.0 # height over the climber when firing, summed
var _was_flying := false
var _query := PhysicsRayQueryParameters3D.new()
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
		elif arg == "--duel-reels":
			_reels = true
		elif arg == "--duel-swap":
			_swap = true
		elif arg == "--duel-log":
			log_rounds = true
	seed(11 + seed_number)
	_query.collision_mask = Tuning.LEVEL_MASK
	for rig in 2:
		_doing.append(PackedFloat32Array())
		_doing[rig].resize(DOING.size())
		_shots_doing.append(PackedInt32Array())
		_shots_doing[rig].resize(DOING.size())
		_hits_doing.append(PackedInt32Array())
		_hits_doing[rig].resize(DOING.size())
	Engine.physics_jitter_fix = 0.0
	Net.my_slot = -1
	var layout := Maps.layout(map)
	var arena := ARENA.instantiate()
	arena.set("layout", layout)
	add_child(arena)
	for slot in 2:
		_bots.append(FightBot.new(41 + slot + 100 * seed_number, skills[slot]))
		_bots[slot].reel_often = _reels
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
			_rigs[who] = args[2]
			_bots[who].skill = skills[args[2]]
			_bots[who].reset(args[2])
			_hp[who] = 150
			_hit_at[args[2]] = Vector3.INF
			_fuel = 1.0
			_was_flying = false
			_low_fall = false
		"health":
			if args[0] in [0, 1]:
				_bots[args[0]].on_health(args[1])
				if args[1] < _hp[args[0]]:
					_note_hit(args[0])
				_hp[args[0]] = args[1]
		"shot":
			_last_weapon = args[5]
			_note_shot(args[0], args[3])
			Net.shot_fired.emit(args[0], args[1], args[2], args[3], args[4], args[5], args[6])
		"claw_hit":
			_claw_hits += 1
			_claw_breaks += int(args[4])
			Net.claw_hit.emit(args[0], args[1], args[2], args[3], args[4], args[5])
		"eliminated":
			_sims[args[0]].set_alive(false)
			_phase_add(args[0], 5, 1.0)
			_winner = _rigs[1 - int(args[0])]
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


# What a bot is about, as an index into DOING.
func _act(sim: Player) -> int:
	if sim.mode == Player.Mode.FLY:
		return 0
	if sim.mode == Player.Mode.WALL or sim.mode == Player.Mode.TRANSFER:
		return 6
	if not sim.is_on_floor():
		return 1
	var still := Vector2(sim.velocity.x, sim.velocity.z).length() < STILL_SPEED
	return (2 if sim.global_position.y > 1.5 else 4) + int(not still)


func _phase_add(slot: int, column: int, amount: float) -> void:
	var table := _phases[_rigs[slot]]
	var key := _bots[slot].phase
	if not table.has(key):
		table[key] = PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	table[key][column] += amount


func _note_shot(slot: int, struck: bool) -> void:
	_phase_add(slot, 2, 1.0)
	if struck:
		_phase_add(slot, 3, 1.0)
		_phase_add(1 - slot, 4, 1.0)
	var rig := _rigs[slot]
	var act := _act(_sims[slot])
	_shots[rig] += 1
	_hits[rig] += int(struck)
	_shots_doing[rig][act] += 1
	_hits_doing[rig][act] += int(struck)
	if rig == 0:
		_above += _sims[slot].global_position.y - _sims[1 - slot].global_position.y


# The first hit of a spell; where it has got to SHIFT_TIME later tells whether it left.
func _note_hit(slot: int) -> void:
	var rig := _rigs[slot]
	if _hit_at[rig] == Vector3.INF:
		_hit_at[rig] = _sims[slot].global_position
		_hit_time[rig] = _time


func _open_to(slot: int) -> bool:
	_query.from = _sims[1 - slot].get_eye_position()
	_query.to = _sims[slot].global_position + Vector3.UP * 1.1
	return _sims[slot].get_world_3d().direct_space_state.intersect_ray(_query).is_empty()


func _measure_rig(slot: int, rig: int, delta: float) -> void:
	var sim := _sims[slot]
	var act := _act(sim)
	_alive[rig] += delta
	_doing[rig][act] += delta
	_phase_add(slot, 0, delta)
	if _bots[slot].sees:
		_phase_add(slot, 1, delta)
	if act in [2, 4] and _open_to(slot):
		_open_still[rig] += delta
	if _hit_at[rig] != Vector3.INF and _time - _hit_time[rig] >= SHIFT_TIME:
		var moved := sim.global_position.distance_to(_hit_at[rig])
		_hits_taken[rig] += 1
		_moved[rig] += moved
		_shifted[rig] += int(moved > 6.0)
		_hit_at[rig] = Vector3.INF
	if rig != 0:
		return
	var fuel := sim.jetpack.fuel
	var flying := sim.jetpack.flying
	_fuel_used += maxf(0.0, _fuel - fuel)
	_fuel = fuel
	_starts += int(flying and not _was_flying)
	if sim.is_on_floor():
		_landed += delta
		_open_landed += delta if _open_to(slot) else 0.0
	if _was_flying and not flying and not sim.is_on_floor() and fuel < Tuning.FLIGHT_START_FUEL:
		_dry += int(fuel <= 0.0)
		_low_fall = true
	if _low_fall and (flying or sim.is_on_floor()):
		_low_fall = false
		_street_drops += int(not flying and sim.global_position.y < 1.5)
	_was_flying = flying


func _measure(delta: float) -> void:
	for who in 2:
		if not _sims[who].alive:
			continue
		_measure_rig(who, _rigs[who], delta)
	for who in 2:
		if not _sims[who].alive:
			continue
		var slot := _rigs[who]
		if _sims[who].global_position.distance_squared_to(_still_at[slot]) > 0.36:
			_still_at[slot] = _sims[who].global_position
			_still[slot] = 0.0
		_still[slot] += delta
		_still_worst[slot] = maxf(_still_worst[slot], _still[slot])
		if _bots[who]._known_age >= FightBot.STALE:
			_search[slot] += delta
			if _sims[who].is_on_floor() and _sims[who].global_position.y < 1.5:
				_street[slot] += delta
		if _sims[1 - who].alive and _bots[1 - who].sees and not _bots[who].sees:
			_exposed[slot] += delta
		if _played < OPENING_ROUNDS and _trace[slot].size() < OPENING_SECONDS and _time + 0.0001 >= _trace[slot].size() + 1:
			_trace[slot].append(_sims[who].global_position)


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
		_server.rules._start(_swap)
		return
	set_physics_process(false)
	var decided := maxi(_wins[0] + _wins[1], 1)
	print("duel %s skill %.2f/%.2f seed %d%s: jetpack %d climber %d draws %d (jetpack %.1f%%), average round %.1f s" % [
		map, skills[0], skills[1], seed_number, " swap" if _swap else "", _wins[0], _wins[1], _draws, 100.0 * _wins[0] / decided, _length / _played])
	print("  kills by %s, shots/hits jetpack %d/%d climber %d/%d" % [_kills, _shots[0], _hits[0], _shots[1], _hits[1]])
	print("  long reaches %d, claw hits %d in %d bursts, breaks %d, longest stand still jetpack %.1f s climber %.1f s" % [
		_bots[0].long_reaches + _bots[1].long_reaches, _claw_hits, _bots[0].claw_bursts + _bots[1].claw_bursts, _claw_breaks, _still_worst[0], _still_worst[1]])
	print("  claw in view while pulling %.1f s, worth shooting %.1f s" % [
		_bots[0].claw_view + _bots[1].claw_view, _bots[0].claw_worth + _bots[1].claw_worth])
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
	for rig in 2:
		var alive := maxf(_alive[rig], 0.001)
		var line := ""
		for act in DOING.size():
			line += "%s %.1f%% (%d/%d)  " % [DOING[act], 100.0 * _doing[rig][act] / alive, _shots_doing[rig][act], _hits_doing[rig][act]]
		print("  %s time (shots/hits): %s" % [NAMES[rig], line])
		if log_rounds:
			for key: String in _phases[rig]:
				var row: PackedFloat32Array = _phases[rig][key]
				print("    phase %-9s %6.1f s, foe in sight %5.1f s, shots %3d hits %3d, hit %3d times, died %d" % [
					key, row[0], row[1], row[2], row[3], row[4], row[5]])
		print("    still in the open %.1f%%, after a hit moved %.1f m in %.0f s, over 6 m in %d of %d" % [
			100.0 * _open_still[rig] / alive, _moved[rig] / maxi(_hits_taken[rig], 1), SHIFT_TIME, _shifted[rig], _hits_taken[rig]])
	var minutes := maxf(_alive[0], 0.001) / 60.0
	print("  jetpack tanks %.1f a minute, starts %.1f a minute, dry %d, low drops to the street %d, landed in the open %.1f%%, fires %.1f m above" % [
		_fuel_used / minutes, _starts / minutes, _dry, _street_drops, 100.0 * _open_landed / maxf(_landed, 0.001), _above / maxi(_shots[0], 1)])
	get_tree().quit()
