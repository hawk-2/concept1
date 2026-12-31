shader_type spatial;
#include "res://player/climber_arms/arm_common.gdshaderinc"

void fragment() {
	if (!IN_SHADOW_PASS && -VERTEX.z < near_cut) {
		discard;
	}
	paint(COLOR, NORMAL, VIEW, ALBEDO, METALLIC, ROUGHNESS, EMISSION);
}
