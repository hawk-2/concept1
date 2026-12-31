shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;

varying vec3 local_point;
varying float profile_tone;

void vertex() {
	local_point = VERTEX;
	profile_tone = COLOR.r;
}

void fragment() {
	vec3 n = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	float softbox = pow(max(dot(n, normalize(vec3(-0.64, 0.72, 0.33))), 0.0), 5.0);
	float strip = pow(max(dot(n, normalize(vec3(0.41, 0.20, 0.89))), 0.0), 35.0);
	float bounce = max(dot(n, normalize(vec3(0.7, 0.12, -0.47))), 0.0);
	float lathe = sin(local_point.y * 17500.0) * 0.011 + sin(local_point.y * 5900.0) * 0.008;
	float patina = sin(local_point.y * 1700.0 + sin(local_point.x * 1300.0) * 1.9) * 0.027;
	vec3 brass = vec3(0.36, 0.253, 0.12) + vec3(0.49, 0.36, 0.16) * softbox;
	brass += vec3(0.46, 0.39, 0.22) * strip + vec3(0.19, 0.13, 0.061) * bounce;
	brass += lathe + patina;
	vec3 steel = vec3(0.32, 0.30, 0.24) + vec3(0.34, 0.32, 0.24) * softbox;
	ALBEDO = mix(brass * (1.0 - profile_tone), steel, smoothstep(0.65, 0.9, profile_tone));
}

