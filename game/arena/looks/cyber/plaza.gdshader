shader_type spatial;
render_mode unshaded;

// Paving slabs, baked contact shade and a line down the middle of each street.
uniform sampler2D contacts : filter_linear, repeat_disable;
uniform float span = 104.0;
varying vec2 ground_position;

void vertex() {
	ground_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 p = ground_position;
	float px = fwidth(p.x) + fwidth(p.y);
	vec2 slab = abs(fract(p / 4.0 + 0.5) - 0.5) * 4.0;
	float seam = 1.0 - smoothstep(0.02, 0.02 + px, min(slab.x, slab.y));
	// Streets run along x and z = 10 + 20n.
	vec2 street = abs(mod(p, 20.0) - 10.0);
	float line = 1.0 - smoothstep(0.06, 0.06 + px, min(street.x, street.y));
	float inside = step(max(abs(p.x), abs(p.y)), span * 0.5 - 4.0);
	vec3 color = vec3(0.146, 0.172, 0.187) * (1.0 - seam * 0.35);
	color += line * inside * vec3(0.04, 0.17, 0.13);
	color *= mix(0.55, 1.08, texture(contacts, p / span + 0.5).r);
	ALBEDO = mix(color * 0.55, color, inside);
}
