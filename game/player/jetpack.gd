extends Node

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
var boosting: bool # there is no booster; the other libraries still read this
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


func reset() -> void:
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
	_tap_remaining = maxf(0.0, _tap_remaining - delta)
	if not flying:
		_strafe = 0.0
		_braking = false
		_braking_rise = false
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

	fuel = maxf(fuel - delta / Tuning.FLIGHT_FUEL_TIME, 0.0)
	if is_zero_approx(fuel):
		fuel = 0.0
	var velocity: Vector3 = player.velocity
	# The held weapon scales the top speeds; the accelerations stay.
	var scale: float = player.speed_scale()
	_strafe = move_toward(_strafe, _sideways(cmd.move), delta / Tuning.FLIGHT_STRAFE_RAMP)
	var horizontal := _level(Vector3(velocity.x, 0.0, velocity.z), player.get_horizontal_move(cmd.move), scale, delta)
	var lift := float(cmd.ascend) - float(cmd.descend)
	var vertical := _rise(velocity.y, lift, player, scale, delta)

	player.velocity = Vector3(horizontal.x, vertical, horizontal.z)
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
		return velocity.move_toward(Vector3.ZERO, Tuning.FLIGHT_GLIDE_DECELERATION * delta)
	var speed := velocity.length()
	if _braking and speed >= Tuning.FLIGHT_TURN_SPEED:
		return velocity.move_toward(Vector3.ZERO, Tuning.FLIGHT_TURN_BRAKE * delta)
	_braking = false
	if speed > Tuning.FLIGHT_TURN_SPEED and velocity.angle_to(direction) > Tuning.FLIGHT_TURN_ANGLE:
		_braking = true
		return velocity.move_toward(Vector3.ZERO, Tuning.FLIGHT_TURN_BRAKE * delta)
	var target := direction * Tuning.FLIGHT_SPEED * (1.0 + Tuning.FLIGHT_STRAFE_BONUS * _strafe) * scale
	var acceleration := Tuning.FLIGHT_ACCELERATION
	if velocity.dot(target) > target.length_squared():
		# Thrown faster than cruise.
		acceleration = Tuning.FLIGHT_GLIDE_DECELERATION
	var steered := velocity.move_toward(target, acceleration * delta)
	if speed <= Tuning.FLIGHT_TURN_SPEED:
		return steered
	# Steering keeps the thrust's speed but turns the motion by at most STEER_ACCELERATION / speed.
	var turn := velocity.signed_angle_to(steered, Vector3.UP)
	var most := STEER_ACCELERATION * scale / speed * delta
	if absf(turn) > most:
		steered = velocity.normalized().rotated(Vector3.UP, signf(turn) * most) * steered.length()
	return steered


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
	elif _braking_rise and absf(speed) >= Tuning.FLIGHT_TURN_SPEED:
		return move_toward(speed, 0.0, Tuning.FLIGHT_TURN_BRAKE * delta)
	elif absf(speed) > Tuning.FLIGHT_TURN_SPEED and speed * lift < 0.0:
		_braking_rise = true
		return move_toward(speed, 0.0, Tuning.FLIGHT_TURN_BRAKE * delta)
	else:
		_braking_rise = false
	var slowing := lift == 0.0 or speed * lift > top
	if target < lift * top:
		slowing = speed > target
	var acceleration := Tuning.FLIGHT_VERTICAL_DECELERATION if slowing \
		else Tuning.FLIGHT_VERTICAL_ACCELERATION
	return move_toward(speed, target, acceleration * delta)


func _cut(player) -> void:
	flying = false
	player.velocity.y = minf(player.velocity.y, 0.0)


# The tank fills whenever the engine is off, a moment after it stopped: standing, sliding or falling.
func _refuel(delta: float) -> void:
	_idle = minf(_idle + delta, Tuning.FLIGHT_REFUEL_DELAY + delta)
	var filling := clampf(_idle - Tuning.FLIGHT_REFUEL_DELAY, 0.0, delta)
	fuel = minf(fuel + filling / Tuning.FLIGHT_REFUEL_TIME, 1.0)
