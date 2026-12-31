extends RefCounted
## Dresses the arena as an industrial ruin. Visual only: collision, sizes and rules stay arena.gd's.

const Layout := preload("res://arena/maps/ruin_layout.gd")
const City = preload("res://arena/looks/ruin/facade/city.gd")
const Arms = preload("res://player/climber_arms/arm_solver.gd")
const Walls = preload("res://arena/looks/ruin/walls.gd")
const Lamps = preload("res://arena/looks/ruin/lamps.gd")
const WaterReflection = preload("res://arena/looks/ruin/water_reflection.gd")
const RuinTuning = preload("res://arena/looks/ruin/ruin_tuning.gd")

const LAYERS_COLOR := preload("layers_color.jpg")
const LAYERS_NORMAL := preload("layers_normal.jpg")
const LAYERS_ARM := preload("layers_arm.jpg")
const NOISE := preload("noise.png")
const CLOUD := preload("cloud.png")
const SURFACE := preload("surface.gdshader")
const STREET := preload("street.gdshader")
const CLOTH := preload("cloth.gdshader")
const SKYLINE := preload("skyline.gdshader")
const OVERCAST := preload("overcast.gdshader")
const FENCE := preload("mesh_fence.gdshader")
const SIDES: Array[Vector3] = [Vector3.BACK, Vector3.RIGHT, Vector3.FORWARD, Vector3.LEFT]


func apply(arena: Node3D) -> void:
	if arena.has_node("RuinLook"):
		return
	var detail := Node3D.new()
	detail.name = "RuinLook"
	arena.add_child(detail)
	_lighting(arena)
	var fog := preload("res://arena/looks/ruin/ruin_fog.gd").apply(arena, detail)

	var props := _surface()
	var small := _surface()
	small.set_shader_parameter(&"small_piece", true)
	var road := _street(false)
	var builder := Walls.new()

	var city := City.new()
	city.name = "City"
	detail.add_child(city)
	city.build()
	for visual: MeshInstance3D in city.find_children("*", "MeshInstance3D", true, false):
		if not visual.has_meta("trim") and visual.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			visual.layers |= WaterReflection.MIRROR_LAYER

	for child in arena.get_node("Level").get_children():
		if child.is_in_group("building"):
			var body := child as StaticBody3D
			var cell: Vector2i = body.get_meta("cell")
			if City.plot(cell)[0] != "":
				var openings := City.openings(cell)
				for side: Array in openings:
					side[0] -= Vector3.UP * body.position.y
					for i in (side[2] as Array[Rect2]).size():
						side[2][i] = (side[2][i] as Rect2).grow(Arms.OPENING_MARGIN)
				body.set_meta(Arms.OPENINGS, openings)
				body.set_meta(Arms.SKIN, City.skin(cell))
			_body_mesh(body).hide()
			(body.get_node("Roof") as MeshInstance3D).hide()
		elif child.is_in_group("cover") or child.is_in_group("structure") or child.is_in_group("perch"):
			_body_mesh(child as StaticBody3D).hide()
		elif child.is_in_group("ground"):
			var ground := _body_mesh(child as StaticBody3D)
			ground.material_override = road
			ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif child.is_in_group("boundary"):
			_body_mesh(child as StaticBody3D).hide()
		elif child.is_in_group("spawn_marker"):
			(child as MeshInstance3D).hide()

	_perimeter(detail, props, builder)
	_cables(detail, arena)
	builder.heavy.attach(detail, "Ledges", props, true).layers |= WaterReflection.MIRROR_LAYER
	builder.fine.attach(detail, "Fittings", small, false)
	builder.rocks.attach(detail, "Debris", small, false)
	var lamps := Lamps.new()
	lamps.name = "Lamps"
	detail.add_child(lamps)
	lamps.build(small)
	for visual in lamps.get_children():
		if visual is MeshInstance3D:
			visual.layers |= WaterReflection.MIRROR_LAYER

	var reflection := WaterReflection.new()
	reflection.name = "WaterReflection"
	detail.add_child(reflection)
	reflection.setup(road)

	var tuning := RuinTuning.new()
	tuning.name = "Tuning"
	var reliefs: Array[ShaderMaterial] = [props, small]
	reliefs.append_array(city.reliefs())
	tuning.setup(reliefs, fog, lamps)
	detail.add_child(tuning)


func _instance(parent: Node3D, label: String, mesh: Mesh, material: Material, big: bool) -> void:
	var node := MeshInstance3D.new()
	node.name = label
	node.mesh = mesh
	node.material_override = material
	if big:
		node.layers |= WaterReflection.MIRROR_LAYER
	parent.add_child(node)


# Slack lines strung across the streets just below the lower roof.
func _cables(detail: Node3D, arena: Node3D) -> void:
	var surf := Walls.Surf.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5113
	for r in range(1, 6):
		for c in range(1, 6):
			for step: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
				if c + step.x > 5 or r + step.y > 5 or rng.randf() > 0.3:
					continue
				var cell := Vector2i(c, r)
				var next_cell := cell + step
				if City.plot(cell)[0] == "" or City.plot(next_cell)[0] == "":
					continue
				var low: float = minf(arena.building_height(c, r), arena.building_height(c + step.x, r + step.y))
				var axis := Vector3(step.x, 0.0, step.y)
				var across := Vector3(step.y, 0.0, step.x)
				var from: Vector3 = arena.cell_center(c, r) + axis * 4.02 + across * rng.randf_range(-3.0, 3.0)
				var to := from + axis * 3.96 + across * rng.randf_range(-1.5, 1.5)
				from.y = low - rng.randf_range(0.15, 0.5)
				to.y = low - rng.randf_range(0.15, 0.7)
				var sag := rng.randf_range(0.2, 0.55)
				var seed_value := rng.randf()
				var last := from
				for i in range(1, 11):
					var f := i / 10.0
					var next := from.lerp(to, f) - Vector3.UP * sag * 4.0 * f * (1.0 - f)
					_strand(surf, last, next, sin(PI * (i - 1) / 10.0), sin(PI * f), seed_value)
					last = next
	_instance(detail, "Cables", surf.mesh(), _shader(CLOTH, {}), false)


func _strand(surf: Walls.Surf, a: Vector3, b: Vector3, wa: float, wb: float, seed_value: float) -> void:
	var along := (b - a).normalized()
	var side := along.cross(Vector3.UP).normalized() * 0.014
	var up := side.cross(along).normalized() * 0.014
	for offset: Vector3 in [side, up]:
		var corners := [[a - offset, wa], [b - offset, wb], [b + offset, wb], [a + offset, wa]]
		for k: int in [0, 1, 2, 0, 2, 3]:
			surf.vertex(corners[k][0], offset.normalized(), Color(corners[k][1], 0, 0), Vector2(0.0, seed_value))


func _perimeter(detail: Node3D, props: Material, builder: Walls) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 70423
	var fence := QuadMesh.new()
	fence.size = Vector2(60.9, 2.03)
	var wire := _shader(FENCE, {})
	var noise := FastNoiseLite.new()
	noise.seed = 17
	noise.frequency = 0.35
	noise.fractal_octaves = 4
	var banks := Walls.Surf.new()
	for side in SIDES:
		var right := Vector3.UP.cross(side)
		var face := Basis(right, Vector3.UP, side)
		# Panels with piers and a coping, inner face on the play boundary.
		for i in 15:
			var u := -28.4 + i * 4.06
			builder.box(builder.heavy, face, side * 30.24 + right * u + Vector3.UP * 1.4, Vector3(4.04, 2.82, 0.46),
				Walls.paint(Walls.CONCRETE, 0, rng.randf_range(0.82, 1.0)))
			builder.box(builder.heavy, face, side * 30.18 + right * (u + 2.03) + Vector3.UP * 1.5, Vector3(0.44, 3.0, 0.6),
				Walls.paint(Walls.CONCRETE, 0, 0.9))
			if rng.randf() > 0.15:
				builder.box(builder.heavy, face.rotated(side, rng.randf_range(-0.012, 0.012)),
					side * 30.2 + right * u + Vector3.UP * 2.88, Vector3(3.9, 0.17, 0.58), Walls.paint(Walls.CONCRETE))
			builder.box(builder.fine, face, side * 30.0 + right * u + Vector3.UP * 1.16, Vector3(4.0, 0.2, 0.02),
				Walls.paint(Walls.PAINT, 6, 0.85))
		var wall := MeshInstance3D.new()
		wall.mesh = fence
		wall.material_override = wire
		wall.transform = Transform3D(face, side * 30.27 + Vector3.UP * 3.80)
		wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		detail.add_child(wall)
		_bank(banks, side, noise)
		for i in 70:
			var u := rng.randf_range(-29.5, 29.5)
			var t := rng.randf()
			var size := rng.randf_range(0.07, 0.34) * (1.0 - t * 0.5)
			builder.rock(side * (29.95 - t * t * 1.2) + right * u + Vector3.UP * ((1.0 - t) * 0.25 + size * 0.1), size,
				Walls.paint(Walls.RUBBLE if i % 5 else Walls.RED, 0, rng.randf_range(0.7, 1.0)))
	_instance(detail, "RubbleBanks", banks.mesh(), props, false)

	var skyline := Walls.Batch.new(BoxMesh.new())
	var prism := PrismMesh.new()
	prism.left_to_right = 0.31
	var gables := Walls.Batch.new(prism)
	var pipe := CylinderMesh.new()
	pipe.height = 1.0
	pipe.top_radius = 0.42
	pipe.bottom_radius = 0.55
	pipe.radial_segments = 10
	pipe.rings = 0
	var stacks := Walls.Batch.new(pipe)
	for side in SIDES:
		var right := Vector3.UP.cross(side)
		var direction := Basis(right, Vector3.UP, side)
		for i in range(14):
			var y := rng.randf_range(3.8, 11.0)
			var width := rng.randf_range(5.1, 14.0)
			var depth := rng.randf_range(6.5, 12.1)
			var lot := right * ((i - 6) * 9.4 + rng.randf_range(-3.2, 3.2))
			lot += side * rng.randf_range(43.0, 68.0)
			skyline.add(Transform3D(direction.scaled_local(Vector3(width, y, depth)),
				lot + Vector3.UP * (y * 0.5 - 0.48)), Color.WHITE)
			# Parapet and roof clutter break the box outline.
			for j in 4:
				var bit := Vector3(rng.randf_range(0.4, 2.6), rng.randf_range(0.25, 1.3), 0.4)
				skyline.add(Transform3D(direction.scaled_local(bit), lot + right * rng.randf_range(-0.45, 0.45) * width
					+ side * -depth * 0.47 + Vector3.UP * (y - 0.5 + bit.y * 0.5)), Color.WHITE)
			if i % 4 == 1:
				var cap := rng.randf_range(1.3, 3.0)
				gables.add(Transform3D(direction.scaled_local(Vector3(width, cap, depth)),
					lot + Vector3.UP * (y + cap * 0.5 - 0.52)), Color.WHITE)
			else:
				var annex := Vector3(width * 0.46, y * rng.randf_range(0.69, 1.43), depth * 0.56)
				skyline.add(Transform3D(direction.scaled_local(annex),
					lot + right * (width * 0.47) + Vector3.UP * (annex.y * 0.5 - 0.46) - side * (depth * 0.39)), Color.WHITE)
			if i % 4 == 0 or i % 7 == 0:
				var stack_y := rng.randf_range(10.0, 23.0)
				var stack_at := lot + right * (width * 0.42) - side * (depth * 0.58)
				stacks.add(Transform3D(Basis.IDENTITY.scaled(Vector3(1.25, stack_y, 1.25)),
					stack_at + Vector3.UP * (stack_y * 0.5 - 0.47)), Color.WHITE)
				stacks.add(Transform3D(Basis.IDENTITY.scaled(Vector3(1.53, 0.30, 1.53)),
					stack_at + Vector3.UP * (stack_y - 0.51)), Color.WHITE)
	var distant := _shader(SKYLINE, {&"noise_tex": NOISE})
	skyline.attach(detail, "IndustrialSkyline", distant, false).layers |= WaterReflection.MIRROR_LAYER
	gables.attach(detail, "FactoryGables", distant, false).layers |= WaterReflection.MIRROR_LAYER
	stacks.attach(detail, "Smokestacks", distant, false).layers |= WaterReflection.MIRROR_LAYER

	var apron := BoxMesh.new()
	apron.size = Vector3(160.0, 0.4, 160.0)
	var yard := MeshInstance3D.new()
	yard.mesh = apron
	yard.material_override = _street(true)
	yard.position = Vector3(0, -0.27, 0)
	yard.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	detail.add_child(yard)


# An eroded heap of rubble slumped against one side of the perimeter wall.
func _bank(surf: Walls.Surf, side: Vector3, noise: FastNoiseLite) -> void:
	var right := Vector3.UP.cross(side)
	var color := Walls.paint(Walls.RUBBLE, 0, 0.9)
	var rows := 5
	var point := func(i: int, j: int) -> Vector3:
		var u := minf(-29.6 + i * 0.4, 29.6)
		var t := j / float(rows)
		var key := u + side.x * 100.0 + side.z * 300.0
		var tall := maxf(0.04, 0.34 + noise.get_noise_2d(key, 0.0) * 0.75)
		var wide := 0.75 + noise.get_noise_2d(key, 40.0) * 0.9
		var y := tall * pow(1.0 - t, 1.5) + noise.get_noise_2d(key * 4.0, t * 9.0) * 0.11 * (1.0 - t)
		return side * (30.02 - t * maxf(0.2, wide)) + right * u + Vector3.UP * (y - 0.015 * t)
	for i in 148:
		for j in rows:
			var a: Vector3 = point.call(i, j + 1)
			var b: Vector3 = point.call(i + 1, j + 1)
			var c: Vector3 = point.call(i + 1, j)
			var d: Vector3 = point.call(i, j)
			var normal := (b - a).cross(d - a).normalized()
			if normal.y < 0.0:
				normal = -normal
			surf.quad(a, b, c, d, normal, color)


func _body_mesh(body: StaticBody3D) -> MeshInstance3D:
	for child in body.get_children():
		if child is MeshInstance3D:
			return child
	return null


func _surface() -> ShaderMaterial:
	return _shader(SURFACE, {&"layers_color": LAYERS_COLOR, &"layers_normal": LAYERS_NORMAL,
		&"layers_arm": LAYERS_ARM, &"noise_tex": NOISE})


func _street(outskirts: bool) -> ShaderMaterial:
	return _shader(STREET, {&"layers_color": LAYERS_COLOR, &"layers_normal": LAYERS_NORMAL,
		&"layers_arm": LAYERS_ARM, &"noise_tex": NOISE, &"outskirts": outskirts})


func _shader(base: Shader, parameters: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = base
	for key: StringName in parameters:
		material.set_shader_parameter(key, parameters[key])
	return material


func _lighting(arena: Node3D) -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = _shader(OVERCAST, {&"cloud": CLOUD})
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.80, 0.81, 0.82)
	environment.ambient_light_energy = 0.85
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = Color(0.36, 0.365, 0.374)
	environment.fog_density = 0.84
	environment.fog_depth_begin = 21.0
	environment.fog_depth_end = 112.0
	environment.fog_depth_curve = 1.59
	environment.fog_sky_affect = 0.0
	(arena.get_node("WorldEnvironment") as WorldEnvironment).environment = environment
	var sun := arena.get_node("Sun") as DirectionalLight3D
	sun.rotation_degrees = Vector3(-13.5, -72.0, 0.0)
	sun.light_color = Color(1.0, 0.79, 0.60)
	sun.light_energy = 1.07
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.94
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 52.0
