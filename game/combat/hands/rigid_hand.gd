extends Node3D
## One arm in a single skinned mesh: palm, forearm and fifteen rigid finger bones, so it costs one draw.
## The wrist pose and elbow guide are camera-relative. art/first_person/make_view.gd bakes to this bone order.

const Grips = preload("res://combat/rifle/grips.gd")
const FOREARM_LENGTH := 0.266
const ELBOW_REACH := 0.300 / FOREARM_LENGTH # the forearm mesh ends this far out per metre of length
const UPPER_LENGTH := 0.300
const FINGERS := [&"Index", &"Middle", &"Ring", &"Little", &"Thumb"]
const LENGTHS: Array[Vector2] = [
	Vector2(0.032, 0.024), Vector2(0.039, 0.026), Vector2(0.035, 0.024),
	Vector2(0.029, 0.019), Vector2(0.027, 0.024),
]
# Right hand; the left mirrors x.
const KNUCKLES: Array[Vector3] = [
	Vector3(-0.0341, 0.068, 0.0), Vector3(-0.0121, 0.069, 0.0), Vector3(0.0121, 0.068, 0.0),
	Vector3(0.0341, 0.060, 0.0), Vector3(-0.0352, 0.024, -0.002),
]
const RIGHT_SPLAY: Array[float] = [0.28, 0.036, -0.045, -0.11, Grips.RIGHT_THUMB_SPLAY]
const LEFT_SPLAY: Array[float] = [-0.12, -0.036, 0.045, 0.11, -0.79]
const TRIGGER_PULL := Vector3(0.057, 0.080, 0.028)
const OPEN: Array[Vector3] = [
	Vector3(0.02, 0.19, 0.16), Vector3(0.06, 0.20, 0.17), Vector3(0.10, 0.24, 0.19),
	Vector3(0.18, 0.30, 0.28), Vector3(0.06, 0.33, 0.18),
]
enum {PALM, FOREARM, DIGITS}
const UPPER := 17 # after the digits

var wrist: Transform3D
var skeleton := Skeleton3D.new()
var shown := MeshInstance3D.new()
var _side: float
var _splay: Array[float]
var _last_curls: Array[Vector3] = [Vector3.INF, Vector3.INF, Vector3.INF, Vector3.INF, Vector3.INF]


func assemble(right: bool) -> void:
	_side = 1.0 if right else -1.0
	_splay = RIGHT_SPLAY if right else LEFT_SPLAY
	add_child(skeleton)
	skeleton.add_bone("Palm")
	skeleton.add_bone("Forearm")
	for i in FINGERS.size():
		for k in 3:
			var bone := skeleton.add_bone("%s%d" % [FINGERS[i], k + 1])
			skeleton.set_bone_parent(bone, PALM if k == 0 else bone - 1)
			skeleton.set_bone_pose_position(bone,
				KNUCKLES[i] * Vector3(_side, 1.0, 1.0) if k == 0 else Vector3(0.0, LENGTHS[i][k - 1], 0.0))
	skeleton.add_bone("Upper")
	var skin := Skin.new()
	for bone in skeleton.get_bone_count():
		skin.add_bind(bone, Transform3D.IDENTITY)
	shown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The bones move the parts, so the engine is told the room they may take.
	shown.custom_aabb = AABB(Vector3.ONE * -2.0, Vector3.ONE * 4.0)
	skeleton.add_child(shown)
	shown.skin = skin
	shown.skeleton = NodePath("..")


static func oriented(distal: Vector3, dorsal: Vector3) -> Basis:
	var y := distal.normalized()
	var z := dorsal.slide(y).normalized()
	return Basis(y.cross(z), y, z)


## With a shoulder the forearm ends at a real elbow and the upper arm runs from there; without one it is folded away.
func pose(at: Transform3D, elbow_direction: Vector3, length: float, braced: float, shoulder := Vector3.INF) -> void:
	wrist = at
	skeleton.set_bone_pose(PALM, wrist)
	var along := -elbow_direction
	var shell := Vector3(_side * 0.48, 0.83, 0.25) + wrist.basis.z * 0.33
	if absf(along.dot(shell.normalized())) > 0.97:
		shell = wrist.basis.x
	var cuff := oriented(along, shell).rotated(along, _side * braced * 0.15)
	cuff.y *= length / FOREARM_LENGTH
	skeleton.set_bone_pose(FOREARM, Transform3D(cuff, wrist.origin))
	var upper := Transform3D(Basis.from_scale(Vector3.ONE * 0.001), wrist.origin)
	if shoulder.is_finite():
		var elbow := wrist.origin + elbow_direction * length * ELBOW_REACH
		var from_shoulder := elbow - shoulder
		upper = Transform3D(oriented(from_shoulder, shell), elbow)
		upper.basis.y *= from_shoulder.length() / UPPER_LENGTH
	skeleton.set_bone_pose(UPPER, upper)


func fingers(from: Array[Vector3], to: Array[Vector3], weight: float = 0.0, trigger: float = 0.0) -> void:
	for i in FINGERS.size():
		var curl := from[i].lerp(to[i], weight)
		if i == 0:
			curl += TRIGGER_PULL * trigger
		if curl == _last_curls[i]:
			continue
		var bone := DIGITS + i * 3
		var knuckle := Basis(Vector3.BACK, _splay[i]) * Basis(Vector3.RIGHT, -curl.x)
		skeleton.set_bone_pose_rotation(bone, knuckle.get_rotation_quaternion())
		skeleton.set_bone_pose_rotation(bone + 1, Quaternion(Vector3.RIGHT, -curl.y))
		skeleton.set_bone_pose_rotation(bone + 2, Quaternion(Vector3.RIGHT, -curl.z))
		_last_curls[i] = curl
