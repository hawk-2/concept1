shader_type spatial;
// Drawn before the faded colour: only the nearest surface of the arm may show through.
render_mode blend_mix, depth_draw_always, unshaded;

uniform float z_clip = 1.0;
uniform float near_cut = 0.0;

void vertex() {
	Z_CLIP_SCALE = z_clip;
}

void fragment() {
	if (-VERTEX.z < near_cut) {
		discard;
	}
	ALBEDO = vec3(0.0);
	ALPHA = 0.0;
}
