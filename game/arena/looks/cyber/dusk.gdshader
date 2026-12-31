shader_type sky;

void sky() {
	vec3 dir = normalize(EYEDIR);
	float height = max(0.0, dir.y);
	float west = pow(max(0.0, dot(normalize(vec3(-0.83, 0.05, -0.56)), dir)), 5.0);
	vec3 horizon = mix(vec3(0.13, 0.22, 0.27), vec3(0.53, 0.30, 0.17), west);
	vec3 roof = vec3(0.037, 0.072, 0.134);
	vec3 light = mix(horizon, roof, smoothstep(0.015, 0.78, height));
	float striation = 0.5 + 0.5 * sin(dir.y * 83.0 + sin(dir.x * 11.0 + dir.z * 9.0) * 1.5);
	float cloud = smoothstep(0.57, 0.96, striation) * (1.0 - smoothstep(0.10, 0.58, height));
	light *= 1.0 - 0.106 * cloud;
	float sun = smoothstep(0.99920, 0.99944, dot(dir, normalize(vec3(-0.83, 0.099, -0.56))));
	COLOR = light + vec3(0.79, 0.47, 0.21) * sun;
}
