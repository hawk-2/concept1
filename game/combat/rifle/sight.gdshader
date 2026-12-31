shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// Holographic sight. The mark sits at infinity along the barrel, so it stays on the aim when the rifle shifts.
uniform vec3 mark_color : source_color = vec3(1.0, 0.16, 0.05);
uniform float brightness = 1.6;

varying flat vec3 forward;

void vertex() {
	forward = normalize((MODELVIEW_MATRIX * vec4(0.0, 0.0, -1.0, 0.0)).xyz);
	Z_CLIP_SCALE = 0.25;
}

void fragment() {
	vec3 ray = normalize(VERTEX);
	vec2 off = ray.xy / -ray.z - forward.xy / -forward.z;
	float r = length(off);
	float soft = fwidth(r) * 0.8;
	float dot_mark = 1.0 - smoothstep(0.0020, 0.0020 + soft, r);
	float ring = 1.0 - smoothstep(0.0009, 0.0009 + soft, abs(r - 0.021));
	ring *= step(0.35, abs(normalize(off + 1e-6).x) * abs(normalize(off + 1e-6).y) * 2.0);
	float mark = max(dot_mark, ring * 0.75);
	vec2 edge = abs(UV - 0.5) * 2.0;
	float glass = 0.05 + 0.10 * smoothstep(0.7, 1.0, max(edge.x, edge.y));
	// Coating: a green to violet cast toward the rim and two soft glare bands, clear around the mark.
	float rim = smoothstep(0.25, 1.0, length(edge) * 0.8);
	float slant = UV.x * 0.8 + UV.y + ray.x * 1.5 - ray.y;
	float glare = smoothstep(0.16, 0.0, abs(slant - 0.55)) * 0.10 + smoothstep(0.05, 0.0, abs(slant - 0.88)) * 0.07;
	vec3 coat = mix(vec3(0.07, 0.20, 0.17), vec3(0.24, 0.11, 0.32), smoothstep(0.1, 0.9, UV.y + ray.x));
	coat = mix(coat, vec3(0.75, 0.82, 0.90), glare * 5.0);
	float film = glass + 0.07 * rim + glare;
	ALBEDO = mix(coat, mark_color * brightness, mark);
	ALPHA = max(film, mark);
}
