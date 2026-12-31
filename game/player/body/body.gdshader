shader_type spatial;
// One material per body. The finish comes from the vertex colour, so edges stay as sharp as the mesh.
// COLOR: R glow, G finish code, B edge light. light_tex: R occlusion, G glow falling on the plates.
stencil_mode write, compare_always, 1;
#include "res://player/body/bones.gdshaderinc"
#include "res://player/body/gloss.gdshaderinc"

uniform sampler2D light_tex : hint_default_white, filter_linear_mipmap;
uniform vec3 armor_color : source_color = vec3(0.055, 0.056, 0.064);
uniform vec3 plate_color : source_color = vec3(0.026, 0.0265, 0.031);
uniform vec3 accent_color : source_color = vec3(0.24, 0.002, 0.004);
uniform vec3 edge_color : source_color = vec3(0.50, 0.52, 0.58);
uniform vec3 mech_color : source_color = vec3(0.016, 0.016, 0.018);
// Engraved lines: light on black armour, dark on white.
uniform vec3 line_color : source_color = vec3(0.15, 0.155, 0.17);
uniform vec3 steel_color : source_color = vec3(0.24, 0.25, 0.27);
uniform vec3 glow_color : source_color = vec3(1.0, 0.03, 0.015);
uniform vec3 flame_color : source_color = vec3(1.0, 0.20, 0.04);
uniform float armor_metal = 0.35;
uniform float armor_rough = 0.16;
uniform float plate_rough = 0.20;
uniform float coat = 0.30;
uniform float coat_rough = 0.22;
uniform float edge_gain = 1.0;
uniform float glow_energy = 2.6;
uniform float spill = 0.55;
uniform float rim_gain = 0.10;
// Against black the armour needs an outline of its own: a dark grey lift where it turns away. So faint
// (about sRGB 40 at most) that it is lost on a bright surface.
uniform vec3 lift_color : source_color = vec3(0.24, 0.26, 0.30);
uniform float lift = 0.0;
uniform float glow_boost = 1.0;
// 1 alive, 0 powered down.
uniform float power = 1.0;
// Share of the body already gone after a power-down.
uniform float gone = 0.0;
// Booster flames as lights: place in body space and strength.
uniform vec4 jets[2];
varying vec3 place;

void vertex() {
	move_part(UV2.x, VERTEX, NORMAL);
	place = VERTEX;
}

void fragment() {
	if (gone > 0.0 && noise_at(FRAGCOORD.xy) < gone) {
		discard;
	}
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
	// Bright edges are for near and middle range; far away they would only shimmer.
	float far = smoothstep(7.0, 28.0, -VERTEX.z);
	float edge = COLOR.b * edge_gain * (1.0 - 0.7 * far);
	// An edge seen from the side is thinner than a pixel; fade it before it breaks into dots.
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	edge *= smoothstep(0.10, 0.50, facing);
	float thin = COLOR.b * (1.0 - smoothstep(0.10, 0.50, facing));
	vec3 base = armor_color * armor + plate_color * plate + accent_color * accent + steel_color * steel + mech_color * mech + line_color * line * (1.0 - 0.8 * far);
	base = mix(base, edge_color, edge);
	// The baked occlusion shades crevices only: spread over a whole plate it reads as grime.
	float open = smoothstep(0.0, 0.55, light.r);
	// Polished surfaces: the plates and bare steel. Joints, cloth and rubber stay matt.
	float gloss = paint + 0.7 * steel;
	vec3 way = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
	ALBEDO = base * (1.0 - glow) * mix(0.55, 1.0, open) * mix(1.0, grounded(way), paint);
	METALLIC = mix(armor_metal * paint + 0.25 * accent + 0.85 * steel + 0.15 * mech, 0.6, edge) * (1.0 - glow);
	ROUGHNESS = mix(armor_rough * (armor + accent) + plate_rough * plate + 0.24 * steel + 0.82 * mech + 0.85 * line, 0.14, edge);
	SPECULAR = mix(mix(0.6, 0.15, mech + line), 0.1, thin);
	ROUGHNESS = mix(ROUGHNESS, 0.8, thin);
	CLEARCOAT = coat * (paint - 0.6 * accent) * (1.0 - COLOR.b);
	CLEARCOAT_ROUGHNESS = coat_rough;
	AO = mix(0.35, 1.0, open);
	AO_LIGHT_AFFECT = 0.4;
	float rim = pow(1.0 - facing, 3.5) * (1.0 - COLOR.b);
	vec3 fire = vec3(0.0);
	if (jets[0].w + jets[1].w > 0.01) {
		vec3 normal = mat3(INV_VIEW_MATRIX) * NORMAL;
		for (int i = 0; i < 2; i++) {
			vec3 to = jets[i].xyz - place;
			float near = dot(to, to);
			fire += jets[i].w * max(dot(normal, to) / sqrt(near), 0.0) * max(0.0, 1.0 - near * 2.4) / (1.0 + near * 30.0) * flame_color;
		}
	}
	float turned = 1.0 - facing;
	vec3 polish = mirrored(way, facing, mix(ROUGHNESS, 0.45, far), base, METALLIC) * gloss * open * (1.0 - glow) * (1.0 - 0.5 * thin);
	EMISSION = polish * power + base * glaze * paint * (1.0 - glow) * open * power + glow_color * (glow_energy * glow + spill * light.g * light.g * (1.0 - glow)) * glow_boost * power + edge_color * paint * rim * rim_gain * light.r + fire * (0.06 + base * 2.0) * light.r
		+ lift_color * lift * turned * turned * mix(0.5, 1.0, light.r) * (1.0 - glow) * power;
}
