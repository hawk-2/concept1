extends RefCounted
## One claw thrown far from the body: what the climber reports, and the arm laid along the line to it.
## Contract on the climber (wall_climber.gd, or a remote player): claw_out(side), claw_tip(side),
## claw_phase(side). Optional claw_root(side): the shoulder the hit capsule starts from.

const Rig = preload("res://player/climber_arms/arm_rig.gd")
const BodyRig = preload("res://player/body/body_rig.gd")
const Tuning = preload("res://core/tuning.gd")

# The front of the claw behind the tip: closed, the toes reach this far; open, only the hub.
const CLOSED_REACH := Rig.CLAW_DEPTH - 0.006
const OPEN_REACH := 0.06
# From this shoulder to tip distance the arm is dead straight, along the hit capsule.
const STRAIGHT := 1.6

var out := false
var phase := &"idle"
var tip := Vector3.ZERO
var surface := Vector3.ZERO # normal of the wall latched on, zero when unknown
var grip := Vector3.INF # where it is drawn while it holds: on what is seen there, which may lie behind the tip
var open := 1.0 # 1: toes spread
var sag := 0.0 # metres the middle of the cable hangs
var broke_age := 10.0
var _gripped_at := Vector3.ZERO # the tip the grip was found for
var _from := Vector3.ZERO
var _to := Vector3.ZERO


## Once a tick. `source` answers the contract, or is null.
func read(source: Object, side: int) -> void:
	var now: bool = source != null and source.claw_out(side)
	if not now:
		out = false
		phase = &"idle"
		surface = Vector3.ZERO
		grip = Vector3.INF
		return
	var next: StringName = source.claw_phase(side)
	var at: Vector3 = source.claw_tip(side)
	if not at.is_finite():
		return
	if not out:
		_to = at
		open = 1.0
		sag = 0.0
	_from = _to
	_to = at
	tip = at
	if next == &"broken" and phase != next:
		broke_age = 0.0
	phase = next
	out = true
	if not holding() or at.distance_squared_to(_gripped_at) > 0.01:
		grip = Vector3.INF
		_gripped_at = at
	elif grip.is_finite():
		take(grip, surface)


## Holds the wall at this drawn point from now on.
func take(at: Vector3, normal: Vector3) -> void:
	grip = at
	surface = normal
	_to = at
	tip = at


## Between the last two ticks.
func blend(weight: float) -> void:
	tip = _from.lerp(_to, weight)


func holding() -> bool:
	return phase == &"latched" or phase == &"reeling"


## Lays `arm` along the line from `root` to the tip.
func pose(arm: Object, root: Vector3, frame: Basis, side: int, delta: float) -> void:
	broke_age += delta
	var spread := 0.0 if holding() else (0.45 if phase == &"retracting" else 1.0)
	open = move_toward(open, spread, delta * 12.0)
	var line := tip - root
	var way := line.normalized() if line.length_squared() > 0.0001 else -frame.z
	var normal := -way
	if holding() and surface != Vector3.ZERO:
		normal = surface
	elif phase == &"broken":
		normal = (-way + Vector3.UP * 1.2).normalized()
	var wrist := tip + normal * lerpf(CLOSED_REACH, OPEN_REACH, open)
	var gap := wrist - root
	var distance := gap.length()
	var slack := 0.0
	match phase:
		&"flying": slack = 0.04
		&"retracting": slack = 0.08
		&"broken": slack = minf(0.6, distance * 0.08)
	sag = move_toward(sag, slack, delta * 2.5)
	var elbow := root + gap.normalized() * Rig.UPPER
	if distance < STRAIGHT:
		# Too near to lie straight: the elbow folds down and out.
		var bent := 0.1 * clampf((STRAIGHT - distance) / 0.4, 0.0, 1.0)
		# Long enough that the elbow never pokes out ahead of the claw.
		var behind := sqrt(maxf(Rig.UPPER * Rig.UPPER - distance * distance + 0.3 * distance, 0.0))
		var fore := maxf(maxf(Rig.FORE_MIN, behind), distance - Rig.UPPER + bent)
		var pole := Vector3.DOWN + frame.x * (-0.6 if side == 0 else 0.6)
		elbow = BodyRig.joint(root, wrist, Rig.UPPER, fore, pole)
	arm.shoulder = root
	arm.elbow = elbow
	arm.wrist = wrist
	arm.normal = normal
	arm.frame = frame
	arm.roll = 0.0
	arm.visible = true
	arm.booster = false


## The shoulder of the hit capsule: fixed to the feet and the body's turn, so a server can work it out.
static func shoulder(feet: Vector3, body: Basis, crouched: bool, side: int) -> Vector3:
	var height := Tuning.CROUCH_HEIGHT if crouched else Tuning.STAND_HEIGHT
	return feet + body * Rig.shoulder(-1.0 if side == 0 else 1.0, height)
