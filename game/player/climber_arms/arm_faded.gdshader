shader_type spatial;
render_mode blend_mix, depth_draw_never;
#include "res://player/climber_arms/arm_common.gdshaderinc"

uniform float alpha = 0.25;

void fragment() {
	if (-VERTEX.z < near_cut) {
		discard;
	}
	paint(COLOR, NORMAL, VIEW, INV_VIEW_MATRIX, ALBEDO, METALLIC, ROUGHNESS, SPECULAR, EMISSION);
	ALPHA = alpha;
}
