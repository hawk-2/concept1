shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// A ribbon swept by the edge. UV.x runs along the strike in time, UV.y from the tip inward.

uniform float head = 0.0;
uniform float fade = 0.0;

void vertex() {
	Z_CLIP_SCALE = 0.25; // with the held model
}

void fragment() {
	// Only what the blade has already passed, thinning away behind it.
	float behind = head - UV.x;
	float tail = step(0.0, behind) * (1.0 - smoothstep(0.05, 0.55, behind));
	float edge = 1.0 - smoothstep(0.0, 0.22, UV.y);
	float body = pow(1.0 - UV.y, 2.0);
	float ends = smoothstep(0.0, 0.12, UV.x);
	ALBEDO = mix(vec3(0.37, 0.49, 0.60), vec3(0.90, 0.96, 1.0), edge);
	ALPHA = fade * tail * ends * (body * 0.34 + edge * 0.45);
}
