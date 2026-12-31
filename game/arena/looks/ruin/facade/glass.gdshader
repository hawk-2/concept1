shader_type spatial;
// Single panes, drawn as solid surfaces: the dim floor behind, the sky and the street in front and the dirt
// on the glass are all worked out here, so there is no extra pass and nothing to sort.
// COLOR = (lean, turn, kind of pane, dust). UV runs from 0 to 1 over the whole pane, broken or not.
render_mode ambient_light_disabled, specular_disabled;

#include "room.gdshaderinc"

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D light_map : filter_linear_mipmap, repeat_disable;
uniform sampler2D cloud : filter_linear_mipmap, repeat_enable; // the sky's
uniform vec4 across = vec4(6.0); // height of what stands opposite, towards +z +x -z -x
uniform vec4 gap = vec4(4.0); // and how far away it is
uniform vec3 ambient = vec3(0.355, 0.375, 0.425);
uniform float open_wall = 0.17;
uniform bool clay = false;

varying flat vec4 v_pane;
varying vec3 world_pos;
varying vec3 world_normal;
varying vec3 local_pos;
varying vec3 local_normal;
varying vec3 local_eye;

void vertex() {
	v_pane = COLOR;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = mat3(MODEL_MATRIX) * NORMAL;
	local_pos = VERTEX;
	local_normal = NORMAL;
	local_eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

// overcast.gdshader without its fine veil, with the breaks in the cloud opened up a little.
vec3 sky(vec3 d) {
	vec2 p = d.xz / (max(d.y, 0.0) + 0.32);
	float dense = textureLod(cloud, p * vec2(0.20, 0.28) + vec2(0.16, 0.63), 1.0).r;
	float clearing = pow(max(dot(normalize(vec3(-0.93, 0.16, 0.32)), d), 0.0), 10.0) * exp(-max(d.y - 0.075, 0.0) * 8.3);
	vec3 horizon = mix(vec3(0.40, 0.42, 0.455), vec3(0.95, 0.66, 0.40), clearing);
	vec3 overhead = mix(vec3(0.17, 0.19, 0.22), vec3(0.62, 0.66, 0.70), smoothstep(0.25, 0.70, dense * 0.83 + 0.08));
	return mix(horizon, overhead, smoothstep(-0.025, 0.55, d.y));
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec3 baked = texture(light_map, UV2).rgb;
	vec3 light = baked * baked / open_wall;
	vec2 id = floor(v_pane.rg * 255.0 + 0.5);
	float kind = v_pane.b;
	bool clear = kind < 0.13;
	bool bright = kind > 0.13 && kind < 0.24;
	bool washed = kind > 0.965; // whitewashed for the blackout
	float dust = clear ? 0.12 : v_pane.a;

	// Cracks run out from one point; the pieces between them no longer lie quite flat.
	vec2 bend = vec2(0.0);
	float crack = 0.0;
	if (kind > 0.26 && kind < 0.34) {
		vec2 q = UV - (0.25 + 0.5 * v_pane.rg);
		float turn = atan(q.y, q.x) / TAU + 0.5;
		float thin = 1.5 * (fwidth(UV.x) + fwidth(UV.y)) * 0.5;
		float piece = 0.0;
		for (int i = 0; i < 6; i++) {
			float k = float(i);
			float a = (k + 0.8 * hash(id + k)) / 6.0;
			a += (hash(id + floor(length(q) * 5.0) + k * 3.0) - 0.5) * 0.012; // not ruler straight
			vec2 along = -vec2(cos(a * TAU), sin(a * TAU));
			float reach = step(0.0, dot(q, along)) * step(length(q), 0.25 + 0.9 * hash(id - k));
			crack = max(crack, reach * smoothstep(thin + 0.004, 0.0, abs(q.x * along.y - q.y * along.x)));
			piece += step(a, turn);
		}
		crack *= clamp(0.006 / thin, 0.12, 1.0);
		bend = (vec2(hash(id + piece * 7.0), hash(id - piece * 5.0)) - 0.5) * 0.10;
	}

	// Each pane hangs in the putty at its own angle, and drawn glass has slow waves in it.
	vec3 n = normalize(world_normal);
	vec3 out_dir = abs(n.x) > abs(n.z) ? vec3(sign(n.x), 0.0, 0.0) : vec3(0.0, 0.0, sign(n.z));
	vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), n));
	vec2 wave = sin(UV.yx * vec2(5.0, 7.0) + UV * vec2(4.0, 3.0) + id) * 0.016;
	vec2 tilt = (v_pane.rg - 0.5) * vec2(0.20, 0.24) + wave + bend;
	tilt.x += bright ? 0.12 : 0.0;
	n = normalize(n + vec3(0.0, 1.0, 0.0) * tilt.x + side * tilt.y);
	vec3 view = normalize(world_pos - CAMERA_POSITION_WORLD);
	vec3 r = reflect(view, n);

	// What it mirrors: the dark front opposite with a paler roof line, or the open sky above it. The front
	// is taken lower than it stands, or a pane at street level would never see any sky.
	vec4 facing = max(vec4(out_dir.z, out_dir.x, -out_dir.z, -out_dir.x), 0.0);
	vec3 hit = world_pos + r * dot(gap, facing) / max(dot(r, out_dir), 0.08);
	float along_street = dot(hit, side);
	float roof = 0.7 + dot(across, facing) * 0.28 + 0.5 * step(0.55, fract(along_street * 0.13)) + 0.35 * step(0.86, fract(along_street * 0.31));
	float blur = fwidth(hit.y) + 0.10;
	float hole = step(0.35, fract(along_street / 2.6)) * step(0.4, fract(hit.y / 1.5));
	vec3 front = mix(vec3(0.060, 0.058, 0.057), vec3(0.020, 0.022, 0.026), hole);
	vec3 seen = mix(front, sky(normalize(r + vec3(0.0, 0.03, 0.0))), smoothstep(roof - blur, roof + blur, hit.y));
	float grazing = pow(1.0 - clamp(-dot(view, n), 0.0, 1.0), 3.5);
	float mirror = mix(clear ? 0.10 : bright ? 0.62 : 0.20 + 0.24 * hash(id), 1.0, grazing);

	// Dirt sits along the putty and thickest in the corners; rain leaves faint runs down the middle.
	vec2 rim = min(UV, 1.0 - UV);
	float spots = texture(noise_tex, UV * 0.23 + id * 0.071).r;
	float fine = texture(noise_tex, UV * 0.9 + id * 0.053).b;
	float runs = texture(noise_tex, vec2(UV.x * 0.55, UV.y * 0.05) + id * 0.037).r;
	float edge = 0.55 * exp(-min(rim.x, rim.y) * 17.0) + 1.1 * exp(-(rim.x + rim.y) * 6.5) + 0.35 * exp(-UV.y * 8.0);
	float dirt = edge * (0.45 + 4.0 * spots * fine) * (0.45 + 0.75 * dust);
	dirt += (0.03 + 0.22 * dust * dust) * (0.5 + spots) + 0.35 * dust * smoothstep(0.52, 0.80, runs) * (0.4 + fine);
	vec3 dirt_color = vec3(0.215, 0.210, 0.190);
	if (washed) {
		dirt = clamp(0.95 - smoothstep(0.55, 0.75, spots * 0.6 + fine * 0.5) * 0.7, 0.0, 1.0);
		dirt_color = vec3(0.30, 0.31, 0.285);
	}
	dirt = clamp(dirt, 0.0, 0.93);

	vec3 inside = clay ? vec3(0.02) : room(local_pos, normalize(local_pos - local_eye), normalize(local_normal));
	vec3 tone = mix(vec3(0.80, 0.94, 0.89), vec3(0.93, 0.95, 0.90), v_pane.g); // old glass is a little green
	float sheltered = clamp(dot(light, vec3(0.45)), 0.55, 1.0);
	ALBEDO = clay ? vec3(0.12) : dirt_color * dirt;
	ROUGHNESS = 0.9;
	EMISSION = clay ? light * 0.05 : mix(inside * tone, seen * tone * sheltered, mirror) * (1.0 - dirt)
		+ dirt_color * dirt * light * ambient + crack * vec3(0.17, 0.185, 0.19) * sheltered;
	AO = clamp(dot(light, vec3(0.36)), 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.4;
}
