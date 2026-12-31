shader_type sky;

// Sky of the other three looks: a gradient, flat cloud bands, a sun or stars.
uniform vec3 horizon = vec3(0.6);
uniform vec3 zenith = vec3(0.3);
uniform float cloud = 0.1;
uniform float stars = 0.0;
uniform vec3 sun_disc = vec3(0.0);

void sky() {
	vec3 dir = normalize(EYEDIR);
	float height = max(0.0, dir.y);
	vec3 light = mix(horizon, zenith, smoothstep(0.015, 0.70, height));
	float band = 0.5 + 0.5 * sin(dir.y * 47.0 + sin(dir.x * 7.0 + dir.z * 5.0) * 2.0);
	light *= 1.0 - cloud * smoothstep(0.45, 0.95, band) * (1.0 - smoothstep(0.10, 0.70, height));
	vec3 cell = floor(dir * 330.0);
	float pick = fract(sin(dot(cell, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
	light += vec3(0.55) * stars * step(0.9975, pick) * smoothstep(0.04, 0.20, height);
	float sun = smoothstep(0.9988, 0.9993, dot(dir, normalize(vec3(-0.83, 0.16, -0.54))));
	COLOR = mix(light, sun_disc, sun * step(0.001, sun_disc.r));
}
