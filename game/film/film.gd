extends Node3D
## Two bots fight in one process, filmed from outside. No server process and no network.
## Each fighter is a hidden simulated player and a visible copy fed its net state 50 ms late, so the
## picture is what an opponent's client draws. The match referee is the server's own code, run here.
## Arguments after "--": --film-map=<name>, --film-seed=N, --film-reel, --film-stills=<path%d.png>, --film-seconds=N.
## Keys: 1-4 cameras, 0 director, T slow motion, Esc leaves.

const FightBot = preload("res://film/fight_bot.gd")
const Player = preload("res://player/player.gd")
const PlayerCommand = preload("res://player/player_command.gd")
const PLAYER := preload("res://player/player.tscn")
const ARENA := preload("res://arena/arena.tscn")
const LAYOUT := "res://arena/maps/%s_layout.gd"
const LOOK := "res://arena/looks/%s/%s_look.gd"
const RifleView = preload("res://combat/rifle_view.gd")
const WeaponGrips = preload("res://combat/weapons/body_grips.gd")
# Where each gun ends on a body, by Tuning.Weapon.
const MUZZLES: Array[Vector3] = [RifleView.MUZZLE, WeaponGrips.SNIPER_MUZZLE, WeaponGrips.PISTOL_MUZZLE, Vector3.ZERO]
const Duel = preload("res://match/duel.gd")
const Tuning = preload("res://core/tuning.gd")
const BodyRig = preload("res://player/body/body_rig.gd")
const DuelServer = preload("res://server/duel_server.gd")
const DuelCommands = preload("res://film/duel_commands.gd")
const ShotEffects = preload("res://combat/shot_effects.gd")
const HitEffects = preload("res://combat/hit_effects.gd")
const GunAudio = preload("res://audio/gun_audio.gd")
const MoveAudio = preload("res://audio/feedback/move_audio.gd")

const DELAY_TICKS := 3 # about 50 ms
const PEERS: Array[int] = [1, 2]
const SKILLS: Array[float] = [0.6, 0.55]
const FLASH_SIZE: Array[float] = [1.0, 1.45, 0.61, 0.0] # by Tuning.Weapon
const TRACER_SIZE: Array[float] = [1.0, 2.2, 0.63, 0.0]
const WIDE_DIRECTIONS: Array[Vector3] = [Vector3.FORWARD, Vector3.BACK, Vector3.RIGHT, Vector3.LEFT,
	Vector3(1, 0, 1), Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(-1, 0, 1)]

enum Cam { CHASE_A, CHASE_B, SIDE, WIDE, SCRIPT }

# A climber's places on each map: a point on the wall and the way it faces.
const SPOTS := {
	"ruin": {
		"climb": [Vector3(0.0, 1.4, 4.0), Vector3.BACK],
		"corner": [Vector3(3.1, 7.4, 4.0), Vector3.BACK],
		"from": [Vector3(-2.6, 4.6, 4.0), Vector3.BACK], # C3 across the street to D3
		"to": [Vector3(1.8, 4.4, 8.0), Vector3.FORWARD],
		"mantle": [Vector3(1.0, 4.0, 8.0), Vector3.FORWARD], # D3 roof
	},
	"cyber": {
		"climb": [Vector3(-6.5, 1.4, -1.0), Vector3.LEFT],
		"corner": [Vector3(-6.5, 6.0, 5.4), Vector3.LEFT],
		"from": [Vector3(-6.5, 6.0, -1.0), Vector3.LEFT], # Spire across to the terminal, below InnerBridge
		"to": [Vector3(-13.5, 6.0, -1.0), Vector3.RIGHT],
		"mantle": [Vector3(-13.5, 4.0, 4.5), Vector3.RIGHT],
	},
}

# Set before the film enters the tree; the command line can set them too.
var reel := false
var seconds := 0.0
var map := "cyber"
var seed_number := 0 # another number, another fight
var stills := "" # a path with %d in it: take the four side pictures there and leave
var quiet := false # the test reads the stats instead of the screen

## What happened, per slot: moves made, shots, time reloading, the longest stretch without moving.
var stats := {
	"moves": [{}, {}], "shots": [0, 0], "hits": [0, 0], "kills": 0, "alive": [0.0, 0.0],
	"reloading": [0.0, 0.0], "contact": [0.0, 0.0], "contact_reloading": [0.0, 0.0],
	"stuck": [0.0, 0.0], "outside": 0, "respawns": 0, "events": [],
	"dry_flight": 0,
	"weapons": [{}, {}], # per weapon: shots the server took, hits, kills
}

var sims: Array[Player] = []
var copies: Array[Player] = []
var bots: Array[FightBot] = []
var server: DuelServer

var _camera := Camera3D.new()
var _effects := ShotEffects.new()
var _hit_fx := HitEffects.new()
var _audio := GunAudio.new()
var _movement: Array[MoveAudio] = []
var _arm_seen: Array[Vector2i] = [Vector2i.ZERO, Vector2i.ZERO] # the arm phase and pull count last heard
var _claws_wired: Array[Node] = [null, null]
var _queue: Array = [] # [tick due, what to do], the way a client hears of things
var _tick := 0
var _life: Array[int] = [0, 0]
var _copy_life: Array[int] = [0, 0]
var _seq := 0
var _layout: Script
var _commands: Array[DuelCommands] = [DuelCommands.new(), DuelCommands.new()]
var _wide_spots: Array[Vector3] = []
var _clock := 0.0 # film seconds, whatever the slow motion
var _rematch_at := -1.0
var _was: Array[Dictionary] = [{}, {}]
var _anchor: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _still: Array[float] = [0.0, 0.0]

var _cam := Cam.WIDE
var _picked := -1 # a camera chosen by key
var _cut_left := 0.0
var _fresh_cut := true
var _eye := Vector3(0, 20, 26)
var _aim_at := Vector3.ZERO
var _chase_yaw: Array[float] = [0.0, 0.0]
var _side_sign := 1.0
var _wide_spot := Vector3(0, 22, 27)
var _script_pose := Callable() # the reel's own shot: returns [eye, target, fov]
var _cast_shape := SphereShape3D.new()


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--film-reel":
			reel = true
		elif arg.begins_with("--film-map="):
			map = arg.get_slice("=", 1)
		elif arg.begins_with("--film-seed="):
			seed_number = arg.get_slice("=", 1).to_int()
		elif arg.begins_with("--film-stills="):
			stills = arg.get_slice("=", 1)
		elif arg.begins_with("--film-seconds="):
			seconds = arg.get_slice("=", 1).to_float()
	seed(7 + seed_number)
	if not map.is_valid_ascii_identifier() or not ResourceLoader.exists(LAYOUT % map):
		push_error("No such map: " + map)
		map = "ruin"
	_layout = load(LAYOUT % map)
	Engine.physics_jitter_fix = 0.0
	Net.my_slot = -1
	var arena := ARENA.instantiate()
	arena.set("layout", _layout)
	add_child(arena)
	for direction in WIDE_DIRECTIONS:
		var scale: float = _layout.BOUND * (0.6 if direction.length_squared() > 1.0 else 0.9)
		_wide_spots.append(direction * scale + Vector3.UP * _layout.CEILING * 0.83)
	_wide_spot = _wide_spots[0]
	_eye = _wide_spot
	if DisplayServer.get_name() != "headless":
		var look: RefCounted = (load(LOOK % [map, map]) as Script).new()
		look.apply(arena)
	add_child(_effects)
	add_child(_audio)
	add_child(_hit_fx)
	for slot in 2:
		bots.append(FightBot.new(41 + slot + 100 * seed_number, SKILLS[slot]))
		# Two seeds in three give one of them the sniper.
		if seed_number % 3 == slot + 1:
			bots[slot].primary = Tuning.Weapon.SNIPER
		sims.append(_make_player(slot, true))
		copies.append(_make_player(slot, false))
		var move := MoveAudio.new()
		move.is_local = false
		copies[slot].add_child(move)
		_movement.append(move)
		sims[slot].carbine.shot.connect(_on_fire.bind(slot))
		sims[slot].reload_started.connect(_on_reload.bind(slot))

	_camera.near = 0.1
	_camera.far = 400.0
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_camera)
	_camera.make_current()
	_cast_shape.radius = 0.3
	Net.spawned.connect(_on_spawn)
	Net.shot_fired.connect(_on_shot)
	Net.eliminated.connect(_on_elimination)

	# The server builds its own world, as it does inside a real match.
	var world := SubViewport.new()
	world.own_world_3d = true
	world.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(world)
	server = DuelServer.new()
	server.configure({"countdown": "0.3", "match-time": "100000", "respawn": "2.5", "map": map})
	server.message.connect(_on_message)
	server.state_relay.connect(_on_relay)
	world.add_child(server)
	for slot in 2:
		_commands[slot].server = server
		_commands[slot].peer = PEERS[slot]
		server.admit(PEERS[slot])
	if stills != "":
		_take_stills(stills)
	elif reel:
		_play_reel()


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func _make_player(slot: int, simulated: bool) -> Player:
	var player := PLAYER.instantiate() as Player
	player.is_local = simulated
	player.slot = slot
	player.flight_ceiling = _layout.JET_CEILING
	add_child(player)
	if simulated:
		_hide_owner_view(player)
	return player


# The simulated player is only a body for the rules: nothing of its own view may be drawn.
func _hide_owner_view(player: Player) -> void:
	player.visible = false
	player.carbine.visible = false
	# The owner's back arms sit outside the player's visibility, so they go altogether.
	if player._back_arms != null:
		player._back_arms.free()
		player._back_arms = null


# ---- the match, as the server and a client hear it

func _on_message(peer: int, event: String, args: Array) -> void:
	var slot := PEERS.find(peer)
	match event:
		"ammo":
			sims[slot].carbine.set_weapon_ammo(args[1], args[0])
		"damaged":
			sims[slot].carbine.flinch(args[2])
		"heavy_swing":
			_later(func() -> void: Net.heavy_swing_started.emit(args[0]))
		"hit":
			stats.hits[slot] += 1
			_later(func() -> void: Net.hit_confirmed.emit(args[0], args[1], args[2]))
	if peer != PEERS[0]:
		return # the rest goes to both alike
	match event:
		"match":
			Net.match_state = args[0]
			for commands in _commands:
				commands.match_id = Net.match_state.match_id
			Net.match_state_changed.emit(args[0])
			if args[0].phase == "ended" and _rematch_at < 0.0:
				_rematch_at = _clock + 3.0
		"spawn":
			var who: int = args[0]
			_life[who] = args[3]
			_commands[who].spawn(args[3])
			sims[who].respawn(args[1], args[2])
			_hide_owner_view(sims[who])
			bots[who].reset(args[2])
			_anchor[who] = sims[who].global_position
			_still[who] = 0.0
			_was[who] = {}
			stats.respawns += 1
			_later(func() -> void: Net.spawned.emit(who, args[1], args[2], args[3]))
		"health":
			if args[0] in [0, 1]:
				bots[args[0]].on_health(args[1])
				_later(func() -> void: Net.health_changed.emit(args[0], args[1]))
		"shot":
			var used: Dictionary = stats.weapons[args[0]]
			var kind: String = Tuning.WEAPONS[args[5]].name
			var tally: Array = used.get_or_add(kind, [0, 0, 0])
			tally[0] += 1
			tally[1] += int(args[3])
			tally[2] += int(args[6])
			_later(func() -> void: Net.shot_fired.emit(args[0], args[1], args[2], args[3], args[4], args[5], args[6]))
		"eliminated":
			stats.kills += 1
			sims[args[0]].set_alive(false)
			_later(func() -> void: Net.eliminated.emit(args[0], args[1]))


func _on_relay(_peer: int, slot: int, _match_id: int, life_id: int, state: Dictionary) -> void:
	_later(func() -> void:
		if _copy_life[slot] == life_id and copies[slot].alive:
			copies[slot].apply_net_state(state)
			_movement[slot].observe_remote_transfer(copies[slot])
			Net.remote_state.emit(slot, state))


func _later(what: Callable) -> void:
	_queue.append([_tick + DELAY_TICKS, what])


func _on_spawn(slot: int, xform: Transform3D, rig: int, life_id: int) -> void:
	_copy_life[slot] = life_id
	copies[slot].respawn(xform, rig)
	_movement[slot].reset()


func _on_shot(slot: int, origin: Vector3, end: Vector3, hit: bool, head: bool, weapon: int, killed: bool) -> void:
	var direction := origin.direction_to(end)
	if hit:
		_hit_fx.hit(end, direction, head, killed)
	_audio.fire_remote(origin, weapon)
	if weapon == Tuning.Weapon.KNIFE or weapon == Tuning.Weapon.KNIFE_HEAVY:
		if not hit:
			_melee(origin, direction)
		return
	# The flash and the tracer start at the drawn rifle, not between the eyes.
	var muzzle := Transform3D(Basis.looking_at(direction), origin + direction * 0.6 + Vector3.DOWN * 0.15)
	var figure := copies[slot].figure
	if figure != null and is_instance_valid(figure.get(&"_gun")):
		muzzle = (figure.get(&"_gun") as Node3D).global_transform.translated_local(MUZZLES[weapon])
	# The same sizes of flash and tracer as the owner sees.
	_effects.fire_muzzle(muzzle, 0.0, true, FLASH_SIZE[weapon])
	if origin.distance_to(end) > 1.0:
		_effects.bullet(muzzle.origin, end, TRACER_SIZE[weapon])
	if hit:
		return
	var ray := PhysicsRayQueryParameters3D.create(end - direction * 0.2, end + direction * 0.2, Tuning.LEVEL_MASK)
	var wall := get_world_3d().direct_space_state.intersect_ray(ray)
	if not wall.is_empty():
		_effects.impact(wall["position"], wall["normal"])
		if origin.distance_to(wall["position"]) < 1.2:
			_effects.surface_blast(wall["position"], wall["normal"])
		_audio.impact(wall["position"])


# A slash that met no body: a mark on whatever wall it met.
func _melee(origin: Vector3, direction: Vector3) -> void:
	var ray := PhysicsRayQueryParameters3D.create(origin, origin + direction * float(Tuning.WEAPONS[Tuning.Weapon.KNIFE].range),
		Tuning.LEVEL_MASK)
	var wall := get_world_3d().direct_space_state.intersect_ray(ray)
	if not wall.is_empty():
		_effects.melee_impact(wall["position"], wall["normal"])
		_audio.knife_hit(wall["position"], false)


func _on_elimination(victim: int, _killer: int) -> void:
	_hit_fx.elimination(copies[victim].global_position + Vector3.UP)
	copies[victim].set_alive(false)


func _on_fire(origin: Vector3, direction: Vector3, weapon: int, slot: int) -> void:
	stats.shots[slot] += 1
	_commands[slot].fire(origin, direction, weapon)


func _on_reload(slot: int) -> void:
	_commands[slot].reload(sims[slot].carbine.weapon)


func _physics_process(delta: float) -> void:
	_tick += 1
	while not _queue.is_empty() and _queue[0][0] <= _tick:
		(_queue.pop_front()[1] as Callable).call()
	var playing: bool = Net.match_state.get("phase") == "playing"
	for slot in 2:
		var sim := sims[slot]
		if not sim.alive:
			continue
		var cmd := PlayerCommand.new()
		_seq += 1
		cmd.seq = _seq
		cmd.yaw = sim.yaw
		cmd.pitch = sim.pitch
		if playing:
			bots[slot].drive(cmd, sim, sims[1 - slot], delta)
		sim.step(cmd, delta)
		if playing:
			_commands[slot].state(_seq, sim.get_net_state())
			_count(slot, cmd, delta)
	if _rematch_at >= 0.0 and _clock >= _rematch_at:
		_rematch_at = -1.0
		for slot in 2:
			server.queue_action(PEERS[slot], Net.match_state.match_id, _life[slot], DuelServer.Action.VOTE, [])


func _count(slot: int, cmd: PlayerCommand, delta: float) -> void:
	var sim := sims[slot]
	var at := sim.global_position
	var moves: Dictionary = stats.moves[slot]
	var was := _was[slot]
	var mode := sim.mode
	var last: int = was.get("mode", mode)
	var velocity := sim.velocity
	var did := func(move: String) -> void: moves[move] = int(moves.get(move, 0)) + 1
	stats.alive[slot] += delta
	var contact := bots[slot].since_seen < 2.0
	if contact:
		stats.contact[slot] += delta
	if sim.carbine.is_reloading():
		stats.reloading[slot] += delta
		if contact:
			stats.contact_reloading[slot] += delta
	if sim.rig == Player.Rig.JETPACK:
		var flying := mode == Player.Mode.FLY
		if sim.jetpack.fuel <= 0.0 and (flying or last == Player.Mode.FLY):
			stats.dry_flight += 1
		if flying and last != Player.Mode.FLY:
			did.call("take off")
		if not flying and last == Player.Mode.FLY and mode == Player.Mode.GROUND:
			did.call("land")
		var now := {
			"fly": flying and Vector2(velocity.x, velocity.z).length() > 6.0,
			"boost": sim.jetpack.boosting,
			"rise": flying and cmd.ascend and velocity.y > 5.0,
			"dive": flying and cmd.descend and velocity.y < -8.0,
		}
		for move: String in now:
			if now[move] and not was.get(move, false):
				did.call(move)
			was[move] = now[move]
	else:
		var climber := sim.wall_climber
		if mode == Player.Mode.WALL and last != Player.Mode.WALL:
			did.call("grab")
		if mode == Player.Mode.TRANSFER and last != Player.Mode.TRANSFER:
			if climber._dash_catching:
				did.call("side dash")
			elif climber._destination != null:
				# From the ground or the air it is only a long grab.
				did.call("transfer" if last == Player.Mode.WALL else "reach")
			else:
				did.call("wall jump")
		var climbing := mode == Player.Mode.WALL and velocity.y > 3.0 and climber._mantle_path.is_empty()
		var rounding: bool = climber._rounding_corner
		var mantling: bool = not climber._mantle_path.is_empty() and climber._ledge == null
		for move: Array in [["climb", climbing], ["corner", rounding], ["mantle", mantling]]:
			if move[1] and not was.get(move[0], false):
				did.call(move[0])
			was[move[0]] = move[1]
	_watch(slot, cmd, delta, last)
	was["mode"] = mode

	_still[slot] += delta
	if at.distance_to(_anchor[slot]) > 0.6:
		_anchor[slot] = at
		_still[slot] = 0.0
	stats.stuck[slot] = maxf(stats.stuck[slot], _still[slot])
	if absf(at.x) > _layout.BOUND or absf(at.z) > _layout.BOUND or at.y < -0.5 or at.y > _layout.CEILING:
		stats.outside += 1
		if stats.outside == 1:
			_note(slot, "outside the arena")


# Things a playtester would write down, with where they happened.
func _watch(slot: int, cmd: PlayerCommand, delta: float, last: int) -> void:
	var sim := sims[slot]
	var was := _was[slot]
	var mode := sim.mode
	var on_wall := mode == Player.Mode.WALL
	if _still[slot] >= 2.0 and _still[slot] - delta < 2.0:
		_note(slot, "still for 2 s in mode %d, phase %s, keys %s" % [mode, bots[slot].phase, cmd.move])
	if sim.rig != Player.Rig.CLIMBER:
		return
	var climber := sim.wall_climber
	var reaching := sim.arm_phase != Player.ArmPhase.NONE
	if reaching:
		was["aimed"] = climber._destination != null
	elif was.get("reaching", false) and not on_wall:
		_note(slot, "transfer broke off" if was.get("aimed", false) else "arms found nothing to hold")
	was["reaching"] = reaching
	if last == Player.Mode.WALL and mode == Player.Mode.AIR and not cmd.jump_pressed and not was.get("jumped", false):
		_note(slot, "came off the wall without jumping (wall %s, lean %d, keys %s, was at %s)" % [was.get("wall", Vector3.ZERO),
			int(was.get("lean", 0)), cmd.move, was.get("at", Vector3.ZERO)])
	was["jumped"] = cmd.jump_pressed
	was["wall"] = sim.wall_n.snapped(Vector3.ONE * 0.1)
	was["lean"] = climber._peek_side
	was["at"] = sim.global_position.snapped(Vector3.ONE * 0.1)
	var free := on_wall and not reaching and climber._mantle_path.is_empty() and climber._glide.is_empty() \
		and not climber._rounding_corner
	var backed := false
	if free:
		for height: float in [Tuning.STAND_HEIGHT * 0.5, Tuning.BODY_RADIUS]:
			var from := sim.global_position + Vector3.UP * height
			var hit := sim.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
				from, from - sim.wall_n * (Tuning.WALL_TRACK_REACH + 0.05), Tuning.LEVEL_MASK))
			backed = backed or not hit.is_empty()
	was["floating"] = float(was.get("floating", 0.0)) + delta if free and not backed else 0.0
	if was.floating >= 0.3 and was.floating - delta < 0.3:
		_note(slot, "hanging with no wall behind (wall %s, lean %d, keys %s)" % [sim.wall_n.snapped(Vector3.ONE * 0.1),
			int(climber._peek_side), cmd.move])
	var pushing := free and cmd.move.y < -0.5 and sim.velocity.length() < 0.2
	was["pushing"] = float(was.get("pushing", 0.0)) + delta if pushing else 0.0
	if was.pushing >= 0.5 and was.pushing - delta < 0.5:
		_note(slot, "holding forward on the wall and not moving")


func _note(slot: int, what: String) -> void:
	var at := sims[slot].global_position
	var layout := _layout
	var lot := ""
	var near := INF
	for r in range(1, layout.ROW_NAMES.size() + 1):
		for c in range(1, layout.COLUMNS + 1):
			var center: Vector3 = layout.cell_center(Vector2i(c, r))
			var distance := Vector2(at.x - center.x, at.z - center.z).length()
			if distance < near:
				near = distance
				lot = layout.ROW_NAMES[r - 1] + str(c)
	stats.events.append("%5.1f s bot %d %s at %s by %s" % [_tick / 60.0, slot, what, at.snapped(Vector3.ONE * 0.1), lot])


# Sets both face to face to exercise the close weapons; dry empties the primaries.
func drill(distance: float, dry: bool) -> void:
	# A new match, so both are alive and the score cannot end it under them.
	server.rules._start(false)
	await _until(func() -> bool: return Net.match_state.get("phase") == "playing", 2.0)
	var mark: Vector3 = _layout.SPAWNS[0] if map == "cyber" else Vector3(0.0, 0.0, 6.0)
	for slot in 2:
		var way := 1.0 if slot == 0 else -1.0
		bots[slot].scripted = true
		bots[slot].armed = true
		_place(slot, mark + Vector3(way * distance * 0.5, 0.0, 0.0), way * PI * 0.5)
		bots[slot].enter("duel")
		if dry:
			var primary: int = bots[slot].primary
			sims[slot].carbine.set_weapon_ammo(primary, 0)
			server.rules.lives[slot].ammo[primary] = 0


# Run the same bot commands on marked faces when the free fight did not reach a maneuver.
func wall_drills() -> void:
	var up := _climber_slot()
	var bot := bots[up]
	var moves: Dictionary = stats.moves[up]
	var spots: Dictionary = SPOTS[map]
	for fighter in bots:
		fighter.scripted = true
		fighter.armed = false
		fighter.enter("hold")
	for drill: Array in [["corner", "corner", "corner"], ["transfer", "from", "transfer"],
			["side dash", "climb", "dash"], ["wall jump", "climb", "leap"]]:
		var move: String = drill[0]
		if moves.has(move):
			continue
		await _take_wall(up, spots[drill[1]])
		bot.enter(drill[2])
		bot.side = 1.0
		if move == "transfer":
			bot.goal = spots.to[0]
		await _until(func() -> bool: return moves.has(move), 3.0)
		bot.enter("hold")


# The climber's arms publish their timing; every change is a sound, as in a match.
func _hear_arms(slot: int) -> void:
	var player := copies[slot]
	var move := _movement[slot]
	var surface := 2 if map == "cyber" else 0
	# Where the arms are drawn they say exactly where and when a claw lands.
	var arms := player.get_node_or_null(^"ClimberArms")
	if arms != null and arms.has_signal(&"claw_planted") and _claws_wired[slot] != arms:
		_claws_wired[slot] = arms
		arms.connect(&"claw_planted", func(point: Vector3, _normal: Vector3, speed: float) -> void:
			move.claw_strike(point, speed, surface))
	var now := Vector2i(player.arm_phase, player.pull_count)
	var before := _arm_seen[slot]
	_arm_seen[slot] = now
	if now == before or not player.alive or now.x == before.x:
		return
	var reach := player.global_position.distance_to(player.arm_target)
	match now.x:
		Player.ArmPhase.REACH:
			move.arm_reach(Tuning.TRANSFER_ARM_TIME * clampf(reach / Tuning.TRANSFER_REACH, 0.2, 1.0))
		Player.ArmPhase.PULL:
			move.transfer_pull(reach / Tuning.TRANSFER_SPEED + 0.1)
		Player.ArmPhase.SETTLE:
			move.transfer_settle(maxf(player.velocity.length(), Tuning.TRANSFER_SPEED * 0.6))
		Player.ArmPhase.NONE:
			if before.x == Player.ArmPhase.REACH:
				move.arm_snap_back()


# ---- cameras

func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.physical_keycode:
		KEY_1, KEY_2, KEY_3, KEY_4:
			_picked = key.physical_keycode - KEY_1
			_cut_to(_picked)
		KEY_0:
			_picked = -1
			_cut_left = 0.0
		KEY_T:
			Engine.time_scale = 1.0 if Engine.time_scale < 1.0 else 0.25
		KEY_ESCAPE:
			# Started from the menu, it goes back there.
			if get_parent() == get_tree().root:
				get_tree().quit()
			else:
				Engine.time_scale = 1.0
				queue_free()


func _cut_to(cam: int) -> void:
	_cam = cam as Cam
	_fresh_cut = true
	if cam == Cam.WIDE:
		_wide_spot = _best_wide()


func _climber_slot() -> int:
	return 0 if copies[0].rig == Player.Rig.CLIMBER else 1


func _direct(delta: float) -> void:
	_cut_left -= delta
	var dead_subject := _cam in [Cam.CHASE_A, Cam.CHASE_B] and not copies[_cam].alive and _cut_left > 1.2
	if dead_subject:
		_cut_left = 1.2
	if _cut_left > 0.0:
		return
	var climber := copies[_climber_slot()]
	var options: Array[int] = [Cam.CHASE_A, Cam.CHASE_B, Cam.WIDE]
	if climber.alive and climber.mode == Player.Mode.WALL:
		options.append_array([Cam.SIDE, Cam.SIDE])
	options.erase(int(_cam))
	if not copies[0].alive:
		options.erase(Cam.CHASE_A)
	if not copies[1].alive:
		options.erase(Cam.CHASE_B)
	_cut_to(options[randi() % options.size()])
	_cut_left = randf_range(3.0, 5.0)


func _process(delta: float) -> void:
	var real := delta / maxf(Engine.time_scale, 0.01)
	_clock += real
	if seconds > 0.0 and _clock >= seconds:
		get_tree().quit()
	for slot in 2:
		_hear_arms(slot)
		_movement[slot].update(copies[slot], delta)
		sims[slot].visible = false
		sims[slot].carbine.visible = false
	# A new life makes the hidden player's camera current again.
	if not _camera.current:
		_camera.make_current()
	if quiet:
		return
	if not reel and stills == "" and _picked < 0:
		_direct(real)
	var pose: Array
	match _cam:
		Cam.CHASE_A, Cam.CHASE_B:
			pose = _chase(_cam, real)
		Cam.SIDE:
			pose = _side()
		Cam.WIDE:
			pose = _wide()
		_:
			pose = _script_pose.call() if _script_pose.is_valid() else _wide()
	# A cut lands at once; after it the camera follows softly.
	var follow := 1.0 if _fresh_cut else 1.0 - exp(-9.0 * real)
	_eye = _eye.lerp(pose[0], follow)
	_aim_at = _aim_at.lerp(pose[1], 1.0 if _fresh_cut else 1.0 - exp(-14.0 * real))
	_camera.fov = lerpf(_camera.fov, pose[2], follow)
	_fresh_cut = false
	# Smoothing may carry the eye through a corner, so the wall is tested last.
	var eye := _pull_in(_aim_at, _eye)
	if eye.distance_squared_to(_aim_at) > 0.01:
		_camera.look_at_from_position(eye, _aim_at)


# As far from the subject toward the wanted place as the walls allow.
func _pull_in(from: Vector3, to: Vector3) -> Vector3:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _cast_shape
	query.transform = Transform3D(Basis.IDENTITY, from)
	query.motion = to - from
	query.collision_mask = Tuning.LEVEL_MASK
	var safe := get_world_3d().direct_space_state.cast_motion(query)
	return from + (to - from) * safe[0]


func _chase(slot: int, delta: float) -> Array:
	var body := copies[slot]
	var feet := body.view_position()
	var wall := body.wall_n
	var yaw := body.yaw
	if body.mode == Player.Mode.WALL and wall != Vector3.ZERO:
		# Behind a climber is inside the wall: stand off it, a little to one side.
		var back := wall + Vector3.UP.cross(wall) * 0.6
		yaw = atan2(back.x, back.z)
	_chase_yaw[slot] = yaw if _fresh_cut else lerp_angle(_chase_yaw[slot], yaw, 1.0 - exp(-5.0 * delta))
	var pivot := feet + Vector3.UP * 1.5
	var offset := Vector3(0.9, 0.7, 4.2).rotated(Vector3.UP, _chase_yaw[slot])
	var eye := _pull_in(pivot, pivot + offset)
	# Squeezed against a wall it would sit on their back: swing round to where there is room.
	for swing: float in [-0.7, 0.7, -1.4, 1.4, PI]:
		if eye.distance_to(pivot) > 2.4:
			break
		var tried := _pull_in(pivot, pivot + offset.rotated(Vector3.UP, swing))
		if tried.distance_to(pivot) > eye.distance_to(pivot):
			eye = tried
	var ahead := Vector3.FORWARD.rotated(Vector3.UP, body.yaw) * 1.5 if body.mode != Player.Mode.WALL else Vector3.ZERO
	return [eye, pivot + ahead, 70.0]


func _side() -> Array:
	var body := copies[_climber_slot()]
	var feet := body.view_position()
	var pivot := feet + Vector3.UP * 1.1
	var wall := body.wall_n
	if body.mode != Player.Mode.WALL or wall == Vector3.ZERO:
		return [_pull_in(pivot, pivot + Vector3(4.0, 1.0, 1.0).rotated(Vector3.UP, body.yaw)), pivot, 55.0]
	var along := Vector3.UP.cross(wall).normalized()
	var out := pivot + wall * 0.25
	var here := _pull_in(out, out + along * _side_sign * 4.5).distance_to(out)
	var there := _pull_in(out, out - along * _side_sign * 4.5).distance_to(out)
	if there > here + 1.0:
		_side_sign = -_side_sign
	var eye := _pull_in(out, out + along * _side_sign * 4.5 + wall * 0.35)
	return [eye, pivot, 55.0]


func _best_wide() -> Vector3:
	var space := get_world_3d().direct_space_state
	var best := _wide_spots[0]
	var best_score := -INF
	for spot in _wide_spots:
		var score := 0.0
		for body in copies:
			var at := body.global_position + Vector3.UP
			if space.intersect_ray(PhysicsRayQueryParameters3D.create(spot, at, Tuning.LEVEL_MASK)).is_empty():
				score += 100.0
			score -= spot.distance_to(at)
		if score > best_score:
			best_score = score
			best = spot
	return best


func _wide() -> Array:
	var a := copies[0].view_position() + Vector3.UP
	var b := copies[1].view_position() + Vector3.UP
	if not copies[0].alive:
		a = b
	if not copies[1].alive:
		b = a
	var apart := rad_to_deg(_wide_spot.direction_to(a).angle_to(_wide_spot.direction_to(b)))
	return [_wide_spot, (a + b) * 0.5, clampf(apart * 1.3 + 8.0, 24.0, 68.0)]


# ---- the reel

# A shot of one fighter from a fixed place, or from a place that travels with them.
func _shot_of(slot: int, eye: Vector3, fov: float, travels := false) -> void:
	_script_pose = func() -> Array:
		var target := copies[slot].view_position() + Vector3.UP
		return [_pull_in(target, target + eye) if travels else eye, target, fov]
	_cut_to(Cam.SCRIPT)


# The camera stays where it is and follows the body down.
func _watch_fall(slot: int) -> void:
	var eye := _eye
	var body := copies[slot]
	_script_pose = func() -> Array:
		var at := body.global_position + Vector3.UP
		if body.figure != null:
			at = body.figure.root.global_position + body.figure.parts[BodyRig.CHEST].origin
		return [eye, at, 55.0]
	_cam = Cam.SCRIPT


# Sets a fighter down for the next part of the reel, as a new life would.
func _place(slot: int, feet: Vector3, yaw: float) -> void:
	var xform := Transform3D(Basis(Vector3.UP, yaw), feet)
	var rig: int = Net.match_state.rigs[slot]
	sims[slot].respawn(xform, rig)
	_hide_owner_view(sims[slot])
	copies[slot].respawn(xform, rig)
	# The server respawn message may still be in the queue dropped below: the copy would stay frozen.
	_copy_life[slot] = _life[slot]
	server._states[slot]["pos"] = feet
	server._puppets[slot].global_position = feet
	bots[slot].reset(rig)
	_movement[slot].reset()
	_queue = _queue.filter(func(item: Array) -> bool: return item[0] > _tick + DELAY_TICKS)
	_anchor[slot] = feet
	_was[slot] = {}


func _wait(film_seconds: float) -> void:
	var until := _clock + film_seconds
	while _clock < until:
		await get_tree().physics_frame


func _until(what: Callable, limit: float) -> void:
	var until := _clock + limit
	while _clock < until and not what.call():
		await get_tree().physics_frame


func _say(part: String) -> void:
	var climber := sims[_climber_slot()]
	var pilot := sims[1 - _climber_slot()]
	print("reel %5.1f s  %-10s jet %s climber %s mode %d wall %s" % [_clock, part, pilot.global_position.snapped(Vector3.ONE * 0.1),
		climber.global_position.snapped(Vector3.ONE * 0.1), climber.mode, climber.wall_n.snapped(Vector3.ONE * 0.1)])


# Stands the climber at the foot of one of the map's walls, takes hold and climbs to the asked height.
func _take_wall(up: int, spot: Array) -> void:
	var at: Vector3 = spot[0]
	var normal: Vector3 = spot[1]
	var sim := sims[up]
	_place(up, Vector3(at.x, 0.0, at.z) + normal * 0.85, atan2(normal.x, normal.z))
	bots[up].enter("approach")
	bots[up].goal = Vector3(at.x, 1.4, at.z)
	await _until(func() -> bool: return sim.mode == Player.Mode.WALL, 3.0)
	if at.y > 1.6:
		bots[up].enter("climb")
		await _until(func() -> bool: return sim.global_position.y > at.y - 2.0, 3.0)
	bots[up].enter("hold")


# Four pictures from the side camera: climbing, a transfer mid-pull, hanging, the mantle.
func _take_stills(path: String) -> void:
	await _until(func() -> bool: return Net.match_state.get("phase") == "playing", 5.0)
	var up := _climber_slot()
	var climber := bots[up]
	var sim := sims[up]
	for bot in bots:
		bot.scripted = true
		bot.armed = false
		bot.enter("hold")
	_place(1 - up, _layout.SPAWNS[1 - up], 0.0)
	var spots: Dictionary = SPOTS.get(map, SPOTS.ruin)
	_picked = Cam.SIDE
	_cut_to(Cam.SIDE)
	Engine.time_scale = 1.0

	await _take_wall(up, spots.climb)
	await _wait(0.5)
	climber.enter("climb")
	var from := sim.global_position.y
	Engine.time_scale = 0.1
	await _until(func() -> bool: return sim.global_position.y > from + 2.0, 6.0)
	await _picture(path % 1)
	climber.enter("hold")
	await _wait(0.6)
	await _picture(path % 3)

	Engine.time_scale = 1.0
	await _take_wall(up, spots.from)
	await _wait(1.2)
	Engine.time_scale = 0.05
	climber.enter("transfer")
	climber.goal = spots.to[0]
	var start: Vector3 = sim.global_position
	await _until(func() -> bool: return sim.arm_phase == Player.ArmPhase.PULL \
		and sim.global_position.distance_to(start) > 1.6, 30.0)
	await _picture(path % 2)

	Engine.time_scale = 1.0
	await _take_wall(up, spots.mantle)
	await _wait(0.5)
	Engine.time_scale = 0.08
	climber.enter("top")

	await _until(func() -> bool: return not sim.wall_climber._mantle_path.is_empty() \
		and sim.global_position.y > sim.wall_climber._mantle_path[0].y - 0.35, 30.0)
	await _picture(path % 4)
	get_tree().quit()


func _picture(file: String) -> void:
	var sim := sims[_climber_slot()]
	_fresh_cut = true
	await get_tree().process_frame
	await get_tree().process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	print("still %s: at %s mode %d arm %d wall %s" % [file.get_file(), sim.global_position.snapped(Vector3.ONE * 0.1),
		sim.mode, sim.arm_phase, sim.wall_n.snapped(Vector3.ONE * 0.1)])
	if DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png(file)


# Slow motion on each step of a transfer: the log gives the film time of every one.
func _log_arm(up: int) -> void:
	var seen := 0
	while is_inside_tree():
		if copies[up].arm_phase != seen:
			seen = copies[up].arm_phase
			print("reel %5.1f s  arm phase %d" % [_clock, seen])
		await get_tree().physics_frame


# One claw plant after another from the side, slowed right down.
func _claw_plant(up: int) -> void:
	_say("claw plant")
	_cut_to(Cam.SIDE)
	await _wait(0.3)
	Engine.time_scale = 0.1
	bots[up].enter("climb")
	await _wait(3.6)
	bots[up].enter("hold")
	Engine.time_scale = 1.0


func _shots_of(slot: int, kind: String) -> int:
	return (stats.weapons[slot].get(kind, [0]) as Array)[0]


# Keeps the trigger live until this bot has used the weapon once more.
func _fire_once(slot: int, kind: String, limit: float, count := 1) -> void:
	var goal := _shots_of(slot, kind) + count
	bots[slot].armed = true
	await _until(func() -> bool: return _shots_of(slot, kind) >= goal, limit)
	bots[slot].armed = false


# A close shot of one fighter's hands, from in front and to the side.
func _hands_shot(slot: int, eye: Vector3, fov: float) -> void:
	_script_pose = func() -> Array:
		var at := copies[slot].view_position() + Vector3.UP * 1.15
		return [_pull_in(at, at + eye), at, fov]
	_cut_to(Cam.SCRIPT)


# The pistol, the knife, then the sniper: one body shot and one to the head. `from` is the west end of an open
# stretch of street running east.
func _weapons(shooter: int, other: int, from: Vector3) -> void:
	for slot in 2:
		bots[slot].scripted = true
		bots[slot].armed = false
		bots[slot].enter("duel")
		bots[slot].steady = true
		server.rules.lives[slot].health = Duel.MAX_HEALTH
	var bot := bots[shooter]
	var east := func(metres: float) -> Vector3: return from + Vector3(metres, 0.0, 0.0)

	_say("pistol")
	_place(shooter, east.call(7.0), PI * 0.5)
	_place(other, east.call(0.0), -PI * 0.5)
	_hands_shot(shooter, Vector3(-1.7, 0.35, -1.7), 42.0)
	Engine.time_scale = 1.0
	await _wait(0.8)
	Engine.time_scale = 0.4
	bot.force_weapon = 1
	await _wait(1.2)
	await _fire_once(shooter, "pistol", 3.0, 2)
	await _wait(0.6)

	_say("knife")
	Engine.time_scale = 1.0
	_place(shooter, east.call(5.2), PI * 0.5)
	_place(other, east.call(3.4), -PI * 0.5)
	_hands_shot(shooter, Vector3(-0.7, 0.45, -2.2), 46.0)
	bot.force_weapon = 0
	await _wait(0.5)
	Engine.time_scale = 0.35
	bot.force_weapon = 2
	await _wait(1.3)
	await _fire_once(shooter, "knife", 3.0)
	await _wait(1.2)

	_say("sniper")
	Engine.time_scale = 1.0
	bot.force_weapon = -1
	bot.primary = Tuning.Weapon.SNIPER
	_place(shooter, east.call(0.0), -PI * 0.5)
	_place(other, east.call(11.0), PI * 0.5)
	for slot in 2:
		server.rules.lives[slot].health = Duel.MAX_HEALTH
	bot.force_weapon = 0
	_script_pose = func() -> Array:
		var a := copies[shooter].view_position() + Vector3.UP * 1.3
		var b := copies[other].view_position() + Vector3.UP * 1.2
		return [_pull_in(a, a + Vector3(-1.5, 0.55, 2.1)), a.lerp(b, 0.35), 46.0]
	_cut_to(Cam.SCRIPT)
	await _wait(1.4)
	bot.aim_head = 0
	Engine.time_scale = 0.35
	await _fire_once(shooter, "sniper", 6.0)
	_say("sniper hit")
	await _wait(1.0)

	_say("headshot")
	bot.force_weapon = -1
	_script_pose = func() -> Array:
		var at := copies[other].view_position() + Vector3.UP * 1.35
		return [_pull_in(at, at + Vector3(-1.6, 0.35, 2.0)), at, 44.0]
	_cut_to(Cam.SCRIPT)
	bot.aim_head = 1
	Engine.time_scale = 0.2
	await _wait(0.6)
	var kills: int = stats.kills
	await _fire_once(shooter, "sniper", 8.0)
	_say("headshot kill" if stats.kills > kills else "no headshot kill")
	await _wait(0.5)
	_watch_fall(other)
	Engine.time_scale = 0.35
	await _wait(1.4)
	# The shooter with the sniper while the loser respawns.
	_hands_shot(shooter, Vector3(1.6, 0.4, 1.9), 46.0)
	Engine.time_scale = 1.0
	await _wait(1.2)
	Engine.time_scale = 1.0
	bot.primary = Tuning.Weapon.RIFLE
	for slot in 2:
		bots[slot].aim_head = -1
		bots[slot].steady = false
		bots[slot].force_weapon = -1
		bots[slot].enter("hold")
	await _until(func() -> bool: return sims[0].alive and sims[1].alive, 6.0)


# A firefight to the death: the shots follow whoever is about to die.
func _last_fight(jet: int, up: int, jet_at: Vector3, up_at: Vector3, side: Vector3) -> void:
	_say("fight")
	Engine.time_scale = 1.0
	_place(jet, jet_at, -PI * 0.5)
	_place(up, up_at, PI * 0.5)
	for slot in 2:
		server.rules.lives[slot].health = Duel.MAX_HEALTH
		bots[slot].scripted = true
		bots[slot].armed = true
		bots[slot].on_health(Duel.MAX_HEALTH)
	bots[jet].skill = 0.95
	bots[up].skill = 0.35
	bots[jet].enter("duel")
	bots[up].enter("duel")
	_shot_of(jet, side, 62.0, true)
	var kills: int = stats.kills
	var fight := _clock
	var turn := 0
	var cut := _clock
	var victim := -1
	while stats.kills == kills and _clock - fight < 18.0:
		await get_tree().physics_frame
		if victim >= 0:
			continue
		# Stay with whoever is about to die, so the kill happens on screen.
		for slot in 2:
			if server.rules.lives[slot].health <= 45:
				victim = slot
		if victim >= 0:
			_cut_to(Cam.CHASE_A + victim)
		elif _clock - cut > 1.8:
			cut = _clock
			turn += 1
			match turn % 3:
				1:
					_cut_to(Cam.CHASE_A + up)
				2:
					_cut_to(Cam.WIDE)
				_:
					_cut_to(Cam.CHASE_A + jet)
	_say("kill" if stats.kills > kills else "no kill")
	for bot in bots:
		bot.armed = false
	if stats.kills > kills:
		_watch_fall(0 if server.rules.lives[0].health <= 0 else 1)
		Engine.time_scale = 0.35
		await _wait(2.4)
		Engine.time_scale = 1.0
	await _wait(1.0)
	print("reel done at %.1f s" % _clock)
	get_tree().quit()


# The spire's west face, under the bridge to the terminal, then down the avenue.
func _city_reel(jet: int, up: int) -> void:
	var climber := bots[up]
	var sim := sims[up]
	var spots: Dictionary = SPOTS.cyber
	_place(jet, _layout.SPAWNS[0], 0.0)

	_say("climb")
	await _take_wall(up, spots.climb)
	_script_pose = func() -> Array:
		var at := copies[up].view_position() + Vector3.UP
		return [_pull_in(at, at + Vector3(-1.3, 0.3, 4.2)), at, 52.0]
	_cut_to(Cam.SCRIPT)
	Engine.time_scale = 0.5
	await _wait(0.6)
	climber.enter("climb")
	await _until(func() -> bool: return sim.global_position.y > 4.7, 5.0)
	climber.enter("hold")
	await _wait(1.0)

	_say("transfer")
	Engine.time_scale = 1.0
	_script_pose = func() -> Array:
		var at := copies[up].view_position() + Vector3.UP
		var eye := Vector3(-9.4, at.y + 0.5, at.z + 5.0)
		return [_pull_in(at, eye), at, 60.0]
	_cut_to(Cam.SCRIPT)
	await _wait(0.7)
	Engine.time_scale = 0.15
	climber.enter("transfer")
	climber.goal = spots.to[0]
	await _until(func() -> bool: return sim.mode == Player.Mode.WALL and sim.wall_n.x > 0.9, 9.0)
	await _wait(1.0)

	_say("take off")
	Engine.time_scale = 0.8
	var flyer := bots[jet]
	var pilot := sims[jet]
	_place(up, _layout.SPAWNS[1], PI)
	var launch: Vector3 = _layout.SPAWNS[0]
	_place(jet, launch, 0.0)
	_shot_of(jet, Vector3(4.2, 1.2, 2.6), 62.0, true)
	await _wait(0.6)
	flyer.enter("takeoff")
	await _until(func() -> bool: return pilot.mode == Player.Mode.FLY, 2.0)
	flyer.enter("rise")
	flyer.goal = launch + Vector3.UP * (13.0 - launch.y)
	await _until(func() -> bool: return pilot.global_position.y > 12.6, 2.5)
	_say("cruise")
	_shot_of(jet, Vector3(4.5, 1.8, 3.0), 66.0, true)
	flyer.enter("cruise")
	flyer.goal = Vector3(10.0, 13.0, 22.0)
	await _until(func() -> bool: return pilot.global_position.distance_to(flyer.goal) < 2.2, 3.5)
	_say("dive")
	flyer.enter("dive")
	flyer.goal = Vector3(10.0, 0.0, 10.0)
	await _until(func() -> bool: return pilot.global_position.y < 3.0 or pilot.mode == Player.Mode.GROUND, 3.0)
	_say("land")
	flyer.enter("land")
	flyer.goal = Vector3(10.0, 0.0, 10.0)
	await _until(func() -> bool: return pilot.mode == Player.Mode.GROUND, 3.0)
	flyer.enter("hold")
	await _wait(0.8)

	await _last_fight(jet, up, Vector3(-9.0, 0.0, 30.0), Vector3(11.0, 0.0, 30.0), Vector3(-3.6, 1.3, 1.1))


func _play_reel() -> void:
	await _until(func() -> bool: return Net.match_state.get("phase") == "playing", 5.0)
	var jet := 0 if Net.match_state.rigs[0] == Player.Rig.JETPACK else 1
	var up := 1 - jet
	var climber := bots[up]
	var flyer := bots[jet]
	var sim := sims[up]
	for bot in bots:
		bot.scripted = true
		bot.armed = false
		bot.enter("hold")
	_log_arm(up)
	if map == "cyber":
		await _city_reel(jet, up)
		return
	_place(jet, _layout.SPAWNS[0], 0.0)

	# Straight up a wall, seen along it. C3's south face, with the street behind.
	_place(up, Vector3(0.0, 0.0, 4.55), 0.0)
	climber.enter("approach")
	climber.goal = Vector3(0.0, 1.4, 4.0)
	_script_pose = func() -> Array:
		var at := copies[up].view_position() + Vector3.UP
		return [Vector3(at.x + 3.8, at.y + 0.2, 4.95), at, 50.0]
	_cut_to(Cam.SCRIPT)
	Engine.time_scale = 0.5
	await _until(func() -> bool: return sim.mode == Player.Mode.WALL, 2.0)
	await _wait(0.8)
	_say("climb")
	for burst in 3:
		climber.enter("climb")
		var from := sim.global_position.y
		await _until(func() -> bool: return sim.global_position.y > from + 1.7, 1.0)
		climber.enter("hold")
		await _wait(0.7)

	await _claw_plant(up)

	# A slow full turn while holding on.
	_say("turn")
	Engine.time_scale = 1.0
	_shot_of(up, Vector3(1.9, 0.5, 2.6), 54.0, true)
	climber.enter("face")
	var began := _clock
	while _clock - began < 5.0:
		var angle := TAU * minf((_clock - began) / 4.6, 1.0)
		climber.goal = Vector3.FORWARD.rotated(Vector3.UP, angle)
		await get_tree().physics_frame
	await _wait(0.4)

	# Round the corner onto the east face.
	_say("corner")
	_place(up, Vector3(1.6, 4.0, 4.45), 0.0)
	climber.enter("approach")
	climber.goal = Vector3(1.6, 5.0, 4.0)
	_script_pose = func() -> Array:
		return [Vector3(7.3, 6.0, 7.1), Vector3(3.6, 4.8, 3.6), 46.0]
	_cut_to(Cam.SCRIPT)
	await _until(func() -> bool: return sim.mode == Player.Mode.WALL, 2.0)
	await _wait(0.8)
	Engine.time_scale = 0.22
	climber.enter("corner")
	climber.side = 1.0
	await _until(func() -> bool: return sim.wall_n.x > 0.9, 4.0)
	await _wait(1.0)
	_say("cornered")

	# Across the street to another wall, in slow motion.
	Engine.time_scale = 1.0
	_place(up, Vector3(-2.6, 3.6, 4.45), 0.0)
	climber.enter("approach")
	climber.goal = Vector3(-2.6, 4.6, 4.0)
	_script_pose = func() -> Array:
		var at := copies[up].view_position() + Vector3.UP
		return [Vector3(at.x - 4.6, at.y + 0.9, 6.1), at, 62.0]
	_cut_to(Cam.SCRIPT)
	await _until(func() -> bool: return sim.mode == Player.Mode.WALL, 2.0)
	await _wait(0.5)
	_say("transfer")
	Engine.time_scale = 0.1
	climber.enter("transfer")
	climber.goal = Vector3(1.8, 4.4, 8.0)
	await _until(func() -> bool: return sim.mode == Player.Mode.WALL and sim.wall_n.z < -0.9, 9.0)
	await _wait(0.9)

	# Off that wall with a jump, caught by the one opposite.
	_say("wall jump")
	Engine.time_scale = 0.3
	climber.enter("leap")
	await _until(func() -> bool: return sim.mode == Player.Mode.WALL and sim.wall_n.z > 0.9, 4.0)
	await _wait(0.6)

	# Up to the lip and over it.
	_say("mantle")
	Engine.time_scale = 1.0
	_place(up, Vector3(1.0, 8.4, 4.45), 0.0)
	climber.enter("approach")
	climber.goal = Vector3(1.0, 9.6, 4.0)
	_script_pose = func() -> Array:
		return [Vector3(5.2, 13.5, 7.0), Vector3(1.0, 11.8, 3.8), 46.0]
	_cut_to(Cam.SCRIPT)
	await _until(func() -> bool: return sim.mode == Player.Mode.WALL, 2.0)
	await _wait(0.4)
	Engine.time_scale = 0.2
	climber.enter("top")
	await _until(func() -> bool: return sim.mode != Player.Mode.WALL, 4.0)
	climber.enter("hold")
	await _wait(0.9)
	_say("over")

	await _weapons(up, jet, Vector3(-9.0, 0.0, 6.0))

	# Cross the silo beside its switchgear and come down onto the next roof.
	Engine.time_scale = 0.6
	_place(up, _layout.SPAWNS[1], PI)
	var pilot := sims[jet]
	_place(jet, Vector3(2.8, 6.05, 12.0), 0.0)
	_shot_of(jet, Vector3(4.2, 1.2, 2.6), 62.0, true)
	await _wait(0.6)
	_say("take off")
	flyer.enter("takeoff")
	await _until(func() -> bool: return pilot.mode == Player.Mode.FLY, 2.0)
	flyer.enter("rise")
	flyer.goal = Vector3(2.8, 13.0, 12.0)
	await _until(func() -> bool: return pilot.global_position.y > 12.6, 2.0)
	_say("cruise")
	_shot_of(jet, Vector3(5.5, 1.8, -0.8), 66.0, true)
	flyer.enter("cruise")
	flyer.goal = Vector3(2.8, 13.0, -6.0)
	await _until(func() -> bool: return pilot.global_position.z < -5.0, 3.0)
	_say("dive")
	flyer.enter("dive")
	flyer.goal = Vector3(2.8, 6.0, -12.0)
	await _until(func() -> bool: return pilot.global_position.y < 9.0, 2.0)
	_say("land")
	_shot_of(jet, Vector3(4.0, 1.4, 2.4), 62.0, true)
	flyer.enter("land")
	flyer.goal = Vector3(2.8, 6.0, -13.0)
	await _until(func() -> bool: return pilot.mode == Player.Mode.GROUND, 3.0)
	flyer.enter("hold")
	await _wait(1.0)

	await _last_fight(jet, up, Vector3(-11.0, 0.0, 6.0), Vector3(9.0, 0.0, 6.0), Vector3(-3.6, 1.3, 1.1))
