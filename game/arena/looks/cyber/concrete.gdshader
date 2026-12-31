shader_type spatial;
render_mode unshaded;

// Bare concrete: form boards, pour joints, rain streaks under each lip, grime at
// the foot and chipped edges. One noise lookup per pixel, no textures.
varying vec3 world_normal;
varying vec3 ink;
varying float height;

void vertex() {
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	ink = COLOR.rgb;
	height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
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
	vec3 n = world_normal;
	float shade = 0.74 - 0.20 * n.x + 0.10 * n.z + 0.30 * max(n.y, 0.0) + 0.42 * min(n.y, 0.0);
	float px = fwidth(UV.x) + fwidth(UV.y);
	float wall = 1.0 - step(0.5, abs(n.y));
	float column = abs(fract(UV.x / 3.0 + 0.5) - 0.5) * 3.0;
	float storey = abs(fract(height / 3.0 + 0.5) - 0.5) * 3.0;
	float joint = 1.0 - smoothstep(0.025, 0.025 + px, mix(column, min(column, storey), wall));
	// Boards 0.5 m high, each poured a slightly different tone; fade out with distance.
	float board = abs(fract(height * 2.0 + 0.5) - 0.5) * 0.5;
	float near = wall * (1.0 - smoothstep(0.03, 0.14, px));
	float seam = (1.0 - smoothstep(0.008, 0.008 + px, board)) * near;
	float tone = (hash(vec2(floor(height * 2.0), floor(UV.x / 3.0))) - 0.5) * wall;
	float spot = noise(vec2(UV.x * 2.3, UV.y * mix(2.3, 0.45, wall)));
	float streak = smoothstep(0.48, 0.90, spot) * (1.0 - smoothstep(0.2, 3.2, UV.y)) * wall;
	float blot = smoothstep(0.66, 0.92, spot);
	float grime = (1.0 - smoothstep(0.0, 0.35 + spot * 0.9, height)) * wall;
	// The foot of a face is left to the grime; the other edges are chipped.
	float edge = min(min(UV.x, UV2.x - UV.x), UV.y);
	float chip = 0.02 + 0.08 * smoothstep(0.55, 0.85, spot);
	float wear = 1.0 - smoothstep(chip, chip + px, edge);
	vec3 color = ink * shade * (1.0 + 0.11 * tone);
	color *= 1.0 - 0.36 * joint - 0.20 * seam;
	color *= 1.0 - 0.44 * streak - 0.20 * blot - 0.55 * grime;
	ALBEDO = mix(color, ink * 1.35 * shade, wear * 0.55);
}
