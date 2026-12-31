// A dim open floor behind a window: joists, posts, far windows and the light they throw on the boards.
// Traced as three planes, in the building's own coordinates. Shared by the glass and by the holes in it.
vec3 room(vec3 pos, vec3 dir, vec3 n) {
	vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), n));
	vec3 ray = vec3(dot(dir, side), dir.y, max(-dot(dir, n), 0.02));
	vec3 at = vec3(dot(pos, side), pos.y, 0.0);
	float level = floor(at.y / 3.0) * 3.0;
	float to_wall = 6.2 / ray.z;
	float to_deck = ((ray.y > 0.0 ? level + 2.85 : level + 0.1) - at.y) / (ray.y > 0.0 ? max(ray.y, 1e-3) : min(ray.y, -1e-3));
	float hit = min(to_wall, to_deck);
	vec3 p = at + ray * hit;
	vec3 color;
	if (to_wall < to_deck) {
		vec2 cell = vec2(fract(p.x / 2.4 + 0.3), p.y - level);
		float window = step(0.22, cell.x) * step(cell.x, 0.72) * step(0.95, cell.y) * step(cell.y, 2.3);
		float bars = step(0.12, fract(cell.x * 8.0)) * step(0.1, fract(cell.y * 2.6));
		color = mix(vec3(0.014, 0.015, 0.016), vec3(0.125, 0.145, 0.165), window * bars);
	} else if (ray.y > 0.0) {
		float joist = step(0.75, fract(p.z * 1.6));
		color = mix(vec3(0.052, 0.050, 0.047), vec3(0.015), joist) * exp(-p.z * 0.25);
	} else {
		// Daylight on the floor: from this side near the wall, in bays from the far windows.
		float bay = smoothstep(0.15, 0.3, fract(p.x / 2.4 + 0.3)) * smoothstep(0.8, 0.65, fract(p.x / 2.4 + 0.3));
		color = vec3(0.085, 0.084, 0.082) * exp(-p.z * 0.6) + vec3(0.050, 0.056, 0.062) * bay * smoothstep(2.5, 6.0, p.z);
	}
	// Posts in the middle of the floor.
	float to_post = 2.6 / ray.z;
	float post = abs(fract((at.x + ray.x * to_post) / 2.7) - 0.5);
	return to_post < hit && post < 0.035 ? vec3(0.007) : color;
}
