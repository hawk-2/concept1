shader_type spatial;
// Street, pavements and the yards beyond the wall, with standing water.

#include "common.gdshaderinc"

uniform bool outskirts = false;
// Planar mirror of the street level, set by water_reflection.gd. Without it a sky colour reflects.
// The picture is sampled where the mirror camera drew it, which may be a frame or two old.
uniform bool use_mirror = false;
uniform mat4 mirror_vp = mat4(1.0);
uniform vec3 sky_low : source_color = vec3(0.36, 0.35, 0.36);
uniform vec3 sky_high : source_color = vec3(0.24, 0.255, 0.28);
uniform sampler2D mirror_tex : source_color, filter_linear_mipmap, repeat_disable;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	vec3 to_eye = CAMERA_POSITION_WORLD - world_pos;
	float dist = length(to_eye);
	vec3 view_dir = to_eye / max(dist, 0.001);
	vec4 broad = texture(noise_tex, p * 0.047);
	vec4 chip = texture(noise_tex, p * 0.31);
	vec2 cell = abs(mod(p + 6.0, 12.0) - 6.0);
	float edge = max(cell.x, cell.y);

	vec2 coal = p - vec2(-24.0, 0.0);
	vec2 dock = p - vec2(24.0, 24.0);
	bool rail_yard = !outskirts && abs(coal.x) < 4.55 && abs(coal.y) < 5.7;
	bool turning_yard = !outskirts && abs(dock.x) < 5.7 && abs(dock.y) < 5.7;
	bool yard = rail_yard || turning_yard;
	bool pavement = !outskirts && !yard && edge < 4.5;
	float layer = rail_yard ? 5.0 : (pavement || turning_yard ? 2.0 : 6.0);
	float tile = pavement ? 2.2 : 2.6;
	vec2 uv = p / tile;
	vec2 gx = dFdx(uv);
	vec2 gy = dFdy(uv);
	float near = 1.0 - smoothstep(5.0, 9.0, dist);
	if (near > 0.0 && !pavement && !yard) {
		vec2 reach = -view_dir.xz / max(view_dir.y, 0.3) * 0.028 * near / tile;
		float shift = textureGrad(layers_arm, vec3(uv, layer), gx, gy).b - 0.5;
		uv += reach * -shift;
	}
	vec3 color = textureGrad(layers_color, vec3(uv, layer), gx, gy).rgb;
	vec3 arm = textureGrad(layers_arm, vec3(uv, layer), gx, gy).rgb;
	vec2 bump = textureGrad(layers_normal, vec3(uv, layer), gx, gy).rg * 2.0 - 1.0;
	float rough = arm.g;
	float ao = mix(1.0, arm.r, 0.8);

	// Grit and broken masonry washed into the gutters and against the walls.
	float rubble_mask = outskirts ? smoothstep(0.52, 0.62, broad.r) :
		smoothstep(0.55, 0.68, broad.r + (chip.r - 0.5) * 0.5 +
		(1.0 - smoothstep(0.0, 0.55, abs(edge - 4.0))) * 0.3);
	if (rubble_mask > 0.001) {
		vec2 ruv = p / 1.7;
		vec2 rx = dFdx(ruv);
		vec2 ry = dFdy(ruv);
		color = mix(color, textureGrad(layers_color, vec3(ruv, 5.0), rx, ry).rgb * vec3(0.8, 0.72, 0.62), rubble_mask);
		bump = mix(bump, textureGrad(layers_normal, vec3(ruv, 5.0), rx, ry).rg * 2.0 - 1.0, rubble_mask);
		rough = mix(rough, 0.95, rubble_mask);
	}

	float contact = 1.0;
	if (!outskirts) {
		if (pavement) {
			vec2 slab = abs(fract(p / 1.22) - 0.5);
			// Joints only run across the pavement: one along it would leave a pale sliver at the kerb.
			float joint = 1.0 - smoothstep(0.006, 0.02, cell.x > cell.y ? slab.y : slab.x);
			color *= (0.78 + 0.3 * chip.a) * (1.0 - joint * 0.55);
			float curb = smoothstep(4.34, 4.37, edge);
			color *= 1.0 + curb * 0.12;
			bump.y += joint * 0.35;
		} else {
			color *= 0.78;
			// Gutter shade below the kerb.
			color *= mix(0.45, 1.0, smoothstep(4.5, 4.72, edge));
		}
		contact = mix(0.45, 1.0, smoothstep(4.0, 4.5, edge));
		float dash = 1.0 - smoothstep(0.025, 0.05, abs(edge - 5.94));
		dash *= smoothstep(0.82, 0.90, min(cell.x, cell.y)) * (1.0 - smoothstep(2.25, 2.36, min(cell.x, cell.y)));
		color = mix(color, vec3(0.36, 0.28, 0.11), dash * smoothstep(0.38, 0.62, chip.r) * 0.8);
	} else {
		float ring = max(abs(p.x), abs(p.y));
		float paint = (1.0 - smoothstep(0.025, 0.12, abs(ring - 36.0))) *
			step(0.5, fract(min(abs(p.x), abs(p.y)) * 0.23));
		color = color * 0.7 + vec3(0.07, 0.055, 0.03) * paint;
	}
	if (rail_yard) {
		float line = abs(abs(coal.x + 0.3) - 0.67);
		float rail = 1.0 - smoothstep(0.033, 0.057, line);
		float ties = 1.0 - smoothstep(0.11, 0.14, abs(fract(coal.y / 0.67) - 0.5) * 0.67);
		float bed = 1.0 - smoothstep(0.85, 1.45, abs(coal.x + 0.3));
		color = mix(color * (0.87 + chip.r * 0.20), vec3(0.081, 0.055, 0.041), ties * bed * 0.72);
		color = mix(color, vec3(0.29, 0.25, 0.19), rail * (0.56 + 0.42 * chip.g));
		contact = 1.0;
	}
	if (turning_yard) {
		float curve = 1.0 - smoothstep(0.035, 0.11, abs(length(dock + vec2(0.85, 0.0)) - 3.7));
		color = mix(color * 1.18, vec3(0.47, 0.34, 0.16), curve * smoothstep(0.36, 0.62, chip.r));
		contact = 1.0;
	}
	color *= 0.72 + 0.56 * broad.a;

	// Pools sit in the low ground; a damp dark rim surrounds each one.
	float low = broad.r * 0.35 + texture(noise_tex, p * 0.083 + 0.53).r * 0.65 + (chip.r - 0.5) * 0.09 - arm.b * 0.05;
	if (!outskirts) {
		low += (1.0 - smoothstep(0.0, 0.35, abs(edge - 4.75))) * 0.1 - rubble_mask * 0.12;
		low -= pavement ? 0.14 : 0.0;
	} else {
		low -= 0.05;
	}
	float damp = smoothstep(0.40, 0.51, low);
	float water = smoothstep(0.515, 0.535, low);
	color *= mix(1.0, 0.5, damp);
	rough = mix(rough, 0.3, damp * 0.8);
	color = mix(color, color * 0.3, water);
	rough = mix(rough, 0.03, water);
	ao = mix(ao, 1.0, water);

	vec3 normal = vec3(bump.x, 1.0, -bump.y);
	vec2 slope = vec2(0.0);
	if (water > 0.0) {
		slope = water_ripple(p, TIME);
		normal = mix(normal, vec3(slope.x, 1.0, slope.y), water);
	}
	ALBEDO = color * mix(1.0, contact, 0.8);
	ROUGHNESS = clamp(rough, 0.03, 1.0);
	SPECULAR = mix(0.35, 0.5, water);
	AO = ao * contact;
	AO_LIGHT_AFFECT = 0.3;
	NORMAL = normalize(mat3(VIEW_MATRIX) * normalize(normal));
	if (water > 0.0) {
		float fresnel = 0.03 + 0.97 * pow(1.0 - clamp(view_dir.y, 0.0, 1.0), 5.0);
		float amount = water * clamp(fresnel * 2.0 + 0.55, 0.0, 0.95);
		// A plain sky colour without a mirror picture, and a floor under dark reflections.
		vec3 seen = mix(sky_low, sky_high, clamp(view_dir.y * 1.6, 0.0, 1.0));
		if (use_mirror && !outskirts) {
			// Viewport textures run bottom-up here, so the screen row is flipped.
			vec4 clip = mirror_vp * vec4(world_pos, 1.0);
			vec2 at = clip.xy / clip.w * vec2(0.5, -0.5) + 0.5;
			if (clip.w > 0.0 && all(greaterThanEqual(at, vec2(0.0))) && all(lessThanEqual(at, vec2(1.0)))) {
				seen = max(seen * 0.6,
					textureLod(mirror_tex, at + slope * 0.35 / max(1.0, dist * 0.18), 0.0).rgb);
			}
		}
		// This replaces the sky reflection inside the pool.
		SPECULAR = mix(SPECULAR, 0.0, water);
		ROUGHNESS = mix(ROUGHNESS, 0.6, water);
		ALBEDO *= 1.0 - amount * 0.8;
		EMISSION = seen * amount;
	}
}
