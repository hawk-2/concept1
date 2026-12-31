shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform bool world_flash = false;
uniform float seed = 0.0;
uniform float shape = 0.0;
uniform float flash_age = 0.0;
varying vec3 flash_data;

void vertex() {
	if (world_flash) {
		flash_data = INSTANCE_CUSTOM.xyz;
		vec3 center = MODELVIEW_MATRIX[3].xyz;
		float size = length(MODELVIEW_MATRIX[0].xyz);
		POSITION = PROJECTION_MATRIX * vec4(center + vec3(VERTEX.xy * size, 0.0), 1.0);
	} else {
		flash_data = vec3(flash_age, seed, shape);
		POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	}
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float roll = flash_data.y * TAU;
	if (world_flash) {
		p = mat2(vec2(cos(roll), sin(roll)), vec2(-sin(roll), cos(roll))) * p;
	}
	float age = flash_data.x;
	float angle = atan(p.y, p.x);
	float r = length(p);
	float reach;
	if (flash_data.z < 0.25) {
		reach = 0.19 + 0.72 * pow(abs(cos(angle * 2.0)), 9.0);
	} else if (flash_data.z < 0.75) {
		reach = 0.15 + 0.76 * pow(abs(cos(angle)), 9.0) + 0.29 * pow(abs(sin(angle)), 18.0);
	} else {
		reach = 0.22 + 0.65 * pow(0.5 + 0.5 * cos(angle * 5.0), 5.0);
	}
	reach *= 0.86 + 0.14 * cos(angle * 3.0 + roll);
	float tongue = 1.0 - smoothstep(0.07, 1.0, r / (reach * mix(1.0, 0.56, age)));
	float core = exp(-r * r * mix(35.0, 92.0, age));
	float heat = clamp(core * 0.93 + tongue * 0.47, 0.0, 1.0);
	ALBEDO = mix(vec3(1.0, 0.32, 0.035), vec3(1.95, 1.55, 1.03), heat);
	ALPHA = max(core * 0.93, tongue * 0.85) * (1.0 - smoothstep(0.12, 1.0, age));
}
