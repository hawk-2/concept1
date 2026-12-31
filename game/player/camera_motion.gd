extends Camera3D
## Moves the view with the body. It only shifts and rolls the camera, so the middle
## of the screen always points along the drawn aim. The player then places it between ticks.

const Tuning = preload("res://core/tuning.gd")

const STRIDE := 1.9 # bob cycles per metre, in radians
const STEP_HEIGHT := 0.017
const STEP_SWAY := 0.011
const STRAFE_ROLL := deg_to_rad(1.5)
const STRAFE_ROLL_SPEED := 19.5 # sideways speed that gives the whole roll
const WALL_ROLL := deg_to_rad(3.0)
const LANDING_DIP := 0.075
const CLAW_DIP := 0.016
const TRANSFER_DIP := 0.032
const MAX_SHIFT := 0.09
const IGNITION_KICK := 0.026
const KICK_RETURN := 0.30 # metres per second
const FLIGHT_LAG := 0.024
const FLIGHT_TURN_ROLL := deg_to_rad(1.2)
const JET_LANDING_GAIN := 0.45

var boost_amount := 0.0 # there is no booster; the weapon view still reads this
var bob: Vector2 # shared with the rifle, so both step together
var shift: Vector3 # the existing eye offset used by the shot ray
var view_shift: Vector3 # includes the rendered jetpack weight
var roll: float
var _phase: float
var _stride: float
var _roll: float
var _dip: float
var _dip_speed: float
var _punch: float
var _punch_roll: float
var _clock: float
var _fall_speed: float
var _was_grounded: bool
var _zoom: float
var _pull_count: int
var _arm_phase: int
var _long_landings: int
var _was_flying: bool
var _thrust_kick: float
var _flight_velocity: Vector3


func reset() -> void:
	bob = Vector2.ZERO
	_stride = 0.0
	_roll = 0.0
	_dip = 0.0
	_dip_speed = 0.0
	_punch = 0.0
	_punch_roll = 0.0
	_fall_speed = 0.0
	_was_grounded = true
	_zoom = 0.0
	_pull_count = 0
	_arm_phase = 0
	_was_flying = false
	_thrust_kick = 0.0
	_flight_velocity = Vector3.ZERO
	shift = Vector3.ZERO
	view_shift = Vector3.ZERO
	roll = 0.0
	transform = Transform3D.IDENTITY
	fov = Settings.fov


func kick() -> void:
	_punch = 1.0
	_punch_roll = randf_range(-1.0, 1.0)


# Called once per rendered frame for the local player.
func update(player, delta: float) -> void:
	var motion: float = Settings.camera_motion
	var velocity: Vector3 = player.velocity
	var grounded: bool = player.mode == player.Mode.GROUND
	var ads: float = player.carbine.ads_blend
	_clock += delta

	var ground_speed := Vector2(velocity.x, velocity.z).length() if grounded else 0.0
	_stride = lerpf(_stride, clampf(ground_speed / Tuning.GROUND_SPEED, 0.0, 1.0), _ease(10.0, delta))
	_phase = fmod(_phase + ground_speed * STRIDE * delta, TAU)
	bob = Vector2(cos(_phase), -absf(sin(_phase))) * _stride

	# Landing pushes the view down on a spring. Remember the fall, because touching down clears it.
	if grounded and not _was_grounded:
		_dip_speed -= clampf((_fall_speed - 3.0) / 14.0, 0.0, 1.0) * LANDING_DIP * 26.0
	if player.pull_count != _pull_count:
		_dip_speed -= clampf(velocity.length() / (Tuning.CLIMB_SPEED * Tuning.CLIMB_PULL_PEAK), 0.0, 1.0) * CLAW_DIP * 26.0
	var reeled: bool = player.wall_climber.long_landings != _long_landings
	_long_landings = player.wall_climber.long_landings
	if reeled or player.arm_phase == player.ArmPhase.SETTLE and _arm_phase != player.ArmPhase.SETTLE:
		_dip_speed -= clampf(player.wall_climber.settle_speed / Tuning.TRANSFER_SPEED, 0.0, 1.0) * TRANSFER_DIP * 26.0
	_pull_count = player.pull_count
	_arm_phase = player.arm_phase
	_was_grounded = grounded
	_fall_speed = maxf(0.0, -velocity.y)
	var step := minf(delta, 0.033)
	_dip_speed += (-_dip * 190.0 - _dip_speed * 21.0) * step
	_dip += _dip_speed * step

	var jetpack: bool = player.rig == player.Rig.JETPACK
	var flying: bool = jetpack and player.jetpack.flying
	var lag := _flight_lag(player.head.global_basis, velocity, flying, delta)

	var right: Vector3 = player.global_basis.x
	var roll_goal := -clampf(velocity.dot(right) / STRAFE_ROLL_SPEED, -1.0, 1.0) * STRAFE_ROLL
	if player.mode == player.Mode.WALL:
		roll_goal += (player.wall_n as Vector3).dot(right) * WALL_ROLL
	_roll = lerpf(_roll, roll_goal, _ease(8.0, delta))
	_punch = move_toward(_punch, 0.0, delta * 11.0)

	shift = Vector3(bob.x * STEP_SWAY, bob.y * STEP_HEIGHT + _dip, 0.0)
	if player.mode == player.Mode.FLY:
		shift += Vector3(sin(_clock * 1.1) * 0.006, sin(_clock * 1.7) * 0.011, 0.0)
	shift.z += _punch * 0.006
	var steady := motion * lerpf(1.0, 0.35, ads)
	shift = (shift * steady).limit_length(MAX_SHIFT)
	var weight := lag * FLIGHT_LAG + Vector3(0.0, -_thrust_kick * 0.25, _thrust_kick)
	if jetpack:
		weight.y += _dip * JET_LANDING_GAIN
	view_shift = (shift + weight * steady).limit_length(MAX_SHIFT)
	roll = (_roll + _punch * _punch_roll * deg_to_rad(0.28) + lag.x * FLIGHT_TURN_ROLL) * steady
	position = view_shift
	rotation = Vector3(0.0, 0.0, roll)

	_zoom = lerpf(_zoom, 1.0 if player.carbine.ads else 0.0, _ease(Tuning.ADS_BLEND_RATE, delta))
	fov = lerpf(Settings.fov, Settings.ads_fov, _zoom)


func _flight_lag(aim_basis: Basis, velocity: Vector3, flying: bool, delta: float) -> Vector3:
	if flying and not _was_flying:
		_thrust_kick = IGNITION_KICK
		_flight_velocity = velocity
	_was_flying = flying
	if not flying:
		_thrust_kick = 0.0
		return Vector3.ZERO
	_thrust_kick = move_toward(_thrust_kick, 0.0, KICK_RETURN * delta)
	_flight_velocity = _flight_velocity.lerp(velocity, _ease(12.0, delta))
	# The camera trails changes in world velocity even if the player turns their head.
	return (aim_basis.transposed() * (_flight_velocity - velocity) / Tuning.FLIGHT_SPEED).limit_length()


func _ease(rate: float, delta: float) -> float:
	return 1.0 - exp(-rate * delta)
