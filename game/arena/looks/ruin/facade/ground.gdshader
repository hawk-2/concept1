shader_type spatial;
// Silt that thins out into single grains, and the plants that stand in it. COLOR = (layer, tint, unused, cover or dryness).
render_mode ambient_light_disabled, cull_disabled, specular_disabled;

uniform sampler2DArray scan_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray scan_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D light_map : filter_linear_mipmap, repeat_disable;
uniform sampler2D weeds : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 ambient = vec3(0.355, 0.375, 0.425);
uniform float open_wall = 0.17;
uniform bool clay = false;

varying flat float v_layer;
varying flat float v_tint;
varying float v_cover;

void vertex() {
	v_layer = floor(COLOR.r * 16.0);
	v_tint = COLOR.g * 2.0;
	v_cover = COLOR.a;
}

void fragment() {
	vec3 baked = texture(light_map, UV2).rgb;
	vec3 light = min(baked * baked / open_wall, vec3(1.6)) + 0.25;
	vec3 color;
	if (v_layer > 14.5) {
		vec4 leaf = texture(weeds, UV);
		if (leaf.a < 0.4) {
			discard;
		}
		color = leaf.rgb * v_tint;
		float grey = dot(color, vec3(0.3, 0.6, 0.1));
		color = mix(color, min(grey, 0.16) * vec3(1.35, 1.10, 0.72), 0.25 + v_cover * 0.55) * 0.75 * mix(0.5, 1.0, smoothstep(1.0, 0.5, fract(UV.y * 2.0)));
		NORMAL = normalize(mat3(VIEW_MATRIX) * vec3(0.0, 1.0, 0.0));
	} else {
		color = texture(scan_color, vec3(UV, 9.0)).rgb;
		vec3 bump = texture(scan_normal, vec3(UV, 9.0)).rgb;
		float fine = texture(scan_color, vec3(UV * 2.7, 11.0)).g;
		if (v_cover * 1.75 + bump.b * 0.55 + fine * 1.2 < 0.80) {
			discard;
		}
		float grey = dot(color, vec3(0.3, 0.6, 0.1));
		color = mix(vec3(grey), color, 0.7) * vec3(0.60, 0.55, 0.47) * v_tint;
		// Moss and black silt close to the wall.
		color = mix(color, vec3(0.045, 0.050, 0.025), smoothstep(0.75, 1.0, v_cover) * (1.0 - bump.b) * 0.8);
		NORMAL = normalize(NORMAL + TANGENT * (bump.r * 2.0 - 1.0) + BINORMAL * (bump.g * 2.0 - 1.0));
	}
	if (clay) {
		color = vec3(0.3);
	}
	ALBEDO = color;
	EMISSION = color * light * ambient;
	ROUGHNESS = 1.0;
	AO = clamp(dot(light, vec3(0.4)), 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.45;
}
