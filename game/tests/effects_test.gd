extends Node3D

const ShotEffects = preload("res://combat/shot_effects.gd")
const HitEffects = preload("res://combat/hit_effects.gd")
const Tuning = preload("res://core/tuning.gd")

@onready var effects: ShotEffects = $ShotEffects

var _failed: int


func _ready() -> void:
	_test_idle()
	_test_tracers()
	_test_impact()
	_test_casing()
	_test_pools()
	_test_muzzle()
	_test_hits()
	_test_magazine()
	print("Effects checks finished with %d failure(s)." % _failed)
	get_tree().quit(0 if _failed == 0 else 1)


func _test_idle() -> void:
	_expect(effects._headless and effects.get_child_count() == 0, "Headless effects allocate no rendering nodes")
	_expect(not effects.is_processing(), "Processing sleeps when no effects are alive")


func _test_tracers() -> void:
	effects.bullet(Vector3.ONE, Vector3.ONE)
	_expect(effects._tracers.count == 0, "Zero-distance tracer leaves the pool idle")
	effects.bullet(Vector3.ZERO, Vector3.RIGHT * 70.0)
	effects._process(0.02)
	var tracer := effects._tracers.slots[0]
	var half_length := tracer.pose.basis.x * 0.5
	_expect(tracer.pose.basis.x.is_equal_approx(Vector3.RIGHT * 2.5)
		and (tracer.pose.origin + half_length).is_equal_approx(Vector3.RIGHT * 7.0),
		"Tracer is 2.5 m long and advances at 350 m/s")
	_expect(is_equal_approx(tracer.pose.basis.y.length(), 0.015), "Tracer is 1.5 cm wide")
	effects._process(0.181)
	_expect(effects._tracers.count == 0 and not effects.is_processing(), "Tracer expires on arrival and processing sleeps")

	var origin := Vector3(7.0, 2.0, -3.0)
	var end := origin + Vector3(0.01, -0.014, 0.019)
	effects.bullet(origin, end)
	var short := effects._tracers.slots[0]
	effects._process(short.life * 0.75)
	var direction := (end - origin).normalized()
	var half_short := short.pose.basis.x * 0.5
	_expect(short.pose.basis.x.dot(direction) > 0.0
		and (short.pose.origin - half_short).is_equal_approx(origin)
		and (short.pose.origin + half_short).is_equal_approx(origin.lerp(end, 0.75)),
		"Short oblique tracer begins at its origin and stays within its segment")
	effects._process(short.life)
	_expect(effects._tracers.count == 0, "A frame crossing the short tracer endpoint retires it")
	effects.bullet(origin, end)
	effects._process(0.016)
	short = effects._tracers.slots[0]
	half_short = short.pose.basis.x * 0.5
	_expect(effects._tracers.count == 1 and (short.pose.origin + half_short).is_equal_approx(end)
		and (short.pose.origin - half_short).is_equal_approx(origin),
		"A subframe shot draws one terminal sample within its bounds")
	effects._process(0.016)
	_expect(effects._tracers.count == 0, "The terminal sample retires the following frame")


func _test_impact() -> void:
	var at := Vector3(1.0, 2.0, 3.0)
	var normal := Vector3(0.3, 0.9, 0.2).normalized()
	effects.impact(at, normal * 2.0)
	var hole := effects._holes.slots[0]
	_expect(effects._holes.count == 1 and is_equal_approx(hole.pose.basis.x.length(), 0.06)
		and (at + normal * 0.004).is_equal_approx(hole.pose.origin)
		and hole.pose.basis.z.normalized().is_equal_approx(normal),
		"Impact quad is 6 cm wide and lies flat 4 mm above the surface")
	var spark_count := effects._sparks.count
	var outwards := true
	for index in range(spark_count):
		outwards = outwards and effects._sparks.slots[index].velocity.dot(normal) > 0.0
	_expect(spark_count >= 5 and spark_count <= 7 and outwards, "Five to seven sparks fly away from the surface")
	var spark := effects._sparks.slots[0]
	var puff := effects._puffs.slots[0]
	var initial_size := puff.pose.basis.x.length()
	effects._process(0.15)
	var spark_tip := spark.pose.origin + spark.pose.basis.x * 0.5
	_expect(spark_tip.is_equal_approx(spark.origin + spark.velocity * 0.15 + Vector3.DOWN * 0.11025),
		"Sparks follow a gravity arc")
	_expect(puff.pose.basis.x.length() > initial_size, "Dust expands after impact")
	effects._process(0.11)
	_expect(effects._sparks.count == 0 and effects._puffs.count == 1, "Sparks expire first at 0.25 s")
	effects._process(0.15)
	_expect(effects._puffs.count == 0 and effects._holes.count == 1, "Dust expires at 0.4 s")
	effects._process(11.58)
	_expect(is_zero_approx(effects._holes.visual_age(hole)), "Hole holds its opacity for 12 s")
	effects._process(0.51)
	_expect(is_equal_approx(effects._holes.visual_age(hole), 0.5), "Hole fades after its hold")
	effects._process(0.51)
	_expect(effects._holes.count == 0, "Hole retires after fading")


func _test_casing() -> void:
	var at := Transform3D(Basis(Vector3.RIGHT, 0.2), Vector3(1.0, 2.0, 3.0))
	var velocity := Vector3(2.0, 1.0, -1.0)
	effects.casing(at, velocity)
	var brass := effects._casings.slots[0]
	_expect(brass.pose.is_equal_approx(at), "Casing starts at the supplied transform")
	effects._process(0.5)
	_expect(brass.pose.origin.is_equal_approx(at.origin + velocity * 0.5 + Vector3.DOWN * 1.225)
		and not brass.pose.basis.is_equal_approx(at.basis), "Casing tumbles and falls under gravity")
	effects._process(0.3)
	_expect(effects._casings.count == 0 and effects.get_child_count() == 0, "Casing disappears at 0.8 s with no physics body")


func _test_pools() -> void:
	for index in range(65):
		var at := Vector3(index, 0.0, 0.0)
		effects.bullet(at, at + Vector3.FORWARD * 70.0)
		effects.impact(at, Vector3.UP)
		effects.casing(Transform3D(Basis.IDENTITY, at), Vector3.UP)
	_expect(_pool_bounds(effects._tracers, 12) and _pool_bounds(effects._casings, 12)
		and _pool_bounds(effects._puffs, 12), "Tracers, casings and dust each cap at 12")
	_expect(_pool_bounds(effects._holes, 64) and _pool_bounds(effects._sparks, 64), "Holes and sparks each cap at 64")
	_expect(_oldest_x(effects._tracers) == 53.0 and _oldest_x(effects._puffs) == 53.0
		and _oldest_x(effects._casings) == 53.0, "Twelve-slot pools replace the oldest")
	var oldest_hole := effects._holes.slots[0]
	for index in range(1, effects._holes.count):
		if effects._holes.slots[index].order < oldest_hole.order:
			oldest_hole = effects._holes.slots[index]
	_expect(oldest_hole.pose.origin.x == 1.0 and _oldest_x(effects._sparks) > 50.0,
		"Sixty-four-slot pools replace the oldest")
	effects.clear()
	_expect(effects._tracers.count == 0 and effects._holes.count == 0 and effects._sparks.count == 0
		and effects._puffs.count == 0 and effects._casings.count == 0 and not effects.is_processing(),
		"Clear drains every pool and stops processing")
	effects.impact(Vector3.ZERO, Vector3.UP)
	_expect(effects._holes.count == 1 and effects.is_processing(), "An effect wakes the pools after clear")
	effects.clear()

	effects.bullet(Vector3.ZERO, Vector3.RIGHT * 3.5)
	effects.bullet(Vector3.UP, Vector3.UP + Vector3.RIGHT * 35.0)
	effects._process(0.005)
	effects._process(0.015)
	_expect(effects._tracers.count == 1 and effects._tracers.slots[0].origin == Vector3.UP
		and is_equal_approx(effects._tracers.slots[0].age, 0.02), "Compaction advances a moved survivor exactly once")
	effects.clear()


func _pool_bounds(pool: ShotEffects.Pool, capacity: int) -> bool:
	return pool.count == capacity and pool.slots.size() == capacity


func _test_muzzle() -> void:
	effects._rng.seed = 77
	var shapes := 0
	for _shot in 18:
		effects.fire_muzzle(Transform3D.IDENTITY, 0.9)
		var flash := effects._flashes.slots[effects._flashes.count - 1]
		shapes |= 1 << roundi(flash.variant * (ShotEffects.FLASH_SHAPES - 1))
		effects._process(Tuning.FIRE_INTERVAL)
	_expect(shapes == (1 << ShotEffects.FLASH_SHAPES) - 1 and effects._flashes.count == 0,
		"World flash samples three silhouettes and clears before the next shot")
	_expect(effects._exhaust.count >= 5 and effects._exhaust.count <= 9, "Smoke builds into a bounded trail during a burst")
	var puff := effects._exhaust.slots[effects._exhaust.count - 1]
	var previous := puff.pose.origin
	effects._process(0.1)
	_expect(puff.pose.origin.y > previous.y and puff.pose.origin.z < previous.z, "Smoke drifts up and away from the muzzle")
	effects._process(1.0)
	_expect(effects.live_count() == 0 and not effects.is_processing(), "Smoke retires and leaves the pool asleep")
	effects.fire_muzzle(Transform3D.IDENTITY, 0.0, false)
	effects.surface_blast(Vector3.ZERO, Vector3.BACK)
	_expect(effects._flashes.count == 0 and effects._exhaust.count == 3
		and effects._exhaust.slots[1].velocity.x * effects._exhaust.slots[2].velocity.x < 0.0,
		"Local fire skips the world flash and surface dust fans out in both directions")
	effects.clear()


func _test_hits() -> void:
	var hits := HitEffects.new()
	add_child(hits)
	hits.hit(Vector3.ZERO, Vector3.FORWARD, false, false)
	_expect(hits._sparks.count == 8 and hits._fragments.count == 4 and hits._arcs.count == 0,
		"Body hit retains its warm sparks and armour fragments")
	hits.clear()
	hits.hit(Vector3.ZERO, Vector3.FORWARD, true, false)
	var head_count := hits.live_count()
	_expect(hits._arcs.count == 1 and hits._smoke.count == 1 and hits._sparks.slots[0].variant == 1.0
		and hits._fragments.slots[0].pose.basis.z.length() < hits._fragments.slots[0].pose.basis.y.length() * 0.2,
		"Headshot adds blue sparks, flat visor shards, a short arc and a helmet puff")
	hits._process(0.075)
	_expect(hits._arcs.count == 0 and hits._smoke.count == 1, "The visor arc clears in under 0.1 s")
	hits.clear()
	hits.hit(Vector3.ZERO, Vector3.FORWARD, true, true)
	_expect(hits.live_count() > head_count and hits._arcs.slots[0].pose.basis.x.length() > 0.36,
		"A killing headshot enlarges the visor burst")
	hits._process(0.4)
	_expect(hits.live_count() == 0 and not hits.is_processing(), "Headshot effects drain from the shared pools")
	hits.queue_free()


func _test_magazine() -> void:
	var hits := HitEffects.new()
	add_child(hits)
	for scenario: String in ["wall", "distant", "visor"]:
		effects.clear()
		hits.clear()
		effects._rng.seed = 73
		hits._rng.seed = 73
		var peak := 0
		for shot in Tuning.MAGAZINE_SIZE:
			effects.fire_muzzle(Transform3D.IDENTITY, clampf(shot * 0.07, 0.0, 1.0))
			effects.casing(Transform3D.IDENTITY, Vector3(2.0, 0.8, 0.5))
			if scenario == "wall":
				effects.surface_blast(Vector3.FORWARD, Vector3.BACK)
				effects.impact(Vector3.FORWARD, Vector3.BACK)
			else:
				effects.bullet(Vector3.ZERO, Vector3.FORWARD * Tuning.SHOT_RANGE)
				if scenario == "visor":
					hits.hit(Vector3.FORWARD * Tuning.SHOT_RANGE, Vector3.FORWARD, true, shot == Tuning.MAGAZINE_SIZE - 1)
			peak = maxi(peak, effects.live_count() + hits.live_count())
			for _frame in 6:
				effects._process(Tuning.FIRE_INTERVAL / 6.0)
				hits._process(Tuning.FIRE_INTERVAL / 6.0)
		print("Full magazine (%s): peak %d live effect instances" % [scenario, peak])
		_expect(peak <= 100, "Full magazine stays within the effect budget (%s)" % scenario)
	hits.queue_free()


func _oldest_x(pool: ShotEffects.Pool) -> float:
	var oldest := pool.slots[0]
	for index in range(1, pool.count):
		if pool.slots[index].order < oldest.order:
			oldest = pool.slots[index]
	return oldest.origin.x


func _expect(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failed += 1
		print("FAIL ", label)

