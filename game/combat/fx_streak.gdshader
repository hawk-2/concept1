shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform bool spark = false;
varying vec3 instance_data;

void vertex() {
	instance_data = INSTANCE_CUSTOM.xyz;
	vec2 travel = MODELVIEW_MATRIX[0].xy;
	float width = length(MODELVIEW_MATRIX[1].xyz);
	vec3 camera_right = vec3(-travel.y, travel.x, 0.0) / max(length(travel), 0.000001);
	vec2 fallback = MODELVIEW_MATRIX[1].xy;
	camera_right = length(travel) > 0.000001 ? camera_right : vec3(normalize(fallback + vec2(0.000001)), 0.0);
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX.x, 0.0, 0.0, 1.0)).xyz
		+ camera_right * VERTEX.y * width;
	POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
}

void fragment() {
	float along = UV.x;
	float across = abs(UV.y - 0.5) * 2.0;
	float taper = mix(0.26, 1.0, smoothstep(0.0, 0.47, along));
	float radius = across / taper;
	float rim = 1.0 - smoothstep(0.48, 1.0, radius);
	float core = 1.0 - smoothstep(0.10, 0.51, radius);
	float caps = smoothstep(0.0, 0.18, along) * (1.0 - smoothstep(0.93, 1.0, along));
	vec3 orange = vec3(1.0, 0.39, 0.075);
	vec3 yellow_white = vec3(1.0, 0.97, 0.79);
	ALBEDO = mix(orange, yellow_white, core);
	ALPHA = rim * caps;
	if (spark) {
		ALPHA *= 1.0 - smoothstep(0.26, 1.0, instance_data.x);
		if (instance_data.z > 0.5) {
			ALBEDO = mix(vec3(0.26, 0.61, 1.0), vec3(1.37, 1.51, 1.68), core);
		} else {
			ALBEDO = mix(ALBEDO, vec3(1.0, 0.34, 0.07), instance_data.x * 0.65);
		}
	}
}

