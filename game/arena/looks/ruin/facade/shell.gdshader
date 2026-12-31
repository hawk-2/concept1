shader_type spatial;
// Scanned materials on real geometry. Sky and bounce light are baked (*_light), stains are baked per
// source (*_weather). COLOR = (layer, tint, unused, extra). UV is in tiles of the scan, UV2 is the light map.
render_mode ambient_light_disabled;

#include "room.gdshaderinc"

uniform sampler2DArray scan_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray scan_normal : filter_linear_mipmap_anisotropic, repeat_enable; // rg normal, b height
uniform sampler2DArray scan_arm : filter_linear_mipmap, repeat_enable;
uniform sampler2D light_map : filter_linear_mipmap, repeat_disable; // square root of the light, a old paint
uniform sampler2D weather_map : filter_linear_mipmap, repeat_disable; // half the multiplier, a damp
uniform vec3 ambient = vec3(0.355, 0.375, 0.425); // the ruin's ambient colour times its energy, linear
uniform float open_wall = 0.17; // baked light on an unshaded wall
uniform float parallax = 1.0; // relief close to the camera; ruin_tuning.gd lowers it with the speed of the view
// Brickwork is laid from strips of the scan: per building and course, which row of the scan and how far shifted.
uniform sampler2D bond : filter_nearest, repeat_disable;
uniform int bond_row = 0;
uniform vec3 brick_tint = vec3(1.0);
uniform vec3 coat_tint = vec3(1.0);
uniform vec3 paint_color = vec3(0.36, 0.335, 0.285);
uniform float lift = 0.42; // extra fill near the ground, so a dark figure stands out in the shade
uniform bool clay = false;
uniform bool blockwork = false; // lightweight weathering for assembled structures
uniform sampler2D block_weather : filter_linear_mipmap, repeat_enable;

varying flat float v_layer;
varying flat vec2 v_param;
varying vec3 local_pos;
varying vec3 local_normal;
varying vec3 local_eye;

//                                brick  common concr  plast  sheet  timber metal  sash   door   debris rust   roof   cast   pale
const float TILE[14] = float[](   3.0,   2.31,  3.0,   3.2,   1.8,   1.57,   3.0,   3.0,   3.0,   2.0,   2.2,   2.2,   2.71,  1.69);
const float RELIEF[14] = float[](  0.014, 0.010, 0.0,   0.004, 0.0,   0.004, 0.0,   0.0,   0.0,   0.02,  0.0,   0.006, 0.0,   0.010);
const float BUMP[14] = float[](   0.85,  1.05,  0.8,   0.9,   0.45,  0.9,   0.6,   0.6,   0.8,   1.0,   0.8,   0.9,   1.0,   0.9);
const float SATURATION[14]=float[](0.66, 0.56,  0.9,   0.75,  0.40,  0.50,  0.8,   0.6,   0.7,   0.7,   0.75,  0.7,   0.45,  0.9);
const vec3 TINT[14] = vec3[](
	vec3(0.86, 0.84, 0.83), vec3(0.82, 0.78, 0.74), vec3(1.30, 1.24, 1.13), vec3(0.88, 0.83, 0.73),
	vec3(0.70, 0.70, 0.68), vec3(1.15, 1.12, 1.05), vec3(0.62, 0.64, 0.65), vec3(0.66, 0.70, 0.66),
	vec3(0.80, 0.92, 0.88), vec3(0.62, 0.58, 0.52), vec3(0.62, 0.58, 0.56), vec3(1.05, 1.02, 0.98),
	vec3(0.66, 0.64, 0.60), vec3(0.70, 0.63, 0.53));

void vertex() {
	v_layer = floor(COLOR.r * 16.0);
	v_param = vec2(COLOR.g * 2.0, COLOR.a);
	local_pos = VERTEX;
	local_normal = NORMAL;
	local_eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

void fragment() {
	int layer = int(v_layer + 0.5);
	float roof = clamp(local_normal.y, 0.0, 1.0);
	vec4 baked = blockwork ? vec4(vec3(0.42, 0.44, 0.46) + roof * 0.09, 0.0) : texture(light_map, UV2);
	vec3 light = baked.rgb * baked.rgb / open_wall;
	light *= 1.35 / (1.0 + 0.18 * light); // open roofs stay below the sky
	vec3 view_dir = normalize(local_eye - local_pos);
	if (layer == 14) {
		ALBEDO = vec3(0.0);
		SPECULAR = 0.0;
		ROUGHNESS = 1.0;
		EMISSION = v_param.y > 0.0 ? room(local_pos, -view_dir, normalize(local_normal)) : vec3(0.004);
	} else {
		float dist = length(local_eye - local_pos);
		vec2 uv = UV;
		int kind = layer == 0 ? 0 : layer == 1 ? 1 : layer == 13 ? 2 : -1;
		if (kind >= 0 && v_param.y < 0.5) {
			float courses = kind == 0 ? 39.0 : kind == 1 ? 30.0 : 22.0;
			float joint = kind == 1 ? 0.12 : 0.0; // where the bed joint sits in this scan
			float up = -UV.y * courses + joint;
			vec2 strip = texelFetch(bond, ivec2(clamp(int(floor(up)), 0, 191), bond_row * 3 + kind), 0).rg;
			uv = vec2(UV.x + strip.y, (joint - strip.x - fract(up)) / courses);
		}
		vec2 gx = dFdx(UV);
		vec2 gy = dFdy(UV);
		vec3 ng = normalize(NORMAL);
		vec3 t = normalize(TANGENT);
		vec3 b = normalize(BINORMAL);
		float close = (1.0 - smoothstep(3.0, 5.0, dist)) * parallax;
		if (!blockwork && !clay && close > 0.0 && RELIEF[layer] > 0.0) {
			vec3 ts = vec3(dot(VIEW, t), dot(VIEW, b), max(dot(VIEW, ng), 0.22));
			vec2 slide = vec2(-ts.x, ts.y) / ts.z * RELIEF[layer] / TILE[layer] * close;
			float depth = 0.0;
			for (int i = 0; i < 2; i++) {
				float want = 1.0 - textureGrad(scan_normal, vec3(uv + slide * depth, float(layer)), gx, gy).b;
				depth = mix(depth, want, 0.72);
			}
			uv += slide * depth;
		}
		vec3 color = textureGrad(scan_color, vec3(uv, float(layer)), gx, gy).rgb;
		vec3 bump = textureGrad(scan_normal, vec3(uv, float(layer)), gx, gy).rgb;
		vec3 arm = textureGrad(scan_arm, vec3(uv, float(layer)), gx, gy).rgb;
		vec4 stain;
		if (blockwork) {
			vec2 weather_uv = roof > 0.5 ? local_pos.xz * 0.19 :
				vec2(local_pos.x + local_pos.z * 0.73, local_pos.y * 0.31) * 0.26;
			vec3 wash = texture(block_weather, weather_uv + vec2(0.14, 0.52)).rgb;
			float runoff = smoothstep(0.38, 0.74, wash.r + (bump.b - 0.5) * 0.17);
			float salt = smoothstep(0.41, 0.69, wash.g) * (1.0 - runoff * 0.66);
			stain = vec4(mix(vec3(0.43, 0.41, 0.39), vec3(0.74, 0.74, 0.69), salt) *
				(0.69 + 0.35 * runoff), mix(0.31, 0.87, wash.b));
		} else {
			stain = texture(weather_map, UV2);
		}
		float grey = dot(color, vec3(0.2126, 0.7152, 0.0722));
		color = mix(vec3(grey), color, SATURATION[layer]) * TINT[layer] * v_param.x;
		color *= kind >= 0 ? brick_tint : layer == 3 ? coat_tint : vec3(1.0);
		if (layer == 4 && v_param.y > 0.5) { // sheets that have rusted right through their zinc
			vec3 rust = textureGrad(scan_color, vec3(uv * 0.8, 10.0), gx * 0.8, gy * 0.8).rgb;
			color = mix(color, rust * vec3(0.50, 0.52, 0.56) * (0.35 + 3.0 * grey) * v_param.x, 0.88);
		}
		float rough = arm.g;
		float height = bump.b;

		// Old paint survives on the sound brick faces and goes first at the joints.
		float paint = smoothstep(0.42, 0.62, baked.a * 1.15 - (1.0 - height) * 0.55 + (grey - 0.12) * 0.9);
		color = mix(color, paint_color * (0.75 + grey * 1.6), paint * 0.72);
		// Stains sink deeper into the joints than into the faces.
		float sink = 1.25 - 0.5 * height;
		if ((layer == 3 || layer == 12) && dist < 9.0) { // grain breaks up the soft edge of stains on smooth walls
			float grain = textureGrad(scan_color, vec3(uv * 5.3, 11.0), gx * 5.3, gy * 5.3).g;
			sink += (grain * 9.0 - 0.75) * (1.0 - smoothstep(5.0, 9.0, dist));
			sink = clamp(sink, 0.35, 2.2);
		}
		color *= pow(max(stain.rgb * 2.0, vec3(0.02)), vec3(sink));
		float damp = stain.a;
		rough = mix(rough, rough * 0.62, damp * 0.8);
		float pool = layer == 11 ? smoothstep(0.72, 0.9, damp + (0.5 - height) * 0.25) : 0.0; // rain water on the roof
		color *= 1.0 - 0.45 * pool;
		float moss = (1.0 - pool) * smoothstep(0.55, 0.95, damp * 1.15 - height * 0.45 + (0.5 - arm.r) * 0.3);
		color = mix(color, vec3(0.040, 0.047, 0.020), moss * 0.62);

		vec2 slope = (bump.rg * 2.0 - 1.0) * BUMP[layer] * (1.0 - pool);
		rough = mix(rough, 0.06, pool);
		float metal = layer == 6 || layer == 8 ? arm.b * 0.35 : 0.0;
		if (clay) {
			color = vec3(0.30);
			slope = vec2(0.0);
			arm = vec3(1.0, 0.9, 0.0);
			rough = 0.9;
			metal = 0.0;
		}
		vec3 n = normalize(ng + t * slope.x + b * slope.y);
		// Baked light says how much arrives; the scan's relief decides which way each grain faces the sky.
		vec3 up = normalize(mat3(VIEW_MATRIX) * vec3(0.0, 1.0, 0.0));
		vec3 sky = normalize(up * 1.1 + ng * 0.55);
		float facing = (0.42 + max(dot(n, sky), -0.3)) / (0.42 + max(dot(ng, sky), -0.3));
		light += lift * smoothstep(3.0, 0.4, local_pos.y) * smoothstep(0.25, 0.7, light);
		vec3 fill = light * ambient * clamp(facing, 0.25, 1.9) * mix(1.0, arm.r * arm.r, 0.85);
		ALBEDO = color;
		EMISSION = color * fill;
		NORMAL = n;
		ROUGHNESS = clamp(rough, 0.2, 1.0);
		METALLIC = metal;
		SPECULAR = 0.35;
		if (pool > 0.0) {
			float glance = pow(1.0 - clamp(dot(n, VIEW), 0.0, 1.0), 4.0);
			EMISSION += pool * vec3(0.19, 0.20, 0.215) * (0.12 + 0.88 * glance);
		}
		AO = clamp(dot(light, vec3(0.4)), 0.0, 1.0) * arm.r;
		AO_LIGHT_AFFECT = 0.45;
	}
}
