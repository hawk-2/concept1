shader_type spatial;
render_mode unshaded;

// Flat painted faces: one tone per facing, wide panel joints and a bright lip
// that shows where a wall ends. No reflections, no textures.
varying vec3 world_normal;
varying vec3 ink;
varying float stripe_pick;
varying float height;

void vertex() {
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	ink = COLOR.rgb;
	stripe_pick = COLOR.a;
	height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	vec3 n = world_normal;
	float shade = 0.86 - 0.16 * n.x + 0.08 * n.z + 0.22 * max(n.y, 0.0) + 0.3 * min(n.y, 0.0);
	float px = fwidth(UV.x) + fwidth(UV.y);
	float wall = 1.0 - step(0.5, abs(n.y));
	float column = abs(fract(UV.x / 4.0 + 0.5) - 0.5) * 4.0;
	float storey = abs(fract(height / 3.0 + 0.5) - 0.5) * 3.0;
	float joint = 1.0 - smoothstep(0.03, 0.03 + px, mix(column, min(column, storey), wall));
	float edge = min(min(UV.x, UV2.x - UV.x), min(UV.y, UV2.y - UV.y));
	float frame = 1.0 - smoothstep(0.10, 0.10 + px, edge);
	float lip = (1.0 - smoothstep(0.16, 0.16 + px, abs(UV.y - 0.24))) * wall;
	vec3 color = ink * shade * mix(0.82, 1.0, clamp(height / 4.0, 0.0, 1.0));
	color *= 1.0 - 0.28 * joint;
	color = mix(color, ink * 1.45, frame * 0.6);
	ALBEDO = mix(color, mix(vec3(0.95, 0.58, 0.22), vec3(0.08, 0.69, 0.51), stripe_pick), lip * 0.8);
}
