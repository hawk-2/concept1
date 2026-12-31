shader_type spatial;
// Ground mist over the whole screen: height fog integrated along each ray up to the
// surface, broken into slow drifting patches. Thick in the streets, gone by roof height.
// A closed form costs less here than marching the ray in steps.
render_mode unshaded, blend_premul_alpha, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler3D noise : filter_linear, repeat_enable;
uniform vec3 sun_direction;
uniform vec3 cool : source_color = vec3(0.40, 0.43, 0.50);
uniform vec3 warm : source_color = vec3(0.62, 0.45, 0.33);
uniform float amount = 0.038;
// Top of the drawn band, in normalized device rows from -1 to 1. Rows above it hold no ray
// that reaches the layer within REACH; ruin_tuning.gd finds it from the camera each frame.
uniform float band_top = 1.0;

const float TOP = 7.0;
const float SCALE_HEIGHT = 1.5;
const float REACH = 60.0;
// Mist thinner than this over a whole ray is nothing to see: its pixels skip the noise read.
const float LEAST = 0.02;

varying vec3 world_ray; // The view ray towards this pixel, unnormalised

void vertex() {
	float y = mix(-1.0, band_top, step(0.0, VERTEX.y));
	POSITION = vec4(VERTEX.x, y, 1.0, 1.0);
	world_ray = mat3(INV_VIEW_MATRIX) * (INV_PROJECTION_MATRIX * vec4(VERTEX.x, y, 1.0, 1.0)).xyz;
}

void fragment() {
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(vec3(SCREEN_UV, depth) * 2.0 - 1.0, 1.0);
	view.xyz /= view.w;
	float dist = length(view.xyz);
	vec3 ray = normalize(world_ray);
	vec3 eye = INV_VIEW_MATRIX[3].xyz;

	// Only the part of the ray below the top of the layer matters.
	float from = 0.0;
	float to = min(dist, REACH);
	float climb = abs(ray.y) < 0.0001 ? 0.0001 : ray.y;
	float cross_at = max((TOP - eye.y) / climb, 0.0);
	if (climb < 0.0) {
		from = cross_at;
	} else {
		to = min(to, cross_at);
	}
	float optical = 0.0;
	if (to > from) {
		float y0 = max(eye.y + ray.y * from, 0.0);
		float y1 = max(eye.y + ray.y * to, 0.0);
		float d0 = exp(-y0 / SCALE_HEIGHT);
		float mean = abs(y1 - y0) < 0.05 ? d0 : (d0 - exp(-y1 / SCALE_HEIGHT)) * SCALE_HEIGHT / (y1 - y0);
		// The patch can only thin it, so a ray this clear stays clear.
		if (1.0 - exp(-mean * (to - from) * amount) > LEAST) {
			vec3 drift = vec3(TIME * 0.011, 0.0, TIME * 0.004);
			vec3 at = eye + ray * mix(from, to, 0.6);
			float patch = textureLod(noise, at * vec3(0.045, 0.11, 0.045) - drift, 0.0).b;
			optical = mean * (to - from) * smoothstep(0.22, 0.78, patch);
		}
	}
	if (optical <= 0.0) {
		discard;
	}
	float through = exp(-optical * amount);
	float facing = max(dot(ray, sun_direction), 0.0);
	ALBEDO = mix(cool, warm, facing * facing * facing) * (1.0 - through);
	ALPHA = 1.0 - through;
}
