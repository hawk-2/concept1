shader_type canvas_item;
render_mode unshaded, blend_mix;

// The visor's one full-screen pass: side curve, turn blur, grade.
// The bend is mirrored in visor_hud.gd glass_source(), the grade in graded().

// Glass. Shares of the half width; the middle is untouched.
uniform float clear_zone = 0.55;
uniform vec2 bend = vec2(0.032, 0.115);
uniform float sheen = 0.022;
// Grade.
uniform float contrast = 0.20; // Share of an S curve.
uniform float black_lift = 0.014; // Keeps figures in dark doorways readable.
uniform vec3 shadow_tint = vec3(-0.006, 0.001, 0.012);
uniform vec3 light_tint = vec3(0.028, 0.010, -0.024);
uniform float saturation = 0.90;
uniform float grain = 0.022;
// Turn blur. Radii are shares of the half screen.
uniform float sharp_radius = 0.25;
uniform float full_radius = 0.65;
uniform float blur_limit = 0.02; // Screen widths.

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D held : hint_default_transparent, repeat_disable, filter_linear; // Camera-fixed things.
uniform bool blurring = false;
uniform mat3 turn = mat3(1.0); // Current view rays in the camera as it was a shutter ago.
uniform vec2 lens = vec2(1.0, 0.5625); // Tangents of the half angles of view.

void fragment() {
	vec2 from_middle = SCREEN_UV - 0.5;
	float side = abs(from_middle.x) * 2.0;
	float ramp = clamp((side - clear_zone) / (1.0 - clear_zone), 0.0, 1.0);
	ramp *= ramp;
	// Samples move towards the centre only, so never past the screen.
	vec2 at = 0.5 + from_middle * (1.0 - bend * ramp);
	vec3 color = textureLod(screen, at, 0.0).rgb;

	if (blurring) {
		float share = smoothstep(sharp_radius, full_radius, length(from_middle) * 2.0);
		if (share > 0.0 && textureLod(held, at, 0.0).a < 0.5) {
			vec2 ndc = vec2(at.x * 2.0 - 1.0, 1.0 - at.y * 2.0);
			vec3 was = turn * vec3(ndc * lens, -1.0);
			vec2 path = (ndc - was.xy / (-was.z * lens)) * vec2(0.5, -0.5);
			path *= share * min(1.0, blur_limit / max(length(path), 0.000001));
			float total = 1.0;
			for (int i = 0; i < 4; i++) {
				vec2 uv = clamp(at + path * (float(i) / 3.0 - 0.5), vec2(0.0), vec2(1.0));
				float weight = 1.0 - step(0.5, textureLod(held, uv, 0.0).a);
				color += textureLod(screen, uv, 0.0).rgb * weight;
				total += weight;
			}
			color /= total;
		}
	}

	color = mix(color, color * color * (3.0 - 2.0 * color), contrast);
	color = color * (1.0 - black_lift) + black_lift;
	float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
	color = mix(vec3(luma), color, saturation);
	color += shadow_tint * (1.0 - luma) * (1.0 - luma) + light_tint * luma * luma;
	vec3 noise = fract(vec3(FRAGCOORD.xyx) * 0.1031 + fract(TIME * 7.13));
	noise += dot(noise, noise.yzx + 33.33);
	color += (fract((noise.x + noise.y) * noise.z) - 0.5) * grain;
	// A faint reflection at the far left and right.
	color += vec3(0.62, 0.68, 0.74) * sheen * smoothstep(0.90, 1.0, side) * (1.0 - abs(from_middle.y));
	COLOR = vec4(color, 1.0);
}
