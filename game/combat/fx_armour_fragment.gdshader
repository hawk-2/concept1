shader_type spatial;
render_mode unshaded, shadows_disabled;

varying float visor;

void vertex() {
	visor = INSTANCE_CUSTOM.z;
}

void fragment() {
	float facet = abs(dot(normalize(NORMAL), normalize(vec3(-0.54, 0.78, 0.32))));
	ALBEDO = mix(vec3(0.095, 0.098, 0.105), vec3(0.36, 0.34, 0.31), pow(facet, 3.0));
	if (visor > 0.5) {
		float edge = 1.0 - abs(dot(normalize(NORMAL), VIEW));
		ALBEDO = mix(vec3(0.11, 0.25, 0.35), vec3(0.73, 0.90, 1.0), max(pow(facet, 4.0), edge * edge));
	}
}
