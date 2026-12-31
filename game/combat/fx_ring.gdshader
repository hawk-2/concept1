shader_type spatial;
// The ring a steel arm gives off where it stops a bullet, lying across the arm. x: age, z: 1 when the arm broke.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

varying vec3 data;

void vertex() {
	data = INSTANCE_CUSTOM.xyz;
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float width = mix(0.16, 0.05, data.x);
	float line = 1.0 - smoothstep(0.0, width, abs(r - 0.82));
	float glow = (1.0 - smoothstep(0.0, 0.30, abs(r - 0.82))) * 0.25;
	vec3 hot = mix(vec3(2.2, 1.55, 0.70), vec3(2.4, 0.62, 0.24), data.z);
	ALBEDO = mix(hot, hot * 0.45, data.x);
	ALPHA = (line + glow) * (1.0 - smoothstep(0.25, 1.0, data.x));
}
