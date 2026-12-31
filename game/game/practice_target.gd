extends StaticBody3D

const Tuning = preload("res://core/tuning.gd")
const Cyborg = preload("res://player/body/cyborg.gd") # loads no mesh by itself
const FULL_HEALTH := 150

var _figure: Cyborg
var _motion := Cyborg.Motion.new()
var _health := 0
var _label: Label3D
var _shape: CollisionShape3D


func _ready() -> void:
	collision_layer = Tuning.PLAYER_LAYER
	collision_mask = 0
	var capsule := CapsuleShape3D.new()
	capsule.radius = Tuning.HIT_RADIUS
	capsule.height = Tuning.STAND_HEIGHT + Tuning.HIT_PADDING * 2.0
	_shape = CollisionShape3D.new()
	_shape.shape = capsule
	_shape.position.y = Tuning.STAND_HEIGHT * 0.5
	add_child(_shape)
	# Dressed as the opponent would be: the other colours, with the outline.
	_figure = Cyborg.create(self, 0, 1 - clampi(Net.my_slot, 0, 1), true)

	_label = Label3D.new()
	_label.position.y = 2.1
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 36
	_label.pixel_size = 0.005
	_label.outline_size = 5
	add_child(_label)
	set_health(FULL_HEALTH)


func _process(delta: float) -> void:
	if _figure == null or _health <= 0:
		return
	_motion.position = global_position
	_motion.yaw = global_rotation.y
	_figure.pose(_motion, delta)


func set_health(hp: int) -> void:
	if _figure != null:
		if hp <= 0 and _health > 0:
			_figure.power_down()
		elif hp > 0 and _health <= 0:
			_figure.reset()
		elif hp < _health:
			_figure.hurt(global_basis.z)
	_health = hp
	_shape.set_deferred("disabled", hp <= 0)
	_label.text = str(hp) if hp > 0 else ""
