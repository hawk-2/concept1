shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

varying vec3 data;

void vertex() {
	data = INSTANCE_CUSTOM.xyz;
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	float size = length(MODELVIEW_MATRIX[0].xyz);
	POSITION = PROJECTION_MATRIX * vec4(center + vec3(VERTEX.xy * size, 0.0), 1.0);
}

float arc_height(float x, float seed) {
	float cell = x * 6.0;
	vec2 corners = vec2(floor(cell), floor(cell) + 1.0);
	vec2 heights = fract(sin((corners + seed * 19.0) * 127.1) * 43758.5453);
	return (mix(heights.x, heights.y, fract(cell)) - 0.5) * 0.43;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float angle = (data.y - 0.5) * 2.5;
	p = mat2(vec2(cos(angle), sin(angle)), vec2(-sin(angle), cos(angle))) * p;
	float path = arc_height(p.x, data.y);
	float gap = abs(p.y - path);
	float fork = abs(p.y - path + max(p.x, 0.0) * 0.63 + 0.025);
	float thread = 1.0 - smoothstep(0.004, 0.020, gap);
	float corona = 1.0 - smoothstep(0.009, 0.075, gap);
	float branch = (1.0 - smoothstep(0.006, 0.034, fork)) * smoothstep(-0.14, 0.20, p.x);
	float edge = 1.0 - smoothstep(0.32, 0.87, abs(p.x));
	float core = exp(-dot(p * vec2(1.0, 1.5), p * vec2(1.0, 1.5)) * 85.0);
	ALBEDO = mix(vec3(0.16, 0.56, 1.35), vec3(1.43, 1.78, 2.0), max(thread, core));
	ALPHA = max((thread + 0.41 * corona + mix(0.34, 0.64, data.z) * branch) * edge, core) * (1.0 - smoothstep(0.08, 1.0, data.x));
}
