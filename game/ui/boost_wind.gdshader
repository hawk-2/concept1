shader_type canvas_item;
render_mode unshaded, blend_mix;

// Air rushing outward from "focus" (screen UV). Lengths are in screen heights.
// Driven by boost_wind.gd; phase restarts on every gust, so it stays small.
uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform float phase = 0.0;
uniform vec2 focus = vec2(0.5);
uniform vec2 aspect = vec2(1.7778, 1.0); // Width over height, 1.

uniform vec3 air_color : source_color = vec3(0.88, 0.95, 1.0);
uniform float streak_alpha : hint_range(0.0, 1.0) = 0.22;
uniform float density : hint_range(0.0, 1.0) = 0.32;
// Share of the way from the screen centre to its edges; corners reach 1.41.
uniform float clear_radius = 0.62;
uniform float full_radius = 1.15;

// Per-frame values, worked out once per corner instead of per pixel.
varying flat float fill;
varying flat float opacity;

vec3 hash3(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yxz + 33.33);
	return fract((q.xxy + q.yzz) * q.zyx);
}

vec4 hash4(vec2 p) {
	vec4 q = fract(p.xyxy * vec4(0.1031, 0.1030, 0.0973, 0.1099));
	q += dot(q, q.wzxy + 33.33);
	return fract((q.xxyz + q.yzzw) * q.zywx);
}

// One depth layer: at most one streak per angular cell and radial segment.
// turn: angle 0..1, r: distance to focus, flow: radial travel coordinate.
float streaks(float turn, float r, float flow, float cells, float speed,
		float rate, float half_width, float fill_share, float px, float seed) {
	float a = turn * cells;
	float cell = mod(floor(a), cells); // Whole cells wrap, so there is no seam.
	vec3 c = hash3(vec2(cell, seed));
	// Every cell has its own speed and offset, which hides any shared pulse.
	float u = (flow - phase * speed * (0.75 + 0.5 * c.x)) * rate + c.y * 37.0;
	vec4 h = hash4(vec2(cell + seed * 7.0, floor(u) + 211.0));

	if (h.x >= fill_share) {
		return 0.0; // Empty slot.
	}

	float len = mix(0.4, 0.95, h.y);
	float t = (fract(u) - (1.0 - len) * h.z) / len;
	float body = smoothstep(0.0, 0.75, t) * (1.0 - smoothstep(0.75, 1.0, t));

	float cell_size = TAU * r / cells;
	float w = min(max(half_width * mix(0.6, 1.5, h.w) * (0.5 + 0.5 * min(r, 1.4)), px * 0.8),
			cell_size * 0.17);
	float d = abs(fract(a) - mix(0.3, 0.7, fract(h.w * 17.0))) * cell_size;
	float line = max(1.0 - d * d / (w * w * 3.0), 0.0); // Soft edge, inside the cell.
	line *= line;

	float present = smoothstep(0.0, 0.12, fill_share - h.x);
	return line * body * present * mix(0.35, 1.0, c.z * c.z);
}

void vertex() {
	// A far focus shows only a slice of the circle, so fill more of its cells.
	float off = smoothstep(0.5, 2.0, length((focus - 0.5) * aspect));
	fill = mix(density, 0.75, off) * mix(0.6, 1.0, strength);
	opacity = pow(strength, 0.7);
}

void fragment() {
	float px = SCREEN_PIXEL_SIZE.y;
	float from_center = length(UV - 0.5) * 2.0;
	if (from_center <= clear_radius) {
		discard; // The middle always stays clear.
	}
	float mask = smoothstep(clear_radius, full_radius, from_center);

	vec2 p = (UV - focus) * aspect;
	float r = max(length(p), 0.001);
	// Speed grows with r near the focus, then more gently far out.
	float flow = r < 1.0 ? log(r) : 2.0 * sqrt(r) - 2.0;
	float turn = atan(p.y, p.x) / TAU + 0.5;
	// Slight drift so the streaks are not ruler straight.
	turn += 0.0016 / (max(r, 1.0) * max(r, 1.0)) * sin(turn * TAU * 5.0 + flow * 4.0 - phase * 5.0);

	float s = streaks(turn, r, flow, 210.0, 3.2, 1.7, 0.0011, fill, px, 3.0) * 0.55;
	s = max(s, streaks(turn, r, flow, 130.0, 4.6, 1.2, 0.0017, fill, px, 11.0) * 0.8);
	s = max(s, streaks(turn, r, flow, 74.0, 6.4, 0.8, 0.0028, fill * 0.8, px, 23.0));

	COLOR = vec4(air_color, s * streak_alpha * mask * opacity);
}
