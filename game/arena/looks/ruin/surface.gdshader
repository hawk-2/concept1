shader_type spatial;
// The yard wall, rubble and lamp fittings. COLOR = (kind, tint, unused, baked occlusion).

#include "common.gdshaderinc"

// Small pieces skip the extra reads that only show on broad walls.
uniform bool small_piece = false;
// Parallax strength, 0 to 1. ruin_tuning.gd lowers it with the speed of the view.
uniform float parallax = 1.0;

varying vec3 world_pos;
varying vec3 world_normal;
varying flat float v_kind;
varying flat float v_tint;

const float TILE[8] = float[](2.3, 1.9, 2.6, 1.7, 1.5, 1.8, 2.4, 1.6);
// Relief in metres for close-range parallax.
const float RELIEF[8] = float[](0.016, 0.045, 0.01, 0.004, 0.008, 0.05, 0.02, 0.03);
const vec3 TINT[8] = vec3[](
	vec3(0.93, 0.87, 0.74), vec3(0.80, 0.66, 0.47), vec3(0.58, 0.66, 0.58), vec3(0.60, 0.68, 0.76),
	vec3(0.33, 0.13, 0.095), vec3(0.17, 0.30, 0.31), vec3(0.42, 0.35, 0.21), vec3(0.36, 0.40, 0.43));

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
	v_kind = floor(COLOR.r * 255.0 + 0.5);
	v_tint = floor(COLOR.g * 255.0 + 0.5);
}

void fragment() {
	int kind = int(v_kind + 0.5);
	int tint_id = int(v_tint + 0.5);
	vec3 n = normalize(world_normal);
	bool top = abs(n.y) > 0.7;
	vec3 t;
	vec3 b;
	if (top) {
		t = vec3(1.0, 0.0, 0.0);
		b = vec3(0.0, 0.0, -1.0);
	} else if (abs(n.x) > abs(n.z)) {
		t = vec3(0.0, 0.0, -sign(n.x));
		b = vec3(0.0, 1.0, 0.0);
	} else {
		t = vec3(sign(n.z), 0.0, 0.0);
		b = vec3(0.0, 1.0, 0.0);
	}
	vec2 block = floor((world_pos.xz + 6.0) / 12.0);
	vec2 p = vec2(dot(world_pos, t), -dot(world_pos, b));
	vec2 shifted = p + fract(block * vec2(0.37, 0.71)) * 3.0;
	vec3 to_eye = CAMERA_POSITION_WORLD - world_pos;
	float dist = length(to_eye);
	vec3 view_dir = to_eye / max(dist, 0.001);

	vec4 broad = texture(noise_tex, p * 0.043 + block * 0.19 + n.x * 0.31);
	vec4 chip = texture(noise_tex, p * 0.29);
	// R occlusion, G erosion, B runoff, A grime.
	float low = 1.0 - smoothstep(0.0, 0.55, world_pos.y - (broad.r - 0.5) * 0.8);
	vec4 m = vec4(mix(1.0, 0.62, exp(-max(world_pos.y, 0.0) / 0.22)),
		broad.r * 1.5 - 0.36 + low * 0.2,
		smoothstep(0.62, 1.0, texture(noise_tex, p * vec2(0.21, 0.09)).g) * (top ? 0.0 : 0.3),
		max(low * 0.8, smoothstep(0.6, 0.9, broad.a) * 0.4));

	// Which material shows: the finish, or what lies beneath where erosion took it off.
	float wear = m.g + (chip.r - 0.5) * 0.6 + (chip.b - 0.5) * 0.09;
	int finish = 2;
	int beneath = 5;
	vec3 finish_tint = vec3(0.82, 0.80, 0.76);
	vec3 beneath_tint = vec3(0.85);
	float threshold = 0.66;
	if (kind == 2) {
		finish = 1;
		finish_tint = vec3(0.90, 0.80, 0.74);
		threshold = 0.76;
	} else if (kind == 3) {
		finish = 3;
		beneath = 4;
		finish_tint = TINT[tint_id] * 1.3;
		beneath_tint = vec3(0.92, 0.78, 0.66);
		threshold = 0.74;
	} else if (kind == 4) {
		finish = 2;
	} else if (kind == 6) {
		finish = 4;
		beneath = 4;
		beneath_tint = vec3(0.6);
	} else if (kind == 7) {
		finish = 5;
		finish_tint = vec3(0.78, 0.70, 0.62);
	}
	float damage = smoothstep(threshold - 0.012, threshold + 0.012, wear);
	int layer = damage > 0.5 ? beneath : finish;

	vec2 uv = shifted / TILE[layer];
	vec2 gx = dFdx(p) / TILE[layer];
	vec2 gy = dFdy(p) / TILE[layer];
	// Parallax only near the camera, fading out so distant walls stay cheap. Two
	// offset-limited steps are enough for a few centimetres of relief.
	float near = (1.0 - smoothstep(4.0, 6.5, dist)) * parallax;
	if (near > 0.0 && !small_piece && !top && RELIEF[layer] > 0.005) {
		vec3 ts = vec3(dot(view_dir, t), dot(view_dir, b), dot(view_dir, n));
		vec2 reach = vec2(-ts.x, ts.y) / max(ts.z, 0.45) * RELIEF[layer] * near / TILE[layer];
		vec2 flat_uv = uv;
		float depth = 1.0 - textureGrad(layers_arm, vec3(uv, float(layer)), gx, gy).b;
		uv = flat_uv + reach * depth;
		depth = mix(depth, 1.0 - textureGrad(layers_arm, vec3(uv, float(layer)), gx, gy).b, 0.5);
		uv = flat_uv + reach * depth;
	}

	vec3 color = textureGrad(layers_color, vec3(uv, float(layer)), gx, gy).rgb;
	vec3 arm = textureGrad(layers_arm, vec3(uv, float(layer)), gx, gy).rgb;
	vec2 bump = textureGrad(layers_normal, vec3(uv, float(layer)), gx, gy).rg * 2.0 - 1.0;
	// A second, rotated read breaks the repeat on the smooth finishes.
	if (!small_piece && layer == 2) {
		vec2 other = vec2(uv.y, -uv.x) * 0.71 + vec2(0.37, 0.13);
		vec3 second = textureGrad(layers_color, vec3(other, float(layer)),
			vec2(gx.y, -gx.x) * 0.71, vec2(gy.y, -gy.x) * 0.71).rgb;
		color = mix(color, second, smoothstep(0.35, 0.65, broad.a));
	}
	float rough = arm.g;
	float metal = 0.0;
	color *= damage > 0.5 ? beneath_tint : finish_tint;
	if (layer == 1) {
		color = mix(color, vec3(dot(color, vec3(0.3, 0.59, 0.11))), 0.22);
	}

	if (layer == 3) {
		rough = mix(0.42, 0.62, arm.g);
		metal = 0.15;
		// Painted sheet: faded patches and bare bright metal along chipped edges.
		color = mix(color, color * 1.45 + 0.02, smoothstep(0.55, 0.85, broad.r) * 0.6);
		float bare = smoothstep(threshold - 0.09, threshold - 0.02, wear) * (1.0 - damage);
		color = mix(color, vec3(0.36, 0.34, 0.31), bare * smoothstep(0.42, 0.66, chip.b));
		metal = mix(metal, 0.9, bare);
		rough = mix(rough, 0.32, bare);
	} else if (layer == 4) {
		metal = mix(0.7, 0.3, arm.g);
		rough = clamp(arm.g * 0.75, 0.3, 0.8);
		if (kind == 6) {
			color = mix(vec3(0.075, 0.07, 0.065), color * 0.7, smoothstep(0.35, 0.7, chip.r));
			rough = mix(0.52, rough, smoothstep(0.35, 0.7, chip.r));
			metal = 0.55;
		}
	}
	if (kind == 2 && damage < 0.5) {
		// Remains of an old lime wash on the lower storeys.
		float wash = smoothstep(0.34, 0.24, wear) * smoothstep(7.0, 2.5, world_pos.y);
		color = mix(color, TINT[tint_id] * (0.35 + 1.6 * dot(color, vec3(0.33))), wash * 0.8);
	}
	// Broad variation, runoff and grime.
	color *= 0.74 + 0.52 * broad.a;
	color *= mix(vec3(1.0), vec3(1.08, 0.98, 0.88), broad.r - 0.4);
	float runoff = m.b;
	if (kind == 3 || kind == 6) {
		float rust = clamp(runoff * 0.95, 0.0, 1.0) * (0.55 + 0.45 * chip.b);
		color = mix(color, vec3(0.20, 0.072, 0.018), rust);
		rough = mix(rough, 0.72, rust);
		metal *= 1.0 - rust * 0.8;
	} else {
		color *= mix(vec3(1.0), vec3(0.34, 0.29, 0.23), clamp(runoff * 1.25, 0.0, 1.0));
		rough -= runoff * 0.18;
	}
	float grime = m.a * (0.6 + 0.8 * chip.b);
	color = mix(color, color * vec3(0.42, 0.37, 0.28) + vec3(0.006, 0.005, 0.003), clamp(grime, 0.0, 1.0));

	float ao = m.r * mix(1.0, arm.r, 0.85) * COLOR.a;
	color *= mix(1.0, ao, 0.35);

	float close = 1.0 - smoothstep(2.0, 4.5, dist);
	if (close > 0.0 && !small_piece) {
		vec2 fine = textureGrad(layers_normal, vec3(shifted * 1.9, 2.0),
			dFdx(p) * 1.9, dFdy(p) * 1.9).rg * 2.0 - 1.0;
		bump += fine * 0.55 * close;
		float grain = texture(noise_tex, p * 1.9).b;
		color *= 1.0 + (grain - 0.5) * 0.3 * close;
	}

	vec3 normal = n + t * bump.x + b * bump.y;
	ALBEDO = color;
	ROUGHNESS = clamp(rough, 0.035, 1.0);
	METALLIC = metal;
	SPECULAR = 0.4;
	AO = ao;
	AO_LIGHT_AFFECT = 0.3;
	NORMAL = normalize(mat3(VIEW_MATRIX) * normalize(normal));
}
