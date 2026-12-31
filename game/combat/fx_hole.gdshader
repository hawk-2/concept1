shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled, fog_disabled;

varying vec2 instance_data;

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
	instance_data = INSTANCE_CUSTOM.xy;
}

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	vec2 seed = vec2(instance_data.y * 33.7, instance_data.y * 57.3);
	float coarse = noise21(p * 4.5 + seed);
	float gravel = noise21(p * 15.0 - seed);
	float grain = noise21(p * 48.0 + seed);
	float r = length(p * vec2(0.96, 1.09));
	float chipped = r + (coarse - 0.5) * 0.43 + (gravel - 0.5) * 0.14;
	float spall = 1.0 - smoothstep(0.65, 0.79, chipped);
	float cavity = 1.0 - smoothstep(0.26, 0.49, chipped + p.x * 0.10);
	float inner_edge = smoothstep(0.23, 0.38, chipped) * (1.0 - smoothstep(0.47, 0.62, chipped));
	float soot = (1.0 - smoothstep(0.50, 0.96, r + coarse * 0.11)) * (0.20 + gravel * 0.15);

	float angle = atan(p.y, p.x);
	float wedge = floor(angle * 1.27 + 0.5);
	float vein = abs(angle - wedge / 1.27 + (coarse - 0.5) * 0.18);
	float crack = (1.0 - smoothstep(0.008, 0.05, vein)) * smoothstep(0.43, 0.53, r);
	crack *= 1.0 - smoothstep(0.67, 0.79 + hash21(vec2(wedge) + seed) * 0.18, r);

	vec3 stone = mix(vec3(0.22, 0.20, 0.18), vec3(0.52, 0.48, 0.41),
		clamp(coarse * 0.55 + gravel * 0.32 + grain * 0.23, 0.0, 1.0));
	stone += inner_edge * (0.10 + p.y * 0.25 - p.x * 0.15);
	stone *= 1.0 - crack * 0.54;
	vec3 pit = vec3(0.046, 0.042, 0.037) + (gravel * 0.045 + grain * 0.045);
	vec3 scorch = vec3(0.115, 0.10, 0.086);
	ALBEDO = mix(scorch, mix(stone, pit, cavity), spall);
	ALPHA = max(max(spall * 0.96, soot), crack * 0.54) * (1.0 - instance_data.x);
}

