shader_type spatial;
// Distant blocks outside the wall: floors, dark window openings and a few lamps left on.

render_mode specular_disabled;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 base_color : source_color = vec3(0.23, 0.215, 0.205);
varying vec3 world_pos;
varying flat vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	float along = abs(world_normal.x) > abs(world_normal.z) ? world_pos.z : world_pos.x;
	vec2 p = vec2(along, world_pos.y);
	float dirt = texture(noise_tex, p * 0.031).r;
	vec3 color = base_color * (0.55 + 0.9 * dirt);
	color *= 1.0 - 0.35 * smoothstep(0.55, 0.95, texture(noise_tex, p * vec2(0.11, 0.023)).g);
	if (abs(world_normal.y) < 0.5) {
		vec2 grid = p / vec2(2.1, 3.0);
		vec2 f = fract(grid);
		vec2 id = floor(grid);
		float hole = step(0.24, f.x) * step(f.x, 0.76) * step(0.3, f.y) * step(f.y, 0.78);
		float kind = fract(sin(dot(id, vec2(12.9898, 78.233))) * 43758.5453);
		color = mix(color, vec3(0.018, 0.019, 0.022), hole * step(0.12, kind));
		color *= 1.0 - step(f.y, 0.07) * 0.35;
		EMISSION = vec3(0.45, 0.25, 0.09) * hole * step(0.985, kind);
	}
	ALBEDO = color;
	ROUGHNESS = 0.95;
}
