shader_type spatial;
// A slab of sunlit dust between buildings, faded softly where it meets anything.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler3D noise : filter_linear, repeat_enable;
uniform vec3 color : source_color = vec3(1.0, 0.68, 0.40);
uniform float strength = 0.22;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 view = INV_PROJECTION_MATRIX * vec4(vec3(SCREEN_UV, textureLod(depth_tex, SCREEN_UV, 0.0).r) * 2.0 - 1.0, 1.0);
	float behind = VERTEX.z - view.z / view.w;
	float soft = clamp(behind / 1.2, 0.0, 1.0) * smoothstep(1.5, 6.0, -VERTEX.z);
	// Dust only shows against walls and ground, never as a streak on open sky.
	soft *= smoothstep(-90.0, -55.0, view.z / view.w);
	float across = sin(UV.y * 3.14159);
	float along = smoothstep(0.0, 0.3, UV.x) * smoothstep(1.0, 0.55, UV.x);
	// The quad is two crossed blades; hide whichever is seen edge on.
	float face = abs(dot(NORMAL, VIEW));
	face *= face;
	float streak = textureLod(noise, vec3(UV.y * 1.7, world_pos.x * 0.03 - TIME * 0.008, world_pos.z * 0.11), 0.0).b;
	ALBEDO = color * strength * soft * across * across * along * face * smoothstep(0.15, 0.85, streak);
}
