// Shared texture layers and water motion for the ruin.
// Layers: 0 plaster, 1 red brick, 2 concrete, 3 paint, 4 rust, 5 rubble, 6 asphalt, 7 brown brick.
uniform sampler2DArray layers_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray layers_normal : filter_linear_mipmap, repeat_enable;
// R ambient occlusion, G roughness, B height.
uniform sampler2DArray layers_arm : filter_linear_mipmap, repeat_enable;
// R eroded field, G vertical streaks, B speckle, A broad variation.
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

// Slope of the water surface: two drifting noise fields and sparse drip rings.
vec2 water_ripple(vec2 p, float t) {
	vec2 a = vec2(
		texture(noise_tex, p * 0.37 + vec2(t * 0.021, t * 0.013)).r,
		texture(noise_tex, p * 0.37 + vec2(0.41 - t * 0.017, t * 0.024)).r);
	vec2 b = vec2(
		texture(noise_tex, p * 0.91 + vec2(-t * 0.043, 0.3 + t * 0.011)).r,
		texture(noise_tex, p * 0.91 + vec2(0.7, t * -0.038)).r);
	vec2 slope = (a - 0.5) * 0.09 + (b - 0.5) * 0.07;
	vec2 cell = floor(p * 1.3);
	float h = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
	vec2 centre = (cell + 0.3 + 0.4 * vec2(h, fract(h * 17.0))) / 1.3;
	float phase = fract(t * (0.35 + 0.3 * h) + h * 7.0);
	vec2 off = p - centre;
	float r = max(length(off), 0.001);
	float front = r - phase * 0.34;
	float ring = sin(front * 95.0) * (1.0 - smoothstep(0.0, 0.055, abs(front))) * (1.0 - phase);
	return slope + off / r * ring * 0.16 * step(0.45, h);
}
