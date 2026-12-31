shader_type spatial;
// Slack cables in the wind. Visual only. UV2.y = seed, COLOR.r = how free the point is.

render_mode cull_disabled;

void vertex() {
	float t = TIME * 1.6 + UV2.y * 9.0;
	float gust = 0.65 + 0.35 * sin(TIME * 0.43 + UV2.y * 5.0);
	VERTEX += vec3(0.5, 0.22, 0.5) * (sin(t) * 0.6 + sin(t * 1.83) * 0.4) * gust * COLOR.r * 0.11;
}

void fragment() {
	ALBEDO = vec3(0.018, 0.016, 0.014);
	ROUGHNESS = 0.55;
}
