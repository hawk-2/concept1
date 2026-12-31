shader_type spatial;
// The tube is placed here, in world space; the braid and the strips are measured in metres, so nothing
// stretches however far the cable is paid out. Three glowing strips keep one in sight from any side.
#define ARM_OWN_VERTEX
#include "res://player/climber_arms/arm_common.gdshaderinc"

uniform vec3 start;
uniform vec3 end;
uniform float sag = 0.0;
uniform float radius = 0.072;

varying float along; // metres from the claw
varying vec2 spot; // about the axis

void vertex() {
	vec3 line = end - start;
	float len = max(length(line), 0.001);
	vec3 way = line / len;
	vec3 side = normalize(cross(way, abs(way.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
	vec3 other = cross(side, way);
	float t = VERTEX.y;
	vec3 out_way = side * NORMAL.x + other * NORMAL.z;
	along = (1.0 - t) * len;
	// Kept as the tube's own point, so the seam has no wrap to smear.
	spot = NORMAL.xz;
	VERTEX = start + line * t + vec3(0.0, -sag * 4.0 * t * (1.0 - t), 0.0) + out_way * radius;
	NORMAL = out_way;
}

void fragment() {
	if (!IN_SHADOW_PASS && -VERTEX.z < near_cut) {
		discard;
	}
	float round_it = atan(spot.y, spot.x) / TAU;
	// Two crossed windings.
	float a = fract(along * 9.0 + round_it * 6.0);
	float b = fract(along * 9.0 - round_it * 6.0);
	float over = step(0.5, a) + step(0.5, b);
	float strip = 1.0 - step(0.16, abs(fract(round_it * 3.0) - 0.5));
	float code = over > 0.5 ? 0.4 : 0.2;
	// Far off the braid is finer than a pixel: it settles to one tone.
	if (fwidth(along) > 0.04) {
		code = 0.4;
	}
	vec4 zone = vec4(strip, mix(code, 0.0, strip), 0.0, 1.0);
	paint(zone, NORMAL, VIEW, INV_VIEW_MATRIX, ALBEDO, METALLIC, ROUGHNESS, SPECULAR, EMISSION);
}
