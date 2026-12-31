extends Node3D
## The ring a climber's steel arm gives off where it stops a shot. Six at most, in one batch; asleep in between.

const ShotEffects = preload("res://combat/shot_effects.gd")
const RING_SHADER := preload("res://combat/fx_ring.gdshader")
const COUNT := 6
const LIFE := 0.32
const WIDTH := 0.9 # metres across at the end
const BROKEN_WIDTH := 1.7

var rings := ShotEffects.Pool.new(COUNT, LIFE)


func _ready() -> void:
	set_process(false)
	if DisplayServer.get_name() == "headless":
		return
	var material := ShaderMaterial.new()
	material.shader = RING_SHADER
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = QuadMesh.new()
	batch.instance_count = COUNT
	batch.visible_instance_count = 0
	rings.batch = batch
	var instance := MultiMeshInstance3D.new()
	instance.top_level = true
	instance.multimesh = batch
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The arms are far from the batch's own place, and it is only drawn while a ring runs.
	instance.custom_aabb = AABB(Vector3.ONE * -200.0, Vector3.ONE * 400.0)
	add_child(instance)
	instance.global_transform = Transform3D.IDENTITY


## along: the way the arm runs; the ring lies across it.
func strike(at: Vector3, along: Vector3, broken: bool) -> void:
	var ring := rings.claim(LIFE * (1.5 if broken else 1.0), 0.0)
	ring.origin = at
	ring.axis = along.normalized() if not along.is_zero_approx() else Vector3.UP
	ring.spin = BROKEN_WIDTH if broken else WIDTH
	ring.variant = 1.0 if broken else 0.0
	_place(ring)
	rings.write(rings.count - 1, 0.0)
	rings.show_count()
	set_process(true)


## One ring too small to see, so its shader is built at the spawn and not in the middle of a fight.
func warm_up(at: Vector3) -> void:
	strike(at, Vector3.UP, false)
	rings.slots[rings.count - 1].spin = 1e-6


func _process(delta: float) -> void:
	var index := 0
	while index < rings.count:
		var ring := rings.slots[index]
		ring.age += delta
		if ring.age >= ring.life:
			rings.remove(index)
			continue
		_place(ring)
		rings.write(index, ring.age / ring.life)
		index += 1
	rings.show_count()
	set_process(rings.count > 0)


func _place(ring: ShotEffects.Slot) -> void:
	var size := ring.spin * lerpf(0.25, 1.0, sqrt(ring.age / ring.life))
	var side := ring.axis.cross(Vector3.RIGHT if absf(ring.axis.y) > 0.95 else Vector3.UP).normalized()
	ring.pose = Transform3D(Basis(side, ring.axis.cross(side), ring.axis).scaled(Vector3.ONE * size), ring.origin)
