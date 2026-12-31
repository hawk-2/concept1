extends Node

signal steam_kicked(pressure: float) # a turn brake pays out, 0 to 1
signal slammed(gained: float) # a fall turned into level speed at the touch, m/s
signal shot_pushed(speed: float) # a coasting body took the kick of its own gun, m/s
signal piton_struck(point: Vector3, normal: Vector3) # the blade holds the machine on a wall
signal piton_left(kicked: bool) # off it again, with the kick of Space or without
signal late_burned(pressure: float) # a fall was caught late, 0 to 1; with a direction held a kick follows
signal skidded(speed: float) # a landing faster than walking, at its first tick on the floor
signal hopped(speed: float) # a jump out of that skid

const Tuning = preload("res://core/tuning.gd")
const PlayerCommand = preload("res://player/player_command.gd")

# Heavy machinery. A wish further than FLIGHT_TURN_ANGLE from the motion is a new direction: the engine
# first sheds the old speed at FLIGHT_TURN_BRAKE and thrusts the new way only under FLIGHT_TURN_SPEED.
# A wish inside the angle steers, but the motion turns no faster than a brake and a fresh start would
# turn it for a wish right at the angle, so sweeping the wish round in small steps never turns quicker.
const TURN_BRAKE_TIME := (Tuning.FLIGHT_SPEED - Tuning.FLIGHT_TURN_SPEED) / Tuning.FLIGHT_TURN_BRAKE \
	+ sqrt(Tuning.FLIGHT_SPEED * Tuning.FLIGHT_SPEED + Tuning.FLIGHT_TURN_SPEED * Tuning.FLIGHT_TURN_SPEED \
		- 2.0 * Tuning.FLIGHT_SPEED * Tuning.FLIGHT_TURN_SPEED * cos(Tuning.FLIGHT_TURN_ANGLE)) \
		/ Tuning.FLIGHT_ACCELERATION
const STEER_TURNS := Tuning.FLIGHT_TURN_ANGLE / TURN_BRAKE_TIME # radians per second at cruise speed
const STEER_ACCELERATION := STEER_TURNS * Tuning.FLIGHT_SPEED # sideways thrust, at any speed

var fuel: float = 1.0 # 0 to 1
var flying: bool
var boosting: bool # the kick of a steam turn is on: flames, sound and the net state read this
var _tap_remaining: float # since the last press of descend
var _was_descending: bool
var _idle: float # seconds since the engine was off
var _braking: bool # level motion is shedding its speed before thrusting a new way
var _strafe: float # share of the strafe bonus the engine has built up, 0 to 1
var _braking_rise: bool # the same for the vertical motion
var refused: int # presses that could not start the engine in the air for lack of fuel; move_audio.gd coughs on each
var braking: bool: # level or vertical motion is shedding its speed before thrusting a new way
	get:
		return _braking or _braking_rise


var skidding: bool # steel feet sliding on after a fast landing
var _on_foot: bool # the last tick was on the floor
var _shed: float # speed the brake has turned into pressure, m/s
var _steam: float # the kick being paid out, 0 to 1
var _steam_left: float # seconds of it
var _pin_left: float # seconds the blade still holds, 0 when it does not
var _pin_normal: Vector3
var _pin_rest: float # until the next pin
var pinned: bool:
	get:
		return _pin_left > 0.0
var _burnt: float # falling speed shed by a late burn, m/s
var _press_age := INF # since the last press of Space


func reset() -> void:
	_burnt = 0.0
	_pin_left = 0.0
	_pin_rest = 0.0
	skidding = false
	_on_foot = false
	_press_age = INF
	_vent()
	_steam_left = 0.0
	fuel = 1.0
	flying = false
	boosting = false
	_tap_remaining = 0.0
	_was_descending = false
	refused = 0
	_idle = 0.0
	_braking = false
	_braking_rise = false
	_strafe = 0.0


func rig_step(player, cmd: PlayerCommand, delta: float) -> bool:
	_pin_rest = maxf(0.0, _pin_rest - delta)
	if pinned:
		_step_pin(player, cmd, delta)
		return true
	_tap_remaining = maxf(0.0, _tap_remaining - delta)
	_press_age = 0.0 if cmd.jump_pressed else _press_age + delta
	if not flying:
		_strafe = 0.0
		_braking = false
		_braking_rise = false
		_vent()
		_burnt = 0.0
		_steam_left = 0.0
	boosting = false
	# Space on the ground jumps. In the air a press starts the engine, and so does
	# holding it once the jump stops rising. The engine needs FLIGHT_START_FUEL to start: below it the
	# body falls while the tank refills.
	var asked: bool = cmd.jump_pressed or (cmd.jump and player.velocity.y <= 0.0)
	if asked and not flying and fuel >= Tuning.FLIGHT_START_FUEL and not player.is_on_floor():
		flying = true
		_tap_remaining = 0.0
	elif cmd.jump_pressed and not flying and fuel < Tuning.FLIGHT_START_FUEL and not player.is_on_floor():
		refused += 1 # not the fuel to start: the sound coughs
	if cmd.descend and not _was_descending:
		# Tapping descend twice cuts the engine.
		if flying and _tap_remaining > 0.0:
			_cut(player)
		_tap_remaining = Tuning.DOUBLE_TAP_WINDOW
	_was_descending = cmd.descend
	if flying and fuel <= 0.0:
		# Dry tank: from here it falls and steers like a jump.
		_cut(player)
	if not flying:
		_refuel(delta)
		return false
	_idle = 0.0
	skidding = false
	_on_foot = false
	player.drift = Vector3.ZERO

	fuel = maxf(fuel - delta / Tuning.FLIGHT_FUEL_TIME, 0.0)
	if is_zero_approx(fuel):
		fuel = 0.0
	var velocity: Vector3 = player.velocity
	# The held weapon scales the top speeds; the accelerations stay.
	var scale: float = player.speed_scale()
	_steam_left = maxf(0.0, _steam_left - delta)
	_strafe = move_toward(_strafe, _sideways(cmd.move), delta / Tuning.FLIGHT_STRAFE_RAMP)
	var horizontal := _level(Vector3(velocity.x, 0.0, velocity.z), player.get_horizontal_move(cmd.move), scale, delta)
	boosting = _steam_left > 0.0 and _steam >= 0.5
	var lift := float(cmd.ascend) - float(cmd.descend)
	var vertical := _rise(velocity.y, lift, player, scale, delta)
	if _burnt > 0.0 and not _braking_rise:
		# Caught: the pressure goes out the way the keys point, or into nothing.
		var pressure := minf(_burnt / Tuning.STEAM_FULL, 1.0)
		_burnt = 0.0
		late_burned.emit(pressure)
		if not cmd.move.is_zero_approx() and not _braking:
			_shed = pressure * Tuning.STEAM_FULL
			_pay_out()

	player.velocity = Vector3(horizontal.x, vertical, horizontal.z)
	var sinking := -vertical
	player.move_and_slide()
	# Carry only the velocity that can continue along the contact.
	for index in range(player.get_slide_collision_count()):
		var normal: Vector3 = player.get_slide_collision(index).get_normal()
		if player.velocity.dot(normal) < 0.0:
			player.velocity = player.velocity.slide(normal)
	if player.is_on_floor():
		flying = false
		_tap_remaining = 0.0
		player.mode = player.Mode.GROUND
		touch(player, cmd, sinking)
	else:
		player.mode = player.Mode.FLY
	return true


# How much of the keys leads sideways: 1 for a pure strafe, a half on the diagonal, 0 straight ahead or back.
func _sideways(move: Vector2) -> float:
	return 0.0 if move.is_zero_approx() else move.x * move.x / move.length_squared()


# Level flight. No wish glides. A wish off the motion by more than the angle brakes until the speed is
# under FLIGHT_TURN_SPEED; the brake holds that long even if the wish moves back inside the angle.
func _level(velocity: Vector3, direction: Vector3, scale: float, delta: float) -> Vector3:
	if direction.is_zero_approx():
		_braking = false
		_vent()
		return velocity.move_toward(Vector3.ZERO, Tuning.FLIGHT_GLIDE_DECELERATION * lightness() * delta)
	var speed := velocity.length()
	if _braking and speed >= Tuning.FLIGHT_TURN_SPEED:
		return _wind(velocity, delta)
	if _braking:
		_pay_out()
	_braking = false
	if speed > Tuning.FLIGHT_TURN_SPEED and velocity.angle_to(direction) > Tuning.FLIGHT_TURN_ANGLE:
		_braking = true
		_steam_left = 0.0
		return _wind(velocity, delta)
	var target := direction * Tuning.FLIGHT_SPEED * (1.0 + Tuning.FLIGHT_STRAFE_BONUS * _strafe) * scale
	var acceleration := Tuning.FLIGHT_ACCELERATION * lightness()
	if _steam_left > 0.0:
		target += direction * Tuning.STEAM_SPEED * _steam
		acceleration = lerpf(acceleration, Tuning.STEAM_ACCELERATION * lightness(), _steam)
	if velocity.dot(target) > target.length_squared():
		# Thrown faster than cruise: the mass keeps most of it.
		acceleration = Tuning.FLIGHT_OVERSPEED_FADE
	var steered := velocity.move_toward(target, acceleration * delta)
	if speed <= Tuning.FLIGHT_TURN_SPEED:
		return steered
	# Steering keeps the thrust's speed but turns the motion by at most STEER_ACCELERATION / speed.
	var turn := velocity.signed_angle_to(steered, Vector3.UP)
	var most := STEER_ACCELERATION * lightness() * scale / speed * delta
	if absf(turn) > most:
		steered = velocity.normalized().rotated(Vector3.UP, signf(turn) * most) * steered.length()
	return steered


# One tick of the vertical brake, harder on a body that falls faster than the engine ever dives.
func _catch(speed: float, delta: float) -> float:
	var late := speed < -Tuning.FLIGHT_DESCEND_SPEED - 0.01
	var brake := Tuning.LATE_BURN_BRAKE if late else Tuning.FLIGHT_TURN_BRAKE
	var caught := move_toward(speed, 0.0, brake * lightness() * delta)
	if late:
		_burnt += caught - speed
	return caught


# One tick of the turn brake: the speed it takes off winds the turbine.
func _wind(velocity: Vector3, delta: float) -> Vector3:
	var slowed := velocity.move_toward(Vector3.ZERO, Tuning.FLIGHT_TURN_BRAKE * lightness() * delta)
	_shed += velocity.length() - slowed.length()
	return slowed


## What the missing fuel does for every thrust and brake: 1 on a full tank. The engine's note should follow it.
func lightness() -> float:
	return 1.0 + Tuning.LIGHT_BONUS * (1.0 - fuel)


func _vent() -> void:
	_shed = 0.0


func _pay_out() -> void:
	_steam = minf(_shed / Tuning.STEAM_FULL, 1.0)
	_steam_left = Tuning.STEAM_TIME
	_vent()
	steam_kicked.emit(_steam)


# Vertical flight. Lift against the motion brakes the same way: it holds until the speed is under
# FLIGHT_TURN_SPEED, and ends when the lift is let go.
func _rise(speed: float, lift: float, player, scale: float, delta: float) -> float:
	var top := Tuning.FLIGHT_DESCEND_SPEED * scale if lift < 0.0 else Tuning.FLIGHT_RISE_SPEED * scale
	# Lift fades out under the ceiling; above it the limit turns negative and the body sinks.
	var room: float = (player.flight_ceiling - player.global_position.y) / Tuning.FLIGHT_CEILING_FADE
	var limit := clampf(room, -1.0, 1.0) * Tuning.FLIGHT_RISE_SPEED * scale
	var target := minf(lift * top, limit)
	if lift == 0.0 or target * lift < 0.0:
		_braking_rise = false # let go, or a ceiling above pushes the body down instead
	elif absf(speed) > Tuning.FLIGHT_TURN_SPEED and speed * lift < 0.0 \
			or _braking_rise and absf(speed) >= Tuning.FLIGHT_TURN_SPEED:
		_braking_rise = true
		return _catch(speed, delta)
	else:
		_braking_rise = false
	var slowing := lift == 0.0 or speed * lift > top
	if target < lift * top:
		slowing = speed > target
	var acceleration := Tuning.FLIGHT_VERTICAL_DECELERATION if slowing \
		else Tuning.FLIGHT_VERTICAL_ACCELERATION
	return move_toward(speed, target, acceleration * lightness() * delta)


# The engine stopped, the mass did not: it flies on (Player.throw) and still rises a little.
func _cut(player) -> void:
	flying = false
	player.velocity.y = minf(player.velocity.y, Tuning.CUT_RISE_KEEP)
	player.throw(player.velocity)


## Level velocity on the floor. Landing fast, the feet slide before they grip.
func ground_velocity(player, steer: Vector3, delta: float) -> Vector3:
	var speed := _speed_of(player)
	if not _on_foot and speed > Tuning.GROUND_SPEED * player.speed_scale() + Tuning.SKID_MARGIN:
		skidding = true
		player.throw(player.velocity)
		skidded.emit(speed)
	_on_foot = true
	if player.drift.is_zero_approx():
		skidding = false
		return steer
	var drift: Vector3 = player.drift
	var along := not steer.is_zero_approx() and steer.normalized().dot(drift.normalized()) > 0.7
	drift = drift.move_toward(steer, (Tuning.SKID_FADE if along else Tuning.SKID_BRAKE) * delta)
	if drift.is_equal_approx(steer) or along and drift.length() <= steer.length():
		skidding = false
		player.drift = Vector3.ZERO
		return steer
	player.drift = drift
	return drift


## The first contact with a floor, coming down at this speed.
func touch(player, cmd: PlayerCommand, sinking: float) -> void:
	var way: Vector3 = player.get_horizontal_move(cmd.move)
	var level := Vector3(player.velocity.x, 0.0, player.velocity.z)
	if not cmd.descend or way.is_zero_approx() or level.dot(way) < 0.0:
		return
	var gained := minf((sinking - Tuning.SLAM_FALL) * Tuning.SLAM_SHARE, Tuning.SLAM_SPEED - level.length())
	if gained <= 0.0:
		return
	player.velocity += way.normalized() * gained
	slammed.emit(gained)


## The heavy stab has landed: in flight, a wall within its reach takes the blade and holds the machine.
func blade_landed(player, origin: Vector3, aim: Vector3) -> void:
	if not flying or _pin_rest > 0.0 or player.rig != player.Rig.JETPACK:
		return
	var reach: float = Tuning.WEAPONS[Tuning.Weapon.KNIFE_HEAVY].range
	var ray := PhysicsRayQueryParameters3D.create(origin, origin + aim * reach, Tuning.LEVEL_MASK)
	var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or (hit["normal"] as Vector3).y > Tuning.PITON_MAX_NORMAL_Y:
		return
	flying = false
	boosting = false
	_braking = false
	_braking_rise = false
	_strafe = 0.0
	_vent()
	_steam_left = 0.0
	_pin_left = Tuning.PITON_TIME
	_pin_normal = hit["normal"]
	_idle = Tuning.FLIGHT_REFUEL_DELAY
	player.velocity = Vector3.ZERO
	player.drift = Vector3.ZERO
	player.mode = player.Mode.AIR
	piton_struck.emit(hit["position"], _pin_normal)


func _step_pin(player, cmd: PlayerCommand, delta: float) -> void:
	player.velocity = Vector3.ZERO
	_refuel(delta)
	_pin_left = maxf(0.0, _pin_left - delta)
	var let_go := cmd.descend and not _was_descending
	_was_descending = cmd.descend
	if cmd.jump_pressed:
		var out := Vector3(_pin_normal.x, 0.0, _pin_normal.z).normalized()
		var way: Vector3 = player.get_horizontal_move(cmd.move)
		if way.dot(out) < 0.0:
			way = way.slide(out)
		way = (way + out * 0.35).normalized()
		player.velocity = way * Tuning.PITON_KICK + Vector3.UP * Tuning.PITON_KICK_RISE
		player.throw(player.velocity)
		_leave_pin(true)
	elif let_go or not pinned or player.weapon != Tuning.Weapon.KNIFE:
		_leave_pin(false)


func _leave_pin(kicked: bool) -> void:
	_pin_left = 0.0
	_pin_rest = Tuning.PITON_REST
	piton_left.emit(kicked)


## Its own gun pushes the machine while nothing else holds it.
func take_kick(player, kind: int, aim: Vector3) -> void:
	if flying or player.rig != player.Rig.JETPACK or player.mode != player.Mode.AIR or not Tuning.SHOT_PUSH.has(kind):
		return
	var push := -aim * float(Tuning.SHOT_PUSH[kind])
	var level := Vector3(player.velocity.x, 0.0, player.velocity.z)
	var kicked := (level + Vector3(push.x, 0.0, push.z)).limit_length(maxf(level.length(), Tuning.THROW_SPEED))
	var rise: float = player.velocity.y
	rise = minf(rise + push.y, maxf(rise, Tuning.SHOT_PUSH_RISE))
	player.velocity = Vector3(kicked.x, rise, kicked.z)
	player.throw(kicked)
	shot_pushed.emit(push.length())


func leave_floor() -> void:
	_on_foot = false
	skidding = false


## Whether a press of Space from just before a fast landing is still to be played, once.
func takes_hop(jumped: bool) -> bool:
	if not skidding:
		return false
	var hop := jumped or _press_age <= Tuning.HOP_EARLY
	if hop:
		_press_age = INF
		skidding = false
		hopped.emit(_speed_of(get_parent()))
	return hop


func _speed_of(player) -> float:
	return Vector2(player.velocity.x, player.velocity.z).length()


# The tank fills whenever the engine is off, a moment after it stopped: standing, sliding or falling.
func _refuel(delta: float) -> void:
	if skidding:
		fuel = minf(fuel + delta / Tuning.FLIGHT_REFUEL_TIME * Tuning.SKID_REFUEL, 1.0)
		_idle = Tuning.FLIGHT_REFUEL_DELAY
		return
	_idle = minf(_idle + delta, Tuning.FLIGHT_REFUEL_DELAY + delta)
	var filling := clampf(_idle - Tuning.FLIGHT_REFUEL_DELAY, 0.0, delta)
	fuel = minf(fuel + filling / Tuning.FLIGHT_REFUEL_TIME, 1.0)
