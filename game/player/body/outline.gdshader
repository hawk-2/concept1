shader_type spatial;
// Low-poly shell pushed out by a fixed number of pixels. The body's stencil keeps only the outer line.
// The strength of this line is a rule of the game, not a setting.
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;
stencil_mode read, compare_not_equal, 1;
#include "res://player/body/bones.gdshaderinc"

uniform vec3 color : source_color = vec3(0.93, 0.04, 0.03);
uniform float width_px = 4.8; // at 1080 lines
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
varying vec2 offset_uv;
varying float view_z;

void vertex() {
	move_part(UV2.x, VERTEX, NORMAL);
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec4 clip = PROJECTION_MATRIX * view;
	vec4 along = PROJECTION_MATRIX * vec4(normalize(mat3(MODELVIEW_MATRIX) * NORMAL), 0.0);
	vec2 dir = normalize((along.xy * clip.w - clip.xy * along.w) * VIEWPORT_SIZE + vec2(1e-6));
	float px = width_px * VIEWPORT_SIZE.y / 1080.0;
	clip.xy += dir * px * 2.0 / VIEWPORT_SIZE * clip.w;
	offset_uv = dir * px / VIEWPORT_SIZE;
	view_z = -view.z;
	POSITION = clip;
}

void fragment() {
	// Only beside a body pixel that is really visible: the line never leaks round cover.
	vec2 src = SCREEN_UV - offset_uv;
	vec4 at = INV_PROJECTION_MATRIX * vec4(vec3(src, textureLod(depth_tex, src, 0.0).r) * 2.0 - 1.0, 1.0);
	if (-at.z / at.w < view_z - 0.5) {
		discard;
	}
	ALBEDO = color;
	ALPHA = 1.0;
}
