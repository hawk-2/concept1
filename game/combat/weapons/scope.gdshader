shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, fog_disabled, shadows_disabled;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float pixel = max(fwidth(p.x), fwidth(p.y));
	float rim = 1.0 - smoothstep(pixel * 0.72, pixel * 1.8, abs(r - 0.72));
	float hair = 1.0 - smoothstep(pixel * 0.30, pixel * 0.94, min(abs(p.x), abs(p.y)));
	hair *= smoothstep(0.024, 0.038, r) * (1.0 - smoothstep(0.58, 0.61, r));
	float posts = 1.0 - smoothstep(pixel * 0.95, pixel * 1.9, min(abs(p.x), abs(p.y)));
	posts *= smoothstep(0.48, 0.51, r) * (1.0 - smoothstep(0.64, 0.66, r));
	float tick = 1.0 - smoothstep(pixel * 0.4, pixel, min(abs(p.y - 0.16), abs(p.y - 0.31)));
	tick *= 1.0 - smoothstep(0.016, 0.019, abs(p.x));
	float dot_mark = 1.0 - smoothstep(pixel * 0.8, pixel * 1.7, r);
	float coating = (1.0 - smoothstep(0.70, 0.73, r)) * (0.012 + 0.035 * r);
	ALBEDO = mix(vec3(0.075, 0.093, 0.105), vec3(1.0, 0.39, 0.21), dot_mark);
	ALPHA = max(max(hair, max(tick, posts)), max(rim * 0.91, max(coating, dot_mark)));
}
