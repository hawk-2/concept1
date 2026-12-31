extends Node3D

const TRACER_COUNT := 12
const HOLE_COUNT := 64
const SPARK_COUNT := 64
const PUFF_COUNT := 12
const CASING_COUNT := 12
const FLASH_COUNT := 4
const EXHAUST_COUNT := 18

const TRACER_SPEED := 350.0
const TRACER_LENGTH := 2.5
const TRACER_WIDTH := 0.015
const HOLE_SIZE := 0.06
const HOLE_OFFSET := 0.004
const HOLE_HOLD := 12.0
const HOLE_FADE := 1.0
const SPARK_LIFE := 0.25
const PUFF_LIFE := 0.4
const CASING_LIFE := 0.8
const FLASH_LIFE := 0.05
const CLOSE_BLAST_RANGE := 1.2
const FLASH_SHAPES := 3
const GRAVITY := Vector3(0.0, -9.8, 0.0)

const STREAK_SHADER := preload("res://combat/fx_streak.gdshader")
const HOLE_SHADER := preload("res://combat/fx_hole.gdshader")
const PUFF_SHADER := preload("res://combat/fx_puff.gdshader")
const CASING_SHADER := preload("res://combat/fx_casing.gdshader")
const FLASH_SHADER := preload("res://combat/rifle/muzzle_flash.gdshader")


class Slot:
	var pose := Transform3D.IDENTITY
	var origin := Vector3.ZERO
	var velocity := Vector3.ZERO
	var axis := Vector3.UP
	var basis := Basis.IDENTITY
	var spin: float
	var age: float
	var life: float
	var seed: float
	var variant: float
	var order: int


class Pool:
	var slots: Array[Slot] = []
	var batch: MultiMesh
	var count: int
	var next_order: int
	var fade_duration: float

	func _init(capacity: int, fade: float) -> void:
		fade_duration = fade
		for _index in range(capacity):
			slots.append(Slot.new())

	func claim(life: float, seed: float) -> Slot:
		var index := count
		if count == slots.size():
			index = 0
			for candidate in range(1, count):
				if slots[candidate].order < slots[index].order:
					index = candidate
		else:
			count += 1

		# Put newly spawned effects at the end of the visible range.
		var slot := slots[index]
		slots[index] = slots[count - 1]
		slots[count - 1] = slot
		if batch != null and index < count - 1:
			write(index, visual_age(slots[index]))
		slot.age = 0.0
		slot.life = life
		slot.seed = seed
		slot.variant = 0.0
		slot.order = next_order
		next_order += 1
		return slot

	func visual_age(slot: Slot) -> float:
		var fade := minf(slot.life, fade_duration)
		return clampf((slot.age - (slot.life - fade)) / fade, 0.0, 1.0)

	func write(index: int, progress: float) -> void:
		if batch == null:
			return
		var slot := slots[index]
		batch.set_instance_transform(index, slot.pose)
		batch.set_instance_custom_data(index, Color(progress, slot.seed, slot.variant, 1.0))

	func show_count() -> void:
		if batch != null:
			batch.visible_instance_count = count

	func remove(index: int) -> void:
		count -= 1
		var expired := slots[index]
		slots[index] = slots[count]
		slots[count] = expired


enum Kind { TRACER, HOLE, SPARK, PUFF, CASING, FLASH, EXHAUST }

var _tracers := Pool.new(TRACER_COUNT, 1.0)
var _holes := Pool.new(HOLE_COUNT, HOLE_FADE)
var _sparks := Pool.new(SPARK_COUNT, SPARK_LIFE)
var _puffs := Pool.new(PUFF_COUNT, PUFF_LIFE)
var _casings := Pool.new(CASING_COUNT, CASING_LIFE)
var _flashes := Pool.new(FLASH_COUNT, FLASH_LIFE)
var _exhaust := Pool.new(EXHAUST_COUNT, 1.0)
var _headless: bool
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	set_process(false)
	_headless = DisplayServer.get_name() == "headless"
	if _headless:
		return

	var quad := QuadMesh.new()
	_make_batch(_tracers, quad, STREAK_SHADER)
	_make_batch(_holes, quad, HOLE_SHADER)
	var spark_material := _make_batch(_sparks, quad, STREAK_SHADER)
	spark_material.set_shader_parameter(&"spark", true)
	_make_batch(_puffs, quad, PUFF_SHADER)
	_make_batch(_casings, _casing_mesh(), CASING_SHADER)
	var flash := _make_batch(_flashes, quad, FLASH_SHADER)
	flash.set_shader_parameter(&"world_flash", true)
	_make_batch(_exhaust, quad, PUFF_SHADER)


func bullet(from: Vector3, to: Vector3, length_scale: float = 1.0) -> void:
	var travel := to - from
	var distance := travel.length()
	if distance <= 0.0:
		return
	var slot := _tracers.claim(distance / TRACER_SPEED, _rng.randf())
	slot.origin = from
	slot.velocity = travel / distance
	slot.spin = length_scale
	_place_tracer(slot)
	_publish(_tracers)


func impact(at: Vector3, normal: Vector3) -> void:
	var outward := normal.normalized() if normal.length_squared() > 0.0 else Vector3.UP
	var surface := _facing_basis(outward)
	var hole := _holes.claim(HOLE_HOLD + HOLE_FADE, _rng.randf())
	var roll := surface.rotated(outward, _rng.randf_range(0.0, TAU))
	hole.pose = Transform3D(roll.scaled(Vector3.ONE * HOLE_SIZE), at + outward * HOLE_OFFSET)
	_publish(_holes)

	_spray_sparks(at, outward, surface, _rng.randi_range(5, 7), 1.0)

	var puff := _puffs.claim(PUFF_LIFE, _rng.randf())
	puff.origin = at + outward * 0.018
	puff.velocity = outward * 0.32 + Vector3.UP * 0.11
	_place_puff(puff)
	_publish(_puffs)


func melee_impact(at: Vector3, normal: Vector3) -> void:
	var outward := normal.normalized() if not normal.is_zero_approx() else Vector3.UP
	_spray_sparks(at, outward, _facing_basis(outward), 7, 0.62)
	set_process(true)


func _spray_sparks(at: Vector3, outward: Vector3, surface: Basis, count: int, life_scale: float) -> void:
	for _index in count:
		var spark := _sparks.claim(SPARK_LIFE * life_scale, _rng.randf())
		var angle := _rng.randf_range(0.0, TAU)
		var tangent := surface.x * cos(angle) + surface.y * sin(angle)
		spark.origin = at + outward * 0.008
		spark.velocity = outward * _rng.randf_range(0.55, 2.4) + tangent * _rng.randf_range(0.35, 2.1)
		_place_spark(spark)
		_sparks.write(_sparks.count - 1, 0.0)
	_sparks.show_count()

## Muzzle basis points down -Z. The local view draws its own flash on the rifle.
func fire_muzzle(muzzle: Transform3D, heat: float = 0.0, show_flash: bool = true, scale: float = 1.0) -> void:
	var forward := -muzzle.basis.z.normalized()
	if show_flash:
		var flash := _flashes.claim(FLASH_LIFE, _rng.randf())
		flash.variant = float(_rng.randi_range(0, FLASH_SHAPES - 1)) / float(FLASH_SHAPES - 1)
		flash.pose = Transform3D(Basis.from_scale(Vector3.ONE * lerpf(0.36, 0.48, flash.seed) * scale),
			muzzle.origin + forward * 0.014)
		_publish(_flashes)
	var smoke := _exhaust.claim(lerpf(0.44, 0.79, heat), _rng.randf())
	smoke.variant = 0.5
	smoke.origin = muzzle.origin + forward * 0.05
	smoke.velocity = forward * _rng.randf_range(0.32, 0.58) + muzzle.basis.x * _rng.randf_range(0.14, 0.30)
	smoke.velocity += Vector3.UP * _rng.randf_range(0.08, 0.18)
	smoke.spin = lerpf(0.105, 0.22, heat) * lerpf(0.8, 1.2, smoke.seed) * scale
	_place_exhaust(smoke)
	_publish(_exhaust)


func surface_blast(at: Vector3, normal: Vector3) -> void:
	var outward := normal.normalized()
	var surface := _facing_basis(outward)
	for side: float in [-1.0, 1.0]:
		var dust := _exhaust.claim(0.34, _rng.randf())
		dust.variant = 1.0
		dust.origin = at + outward * 0.024 + surface.x * (side * 0.047)
		dust.velocity = outward * 0.25 + surface.x * (side * _rng.randf_range(0.47, 0.75)) + Vector3.UP * 0.10
		dust.spin = 0.24
		_place_exhaust(dust)
		_exhaust.write(_exhaust.count - 1, 0.0)
	_exhaust.show_count()
	set_process(true)


func casing(at: Transform3D, velocity: Vector3, size: float = 1.0) -> void:
	var slot := _casings.claim(CASING_LIFE, _rng.randf())
	slot.origin = at.origin
	slot.velocity = velocity
	slot.basis = at.basis.orthonormalized().scaled(Vector3.ONE * size)
	slot.axis = Vector3(1.0, _rng.randf_range(-0.35, 0.35), _rng.randf_range(-1.0, 1.0)).normalized()
	slot.spin = _rng.randf_range(13.0, 23.0)
	slot.pose = Transform3D(slot.basis, slot.origin)
	_publish(_casings)


func clear() -> void:
	for pool: Pool in [_tracers, _holes, _sparks, _puffs, _casings, _flashes, _exhaust]:
		pool.count = 0
		pool.show_count()
	set_process(false)


func live_count() -> int:
	return _tracers.count + _holes.count + _sparks.count + _puffs.count + _casings.count + _flashes.count + _exhaust.count


# One slot of every pool too small to see, for the match warm-up: each shader is built on the frame
# it is first drawn, and clear() retires the slots before the next frame.
func warm_up(at: Vector3) -> void:
	if _headless:
		return
	set_process(false)
	for pool: Pool in [_tracers, _holes, _sparks, _puffs, _casings, _flashes, _exhaust]:
		pool.claim(1.0, 0.0)
		pool.slots[pool.count - 1].pose = Transform3D(Basis.from_scale(Vector3.ONE * 1e-6), at)
		pool.write(pool.count - 1, 0.0)
		pool.show_count()


func _publish(pool: Pool) -> void:
	pool.write(pool.count - 1, 0.0)
	pool.show_count()
	set_process(true)


func _process(delta: float) -> void:
	_advance(_tracers, Kind.TRACER, delta)
	_advance(_holes, Kind.HOLE, delta)
	_advance(_sparks, Kind.SPARK, delta)
	_advance(_puffs, Kind.PUFF, delta)
	_advance(_casings, Kind.CASING, delta)
	_advance(_flashes, Kind.FLASH, delta)
	_advance(_exhaust, Kind.EXHAUST, delta)
	if live_count() == 0:
		set_process(false)


func _advance(pool: Pool, kind: Kind, delta: float) -> void:
	var previous_count := pool.count
	var index := 0
	var moved := false
	while index < pool.count:
		var slot := pool.slots[index]
		# Give shots shorter than one frame an in-bounds terminal sample.
		var first_step := slot.age == 0.0
		slot.age += delta
		if slot.age >= slot.life and not (kind == Kind.TRACER and first_step):
			pool.remove(index)
			moved = true
			continue

		match kind:
			Kind.TRACER:
				_place_tracer(slot)
			Kind.SPARK:
				_place_spark(slot)
			Kind.PUFF:
				_place_puff(slot)
			Kind.CASING:
				var position_at_age := slot.origin + slot.velocity * slot.age + GRAVITY * (0.5 * slot.age * slot.age)
				slot.pose = Transform3D(slot.basis.rotated(slot.axis, slot.spin * slot.age), position_at_age)
			Kind.EXHAUST:
				_place_exhaust(slot)
		if kind != Kind.HOLE or moved or slot.age >= HOLE_HOLD:
			pool.write(index, pool.visual_age(slot))
		moved = false
		index += 1
	if pool.count != previous_count:
		pool.show_count()


func _place_tracer(slot: Slot) -> void:
	var head := minf(slot.age, slot.life) * TRACER_SPEED
	var length := minf(head, TRACER_LENGTH * slot.spin)
	var center := slot.origin + slot.velocity * (head - length * 0.5)
	slot.pose = Transform3D(_streak_basis(slot.velocity, length, TRACER_WIDTH), center)


func _place_spark(slot: Slot) -> void:
	var direction := (slot.velocity + GRAVITY * slot.age).normalized()
	var progress := slot.age / slot.life
	var length := lerpf(0.037, 0.010, progress) * lerpf(0.75, 1.45, slot.seed)
	var head := slot.origin + slot.velocity * slot.age + GRAVITY * (0.5 * slot.age * slot.age)
	slot.pose = Transform3D(_streak_basis(direction, length, 0.0035), head - direction * length * 0.5)


func _place_puff(slot: Slot) -> void:
	var size := lerpf(0.075, 0.31, sqrt(slot.age / slot.life))
	slot.pose = Transform3D(Basis.from_scale(Vector3.ONE * size), slot.origin + slot.velocity * slot.age)


func _place_exhaust(slot: Slot) -> void:
	var progress := slot.age / slot.life
	var size := slot.spin * lerpf(0.24, 1.0, sqrt(progress))
	var rise := Vector3.UP * (0.32 * slot.age * slot.age)
	slot.pose = Transform3D(Basis.from_scale(Vector3.ONE * size), slot.origin + slot.velocity * slot.age + rise)


func _facing_basis(normal: Vector3) -> Basis:
	var reference := Vector3.RIGHT if absf(normal.y) > 0.95 else Vector3.UP
	var tangent := reference.cross(normal).normalized()
	return Basis(tangent, normal.cross(tangent), normal)


func _streak_basis(direction: Vector3, length: float, width: float) -> Basis:
	var cross_section := _facing_basis(direction)
	return Basis(direction * length, cross_section.x * width, cross_section.y * width)


func _make_batch(pool: Pool, mesh: Mesh, shader: Shader) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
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
	instance.extra_cull_margin = 0.2
	add_child(instance)
	instance.global_transform = Transform3D.IDENTITY
	return material


func _casing_mesh() -> ArrayMesh:
	# Profile runs from the primer up the outside and into the hollow mouth.
	var profile: Array[Vector3] = [
		Vector3(0.0, -0.0175, 0.95), Vector3(0.0013, -0.0175, 0.95),
		Vector3(0.00145, -0.0175, 0.2), Vector3(0.00365, -0.0175, 0.2),
		Vector3(0.004, -0.01715, 0.05), Vector3(0.004, -0.0161, 0.05),
		Vector3(0.00335, -0.01555, 0.25), Vector3(0.00335, -0.01445, 0.25),
		Vector3(0.0039, -0.01355, 0.0), Vector3(0.00385, 0.008, 0.0),
		Vector3(0.0031, 0.012, 0.08), Vector3(0.0031, 0.01715, 0.05),
		Vector3(0.0029, 0.0175, 0.1), Vector3(0.00253, 0.0175, 0.18),
		Vector3(0.00238, 0.01715, 0.38), Vector3(0.00238, 0.008, 0.5),
		Vector3(0.0, 0.007, 0.62),
	]
	const SIDES := 12
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring in range(profile.size() - 1):
		var start := profile[ring]
		var end := profile[ring + 1]
		var profile_normal := Vector2(end.y - start.y, start.x - end.x).normalized()
		for side in range(SIDES):
			var a := TAU * float(side) / SIDES
			var b := TAU * float(side + 1) / SIDES
			_casing_vertex(surface, start, a, profile_normal)
			_casing_vertex(surface, start, b, profile_normal)
			_casing_vertex(surface, end, a, profile_normal)
			_casing_vertex(surface, start, b, profile_normal)
			_casing_vertex(surface, end, b, profile_normal)
			_casing_vertex(surface, end, a, profile_normal)
	surface.index()
	return surface.commit()


func _casing_vertex(surface: SurfaceTool, point: Vector3, angle: float, profile_normal: Vector2) -> void:
	var radial := Vector3(cos(angle), 0.0, sin(angle))
	surface.set_normal(radial * profile_normal.x + Vector3.UP * profile_normal.y)
	surface.set_color(Color(point.z, 0.0, 0.0))
	surface.add_vertex(radial * point.x + Vector3.UP * point.y)

