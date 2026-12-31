shader_type spatial;
render_mode unshaded;

// Ground of the other three looks: slabs, baked contact shade, street lines.
uniform sampler2D contacts : filter_linear, repeat_disable;
uniform float span = 104.0;
uniform vec3 base = vec3(0.2);
uniform vec3 line_ink = vec3(0.4);
// Negative: the slab joints glow in the line's colour instead of darkening.
uniform float seam_dark = 0.4;
uniform float stain = 0.3;
uniform float dash = 0.0;
uniform float glow = 0.0;
// Ground tone right against a wall, and away from any.
uniform float contact_dark = 0.55;
uniform float open_light = 1.08;
varying vec2 ground_position;

void vertex() {
	ground_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec2 p = ground_position;
	float px = fwidth(p.x) + fwidth(p.y);
	vec2 slab = abs(fract(p / 4.0 + 0.5) - 0.5) * 4.0;
	float seam = 1.0 - smoothstep(0.02, 0.02 + px, min(slab.x, slab.y));
	// Streets run along x and z = 10 + 20n.
	vec2 street = abs(mod(p, 20.0) - 10.0);
	float near = min(street.x, street.y);
	float line = 1.0 - smoothstep(0.08, 0.08 + px, near);
	float along = street.x < street.y ? p.y : p.x;
	line *= mix(1.0, step(0.5, fract(along / 3.0)), dash);
	float inside = step(max(abs(p.x), abs(p.y)), span * 0.5 - 4.0);
	float spot = noise(p * 0.7);
	vec3 color = base * (1.0 - stain * smoothstep(0.50, 0.85, spot));
	color *= 1.0 - seam * max(seam_dark, 0.0);
	color += line_ink * seam * max(-seam_dark, 0.0) * 0.045;
	color += line_ink * glow * inside * 0.12 / (1.0 + near * near * 6.0);
	color = mix(color, line_ink, line * inside * (1.0 - 0.45 * spot * stain));
	color *= mix(contact_dark, open_light, texture(contacts, p / span + 0.5).r);
	ALBEDO = mix(color * 0.55, color, inside);
}
