shader_type spatial;
render_mode cull_disabled, specular_disabled;

varying vec3 p;

void vertex() {
	p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 n = abs(normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz));
	float x = n.x > n.z ? p.z : p.x;
	vec2 diamond = vec2(x + p.y, x - p.y) * 5.6;
	vec2 wire = abs(fract(diamond) - 0.5);
	float distance_to_wire = min(wire.x, wire.y);
	float post = abs(fract(x / 3.6) - 0.5) * 3.6;
	bool frame = post < 0.052 || p.y > 4.75 || p.y < 2.89;
	if (!frame && distance_to_wire > 0.080) {
		discard;
	}
	ALBEDO = frame ? vec3(0.20, 0.21, 0.19) : vec3(0.19, 0.20, 0.19);
	ROUGHNESS = 0.80;
}
