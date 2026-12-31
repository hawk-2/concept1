shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

varying vec3 instance_data;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise21(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0)), f.x), f.y);
}

void vertex() {
	instance_data = INSTANCE_CUSTOM.xyz;
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	float size = length(MODELVIEW_MATRIX[0].xyz);
	POSITION = PROJECTION_MATRIX * vec4(center + vec3(VERTEX.xy * size, 0.0), 1.0);
}

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float age = instance_data.x;
	vec2 q = p * 3.6 + vec2(instance_data.y * 27.0) + vec2(age * 0.53, -age * 0.31);
	float billows = noise21(q) * 0.67 + noise21(q * 2.25) * 0.23 + noise21(q * 5.1) * 0.10;
	float falloff = 1.0 - smoothstep(0.08, 0.96, length(p * vec2(1.0, 1.14)) + (billows - 0.5) * 0.55);
	float density = smoothstep(0.12, 0.74, billows);
	float shade = density * 0.8 - p.y * 0.19;
	float strength = 0.82;
	if (instance_data.z > 0.75) {
		ALBEDO = mix(vec3(0.29, 0.21, 0.14), vec3(0.78, 0.66, 0.49), shade);
		strength = 0.66;
	} else if (instance_data.z > 0.25) {
		ALBEDO = mix(vec3(0.27, 0.30, 0.33), vec3(0.69, 0.72, 0.74), shade);
		strength = 0.50 * smoothstep(0.0, 0.13, age);
	} else {
		ALBEDO = mix(vec3(0.31, 0.31, 0.29), vec3(0.67, 0.66, 0.61), shade);
	}
	ALPHA = falloff * density * strength * (1.0 - smoothstep(0.08, 1.0, age));
}

