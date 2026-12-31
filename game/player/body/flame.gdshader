shader_type spatial;
// Soft exhaust: brightest at the nozzle, fading along its length and toward its edges.
render_mode unshaded, blend_add, depth_draw_never, cull_back, fog_disabled, shadows_disabled;
#include "res://player/body/bones.gdshaderinc"

uniform vec3 outer_color : source_color = vec3(1.0, 0.20, 0.04);
uniform vec3 inner_color : source_color = vec3(1.0, 0.82, 0.55);
// Per booster: length in metres, brightness, width.
uniform vec4 jets[2];
varying float run;
varying float bright;

void vertex() {
	vec4 jet = jets[int(UV2.x + 0.5) & 1];
	run = COLOR.a;
	bright = jet.y;
	VERTEX *= vec3(jet.z, jet.x, jet.z);
	VERTEX.y -= 0.150;
	move_part(UV2.x, VERTEX, NORMAL);
	NORMAL = normalize(NORMAL);
}

void fragment() {
	float facing = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	// Shock diamonds in the hot core.
	float bands = 1.0 + 0.35 * COLOR.r * sin(run * 26.0) * (1.0 - run);
	float a = pow(facing, COLOR.g * 4.0) * pow(1.0 - run, 1.5) * bands;
	ALBEDO = mix(outer_color, inner_color, step(0.75, COLOR.r)) * mix(0.55, 1.2, COLOR.r) * bright;
	ALPHA = clamp(a, 0.0, 1.0);
}
