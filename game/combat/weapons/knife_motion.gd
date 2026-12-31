extends RefCounted
## The knife in camera space, held in reverse grip (blade out of the bottom of the fist, edge forward, thumb on the
## pommel): guard, draw, a forehand draw-cut and backhand, and the heavy stab. Allocates nothing while it runs.
## A pose is where the grip is, where the blade points, where its edge faces and which way the forearm leaves.

const Tuning = preload("res://core/tuning.gd")

const GRIP := Vector3(0.0, 0.0, 0.05) # middle of the handle, in the knife's own space
const TIP := Vector3(0.0, -0.002, -0.273)
const VARIANTS := 2 # the light chain: forehand right to left, backhand left to right
const HEAVY := 2 # the stab, outside the chain
const COMBO_RESET := 0.8 # seconds without a strike before the chain starts over
# The blade holds this long when it lands, then catches up, so every attack still ends on time.
const HOLD: Array[float] = [0.035, 0.035, 0.070]
const CATCH_UP := 0.14
const HIT := Tuning.KNIFE_HIT_DELAY
const HEAVY_HIT := Tuning.KNIFE_HEAVY_HIT_DELAY
# Per attack, seconds: loaded (the strike starts), blade on the crosshair, end of the follow-through, held, back on guard.
const WIND: Array[float] = [0.050, 0.055, 0.215]
const LAND: Array[float] = [HIT, HIT, HEAVY_HIT]
const END: Array[float] = [0.210, 0.210, 0.385]
const HELD: Array[float] = [0.300, 0.300, 0.550]
const DONE: Array[float] = [0.530, 0.530, 1.060]
const TIP_DEPTH: Array[float] = [0.63, 0.63, 0.80] # how far out the tip crosses the crosshair
const DRAW_END := 0.30
const DRAW_START := 0.10 # the old weapon is away by now

enum {AT, BLADE, EDGE, ELBOW}
# A strike key is [seconds, grip, blade, edge, elbow, ease into it, bow of the path, grip measured from the hit].
enum {T, K_AT, K_BLADE, K_EDGE, K_ELBOW, EASE, BOW, ON_TARGET}
enum {SNAP, DRIVE, DRAG, HAUL} # fast start and hard stop; accelerating; even; heavy start and stop

# The guard: fist by the chest, blade out to the side and down, knuckles forward, elbow in.
const REST: Array[Vector3] = [Vector3(0.160, -0.125, -0.400), Vector3(0.86, -0.48, -0.17),
	Vector3(0.23, 0.71, -0.66), Vector3(0.30, -0.85, 0.45)]
const STRIKES := [
	[ # Draw-cut, right to left: the elbow flares and leads, the fist follows with the edge first.
		[0.050, Vector3(0.270, 0.075, -0.440), Vector3(0.52, -0.72, -0.46), Vector3(-0.82, -0.52, -0.12), Vector3(0.93, -0.12, 0.35), SNAP, Vector3.ZERO, false],
		[HIT, Vector3.ZERO, Vector3(0.36, -0.73, -0.58), Vector3(-0.91, -0.41, -0.06), Vector3(0.84, -0.46, 0.28), DRIVE, Vector3(0.0, -0.015, -0.030), true],
		[0.150, Vector3(-0.022, -0.004, 0.004), Vector3(0.30, -0.75, -0.59), Vector3(-0.93, -0.37, -0.02), Vector3(0.84, -0.47, 0.27), DRAG, Vector3.ZERO, true],
		[0.210, Vector3(-0.255, 0.075, -0.470), Vector3(-0.05, -0.76, -0.65), Vector3(-0.97, -0.20, 0.12), Vector3(0.88, -0.45, 0.14), SNAP, Vector3(0.0, -0.020, -0.030), false],
		[0.300, Vector3(-0.272, 0.052, -0.462), Vector3(-0.09, -0.78, -0.62), Vector3(-0.97, -0.18, 0.15), Vector3(0.86, -0.49, 0.14), DRAG, Vector3.ZERO, false],
		[0.475, Vector3(0.172, -0.145, -0.398), Vector3(0.88, -0.45, -0.14), Vector3(0.23, 0.71, -0.66), Vector3(0.30, -0.85, 0.45), HAUL, Vector3(0.0, -0.080, -0.020), false],
		[0.530, REST[AT], REST[BLADE], REST[EDGE], REST[ELBOW], SNAP, Vector3.ZERO, false],
	],
	[ # Backhand: loaded low on the left, the fist turned over, then ripped up and out to the right.
		[0.055, Vector3(-0.175, 0.020, -0.470), Vector3(-0.55, -0.70, -0.45), Vector3(0.78, -0.62, 0.02), Vector3(0.94, -0.30, 0.16), SNAP, Vector3(0.0, -0.040, -0.030), false],
		[HIT, Vector3.ZERO, Vector3(-0.46, -0.70, -0.55), Vector3(0.85, -0.50, 0.08), Vector3(0.80, -0.55, 0.24), DRIVE, Vector3(0.0, -0.025, -0.030), true],
		[0.150, Vector3(0.022, 0.008, 0.004), Vector3(-0.40, -0.73, -0.56), Vector3(0.88, -0.46, 0.09), Vector3(0.81, -0.54, 0.23), DRAG, Vector3.ZERO, true],
		[0.210, Vector3(0.300, 0.150, -0.470), Vector3(-0.05, -0.74, -0.67), Vector3(0.96, -0.22, 0.17), Vector3(0.72, -0.66, 0.20), SNAP, Vector3(0.0, 0.0, -0.030), false],
		[0.300, Vector3(0.314, 0.132, -0.462), Vector3(-0.02, -0.77, -0.64), Vector3(0.96, -0.20, 0.18), Vector3(0.70, -0.68, 0.22), DRAG, Vector3.ZERO, false],
		[0.475, Vector3(0.155, -0.148, -0.398), Vector3(0.85, -0.51, -0.16), Vector3(0.23, 0.71, -0.66), Vector3(0.30, -0.85, 0.45), HAUL, Vector3(0.0, -0.030, 0.0), false],
		[0.530, REST[AT], REST[BLADE], REST[EDGE], REST[ELBOW], SNAP, Vector3.ZERO, false],
	],
	[ # Stab: up into a high guard, then the fist hammers down and forward with the shoulder behind it.
		[0.160, Vector3(0.232, 0.150, -0.370), Vector3(-0.20, -0.58, -0.79), Vector3(-0.10, 0.80, -0.59), Vector3(0.82, -0.45, 0.35), SNAP, Vector3(0.030, 0.0, 0.0), false],
		[0.215, Vector3(0.245, 0.172, -0.352), Vector3(-0.17, -0.52, -0.84), Vector3(-0.10, 0.85, -0.52), Vector3(0.84, -0.42, 0.35), DRAG, Vector3.ZERO, false],
		[HEAVY_HIT, Vector3.ZERO, Vector3(-0.36, -0.73, -0.58), Vector3(-0.22, 0.68, -0.70), Vector3(0.74, -0.57, 0.36), DRIVE, Vector3(0.0, 0.050, -0.040), true],
		[0.385, Vector3(-0.006, -0.034, -0.014), Vector3(-0.33, -0.78, -0.53), Vector3(-0.22, 0.62, -0.75), Vector3(0.70, -0.62, 0.36), SNAP, Vector3.ZERO, true],
		[0.550, Vector3(-0.008, -0.042, -0.014), Vector3(-0.32, -0.79, -0.52), Vector3(-0.22, 0.61, -0.76), Vector3(0.70, -0.62, 0.36), DRAG, Vector3.ZERO, true],
		[0.740, Vector3(0.215, 0.050, -0.385), Vector3(-0.22, -0.64, -0.74), Vector3(-0.28, 0.70, -0.66), Vector3(0.62, -0.60, 0.50), HAUL, Vector3(0.0, 0.025, 0.040), false],
		[0.990, Vector3(0.162, -0.152, -0.396), Vector3(0.88, -0.45, -0.14), Vector3(0.23, 0.71, -0.66), Vector3(0.30, -0.85, 0.45), HAUL, Vector3(0.020, 0.0, 0.0), false],
		[1.060, REST[AT], REST[BLADE], REST[EDGE], REST[ELBOW], SNAP, Vector3.ZERO, false],
	],
]
# Camera roll in degrees (positive tips the top to the left), the push in (degrees of lens) and the kick after the
# blade has passed, yaw and pitch.
const ROLL: Array[float] = [2.2, -2.2, 1.6]
const PUSH: Array[float] = [1.4, 1.4, 3.4]
const KICK: Array[Vector2] = [Vector2(0.8, -0.1), Vector2(-0.8, -0.1), Vector2(0.25, -2.6)]
# Where the free hand goes to balance each attack, how far the right shoulder drives with it, and the stab's guard.
const COUNTER: Array[Vector3] = [Vector3(-0.035, -0.040, 0.030), Vector3(-0.040, -0.020, 0.020), Vector3.ZERO]
const SHOULDER: Array[Vector3] = [Vector3(-0.060, 0.020, -0.070), Vector3(0.050, 0.030, -0.070), Vector3(-0.050, 0.035, -0.150)]
const OFF_GUARD := Vector3(-0.135, -0.135, -0.400) # the left fist, up in front of the chin

var pose := Transform3D.IDENTITY # of the knife model
var elbow := Vector3(0.45, -0.70, 0.55)
var effort: float # 0 at rest, 1 in the middle of a cut
var glow: float # the lit core, 0 to 1 over the strike
var flex: float # the segments run apart on the stab, 0 to 1
var guard: float # the free fist raised, 0 to 1
var shoulder := Vector3.ZERO # how far the right shoulder has moved with the strike
var _at: Vector3
var _turn: Quaternion
var _from_at: Vector3 # where the last strike found the knife
var _from_turn: Quaternion
var _from_elbow: Vector3


static func orientation(blade: Vector3, edge: Vector3) -> Quaternion:
	var z := -blade.normalized()
	var y := -edge.slide(z).normalized()
	return Basis(y.cross(z), y, z).get_rotation_quaternion()


# Keeps the pose the next strike leaves from, so a new one never jumps.
func begin() -> void:
	_from_at = _at
	_from_turn = _turn
	_from_elbow = elbow


func rest(time: float) -> void:
	_at = REST[AT] + Vector3(sin(time * 1.3) * 0.004, sin(time * 2.1) * 0.0035, 0.0)
	_turn = orientation(REST[BLADE] + Vector3(sin(time * 1.7) * 0.012, sin(time * 1.1) * 0.016, 0.0), REST[EDGE])
	elbow = REST[ELBOW]
	_calm()
	begin()
	_compose()


## `age` runs from the press, `time` drives the idle sway.
func strike(variant: int, age: float, time: float) -> void:
	var keys: Array = STRIKES[variant]
	var next := 0
	while next < keys.size() and age >= float(keys[next][T]):
		next += 1
	if next == keys.size():
		rest(time)
		return
	var target := Vector3(0.0, 0.0, -TIP_DEPTH[variant]) - Basis(_key_turn(keys, _hit_key(keys, variant))) * (TIP - GRIP)
	var to: Array = keys[next]
	var from_at := _from_at
	var from_turn := _from_turn
	var from_elbow := _from_elbow
	var start := 0.0
	if next > 0:
		var last: Array = keys[next - 1]
		start = last[T]
		from_at = _key_at(last, target)
		from_turn = _key_turn(keys, next - 1)
		from_elbow = last[K_ELBOW]
	var u := clampf((age - start) / (float(to[T]) - start), 0.0, 1.0)
	var moved := u
	var turned := u
	var led := u
	match int(to[EASE]):
		SNAP:
			moved = 1.0 - pow(1.0 - u, 2.4)
			turned = moved
			led = moved
		DRIVE:
			# The elbow goes first and the wrist snaps over last.
			moved = pow(u, 1.7)
			turned = pow(u, 2.3)
			led = u
		HAUL:
			moved = u * u * u * (u * (u * 6.0 - 15.0) + 10.0)
			turned = moved
			led = moved
	var sway := Vector3(sin(time * 1.3) * 0.004, sin(time * 2.1) * 0.0035, 0.0) * (moved if next == keys.size() - 1 else 0.0)
	_at = from_at.lerp(_key_at(to, target), moved) + (to[BOW] as Vector3) * sin(moved * PI) + sway
	_turn = from_turn.slerp(_key_turn(keys, next), turned)
	elbow = from_elbow.lerp(to[K_ELBOW], led)
	effort = smoothstep(0.0, WIND[variant], age) * (1.0 - smoothstep(HELD[variant], DONE[variant], age))
	glow = smoothstep(0.0, LAND[variant], age) * (1.0 - smoothstep(END[variant], DONE[variant] - 0.08, age))
	shoulder = SHOULDER[variant] * (smoothstep(WIND[variant] - 0.02, LAND[variant], age)
		* (1.0 - smoothstep(HELD[variant], DONE[variant], age)))
	var heavy := variant == HEAVY
	flex = smoothstep(WIND[variant], HEAVY_HIT, age) * (1.0 - smoothstep(HELD[variant], 0.72, age)) if heavy else 0.0
	guard = smoothstep(0.0, 0.14, age) * (1.0 - smoothstep(0.62, 0.98, age)) if heavy else 0.0
	_compose()


static func _hit_key(keys: Array, variant: int) -> int:
	for i in keys.size():
		if keys[i][T] == LAND[variant]:
			return i
	return 0


static func _key_at(key: Array, target: Vector3) -> Vector3:
	return target + (key[K_AT] as Vector3) if key[ON_TARGET] else key[K_AT]


static func _key_turn(keys: Array, index: int) -> Quaternion:
	return orientation(keys[index][K_BLADE], keys[index][K_EDGE])


## A quick pull up from below, then held in view with a short roll of the wrist while the blade runs out.
func draw(time: float) -> void:
	var rest_turn := orientation(REST[BLADE], REST[EDGE])
	var low := Vector3(0.270, -0.400, -0.340)
	var high := Vector3(0.155, -0.095, -0.390)
	var up := 1.0 - pow(1.0 - clampf((time - DRAW_START) / 0.10, 0.0, 1.0), 2.0)
	var settle := smoothstep(0.23, DRAW_END, time)
	_at = low.lerp(high, up).lerp(REST[AT], settle)
	# Tips past rest and comes back, with one roll about the blade on the way.
	var past := rest_turn * Quaternion(Vector3.RIGHT, 0.22)
	var start := rest_turn * Quaternion(Vector3.RIGHT, -1.9)
	_turn = start.slerp(past, up).slerp(rest_turn, settle) * Quaternion(Vector3.BACK, -0.8 * (1.0 - smoothstep(0.12, 0.27, time)))
	elbow = REST[ELBOW]
	_calm()
	begin()
	_compose()


func _calm() -> void:
	effort = 0.0
	glow = 0.0
	flex = 0.0
	guard = 0.0
	shoulder = Vector3.ZERO


func _compose() -> void:
	elbow = elbow.normalized()
	var turned := Basis(_turn)
	pose = Transform3D(turned, _at - turned * GRIP)
