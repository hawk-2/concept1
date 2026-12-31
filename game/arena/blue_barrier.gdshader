shader_type spatial;
render_mode specular_disabled;

// Arena perimeter barrier: repeating diagonal blue stripes in world space, so the
// pattern lines up across all four walls and reads from the street and the air.

uniform vec3 base_color: source_color = vec3(0.04, 0.06, 0.12);
uniform vec3 stripe_color: source_color = vec3(0.10, 0.45, 1.0);
uniform float period = 4.0;
uniform float stripe_ratio = 0.5;
uniform float slope = 0.8;
uniform float glow = 0.25;

varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float h = mix(world_pos.x, world_pos.z, step(abs(world_nrm.x), abs(world_nrm.z)));
	float t = fract((h + slope * world_pos.y) / period);
	float w = fwidth(t) * 1.5;
	float stripe = smoothstep(-w, w, t) * (1.0 - smoothstep(stripe_ratio - w, stripe_ratio + w, t));
	ALBEDO = mix(base_color, stripe_color, stripe);
	ROUGHNESS = 1.0;
	EMISSION = stripe_color * stripe * glow;
}
