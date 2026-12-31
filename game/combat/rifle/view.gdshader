shader_type spatial;
// Rifle, hands and forearms of the first-person view. Same finishes and colour parameters as the bodies.
// COLOR: R glow, G finish code, B edge light. light_tex: R occlusion, G glow falling on the plates.

uniform sampler2D light_tex : filter_linear_mipmap;
uniform vec3 armor_color : source_color = vec3(0.055, 0.056, 0.064);
uniform vec3 plate_color : source_color = vec3(0.026, 0.0265, 0.031);
uniform vec3 accent_color : source_color = vec3(0.24, 0.002, 0.004);
uniform vec3 edge_color : source_color = vec3(0.50, 0.52, 0.58);
uniform vec3 mech_color : source_color = vec3(0.016, 0.016, 0.018);
// Engraved lines: light on black armour, dark on white.
uniform vec3 line_color : source_color = vec3(0.15, 0.155, 0.17);
uniform vec3 steel_color : source_color = vec3(0.24, 0.25, 0.27);
uniform vec3 glow_color : source_color = vec3(1.0, 0.03, 0.015);
uniform float armor_metal = 0.35;
uniform float armor_rough = 0.42;
uniform float plate_rough = 0.46;
uniform float coat = 0.30;
uniform float coat_rough = 0.22;
uniform float edge_gain = 1.0;
uniform float glow_energy = 2.6;
uniform float spill = 0.55;
uniform float rim_gain = 0.10;
// The low warm sun bronzes black at this distance; less gloss on the paint keeps it black.
uniform float paint_gloss = 0.35;
// Sky, ground and a strip light mirrored in the satin: keeps the facets apart in shade.
uniform float mirror = 1.0;
// 0.25 while the model is held, 1 for the magazine that falls into the world.
uniform float near_clip = 0.25;
uniform float barrel_heat = 0.0;
// While the weapon is being drawn: three rows per piece, COLOR.a naming the piece. See weapons/assembly.gd.
uniform bool assembling = false;
uniform vec4 pieces[30];
varying float local_z;

void vertex() {
	local_z = VERTEX.z;
	if (assembling) {
		int row = int((1.0 - COLOR.a) * 32.0 + 0.5) * 3;
		vec4 at = vec4(VERTEX, 1.0);
		VERTEX = vec3(dot(pieces[row], at), dot(pieces[row + 1], at), dot(pieces[row + 2], at));
		NORMAL = normalize(vec3(dot(pieces[row].xyz, NORMAL), dot(pieces[row + 1].xyz, NORMAL), dot(pieces[row + 2].xyz, NORMAL)));
	}
	Z_CLIP_SCALE = near_clip;
}

void fragment() {
	vec2 light = texture(light_tex, UV).rg;
	float code = COLOR.g;
	float armor = step(0.9, code);
	float plate = step(0.7, code) - armor;
	float accent = step(0.5, code) - armor - plate;
	float steel = step(0.3, code) - armor - plate - accent;
	float mech = step(0.1, code) - armor - plate - accent - steel;
	float line = 1.0 - step(0.1, code);
	float paint = armor + plate + accent;
	float glow = step(0.5, COLOR.r);
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// An edge seen from the side is thinner than a pixel; fade it before it breaks into dots.
	float seen = smoothstep(0.10, 0.50, facing);
	float edge = COLOR.b * edge_gain * seen;
	float thin = COLOR.b * (1.0 - seen);
	vec3 base = armor_color * armor + plate_color * plate + accent_color * accent + steel_color * steel + mech_color * mech + line_color * line;
	base = mix(base, edge_color, edge) * (1.0 - glow);
	float shade = mix(0.45, 1.0, light.r);
	float metal = mix(armor_metal * paint + 0.25 * accent + 0.85 * steel + 0.15 * mech, 0.6, edge) * (1.0 - glow);
	float rough = mix(armor_rough * (armor + accent) + plate_rough * plate + 0.30 * steel + 0.72 * mech + 0.8 * line, 0.34, edge);
	rough = mix(rough, 0.8, thin);
	ALBEDO = base * shade;
	METALLIC = mix(metal, metal * paint_gloss, paint * (1.0 - COLOR.b));
	ROUGHNESS = rough;
	SPECULAR = mix(mix(mix(0.5, 0.2, mech), 0.5 * paint_gloss, paint * (1.0 - COLOR.b)), 0.1, thin);
	CLEARCOAT = coat * paint_gloss * (paint - 0.6 * accent) * (1.0 - COLOR.b);
	CLEARCOAT_ROUGHNESS = coat_rough;
	AO = light.r;
	AO_LIGHT_AFFECT = 0.55;

	vec3 bounce = reflect(-VIEW, NORMAL);
	vec3 world = mat3(INV_VIEW_MATRIX) * bounce;
	float blur = 0.10 + rough * rough * 1.4;
	vec3 around = mix(vec3(0.035, 0.032, 0.030), mix(vec3(0.52, 0.55, 0.60), vec3(0.24, 0.27, 0.33), clamp(world.y, 0.0, 1.0)), smoothstep(-blur, blur, world.y));
	around += vec3(0.75, 0.80, 0.88) * smoothstep(0.28 + blur, 0.0, abs(dot(bounce, vec3(0.45, -0.80, 0.40)) - 0.05)) * step(0.0, bounce.y + bounce.z);
	vec3 f0 = mix(vec3(0.04), base, metal) + 0.03 * coat * paint;
	vec3 sheen = around * (f0 + (max(vec3(1.0 - rough), f0) - f0) * pow(1.0 - facing, 5.0)) * (1.2 - rough) * light.r * light.r * mirror;
	float rim = pow(1.0 - facing, 3.5) * (1.0 - COLOR.b);
	EMISSION = glow_color * (glow_energy * glow + spill * light.g * light.g * (1.0 - glow)) + edge_color * paint * rim * rim_gain * light.r + sheen * (1.0 - glow);
	if (barrel_heat > 0.0 && local_z < -0.455) {
		float barrel = smoothstep(0.455, 0.572, -local_z) * (1.0 - 0.35 * smoothstep(0.648, 0.675, -local_z));
		float hot_metal = mech * 0.76 + steel * (0.32 + 0.40 * rim) + line * 0.18;
		vec3 hot = mix(vec3(0.55, 0.035, 0.012), vec3(1.08, 0.21, 0.040), barrel_heat);
		EMISSION += hot * barrel * hot_metal * barrel_heat;
	}
}
