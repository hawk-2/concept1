shader_type spatial;
render_mode unshaded;

// Near black blocks drawn by their edges, cyan or magenta by finish. The same
// light spills beside each line, and the foot of each wall is washed by the lit
// street so a player in front of it stands out as a dark shape.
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
	float shade = 0.90 - 0.30 * n.x + 0.15 * n.z + 0.60 * max(n.y, 0.0);
	float px = fwidth(UV.x) + fwidth(UV.y);
	float wall = 1.0 - step(0.5, abs(n.y));
	float column = abs(fract(UV.x / 4.0 + 0.5) - 0.5) * 4.0;
	float storey = abs(fract(height / 3.0 + 0.5) - 0.5) * 3.0;
	float joint = 1.0 - smoothstep(0.012, 0.012 + px, mix(column, min(column, storey), wall));
	float edge = min(min(UV.x, UV2.x - UV.x), min(UV.y, UV2.y - UV.y));
	float line = 1.0 - smoothstep(0.045, 0.045 + px, edge);
	float spill = 1.0 / (1.0 + edge * edge * 30.0);
	vec3 glow = mix(vec3(0.90, 0.02, 0.62), vec3(0.0, 0.72, 0.90), stripe_pick);
	float foot = max(0.0, 1.0 - height / 3.2) * wall;
	vec3 color = ink * shade + glow * (joint * 0.07 + spill * 0.16);
	color += mix(vec3(0.10, 0.11, 0.21), glow * 0.22, 0.35) * foot * foot;
	// Roofs are lit like the streets, and no wall is quite black.
	color += vec3(0.028, 0.034, 0.066) * max(n.y, 0.0) + vec3(0.006, 0.008, 0.018) * wall;
	ALBEDO = mix(color, glow, line);
}
