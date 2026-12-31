extends Node3D
## Independent flight trace for the jetpack rig. It drives the real rig through
## player.step() at 60 Hz with plain commands and prints one table of what the
## body did. --fixed-fps 60 only makes the run finish in seconds instead of
## real time; the ticks are the same.
## Run: godot --headless --fixed-fps 60 --path game res://tests/flight_trace.tscn

const PlayerCommand = preload("res://player/player_command.gd")
const Player = preload("res://player/player.gd")
const Tuning = preload("res://core/tuning.gd")
const DELTA := 1.0 / 60.0
## A speed counts as reached at this share of the speed the rig settles on.
const REACHED := 0.99
## Slower than this counts as stopped, in m/s.
const STOP_SPEED := 0.01
## Every run faces -Z: W flies toward -Z and D toward +X.
const IN_W := Vector2(0.0, -1.0)
const IN_S := Vector2(0.0, 1.0)
const IN_D := Vector2(1.0, 0.0)
const IN_WD := Vector2(1.0, -1.0)
const ORIGIN := Vector3(0.0, 0.02, 0.0)
## Descents start here, in the air, so they never reach the floor.
const HIGH := Vector3(60.0, 60.0, 60.0)
## The wall the body scrapes along starts at this x and lies toward +X.
const SCRAPE_X := 30.0
## The wall the body hits head-on starts at this z and lies toward -Z.
const HEADON_X := -30.0
const HEADON_Z := -60.0
## How far off the motion the swept wish stays, just inside FLIGHT_TURN_ANGLE.
const SWEEP_OFF := deg_to_rad(49.0)
## The tap cycles start here, high enough that the longest fall stays in the air.
const TAP_HIGH := Vector3(60.0, 150.0, 60.0)

@onready var player: Player = $Player

var _tick: int
var _bad_ticks: int # ticks with a NaN or an infinity in the body state
var _rows: Array[PackedStringArray] = []
var _failures: Array[String] = []
var _cruise: float # horizontal speed of W alone after 3 s
var _burn: bool # the tank drains; otherwise it is topped up so long runs can be measured
var _reverse_ticks: int # a full reversal by braking and thrusting back


func _ready() -> void:
	await _test_transitions()
	await _test_speeds()
	await _test_weapons()
	await _test_ramp()
	await _test_reversal()
	await _test_steering()
	await _test_vertical()
	await _test_stops()
	await _test_walls()
	await _test_tank()
	await _test_tapping()
	await _test_ceiling()
	_row("finite state", "every tick of this run", "%d bad" % _bad_ticks, "of %d" % _tick,
		_judge(_bad_ticks == 0, "no NaN or infinity in position, velocity or fuel"))
	_print_table()
	print("Flight checks finished with %d failure(s)." % _failures.size())
	get_tree().quit(0 if _failures.is_empty() else 1)


func _test_transitions() -> void:
	# One tap is a jump. Two take off.
	await _respawn(ORIGIN)
	var cmd := _command()
	cmd.jump = true
	cmd.jump_pressed = true
	await _step(cmd)
	var jumped: bool = player.velocity.y > 0.0 and player.mode == Player.Mode.AIR
	cmd.jump = false
	cmd.jump_pressed = false
	await _run(cmd, 10)
	_row("takeoff", "one tap of Space", "jump" if jumped else "see check", "",
		_judge(jumped and not player.jetpack.flying, "one tap jumps and does not start flight"))

	await _respawn(ORIGIN)
	await _double_tap(6)
	var took_off: bool = player.jetpack.flying and player.mode == Player.Mode.FLY
	await _run(_command(), 60)
	_row("takeoff", "two taps of Space, 0.12 s apart", "flight" if took_off else "no flight", "",
		_judge(took_off and player.jetpack.flying and player.mode == Player.Mode.FLY,
			"a double-tap takes off and the flight holds"))
	_row("hover", "feet above the floor after 1 s", "%.2f" % player.global_position.y, "m")
	_row("hover", "speed left after 1 s without input", "%.4f" % player.velocity.length(), "m/s")

	# Two taps of descend cut the jets. Climb first: each tap also lowers the player.
	cmd = _command()
	cmd.ascend = true
	await _run(cmd, 40)
	await _double_descend()
	await _run(_command(), 6)
	var cut: bool = not player.jetpack.flying and player.mode == Player.Mode.AIR and player.velocity.y < 0.0
	var from_y: float = player.global_position.y
	await _run(_command(), 10)
	_row("cut-off", "two taps of Ctrl in flight", "falls" if cut else "see check", "",
		_judge(cut and player.global_position.y < from_y, "a double-tap in flight cuts the jets and the body falls"))

	# Two more taps bring them back.
	await _double_tap(6)
	await _run(_command(), 6)
	_row("takeoff", "two taps while falling", "flight" if player.jetpack.flying else "no flight", "",
		_judge(player.jetpack.flying and player.mode == Player.Mode.FLY, "a double-tap restarts the flight in mid-air"))

	# Descending onto the floor ends the flight.
	cmd = _command()
	cmd.descend = true
	var ticks: int = await _run_until(cmd, func() -> bool: return player.mode == Player.Mode.GROUND, 300)
	await _run(_command(), 6)
	_row("landing", "Ctrl held from a hover", _secs(ticks), "s",
		_judge(ticks >= 0 and player.mode == Player.Mode.GROUND and not player.jetpack.flying,
			"descending onto the floor ends in a standstill on the ground"))

	# So does falling after a cut-off.
	await _double_tap(6)
	await _run(_command(), 30)
	await _double_descend()
	ticks = await _run_until(_command(), func() -> bool: return player.mode == Player.Mode.GROUND, 300)
	_row("landing", "fall after a cut-off", _secs(ticks), "s",
		_judge(ticks >= 0 and player.mode == Player.Mode.GROUND and not player.jetpack.flying,
			"the body lands and stays on the ground after a cut-off"))

	# Holding it from the ground is enough.
	await _respawn(ORIGIN)
	cmd = _command()
	cmd.jump = true
	cmd.ascend = true
	cmd.jump_pressed = true
	await _step(cmd)
	cmd.jump_pressed = false
	ticks = await _run_until(cmd, func() -> bool: return player.jetpack.flying, 60)
	_row("takeoff", "Space held from the ground", _secs(ticks), "s",
		_judge(ticks >= 0 and ticks * DELTA <= 0.3, "the engine starts as the jump tops out"))


func _test_speeds() -> void:
	var names: Array[String] = ["W", "W+D", "W+rise", "W+descend", "W+D+descend"]
	var top: Array[Vector3] = [] # horizontal, forward and signed vertical top speed
	for index in range(names.size()):
		await _launch(HIGH if index >= 3 else ORIGIN)
		var cmd := _command()
		cmd.move = IN_WD if index == 1 or index == 4 else IN_W
		cmd.ascend = index == 2
		cmd.descend = index >= 3
		var fastest := Vector3.ZERO
		var down := 0.0
		for _i in range(180):
			await _step(cmd)
			fastest.x = maxf(fastest.x, _h_speed())
			fastest.y = maxf(fastest.y, _fwd())
			fastest.z = maxf(fastest.z, player.velocity.y)
			down = maxf(down, -player.velocity.y)
		fastest.z = -down if down > fastest.z else fastest.z
		top.append(fastest)

	var alone: Vector3 = top[0]
	for index in range(names.size()):
		var speed: Vector3 = top[index]
		var check := ""
		match index:
			1:
				var most := alone.x * (1.0 + Tuning.FLIGHT_STRAFE_BONUS * 0.5)
				check = _judge(absf(speed.x - most) <= 0.01, "W plus half the strafe bonus (%.3f m/s)" % most)
			2, 3:
				var kept: float = speed.y / alone.y if alone.y > 0.0 else 0.0
				check = _judge(kept >= 0.97, "keeps %.1f%% of the W forward speed" % (kept * 100.0))
			4:
				check = "forward %.3f m/s" % speed.y
		_row("top speed h / v", names[index], "%.3f / %+.3f" % [speed.x, speed.z], "m/s", check)


## The held weapon scales the flight top speeds (Tuning.WEAPONS "speed") and nothing else.
func _test_weapons() -> void:
	for kind: int in [Tuning.Weapon.KNIFE, Tuning.Weapon.PISTOL, Tuning.Weapon.RIFLE, Tuning.Weapon.SNIPER]:
		var scale: float = Tuning.WEAPONS[kind].speed
		await _launch(HIGH)
		var cmd := _command()
		cmd.primary = kind if kind == Tuning.Weapon.SNIPER else Tuning.Weapon.RIFLE
		cmd.weapon = 0 if kind == Tuning.Weapon.RIFLE or kind == Tuning.Weapon.SNIPER \
			else (1 if kind == Tuning.Weapon.PISTOL else 2)
		cmd.move = IN_W
		await _step(cmd)
		await _run(cmd, 59)
		var cruise := _h_speed()
		cmd.ascend = true
		await _run(cmd, 60)
		var rise: float = player.velocity.y
		cmd.ascend = false
		cmd.descend = true
		await _run(cmd, 60)
		_row("speed by weapon", "%s held (x%.2f): cruise, rise, descend" % [Tuning.WEAPONS[kind].name, scale],
			"%.2f / %+.2f / %+.2f" % [cruise, rise, player.velocity.y], "m/s",
			_judge(player.weapon == kind and absf(cruise - Tuning.FLIGHT_SPEED * scale) < 0.01
				and absf(rise - Tuning.FLIGHT_RISE_SPEED * scale) < 0.01
				and absf(player.velocity.y + Tuning.FLIGHT_DESCEND_SPEED * scale) < 0.01,
				"the base speeds times %.2f" % scale))


func _test_ramp() -> void:
	await _launch(ORIGIN)
	var cmd := _command()
	cmd.move = IN_W
	var from: Vector3 = player.global_position
	var speeds: Array[float] = []
	var path: Array[Vector3] = []
	for _i in range(180):
		await _step(cmd)
		speeds.append(_h_speed())
		path.append(player.global_position)
	_cruise = speeds[speeds.size() - 1]
	var reach: int = _first_above(speeds, REACHED * _cruise) + 1
	_row("time to cruise", "W from a still hover", _secs(reach), "s", "99%% of %.3f" % _cruise)
	_row("cruise speed", "W held for 3 s", "%.3f" % _cruise, "m/s")
	# Stop to full speed: the expected time and distance from rest at FLIGHT_ACCELERATION.
	var due: float = Tuning.FLIGHT_SPEED / Tuning.FLIGHT_ACCELERATION
	var far: float = Tuning.FLIGHT_SPEED * Tuning.FLIGHT_SPEED / (2.0 * Tuning.FLIGHT_ACCELERATION)
	var gone := _flat_distance(from, path[reach - 1])
	_row("stop to full speed", "W from a still hover, to 99% of cruise", _secs(reach), "s",
		_judge(absf(reach * DELTA - due) <= DELTA + 1e-9, "about %.2f s from rest" % due))
	_row("stop to full distance", "straight line, by then", "%.3f" % gone, "m",
		_judge(absf(gone - far) <= Tuning.FLIGHT_SPEED * DELTA, "about %.2f m from rest" % far))


func _test_reversal() -> void:
	# A new direction brakes the old speed to under FLIGHT_TURN_SPEED, then kicks the new way (steam turn).
	var speed := Tuning.FLIGHT_SPEED
	var turn := Tuning.FLIGHT_TURN_SPEED
	var due: float = (speed - turn) / Tuning.FLIGHT_TURN_BRAKE + (speed + turn) / Tuning.STEAM_ACCELERATION
	var far: float = (speed * speed - turn * turn) / (2.0 * Tuning.FLIGHT_TURN_BRAKE) \
		+ (turn * turn + speed * speed) / (2.0 * Tuning.STEAM_ACCELERATION)
	var back := await _turn_from_cruise(IN_S, Vector3(0.0, 0.0, 1.0))
	_reverse_ticks = back["ticks"]
	var braking := ceili(((speed - turn) / Tuning.FLIGHT_TURN_BRAKE) / DELTA)
	_row("full reversal", "W to S at cruise, %.2f s of brake" % (back["brake"] * DELTA), _secs(back["ticks"]), "s",
		_judge(back["ticks"] > 0 and absf(back["ticks"] * DELTA - due) <= 2.0 * DELTA + 1e-9
			and absi(back["brake"] - braking) <= 1 and back["new_way"] <= 1e-4
			and absf(back["first_drop"] - Tuning.FLIGHT_TURN_BRAKE * DELTA) <= 1e-3,
			"about %.2f s; no speed the new way above %.0f m/s; the brake starts on the very tick" % [due, turn]))
	_row("reversal distance", "travelled until back at full speed", "%.3f" % back["path"], "m",
		_judge(absf(back["path"] - far) <= 2.0 * speed * DELTA, "about %.2f m" % far))
	_row("reversal overshoot", "carried past the turn, along the old way", "%.3f" % back["over"], "m")

	# A right angle: the same brake, then a thrust that ends up steering the last part.
	var due90: float = (speed - turn) / Tuning.FLIGHT_TURN_BRAKE \
		+ sqrt(speed * speed + turn * turn) / Tuning.STEAM_ACCELERATION
	var right := await _turn_from_cruise(IN_D, Vector3(1.0, 0.0, 0.0))
	_row("90 degree turn", "W to D at cruise, %.2f s of brake" % (right["brake"] * DELTA), _secs(right["ticks"]), "s",
		_judge(right["ticks"] > 0 and right["ticks"] * DELTA >= due90 - DELTA - 1e-9
			and right["ticks"] <= back["ticks"] + 1 and right["new_way"] <= 1e-4,
			"at least the %.2f s of a brake and a thrust, no longer than a full reversal" % due90))
	_row("90 degree distance", "travelled until at full speed the new way", "%.3f" % right["path"], "m")
	_row("90 degree overshoot", "carried past the turn, along the old way", "%.3f" % right["over"], "m")


## Flies W at cruise, then asks for wish until the motion runs at 99% of cruise along way.
func _turn_from_cruise(wish: Vector2, way: Vector3) -> Dictionary:
	await _launch(HIGH)
	var cmd := _command()
	cmd.move = IN_W
	await _run(cmd, 180)
	var from: Vector3 = player.global_position
	var speed0 := _h_speed()
	cmd.move = wish
	var path := 0.0
	var brake := 0
	var new_way := 0.0 # most speed along the new way while the old speed was still above FLIGHT_TURN_SPEED
	var first_drop := 0.0
	var ticks := 0
	while ticks < 300:
		var last: Vector3 = player.global_position
		await _step(cmd)
		ticks += 1
		if ticks == 1:
			first_drop = speed0 - _h_speed()
		path += _flat_distance(last, player.global_position)
		if player.jetpack._braking:
			brake += 1
			new_way = maxf(new_way, player.velocity.dot(way))
		if player.velocity.dot(way) >= REACHED * _cruise:
			break
	return {"ticks": ticks, "brake": brake, "path": path, "new_way": new_way, "first_drop": first_drop,
		"over": -(player.global_position.z - from.z)}


func _test_steering() -> void:
	# A wish inside the angle steers. Swept round in small steps it must not beat braking and thrusting back.
	await _launch(HIGH)
	var cmd := _command()
	cmd.move = IN_W
	await _run(cmd, 180)
	var start := _heading()
	var ticks := 0
	while ticks < 400 and absf(wrapf(_heading() - start, 0.0, TAU)) < PI - deg_to_rad(0.5):
		var wish: float = _heading() + SWEEP_OFF
		cmd.move = Vector2(sin(wish), -cos(wish))
		await _step(cmd)
		ticks += 1
	_row("steering sweep", "wish kept %.0f degrees off the motion, round to the back" % rad_to_deg(SWEEP_OFF),
		_secs(ticks), "s", _judge(ticks >= _reverse_ticks,
			"a full turn by steering takes at least the %.3f s of a brake and a thrust back" % (_reverse_ticks * DELTA)))

	# What a keyboard can sweep: W+D, then D once D is inside the angle.
	var straight := await _turn_from_cruise(IN_D, Vector3.RIGHT)
	await _launch(HIGH)
	cmd = _command()
	cmd.move = IN_W
	await _run(cmd, 180)
	ticks = 0
	while ticks < 300:
		var to_d: float = absf(angle_difference(_heading(), PI * 0.5))
		cmd.move = IN_WD if to_d > Tuning.FLIGHT_TURN_ANGLE else IN_D
		await _step(cmd)
		ticks += 1
		if player.velocity.x >= REACHED * _cruise:
			break
	_row("two-step turn", "W+D, then D once it is inside the angle", _secs(ticks), "s",
		_judge(ticks >= straight["ticks"], "no quicker than braking for D at once (%.3f s)" % (straight["ticks"] * DELTA)))

	# The brake holds until the speed is under FLIGHT_TURN_SPEED, even with the wish back inside the angle.
	await _launch(HIGH)
	cmd = _command()
	cmd.move = IN_W
	await _run(cmd, 180)
	cmd.move = IN_S
	await _run(cmd, 5)
	cmd.move = IN_W
	var held := 0
	while held < 60 and player.jetpack._braking:
		await _step(cmd)
		held += 1
	var braking := ceili(((Tuning.FLIGHT_SPEED - Tuning.FLIGHT_TURN_SPEED) / Tuning.FLIGHT_TURN_BRAKE) / DELTA)
	_row("brake holds", "S for 5 ticks, then W again: more ticks of brake", "%d" % held, "",
		_judge(absi(held - (braking - 5)) <= 1,
			"the brake runs its %.2f s before the engine thrusts the old way again" %
			((Tuning.FLIGHT_SPEED - Tuning.FLIGHT_TURN_SPEED) / Tuning.FLIGHT_TURN_BRAKE)))


func _test_vertical() -> void:
	# Lift against the motion brakes the same way, from 9 m/s up to 11 m/s down and back.
	var speed := Tuning.FLIGHT_RISE_SPEED
	var turn := Tuning.FLIGHT_TURN_SPEED
	var due: float = (speed - turn) / Tuning.FLIGHT_TURN_BRAKE \
		+ (Tuning.FLIGHT_DESCEND_SPEED + turn) / Tuning.FLIGHT_VERTICAL_ACCELERATION
	await _launch(HIGH)
	var cmd := _command()
	cmd.ascend = true
	await _run(cmd, 40)
	cmd.ascend = false
	cmd.descend = true
	var before: float = player.velocity.y
	await _step(cmd)
	var first_drop: float = before - player.velocity.y
	var ticks := 1
	while ticks < 120 and player.velocity.y > -REACHED * Tuning.FLIGHT_DESCEND_SPEED:
		await _step(cmd)
		ticks += 1
	_row("rise to fall", "Space to Ctrl at %.0f m/s up" % speed, _secs(ticks), "s",
		_judge(absf(first_drop - Tuning.FLIGHT_TURN_BRAKE * DELTA) <= 1e-3 and ticks * DELTA >= due - DELTA - 1e-9,
			"the brake starts on the very tick; at least the %.2f s of a brake and a thrust" % due))
	cmd.ascend = true
	cmd.descend = false
	before = player.velocity.y
	await _step(cmd)
	first_drop = before - player.velocity.y
	ticks = 1
	while ticks < 120 and player.velocity.y < REACHED * speed:
		await _step(cmd)
		ticks += 1
	_row("fall to rise", "Ctrl to Space at %.0f m/s down" % Tuning.FLIGHT_DESCEND_SPEED, _secs(ticks), "s",
		_judge(absf(first_drop + Tuning.FLIGHT_TURN_BRAKE * DELTA) <= 1e-3,
			"the brake starts on the very tick (%.2f s)" % (ticks * DELTA)))

func _test_stops() -> void:
	await _launch(ORIGIN)
	var cmd := _command()
	cmd.move = IN_W
	await _run(cmd, 180)
	var from: Vector3 = player.global_position
	var speed0: float = _h_speed()
	cmd.move = Vector2.ZERO
	var speeds: Array[float] = []
	var path: Array[Vector3] = []
	for _i in range(120):
		await _step(cmd)
		speeds.append(_h_speed())
		path.append(player.global_position)
	var stop: int = _first_below(speeds, STOP_SPEED) + 1
	var stop_time: float = stop * DELTA
	_row("time to stop", "everything released at %.2f m/s" % speed0, _secs(stop), "s",
		_judge(stop > 0 and stop_time >= 0.25 - 1e-9 and stop_time <= 0.45 + 1e-9, "stops in 0.25 to 0.45 s"))
	var distance := "n/a"
	if stop > 0:
		distance = "%.3f" % _flat_distance(from, path[stop - 1])
	_row("distance to stop", "straight line", distance, "m")
	# The body must be at rest one second after the release, and stay there.
	var drift: float = path[119].distance_to(path[59])
	_row("hover drift", "second after the first", "%.6f" % drift, "m",
		_judge(drift == 0.0, "exactly 0 one second after a stop"))
	_row("hover drift", "first second after the release",
		"%.4f" % path[59].distance_to(from), "m", "%.4f m/s at 1 s" % speeds[59])


func _test_walls() -> void:
	# Scraping: W+D pushes into a wall that runs along the way.
	for _once in range(1):
		await _launch(Vector3(SCRAPE_X - 2.0, 0.02, 0.0))
		var cmd := _command()
		cmd.move = IN_WD
		var contact: Array[bool] = []
		var forward: Array[float] = []
		var nearest_x := -INF # the wall is on the +X side
		while contact.size() < 240:
			await _step(cmd)
			contact.append(player.is_on_wall())
			forward.append(_fwd())
			nearest_x = maxf(nearest_x, player.global_position.x)
		var first: int = contact.find(true) + 1
		var kept := 0.0
		var used := 0
		for index in range(maxi(0, contact.size() - 60), contact.size()):
			if contact[index]:
				kept += forward[index]
				used += 1
		kept = kept / used if used > 0 else 0.0
		var top_on_wall := 0.0
		for index in range(contact.size()):
			if contact[index]:
				top_on_wall = maxf(top_on_wall, forward[index])
		_row("speed kept scraping", "W+D along a wall", "%.3f" % kept, "m/s forward",
			("%.0f%% of W at cruise (top %.3f on the wall); first contact %s; %d of the last 60 ticks on it; nearest x %.3f, face at %.1f"
			% [kept / _cruise * 100.0, top_on_wall, _secs(first), used, nearest_x, SCRAPE_X]))

	# Head-on: W straight into a wall.
	for _once in range(1):
		await _launch(Vector3(HEADON_X, 0.02, HEADON_Z + 15.0))
		var cmd := _command()
		cmd.move = IN_W
		var approach := 0.0
		var hit_speed := 0.0
		var hit_tick := -1
		var ticks := 0
		while ticks < 240 and hit_tick < 0:
			approach = _h_speed()
			await _step(cmd)
			ticks += 1
			if player.is_on_wall():
				hit_tick = ticks
				hit_speed = _h_speed()
		var after: Array[float] = []
		for _i in range(30):
			await _step(cmd)
			after.append(_h_speed())
		var note := "no wall contact, z %.2f" % player.global_position.z
		if hit_tick >= 0:
			note = ("%.0f%% of the %.2f m/s approach at %s; top %.0f%% in the next 0.5 s; z %.3f, wall face at %.1f" % [
				hit_speed / approach * 100.0, approach, _secs(hit_tick), float(after.max()) / approach * 100.0,
				player.global_position.z, HEADON_Z])
		_row("speed kept head-on", "W into a wall",
			"%.3f" % hit_speed, "m/s", note)
		# Half a second later D is added: how fast is the body a quarter second after that?
		cmd.move = IN_WD
		await _run(cmd, 15)
		_row("speed after the hit", "D added 0.5 s after the hit, 0.25 s of W+D",
			"%.3f" % _h_speed(), "m/s")


func _test_tank() -> void:
	await _launch(HIGH)
	await _respawn(ORIGIN)
	_burn = true
	await _double_tap(6)
	var cmd := _command()
	cmd.ascend = true
	var from_tick := _tick - 1 # the takeoff tick burns too
	await _run_until(cmd, func() -> bool: return not player.jetpack.flying, 600)
	var flown := _tick - from_tick - 1 # the last tick found it dry
	_row("tank", "flight on one tank", _secs(flown), "s",
		_judge(absf(flown * DELTA - Tuning.FLIGHT_FUEL_TIME) <= 0.0201, "lasts %.1f s" % Tuning.FLIGHT_FUEL_TIME))
	var height: float = player.global_position.y
	var dry_tick := _tick # the tick that found the tank dry
	var fall: int = await _run_until(cmd, func() -> bool: return player.is_on_floor(), 300)
	var free_fall := sqrt(2.0 * height / Tuning.GRAVITY)
	var filled := clampf((fall * DELTA - Tuning.FLIGHT_REFUEL_DELAY) / Tuning.FLIGHT_REFUEL_TIME, 0.0, 1.0)
	_row("tank", "fall from %.1f m, Space held" % height, _secs(fall), "s",
		_judge(fall > 0 and absf(fall * DELTA - free_fall) < 0.15
			and absf(player.jetpack.fuel - filled) <= 0.03,
			"falls freely (%.2f s as a free fall) while the engine is off and the tank refills to %.2f" % [free_fall, filled]))
	var refill: int = await _run_until(_command(), func() -> bool: return player.jetpack.fuel >= 1.0, 600)
	var due := Tuning.FLIGHT_REFUEL_DELAY + Tuning.FLIGHT_REFUEL_TIME
	_row("tank", "empty to full, falling then standing", _secs(fall + refill), "s",
		_judge(refill >= 0 and absf((fall + refill) * DELTA - due) <= 0.04, "full %.2f s after the engine stopped" % due))
	_burn = false


## The engine off refills the tank. Cutting it and restarting must never be free flight: climbing
## back out of a fall must spend more fuel than the fall refilled, for every length of fall.
func _test_tapping() -> void:
	_burn = true
	var climb: float = Tuning.FLIGHT_RISE_SPEED * Tuning.FLIGHT_FUEL_TIME # metres one tank climbs
	var shown: Array[int] = [15, 30, 45, 60, 90, 120]
	var best := -1.0 # the most fuel any fall length has left after the climb back
	var best_fall := 0.0
	var paper := -INF # the best the refilled fuel alone could climb, over the fall it came from
	var paper_fall := 0.0
	for fall_ticks in range(6, 150):
		var tap := await _tap(fall_ticks)
		if tap["net"] > best:
			best = tap["net"]
			best_fall = fall_ticks * DELTA
		if tap["gained"] * climb - tap["fallen"] > paper:
			paper = tap["gained"] * climb - tap["fallen"]
			paper_fall = fall_ticks * DELTA
		if fall_ticks in shown:
			var text: String
			if tap["climbed"]:
				text = "the climb back spent the refill and %.3f more, %.1f m down at the lowest, back in %.2f s" \
					% [-tap["net"], tap["lowest"], tap["back"] * DELTA]
			else:
				text = "ran dry %.0f m below the cut: the fall was never paid back" % tap["lowest"]
			_row("tap cycle", "cut at a rise, fall %.2f s, climb back to the cut height" % (fall_ticks * DELTA),
				"%+.3f" % tap["net"], "fuel",
				_judge(tap["net"] < 0.0, "%.3f refilled in a %.1f m fall (that fuel could climb %.1f m); %s"
					% [tap["gained"], tap["fallen"], tap["gained"] * climb, text]))
	_row("tap cycle", "every fall from 0.10 to 2.47 s, tick by tick: the best for the tapper", "%+.3f" % best, "fuel",
		_judge(best < 0.0, "no fall length refills more than the climb back spends (best: a %.2f s fall)" % best_fall))
	_row("tap cycle", "the refilled fuel alone, before the restart: the best fall", "%+.2f" % paper, "m of climb",
		"paper balance against the height fallen, for a %.2f s fall; the restart's brake and climb make it a loss" % paper_fall)
	_burn = false


## Rises on the engine, cuts it, falls for fall_ticks, then climbs back to the height of the cut.
func _tap(fall_ticks: int) -> Dictionary:
	await _launch(TAP_HIGH)
	var cmd := _command()
	cmd.ascend = true
	await _run(cmd, 40)
	await _double_descend()
	var fuel0: float = player.jetpack.fuel
	var cut: float = player.global_position.y
	await _run(_command(), fall_ticks)
	var fallen: float = cut - player.global_position.y
	var gained: float = player.jetpack.fuel - fuel0
	cmd.jump = true
	var lowest := fallen
	var back := 0
	while back < 900 and player.global_position.y < cut:
		await _step(cmd)
		back += 1
		lowest = maxf(lowest, cut - player.global_position.y)
		if not player.jetpack.flying:
			break # dry on the way back: from here it falls
	var climbed: bool = player.global_position.y >= cut
	return {"net": player.jetpack.fuel - fuel0 if climbed else -1.0, "climbed": climbed, "gained": gained,
		"fallen": fallen, "lowest": lowest, "back": back}


func _test_ceiling() -> void:
	var ceiling := 20.0 # the game has no height limit; this check sets its own
	await _launch(ORIGIN)
	player.flight_ceiling = ceiling
	var cmd := _command()
	cmd.ascend = true
	var highest := 0.0
	for _i in range(180):
		await _step(cmd)
		highest = maxf(highest, player.global_position.y)
	_row("ceiling", "Space held for 3 s", "%.3f" % highest, "m",
		_judge(highest <= ceiling and highest > ceiling - 0.1, "stops at a set ceiling of %.1f m" % ceiling))
	cmd.move = IN_W
	await _run(cmd, 30)
	_row("ceiling", "W and Space at the ceiling", "%.3f" % _h_speed(), "m/s",
		_judge(absf(_h_speed() - _cruise) <= 0.01, "full cruise sideways"))
	player.flight_ceiling = Tuning.FLIGHT_CEILING_DEFAULT


func _respawn(at: Vector3) -> void:
	await get_tree().physics_frame
	player.respawn(Transform3D(Basis.IDENTITY, at), Player.Rig.JETPACK)
	await _run(_command(), 12)


func _double_descend() -> void:
	for down: bool in [false, true, false, true]:
		var cmd := _command()
		cmd.descend = down
		await _run(cmd, 3)


func _double_tap(gap: int) -> void:
	for press in range(2):
		var cmd := _command()
		cmd.jump = true
		cmd.jump_pressed = true
		await _step(cmd)
		if press == 0:
			cmd.jump = false
			cmd.jump_pressed = false
			await _run(cmd, gap)


func _launch(at: Vector3) -> void:
	await _respawn(at)
	await _double_tap(6)
	await _run(_command(), 60)


func _run(cmd: PlayerCommand, count: int) -> void:
	for _i in range(count):
		await _step(cmd)


func _run_until(cmd: PlayerCommand, done: Callable, limit: int) -> int:
	var ticks := 0
	while ticks < limit and not done.call():
		await _step(cmd)
		ticks += 1
	return ticks if done.call() else -1


func _step(cmd: PlayerCommand) -> void:
	await get_tree().physics_frame
	_tick += 1
	if not _burn:
		player.jetpack.fuel = 1.0
	player.step(cmd, DELTA)
	if not (player.velocity.is_finite() and player.global_position.is_finite() and is_finite(player.jetpack.fuel)):
		_bad_ticks += 1


func _command() -> PlayerCommand:
	return PlayerCommand.new()


func _h_speed() -> float:
	return Vector2(player.velocity.x, player.velocity.z).length()


func _fwd() -> float:
	return -player.velocity.z


## Which way the motion heads, in radians: 0 is W and a right angle is D.
func _heading() -> float:
	return atan2(player.velocity.x, -player.velocity.z)


func _flat_distance(from: Vector3, to: Vector3) -> float:
	return Vector2(to.x - from.x, to.z - from.z).length()


func _first_above(values: Array[float], limit: float) -> int:
	for index in range(values.size()):
		if values[index] >= limit:
			return index
	return -1


func _first_below(values: Array[float], limit: float) -> int:
	for index in range(values.size()):
		if values[index] <= limit:
			return index
	return -1


## Seconds for a number of ticks; zero or fewer prints n/a.
func _secs(ticks: int) -> String:
	return "n/a" if ticks <= 0 else "%.3f" % (ticks * DELTA)


func _row(metric: String, what: String, value: String, unit: String = "", check: String = "") -> void:
	_rows.append(PackedStringArray([metric, what, value, unit, check]))


func _judge(ok: bool, text: String) -> String:
	if ok:
		return "PASS " + text
	_failures.append(text)
	return "FAIL " + text


func _print_table() -> void:
	var widths: Array[int] = [6, 6, 6, 6, 6]
	for row in _rows:
		for i in range(5):
			widths[i] = maxi(widths[i], row[i].length())
	print("")
	print("Jetpack flight trace: the real rig, driven through player.step() at 60 Hz.")
	print("A speed is reached at 99% of what the rig settles on; stopped is 0.01 m/s or less; times count ticks.")
	_cells(PackedStringArray(["metric", "case", "value", "unit", "check"]), widths)
	var rule: PackedStringArray = []
	for width in widths:
		rule.append("-".repeat(width))
	print("  ".join(rule))
	for row in _rows:
		_cells(row, widths)


func _cells(cells: PackedStringArray, widths: Array[int]) -> void:
	var line: PackedStringArray = []
	for i in range(5):
		line.append(cells[i].rpad(widths[i]) if i < 2 or i == 3 else cells[i].lpad(widths[i]))
	print("  ".join(line))
