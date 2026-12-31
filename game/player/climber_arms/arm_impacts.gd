extends Node3D
## Dust, chips and a scar where a claw strikes. Two pools, moved by their shaders: a burst costs a few
## instance writes, and a frame one uniform while anything is still in the air.

const BURSTS := 8
const CHIPS := 9 # per burst, after the dust puffs
const PUFFS := 3
const SCARS := 24
const LIFE := 0.55

const FLY := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float now;
varying float fade;
varying float soft;
void vertex() {
	vec4 d = INSTANCE_CUSTOM; // born, seed, wall normal packed, 1 for dust
	float age = now - d.x;
	float alive = step(0.0, age) * step(age, 0.55);
	vec3 n = normalize(MODEL_MATRIX[2].xyz);
	vec3 r = fract(sin(vec3(d.y * 12.9898, d.y * 78.233, d.y * 37.719)) * 43758.5453) - 0.5;
	vec3 v = n * (1.2 + r.z * 1.2) + vec3(r.x, r.y, r.z) * 3.2;
	vec3 at = MODEL_MATRIX[3].xyz;
	soft = d.w;
	if (d.w > 0.5) {
		at += n * (0.08 + age * 0.7) + vec3(r.x, r.y + age * 0.3, r.z) * 0.22;
		float size = (0.16 + age * 0.9) * alive;
		VERTEX *= size;
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], vec4(at, 1.0));
		fade = (1.0 - age / 0.55) * 0.42;
	} else {
		at += v * age + vec3(0.0, -9.0 * age * age, 0.0);
		VERTEX *= (0.022 + abs(r.x) * 0.03) * alive;
		float a = age * (9.0 + d.y * 7.0);
		VERTEX.xy = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * VERTEX.xy;
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(1, 0, 0, 0), vec4(0, 1, 0, 0), vec4(0, 0, 1, 0), vec4(at, 1.0));
		fade = 1.0 - smoothstep(0.35, 0.55, age);
	}
}
void fragment() {
	float disc = 1.0 - smoothstep(0.2, 0.5, length(UV - 0.5));
	ALBEDO = mix(vec3(0.07, 0.065, 0.06), vec3(0.30, 0.27, 0.23), soft);
	ALPHA = fade * mix(1.0, disc, soft);
}
"""

const SCAR := """
shader_type spatial;
render_mode unshaded, depth_draw_never;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	// Three gouges, as the claws bite, and a chipped middle.
	float gouge = smoothstep(0.86, 0.98, cos(a * 3.0 - 1.57)) * (1.0 - smoothstep(0.55, 1.0, r)) * step(0.3, r);
	float pit = 1.0 - smoothstep(0.16, 0.34 + 0.08 * sin(a * 7.0), r);
	ALBEDO = vec3(0.02);
	ALPHA = max(gouge * 0.8, pit * 0.55);
}
"""

var _fly := MultiMesh.new()
var _scars := MultiMesh.new()
var _look := ShaderMaterial.new()
var _now := 0.0
var _until := 0.0
var _burst := 0
var _scar := 0


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var shader := Shader.new()
	shader.code = FLY
	_look.shader = shader
	_pool(_fly, BURSTS * (CHIPS + PUFFS), _look, true)
	var flat := Shader.new()
	flat.code = SCAR
	var mark := ShaderMaterial.new()
	mark.shader = flat
	mark.render_priority = -1
	_pool(_scars, SCARS, mark, false)
	set_process(false)


func _pool(multi: MultiMesh, count: int, look: ShaderMaterial, custom: bool) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = look
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_custom_data = custom
	multi.mesh = quad
	multi.instance_count = count
	for i in count:
		multi.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
		if custom:
			multi.set_instance_custom_data(i, Color(-10.0, 0.0, 0.0, 0.0))
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Instances are placed all over the map.
	node.custom_aabb = AABB(Vector3(-200, -50, -200), Vector3(400, 200, 400))
	add_child(node)


## A claw struck at `point` on a surface facing `normal`.
func burst(point: Vector3, normal: Vector3) -> void:
	var n := normal.normalized()
	var side := n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized()
	var facing := Basis(side, n.cross(side), n)
	var first := _burst * (CHIPS + PUFFS)
	_burst = (_burst + 1) % BURSTS
	for i in CHIPS + PUFFS:
		_fly.set_instance_transform(first + i, Transform3D(facing, point + n * 0.03))
		_fly.set_instance_custom_data(first + i, Color(_now, fposmod(_burst * 0.37 + i * 0.619, 1.0) + 0.01, 0.0,
			1.0 if i < PUFFS else 0.0))
	_scars.set_instance_transform(_scar, Transform3D(facing.scaled_local(Vector3(0.52, 0.52, 1.0)), point + n * 0.012))
	_scar = (_scar + 1) % SCARS
	_until = _now + LIFE
	set_process(true)


func _process(delta: float) -> void:
	_now += delta
	_look.set_shader_parameter(&"now", _now)
	if _now > _until:
		set_process(false)
