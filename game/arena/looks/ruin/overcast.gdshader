shader_type sky;

uniform sampler2D cloud : filter_linear_mipmap, repeat_enable;

void sky() {
	vec3 d = EYEDIR;
	vec2 p = d.xz / (max(d.y, 0.0) + 0.32);
	float dense = texture(cloud, p * vec2(0.20, 0.28) + vec2(0.16, 0.63)).r;
	float veil = texture(cloud, p * 0.63 + vec2(0.43, 0.29)).r;
	float shape = smoothstep(0.25, 0.76, dense * 0.83 + veil * 0.17);
	float sunset = pow(max(dot(normalize(vec3(-0.93, 0.16, 0.32)), d), 0.0), 10.0);
	float clearing = sunset * exp(-max(d.y - 0.075, 0.0) * 8.3);
	vec3 horizon = mix(vec3(0.32, 0.33, 0.353), vec3(0.72, 0.49, 0.30), clearing);
	vec3 overhead = mix(vec3(0.112, 0.122, 0.142), vec3(0.36, 0.377, 0.397), shape);
	float amber = clearing * smoothstep(0.47, 0.70, dense) * 0.45;
	overhead = mix(overhead, vec3(0.57, 0.383, 0.27), amber);
	COLOR = mix(horizon, overhead, smoothstep(-0.025, 0.42, d.y));
}
