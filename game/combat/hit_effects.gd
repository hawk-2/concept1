extends Node3D
## World-space armour and visor bursts. Incoming direction points into the target.

const ShotEffects = preload("res://combat/shot_effects.gd")
const STREAK_SHADER := preload("res://combat/fx_streak.gdshader")
const FRAGMENT_SHADER := preload("res://combat/fx_armour_fragment.gdshader")
const SMOKE_SHADER := preload("res://combat/fx_armour_smoke.gdshader")
const ARC_SHADER := preload("res://combat/fx_visor_arc.gdshader")
const GRAVITY := Vector3(0.0, -9.8, 0.0)

const SPARK_COUNT := 56
const FRAGMENT_COUNT := 36
const SMOKE_COUNT := 12
const ARC_COUNT := 4

enum Kind { SPARK, FRAGMENT, SMOKE, ARC }

var _sparks: ShotEffects.Pool
var _fragments: ShotEffects.Pool
var _smoke: ShotEffects.Pool
var _arcs: ShotEffects.Pool
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	set_process(false)
	_sparks = ShotEffects.Pool.new(SPARK_COUNT, 0.22)
	_fragments = ShotEffects.Pool.new(FRAGMENT_COUNT, 0.29)
	_smoke = ShotEffects.Pool.new(SMOKE_COUNT, 0.64)
	_arcs = ShotEffects.Pool.new(ARC_COUNT, 0.1)
	if DisplayServer.get_name() == "headless":
		return
	var quad := QuadMesh.new()
	var sparks := ShaderMaterial.new()
	sparks.shader = STREAK_SHADER
	sparks.set_shader_parameter(&"spark", true)
	_make_batch(_sparks, quad, sparks)

	var fragment := ShaderMaterial.new()
	fragment.shader = FRAGMENT_SHADER
	_make_batch(_fragments, _fragment_mesh(), fragment)

	var smoke := ShaderMaterial.new()
	smoke.shader = SMOKE_SHADER
	_make_batch(_smoke, quad, smoke)

	var arc := ShaderMaterial.new()
	arc.shader = ARC_SHADER
	_make_batch(_arcs, quad, arc)


func hit(at: Vector3, direction: Vector3, head: bool, killed: bool) -> void:
	if head:
		_head_hit(at, _outward(direction), killed)
	else:
		body_hit(at, direction)


func body_hit(at: Vector3, direction: Vector3) -> void:
	var normal := _outward(direction)
	_burst(at + normal * 0.028, normal, 8, 4, false)


func _outward(direction: Vector3) -> Vector3:
	return Vector3.UP if direction.is_zero_approx() else -direction.normalized()


func _head_hit(at: Vector3, normal: Vector3, killed: bool) -> void:
	# The confirmed head point is inside the helmet volume.
	var visor := at + normal * 0.115
	_burst(visor, normal, 19 if killed else 11, 9 if killed else 5, killed, true)
	var arc := _arcs.claim(0.086 if killed else 0.069, _rng.randf())
	arc.variant = 1.0 if killed else 0.0
	arc.pose = Transform3D(Basis.from_scale(Vector3.ONE * (0.51 if killed else 0.36)), visor)
	_arcs.write(_arcs.count - 1, 0.0)
	_arcs.show_count()
	for index in (2 if killed else 1):
		var puff := _smoke.claim(0.27, _rng.randf())
		puff.variant = 1.0
		puff.origin = visor + Vector3.UP * (0.025 + 0.035 * index)
		puff.velocity = normal * 0.22 + Vector3.UP * (0.30 + 0.12 * index)
		puff.spin = 0.16 if killed else 0.115
		_place(puff, Kind.SMOKE)
		_smoke.write(_smoke.count - 1, 0.0)
	_smoke.show_count()


func elimination(at: Vector3) -> void:
	_burst(at, Vector3.ZERO, 24, 15, true)
	for index in range(5):
		var slot := _smoke.claim(_rng.randf_range(0.42, 0.64), _rng.randf())
		var spread := _random_direction()
		slot.origin = at + spread * _rng.randf_range(0.03, 0.16)
		slot.velocity = Vector3.UP * _rng.randf_range(0.32, 0.76) + spread * 0.46
		slot.spin = _rng.randf_range(0.23, 0.51)
		_place(slot, Kind.SMOKE)
		_smoke.write(_smoke.count - 1, 0.0)
	_smoke.show_count()


func clear() -> void:
	for pool: ShotEffects.Pool in [_sparks, _fragments, _smoke, _arcs]:
		pool.count = 0
		pool.show_count()
	set_process(false)


func live_count() -> int:
	return _sparks.count + _fragments.count + _smoke.count + _arcs.count


# One slot of every pool too small to see, for the match warm-up (see ShotEffects.warm_up).
func warm_up(at: Vector3) -> void:
	set_process(false)
	for pool: ShotEffects.Pool in [_sparks, _fragments, _smoke, _arcs]:
		pool.claim(1.0, 0.0)
		pool.slots[pool.count - 1].pose = Transform3D(Basis.from_scale(Vector3.ONE * 1e-6), at)
		pool.write(pool.count - 1, 0.0)
		pool.show_count()


func _burst(at: Vector3, normal: Vector3, sparks: int, fragments: int, large: bool, head := false) -> void:
	var strength := (1.28 if head else 1.48) if large else 1.0
	var spark_span := 0.027 if head else (0.14 if large else 0.022)
	var shard_span := 0.033 if head else (0.18 if large else 0.035)
	for index in range(sparks):
		var slot := _sparks.claim(_rng.randf_range(0.12, 0.22) * (1.16 if large else 1.0), _rng.randf())
		slot.variant = float(head)
		slot.origin = at + _random_direction() * spark_span
		slot.velocity = _ejection(normal) * _rng.randf_range(2.2, 5.0 if head else 6.4) * strength + Vector3.UP * 0.4
		slot.spin = strength * (0.88 if head else 1.0)
		_place(slot, Kind.SPARK)
		_sparks.write(_sparks.count - 1, 0.0)
	for index in range(fragments):
		var slot := _fragments.claim(_rng.randf_range(0.19, 0.29) * strength, _rng.randf())
		slot.variant = float(head)
		slot.origin = at + _random_direction() * shard_span
		slot.velocity = _ejection(normal) * _rng.randf_range(0.85, 3.3) * strength + Vector3.UP * 1.2
		slot.axis = _random_direction()
		slot.basis = Basis(slot.axis, _rng.randf_range(0.0, TAU))
		slot.spin = _rng.randf_range(9.0, 29.0)
		_place(slot, Kind.FRAGMENT)
		_fragments.write(_fragments.count - 1, 0.0)
	_sparks.show_count()
	_fragments.show_count()
	set_process(true)


func _ejection(normal: Vector3) -> Vector3:
	var random := _random_direction()
	if normal.is_zero_approx():
		return random
	# Most chips rebound out of the strike, with a wide sideways scatter.
	return (random + normal * 1.16).normalized()


func _random_direction() -> Vector3:
	var y := _rng.randf_range(-1.0, 1.0)
	var azimuth := _rng.randf_range(0.0, TAU)
	var span := sqrt(1.0 - y * y)
	return Vector3(cos(azimuth) * span, y, sin(azimuth) * span)


func _process(delta: float) -> void:
	_step(_sparks, Kind.SPARK, delta)
	_step(_fragments, Kind.FRAGMENT, delta)
	_step(_smoke, Kind.SMOKE, delta)
	_step(_arcs, Kind.ARC, delta)
	if live_count() == 0:
		set_process(false)


func _step(pool: ShotEffects.Pool, kind: Kind, delta: float) -> void:
	var previous_count := pool.count
	var index := 0
	while index < pool.count:
		var slot := pool.slots[index]
		slot.age += delta
		if slot.age >= slot.life:
			pool.remove(index)
			continue
		if kind != Kind.ARC:
			_place(slot, kind)
		pool.write(index, slot.age / slot.life)
		index += 1
	if pool.count != previous_count:
		pool.show_count()


func _place(slot: ShotEffects.Slot, kind: Kind) -> void:
	var progress := slot.age / slot.life
	var at := slot.origin + slot.velocity * slot.age
	if kind == Kind.SMOKE:
		var size := slot.spin * lerpf(0.45, 1.75, sqrt(progress))
		slot.pose = Transform3D(Basis.from_scale(Vector3.ONE * size), at)
		return
	at += GRAVITY * (0.5 * slot.age * slot.age)
	if kind == Kind.SPARK:
		var travel := (slot.velocity + GRAVITY * slot.age).normalized()
		var length := slot.spin * lerpf(0.080, 0.012, progress) * lerpf(0.53, 1.56, slot.seed)
		var width := slot.spin * lerpf(0.0040, 0.0060, slot.seed)
		var reference := Vector3.UP if absf(travel.y) < 0.95 else Vector3.RIGHT
		var side := reference.cross(travel).normalized()
		var cross_section := Basis(travel * length, side * width, travel.cross(side) * width)
		slot.pose = Transform3D(cross_section, at - travel * (length * 0.5))
	else:
		var size := lerpf(0.013, 0.042, slot.seed) * (1.0 - smoothstep(0.65, 1.0, progress))
		var turn := Basis(slot.axis, slot.age * slot.spin) * slot.basis
		var shape := Vector3(0.72, 1.29, 0.15) if slot.variant > 0.5 else Vector3.ONE
		slot.pose = Transform3D(turn.scaled_local(shape * size), at)


func _make_batch(pool: ShotEffects.Pool, mesh: Mesh, material: Material) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = mesh
	batch.instance_count = pool.slots.size()
	batch.visible_instance_count = 0
	pool.batch = batch

	var instance := MultiMeshInstance3D.new()
	instance.top_level = true
	instance.multimesh = batch
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.extra_cull_margin = 0.52
	add_child(instance)
	instance.global_transform = Transform3D.IDENTITY


func _fragment_mesh() -> ArrayMesh:
	var points := [Vector3(-0.63, -0.32, -0.35), Vector3(0.65, -0.20, -0.18),
		Vector3(-0.14, 0.64, -0.06), Vector3(-0.08, -0.24, 0.48)]
	var faces := [Vector3i(0, 2, 1), Vector3i(0, 1, 3), Vector3i(1, 2, 3), Vector3i(2, 0, 3)]

	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	mesh.set_smooth_group(-1)
	for index in range(faces.size()):
		var face: Vector3i = faces[index]
		mesh.add_vertex(points[face.x])
		mesh.add_vertex(points[face.y])
		mesh.add_vertex(points[face.z])
	mesh.generate_normals()
	return mesh.commit()
