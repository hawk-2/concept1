extends Node
## Keeps the ruin in step with the Settings switches and with the camera: lowers the wall
## parallax while the eye moves fast, when a few centimetres of relief cannot be seen, and
## tells the mist which rows of the screen can hold any. Visual only.

## Parallax is full up to the first speed and gone from the second, in metres per second.
const RELIEF_FULL_UNTIL := 7.0
const RELIEF_GONE_FROM := 12.0
## The mist layer, as fog.gdshader has it.
const MIST_TOP := 7.0
const MIST_REACH := 60.0

var _surface: Array[ShaderMaterial] = []
var _fog: Node3D
var _lamps: Node3D
var _mist: ShaderMaterial
var _strength := 1.0
var _eye := Vector3.INF
var _speed := 0.0
var _band := 1.0


func setup(surface: Array[ShaderMaterial], fog: Node3D, lamps: Node3D) -> void:
	_surface = surface
	_fog = fog
	_lamps = lamps
	if fog != null and fog.has_node("Mist"):
		_mist = (fog.get_node("Mist") as MeshInstance3D).material_override


func _ready() -> void:
	Settings.quality_changed.connect(_apply)
	_apply()


func _apply() -> void:
	if _fog != null:
		_fog.visible = Settings.mist
		# The fall of lit mist under each lamp belongs to the lamp.
		for node: Node in _fog.get_children():
			if str(node.name).begins_with("Spill"):
				node.visible = Settings.lamps
	if _lamps != null:
		_lamps.visible = Settings.lamps
	_eye = Vector3.INF
	_speed = 0.0
	_set_strength(1.0 if Settings.parallax else 0.0)


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := camera.global_position
	if _eye.is_finite() and delta > 0.0:
		_speed = lerpf(_speed, _eye.distance_to(eye) / delta, 0.3)
		if Settings.parallax:
			_set_strength(clampf(inverse_lerp(RELIEF_GONE_FROM, RELIEF_FULL_UNTIL, _speed), 0.0, 1.0))
	_eye = eye
	if _mist != null:
		_set_band(_mist_band(camera))


func _set_strength(value: float) -> void:
	if absf(value - _strength) < 0.02:
		return
	_strength = value
	for material: ShaderMaterial in _surface:
		material.set_shader_parameter(&"parallax", value)


func _set_band(value: float) -> void:
	if absf(value - _band) < 0.004:
		return
	_band = value
	_mist.set_shader_parameter(&"band_top", value)


# The lowest screen row from which no view ray can drop to the mist layer within its reach:
# above it the mist need not be drawn. Found per column of the screen, by halving the interval.
func _mist_band(camera: Camera3D) -> float:
	if camera.global_position.y <= MIST_TOP:
		return 1.0 # inside the layer: every ray starts in it
	var basis := camera.global_basis
	var lens := camera.get_camera_projection()
	var drop := sin(atan((camera.global_position.y - MIST_TOP) / MIST_REACH))
	var across := 1.0 / lens.x.x
	var down := 1.0 / lens.y.y
	var top := -1.0
	var rising := basis.y * down
	for column in 9:
		var x := -1.0 + column / 4.0
		var fixed := basis.x * (x * across) - basis.z
		if not _clears_mist(fixed + rising, drop):
			return 1.0 # mist can reach the top row, so the whole band is drawn
		if _clears_mist(fixed - rising, drop):
			continue # nothing in this column
		var low := -1.0
		var high := 1.0
		for step in 12:
			var middle := (low + high) * 0.5
			if _clears_mist(fixed + rising * middle, drop):
				high = middle
			else:
				low = middle
		top = maxf(top, high)
	return top - 0.01


func _clears_mist(ray: Vector3, drop: float) -> bool:
	return ray.y > -drop * ray.length()
