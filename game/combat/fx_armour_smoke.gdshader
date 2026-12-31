shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

varying vec3 data;

float noise21(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 id = dot(cell, vec2(127.1, 311.7)) + vec4(0.0, 127.1, 311.7, 438.8);
	vec4 v = fract(sin(id) * 43758.5453);
	return mix(mix(v.x, v.y, f.x), mix(v.z, v.w, f.x), f.y);
}

void vertex() {
	data = INSTANCE_CUSTOM.xyz;
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	float size = length(MODELVIEW_MATRIX[0].xyz);
	POSITION = PROJECTION_MATRIX * vec4(center + vec3(VERTEX.xy * size, 0.0), 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float age = data.x;
	vec2 q = p * 3.3 + data.y * 41.0 + vec2(age * 0.55, age * 0.84);
	float billows = noise21(q) * 0.74 + noise21(q * 2.45) * 0.26;
	float edge = 1.0 - smoothstep(0.19, 0.99, length(p) + (billows - 0.5) * 0.52);
	float density = smoothstep(0.07, 0.76, billows);
	float life = smoothstep(0.0, 0.12, age) * (1.0 - smoothstep(0.28, 1.0, age));
	ALBEDO = mix(vec3(0.071, 0.068, 0.063), vec3(0.30, 0.276, 0.248), density * 0.74 + p.y * 0.14);
	ALPHA = edge * density * life * 0.74;
	if (data.z > 0.5) {
		ALBEDO = mix(vec3(0.28, 0.34, 0.38), vec3(0.63, 0.71, 0.76), density);
		ALPHA *= 0.65;
	}
}
