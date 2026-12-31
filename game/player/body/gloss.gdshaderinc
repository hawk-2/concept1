// Polished armour: a painted surround mirrored in the plates. No texture and no extra pass, so it costs a few
// sums and looks the same on every map.
// Strength of the mirror, and how far a plate darkens where it mirrors the ground (what makes white read as gloss).
uniform float sheen = 1.0;
uniform float sheen_shade = 0.0;
// Share of its colour a plate gives off by itself: white stays white in shade and at night.
uniform float glaze = 0.0;

// What a ray leaving the surface sees: dark ground, a hard horizon, open sky and two strip lights.
vec3 surround(vec3 way, float blur) {
	float above = smoothstep(-blur, blur, way.y);
	vec3 sky = mix(vec3(0.66, 0.71, 0.78), vec3(0.20, 0.28, 0.44), clamp(way.y * 1.5, 0.0, 1.0));
	vec3 seen = mix(vec3(0.030, 0.028, 0.027), sky, above);
	float high = smoothstep(0.10 + blur, 0.02, abs(way.y - 0.46));
	float low = smoothstep(0.06 + blur, 0.01, abs(dot(way, vec3(0.62, 0.50, -0.60)) - 0.30)) * above;
	return seen + vec3(1.7, 1.8, 2.0) * high * smoothstep(0.15, 0.75, abs(way.x * 0.8 + way.z * 0.6)) + vec3(1.1, 1.15, 1.25) * low;
}

// Light added by the mirror: a little seen head on, much more where the plate turns away. Metal tints it.
vec3 mirrored(vec3 way, float facing, float rough, vec3 base, float metal) {
	float turned = 1.0 - facing;
	turned *= turned * turned;
	vec3 head_on = mix(vec3(0.075), base, metal);
	return surround(way, 0.025 + rough * rough) * mix(head_on, vec3(0.55), turned) * sheen;
}

// The share of its own colour a plate keeps, by where its mirror looks.
float grounded(vec3 way) {
	return 1.0 - sheen_shade * smoothstep(0.12, -0.12, way.y);
}
