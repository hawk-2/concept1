extends RefCounted
## Parts, joints and sizes of the two bodies. Rest pose: feet at the origin, facing -Z.
## Limbs run along their own -Y with the front at -Z. art/cyborg/make_bodies.gd bakes to this order.

const PARTS := ["Pelvis", "Abdomen", "Chest", "Head", "PauldronL", "PauldronR", "UpperArmL", "UpperArmR",
	"ForearmL", "ForearmR", "HandL", "HandR", "GripL", "GripR", "TassetL", "TassetR", "ThighL", "ThighR",
	"ShinL", "ShinR", "FootL", "FootR", "CarriageL", "CarriageR", "BoosterL", "BoosterR", "Weapon", "Magazine"]
enum {PELVIS, ABDOMEN, CHEST, HEAD, PAULDRON_L, PAULDRON_R, UPPER_L, UPPER_R, FORE_L, FORE_R, HAND_L, HAND_R,
	GRIP_L, GRIP_R, TASSET_L, TASSET_R, THIGH_L, THIGH_R, SHIN_L, SHIN_R, FOOT_L, FOOT_R, CARRIAGE_L, CARRIAGE_R,
	BOOSTER_L, BOOSTER_R, WEAPON, MAGAZINE, COUNT}
## The back arms' pieces for one arm, named as arm_view.gd names them.
const ARM_PARTS := ["Knuckle", "Carrier", "Upper", "Elbow", "Sleeve", "Middle", "Rod", "Wrist",
	"Toe0", "Toe1", "Toe2", "Pad0", "Pad1", "Pad2"]

const HIP_HEIGHT := 1.0
const ABDOMEN_AT := Vector3(0, 0.095, 0)
const CHEST_AT := Vector3(0, 0.135, 0)
const HEAD_AT := Vector3(0, 0.404, -0.026)
const UPPER_ARM := 0.292
const FOREARM := 0.266
const THIGH := 0.435
const SHIN := 0.450
## Ankle over the sole, and from the ankle to the ball of the foot.
const ANKLE := 0.0955
const BALL := Vector3(0, -0.0955, -0.125)
# Right side of [heavy, climber]; the left mirrors x.
const SHOULDER: Array[Vector3] = [Vector3(0.212, 0.248, 0.004), Vector3(0.186, 0.248, 0.004)]
const HIP: Array[Vector3] = [Vector3(0.1, -0.015, 0), Vector3(0.09, -0.015, 0)]
const TASSET: Array[Vector3] = [Vector3(0.1, 0.068, -0.02), Vector3(0.092, 0.068, -0.02)]
## Jetpack rail, in the chest's space.
const PACK := Vector3(0, 0.125, 0.215)
const RAIL_HALF := Vector2(0.140, 0.215)
const RAIL_ROUND := 0.070
const BOOSTER_OUT := 0.092
const NOZZLE := 0.158
## Radius of the two rails round the climber's upper back, about the chest's axis.
const RING := 0.190


## The middle joint of a two-part limb from a to b, bent towards the pole.
static func joint(a: Vector3, b: Vector3, l1: float, l2: float, pole: Vector3) -> Vector3:
	var d := b - a
	var length := clampf(d.length(), 0.05, (l1 + l2) * 0.9995)
	var n := d.normalized()
	var x := (l1 * l1 - l2 * l2 + length * length) / (2.0 * length)
	return a + n * x + pole.slide(n).normalized() * sqrt(maxf(l1 * l1 - x * x, 0.0))
