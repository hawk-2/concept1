// The cyborg bodies' finish and colour parameters, read from the vertex colour.
// COLOR: R glow, G finish code (1 armour, 0.8 second plate, 0.6 accent, 0.4 steel, 0.2 mechanics), B edge light.
#include "res://player/body/gloss.gdshaderinc"
uniform vec3 armor_color : source_color = vec3(0.055, 0.056, 0.064);
uniform vec3 plate_color : source_color = vec3(0.026, 0.0265, 0.031);
uniform vec3 accent_color : source_color = vec3(0.24, 0.002, 0.004);
uniform vec3 edge_color : source_color = vec3(0.50, 0.52, 0.58);
uniform vec3 mech_color : source_color = vec3(0.016, 0.016, 0.018);
uniform vec3 line_color : source_color = vec3(0.15, 0.155, 0.17);
uniform vec3 steel_color : source_color = vec3(0.24, 0.25, 0.27);
uniform vec3 glow_color : source_color = vec3(1.0, 0.03, 0.015);
uniform float armor_metal = 0.35;
uniform float armor_rough = 0.16;
uniform float plate_rough = 0.20;
uniform float edge_gain = 1.0;
uniform float glow_energy = 2.6;
uniform float rim_gain = 0.10;
uniform float z_clip = 1.0;
// A reaching arm is cut off this close to the eye.
uniform float near_cut = 0.0;

#ifndef ARM_OWN_VERTEX
void vertex() {
	// Flying arms are squashed towards the eye, as the rifle is, so walls cannot swallow them.
	Z_CLIP_SCALE = z_clip;
}
#endif

void paint(vec4 zone, vec3 normal, vec3 view, mat4 inv_view, out vec3 albedo, out float metal, out float rough, out float spec, out vec3 emit) {
	float code = zone.g;
	float armor = step(0.9, code);
	float plate = step(0.7, code) - armor;
	float accent = step(0.5, code) - armor - plate;
	float steel = step(0.3, code) - armor - plate - accent;
	float mech = step(0.1, code) - armor - plate - accent - steel;
	float line = 1.0 - step(0.1, code);
	float paint_zone = armor + plate + accent;
	float glow = step(0.5, zone.r);
	float facing = clamp(dot(normal, view), 0.0, 1.0);
	float edge = zone.b * edge_gain * smoothstep(0.10, 0.50, facing);
	vec3 base = armor_color * armor + plate_color * plate + accent_color * accent + steel_color * steel + mech_color * mech + line_color * line;
	vec3 way = mat3(inv_view) * reflect(-view, normal);
	base = mix(base, edge_color, edge);
	albedo = base * (1.0 - glow) * mix(1.0, grounded(way), paint_zone);
	metal = mix(armor_metal * paint_zone + 0.25 * accent + 0.85 * steel + 0.15 * mech, 0.6, edge) * (1.0 - glow);
	rough = mix(armor_rough * (armor + accent) + plate_rough * plate + 0.24 * steel + 0.82 * mech + 0.85 * line, 0.14, edge);
	spec = mix(0.6, 0.15, mech + line);
	// A thin edge sheen keeps the dark plates readable against dark walls.
	float rim = pow(1.0 - facing, 3.5) * (1.0 - zone.b);
	emit = glow_color * glow_energy * glow + edge_color * paint_zone * rim * rim_gain
		+ base * glaze * paint_zone * (1.0 - glow) + mirrored(way, facing, rough, base, metal) * (paint_zone + 0.7 * steel) * (1.0 - glow);
}
