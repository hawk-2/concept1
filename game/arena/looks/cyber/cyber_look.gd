extends RefCounted
## Lightweight dusk city. The visible boxes are the layout's colliders, with
## baked contact shade on the ground and one flat shader.
## `style` picks the look: "dusk", "concrete", "industry" or "grid" (styles.gd).

const Layout := preload("res://arena/maps/cyber_layout.gd")
const Plates := preload("plates.gd")
const Styles := preload("styles.gd")
const CONTACT_SIZE := 256
const CONTACT_SPAN := Layout.BOUND * 2.0 + 4.0
const DIRECTIONS: Array[Vector3] = [Vector3.BACK, Vector3.FORWARD, Vector3.RIGHT, Vector3.LEFT]

## Set before apply(); this line is the game's choice.
static var style := "dusk"

## A look that always wears one style sets this; "" follows `style`.
var own_style := ""
var _set: Dictionary
var _layout: Script = Layout


func apply(arena: Node3D) -> void:
	if arena.has_node("CyberLook"):
		return
	var chosen := own_style if own_style else style
	assert(Styles.SETS.has(chosen), "unknown city style " + chosen)
	_set = Styles.SETS[chosen]
	_layout = arena.layout
	var city := Node3D.new()
	city.name = "CyberLook"
	arena.add_child(city)
	_lighting(arena)
	var metal := ShaderMaterial.new()
	metal.shader = _set.walls
	var paving := ShaderMaterial.new()
	paving.shader = _set.ground
	for label: String in _set.ground_set:
		paving.set_shader_parameter(label, _set.ground_set[label])
	paving.set_shader_parameter(&"contacts", _contacts(arena))
	paving.set_shader_parameter(&"span", CONTACT_SPAN)

	for body: Node in arena.get_node("Level").get_children():
		for visual: MeshInstance3D in body.find_children("*", "MeshInstance3D", false, false):
			if body.is_in_group("ground"):
				visual.material_override = paving
				visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			else:
				visual.hide()
		if body.is_in_group("spawn_marker"):
			body.hide()

	for r in range(1, _layout.ROW_NAMES.size() + 1):
		for c in range(1, _layout.COLUMNS + 1):
			var cell := Vector2i(c, r)
			var mesh := _plates().build(cell)
			if mesh != null:
				var district := _instance(city, mesh, metal, _layout.cell_center(cell))
				district.name = "District%s%d" % [_layout.ROW_NAMES[r - 1], c]

	var perches := _instance(city, _plates().build_boxes(_layout.perch_parts()), metal, Vector3.ZERO)
	perches.name = "Perches"

	var apron := PlaneMesh.new()
	apron.size = Vector2.ONE * (CONTACT_SPAN + 140.0)
	_instance(city, apron, paving, Vector3.DOWN * 0.12)
	_perimeter(city)
	_skyline(city)


func _lighting(arena: Node3D) -> void:
	var environment := Environment.new()
	var sky := Sky.new()
	var gradient := ShaderMaterial.new()
	gradient.shader = _set.sky
	for label: String in _set.sky_set:
		gradient.set_shader_parameter(label, _set.sky_set[label])
	sky.sky_material = gradient
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = _set.ambient
	environment.ambient_light_energy = _set.ambient_energy
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = _set.fog
	environment.fog_density = _set.fog_density
	environment.fog_depth_begin = _set.fog_begin
	environment.fog_depth_end = _set.fog_end
	environment.fog_depth_curve = _set.fog_curve
	environment.fog_sky_affect = 0.0
	(arena.get_node("WorldEnvironment") as WorldEnvironment).environment = environment

	# One light for the rigs. The city plates, seams and street contacts are baked.
	var sun := arena.get_node("Sun") as DirectionalLight3D
	sun.rotation_degrees = _set.sun_turn
	sun.light_color = _set.sun
	sun.light_energy = _set.sun_energy
	sun.shadow_enabled = false


func _contacts(arena: Node3D) -> ImageTexture:
	var map := Image.create(CONTACT_SIZE, CONTACT_SIZE, false, Image.FORMAT_L8)
	map.fill(Color.WHITE)
	var density := CONTACT_SIZE / CONTACT_SPAN
	var center := Vector2.ONE * CONTACT_SPAN * 0.5
	var shade: Array = _set.shade
	for body: Node in arena.get_node("Level").get_children():
		if not (body.is_in_group("building") or body.is_in_group("structure") or body.is_in_group("perch")):
			continue
		var shape_node := body.get_child(0) as CollisionShape3D
		var half := (shape_node.shape as BoxShape3D).size * 0.5
		var frame: Transform3D = (body as Node3D).transform * shape_node.transform
		var world_span := frame * AABB(-half, half * 2.0)
		# A raised deck shades the ground straight under it, if the look asks for it.
		var raised := world_span.position.y > 0.08
		if raised and shade[3] >= 1.0:
			continue
		# Shade follows the footprint as it is turned, not its square bounds.
		var into := frame.affine_inverse()
		var box := Rect2(Vector2(world_span.position.x, world_span.position.z), Vector2(world_span.size.x, world_span.size.z))
		var near_box := box.grow(shade[1] + 0.15)
		var a := Vector2i(((near_box.position + center) * density).floor()).max(Vector2i.ZERO)
		var b := Vector2i(((near_box.end + center) * density).ceil()).min(Vector2i.ONE * CONTACT_SIZE)
		for y in range(a.y, b.y):
			for x in range(a.x, b.x):
				var p := (Vector2(x, y) + Vector2.ONE * 0.5) / density - center
				var local := into * Vector3(p.x, frame.origin.y, p.y)
				var outside := Vector2(absf(local.x) - half.x, absf(local.z) - half.z)
				var away := outside.max(Vector2.ZERO).length()
				var shadow := lerpf(shade[2], 1.0, smoothstep(shade[0], shade[1], away))
				if raised:
					shadow = shade[3] if away <= 0.0 else 1.0
				var value := minf(map.get_pixel(x, y).r, shadow)
				map.set_pixel(x, y, Color(value, value, value))
	return ImageTexture.create_from_image(map)


func _plates() -> Plates:
	var plates := Plates.new()
	plates.layout = _layout
	if not _set.inks.is_empty():
		plates.inks = _set.inks
	return plates


func _perimeter(city: Node3D) -> void:
	var frame := SurfaceTool.new()
	var beacons := SurfaceTool.new()
	var unit := BoxMesh.new()
	frame.begin(Mesh.PRIMITIVE_TRIANGLES)
	beacons.begin(Mesh.PRIMITIVE_TRIANGLES)
	var length := Layout.BOUND * 2.0 + 1.0
	for direction in DIRECTIONS:
		var axis := Vector3.UP.cross(direction)
		var basis := Basis(axis, Vector3.UP, direction)
		_append(frame, unit, basis, direction * (Layout.BOUND + 0.54) + Vector3.UP * 0.55, Vector3(length, 1.1, 1.06))
		for i in range(-4, 5):
			var at := direction * (Layout.BOUND - 0.02) + axis * i * 11.0
			_append(beacons, unit, basis, at + Vector3.UP * 0.8, Vector3(0.6, 0.1, 0.04))
	var trim := StandardMaterial3D.new()
	trim.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	trim.albedo_color = _set.trim
	_instance(city, frame.commit(), trim, Vector3.ZERO)
	var strip := StandardMaterial3D.new()
	strip.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	strip.albedo_color = _set.beacon
	_instance(city, beacons.commit(), strip, Vector3.ZERO)


func _skyline(city: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 21541
	var unit := BoxMesh.new()
	var hulls := SurfaceTool.new()
	hulls.begin(Mesh.PRIMITIVE_TRIANGLES)
	for direction in DIRECTIONS:
		var axis := Vector3.UP.cross(direction)
		var basis := Basis(axis, Vector3.UP, direction)
		for i in 9:
			var x := (i - 4) * 18.0 + rng.randf_range(-4.0, 4.0)
			var at := direction * (Layout.BOUND + rng.randf_range(18.0, 36.0)) + axis * x
			var height := rng.randf_range(8.0, 30.0)
			var size := Vector3(rng.randf_range(7.0, 14.0), height, rng.randf_range(6.0, 11.0))
			_append(hulls, unit, basis, at + Vector3.UP * (height * 0.5), size)
	var distant := StandardMaterial3D.new()
	distant.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	distant.albedo_color = _set.skyline
	_instance(city, hulls.commit(), distant, Vector3.ZERO)


func _append(surface: SurfaceTool, source: Mesh, basis: Basis, at: Vector3, size: Vector3) -> void:
	surface.append_from(source, 0, Transform3D(basis.scaled_local(size), at))


func _instance(parent: Node3D, mesh: Mesh, material: Material, at: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = at
	parent.add_child(node)
	return node
