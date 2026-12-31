extends Node3D
## The paid-out cable of one arm: a braided tube whose pattern is measured in metres, steel couplers
## at a fixed pitch that travel with the claw, and the flash when it breaks. World space; no allocations.

const CABLE := preload("res://player/climber_arms/arm_cable.gdshader")
const SOLID := preload("res://player/climber_arms/arm.gdshader")
const RADIUS := 0.072
const COUPLER_RADIUS := 0.105
const COUPLER_LENGTH := 0.09
const PITCH := 1.1 # metres between couplers
const FIRST := 0.32 # from the claw to the first one
const COUPLERS := 34 # enough for 35 m and more
const FLASH := 0.2

static var _tube: ArrayMesh
static var _coupler: ArrayMesh
static var _spark: QuadMesh

var cable := MeshInstance3D.new()
var couplers := MultiMeshInstance3D.new()
var spark := MeshInstance3D.new()
var start := Vector3.ZERO
var end := Vector3.ZERO
var droop := 0.0
var places: Array[Transform3D] = [] # of the couplers; headless keeps none in the multimesh
var _cable_look := ShaderMaterial.new()
var _coupler_look := ShaderMaterial.new()
var _spark_look := StandardMaterial3D.new()


func _init() -> void:
	places.resize(COUPLERS)
	if _tube == null:
		_tube = _cylinder(8, 32, false)
		_coupler = _cylinder(8, 3, true)
		_spark = QuadMesh.new()
	_cable_look.shader = CABLE
	_cable_look.set_shader_parameter(&"radius", RADIUS)
	cable.mesh = _tube
	cable.material_override = _cable_look
	_coupler_look.shader = SOLID
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.mesh = _coupler
	many.instance_count = COUPLERS
	many.visible_instance_count = 0
	couplers.multimesh = many
	couplers.material_override = _coupler_look
	_spark_look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_spark_look.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_spark_look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_spark_look.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_spark_look.billboard_keep_scale = true
	var burst := GradientTexture2D.new()
	burst.gradient = Gradient.new()
	burst.gradient.set_color(0, Color(1.0, 0.95, 0.75, 1.0))
	burst.gradient.set_color(1, Color(1.0, 0.45, 0.1, 0.0))
	burst.fill = GradientTexture2D.FILL_RADIAL
	burst.fill_from = Vector2(0.5, 0.5)
	burst.fill_to = Vector2(1.0, 0.5)
	_spark_look.albedo_texture = burst
	spark.mesh = _spark
	spark.material_override = _spark_look
	spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for node: GeometryInstance3D in [cable, couplers, spark]:
		node.visible = false
		add_child(node)


func paint(colours: Dictionary) -> void:
	for label: String in colours:
		_cable_look.set_shader_parameter(label, colours[label])
		_coupler_look.set_shader_parameter(label, colours[label])


func set_shadow(mode: GeometryInstance3D.ShadowCastingSetting) -> void:
	cable.cast_shadow = mode
	couplers.cast_shadow = mode
	# The unseen set for the owner's shadow must not flash in the eyes either.
	spark.layers = 0 if mode == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY else 1


## The eye-side cut of the owner's own arms.
func set_near_cut(cut: float) -> void:
	_cable_look.set_shader_parameter(&"near_cut", cut)
	_coupler_look.set_shader_parameter(&"near_cut", cut)


func stow() -> void:
	cable.visible = false
	couplers.visible = false
	couplers.multimesh.visible_instance_count = 0


## From the mouth of the housing to the back of the claw, the middle hanging `sag` metres.
func draw(from: Vector3, to: Vector3, sag: float) -> void:
	start = from
	end = to
	droop = sag
	var line := to - from
	var length := line.length()
	if length < 0.02:
		stow()
		return
	cable.visible = true
	_cable_look.set_shader_parameter(&"start", from)
	_cable_look.set_shader_parameter(&"end", to)
	_cable_look.set_shader_parameter(&"sag", sag)
	var box := AABB(from, Vector3.ZERO).expand(to).grow(0.2 + sag)
	cable.custom_aabb = box
	var way := line / length
	var side := way.cross(Vector3.UP if absf(way.y) < 0.95 else Vector3.RIGHT).normalized()
	var count := 0
	var back := FIRST
	while back < length - COUPLER_LENGTH and count < COUPLERS:
		var t := 1.0 - back / length
		var at := from + line * t + Vector3.DOWN * (sag * 4.0 * t * (1.0 - t))
		places[count] = Transform3D(Basis(side, way, side.cross(way)).scaled_local(Vector3(COUPLER_RADIUS, COUPLER_LENGTH, COUPLER_RADIUS)), at)
		couplers.multimesh.set_instance_transform(count, places[count])
		count += 1
		back += PITCH
	couplers.multimesh.visible_instance_count = count
	couplers.visible = count > 0
	couplers.custom_aabb = box


func flash(at: Vector3, age: float) -> void:
	spark.visible = age < FLASH
	if not spark.visible:
		return
	var k := age / FLASH
	var size := 0.5 + 1.1 * sqrt(k)
	spark.transform = Transform3D(Basis.from_scale(Vector3(size, size * (0.35 if fmod(age, 0.07) < 0.035 else 1.0), size)), at)
	_spark_look.albedo_color = Color(1.0, 1.0, 1.0, 1.0 - k * k)


# Radius 1 round +Y. The cable runs y 0..1; a coupler is centred, one unit long, with capped ends
# and a glow band. COLOR is the arm shaders' zone code.
static func _cylinder(sides: int, rings: int, capped: bool) -> ArrayMesh:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var indices := PackedInt32Array()
	var levels: Array = []
	if capped:
		# y, radius, finish code, glow
		levels = [[-0.5, 0.82, 0.4, 0.0], [-0.14, 1.0, 0.4, 0.0], [-0.14, 1.0, 0.0, 1.0], [0.14, 1.0, 0.0, 1.0],
			[0.14, 1.0, 0.4, 0.0], [0.5, 0.82, 0.4, 0.0]]
	else:
		for i in rings + 1:
			levels.append([float(i) / rings, 1.0, 0.2, 0.0])
	for level: Array in levels:
		for s in sides + 1:
			var a := TAU * s / sides
			var out := Vector3(cos(a), 0.0, sin(a))
			points.append(out * float(level[1]) + Vector3.UP * float(level[0]))
			normals.append(out)
			colours.append(Color(level[3], level[2], 0.0))
	for i in levels.size() - 1:
		for s in sides:
			var a := i * (sides + 1) + s
			var b := a + sides + 1
			indices.append_array([a, a + 1, b, a + 1, b + 1, b])
	if capped:
		for end_level: int in [0, levels.size() - 1]:
			var up := -1.0 if end_level == 0 else 1.0
			var base := points.size()
			points.append(Vector3(0.0, levels[end_level][0], 0.0))
			normals.append(Vector3(0.0, up, 0.0))
			colours.append(Color(0.0, 0.2, 0.0))
			for s in sides + 1:
				points.append(points[end_level * (sides + 1) + s])
				normals.append(Vector3(0.0, up, 0.0))
				colours.append(Color(0.0, 0.2, 0.0))
			for s in sides:
				var a := base + 1 + s
				if up > 0.0:
					indices.append_array([base, a + 1, a])
				else:
					indices.append_array([base, a, a + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_INDEX] = indices
	var made := ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return made
