// One transform per rigid part, as three rows. UV2.x is the part number.
uniform vec4 bones[84];

void move_part(float part, inout vec3 vertex, inout vec3 normal) {
	int row = int(part + 0.5) * 3;
	vec4 at = vec4(vertex, 1.0);
	vertex = vec3(dot(bones[row], at), dot(bones[row + 1], at), dot(bones[row + 2], at));
	normal = vec3(dot(bones[row].xyz, normal), dot(bones[row + 1].xyz, normal), dot(bones[row + 2].xyz, normal));
}

float noise_at(vec2 pixel) {
	return fract(52.9829189 * fract(dot(floor(pixel), vec2(0.06711056, 0.00583715))));
}
