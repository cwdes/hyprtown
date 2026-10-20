// The pavilions' board-formed concrete as poured, not as blocks (LOOK_PLAYBOOK action 20; after Control's many
// concretes, Vesterinen 2019): what varies across a wall at the scale of the building, shared by the concrete
// (nordic_concrete.gdshader) and its tie holes (nordic_tie.gdshader) so a hole's rim matches the wall round it.
// Needs `uniform sampler2D blotches` (Materials.blotches(): r large soft blotches, g finer ones).

// A world-space tint in large soft blotches: about +-5% in value with a slight green or brown lean, on the wall's own
// plane (x or z across it, y up), so neighbouring walls and their corners share it.
vec3 concrete_macro(sampler2D noise, vec3 world, vec3 normal) {
	vec2 p = abs(normal.x) > abs(normal.z) ? world.zy : world.xy;
	if (abs(normal.y) > 0.7) {
		p = world.xz;
	}
	float broad = texture(noise, p / 23.0 + vec2(0.31, 0.17)).r;
	float soft = texture(noise, p / 7.3 + vec2(0.71, 0.43)).g;
	float lean = texture(noise, p / 41.0 + vec2(0.53, 0.89)).g;
	float value = 1.0 + (broad - 0.5) * 0.16 + (soft - 0.5) * 0.07;
	// Green where it leans one way, a warm brown the other: a few per cent, never a colour of its own.
	vec3 hue = mix(vec3(0.975, 1.0, 0.965), vec3(1.025, 1.0, 0.975), smoothstep(0.3, 0.7, lean));
	return hue * value;
}

float concrete_hash(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

// One pour: a wall's plane (its normal in the building's frame and its offset, to half a metre) and its lift (the
// height of one day's pour, LIFT). x: its tone, y: its hue, z: how far its formwork boards are shifted along.
vec3 concrete_pour(vec3 local_position, vec3 local_normal, float lift) {
	vec3 n = round(local_normal * 2.0) / 2.0;
	float plane = floor(dot(local_position, n) / 0.5);
	float level = floor(local_position.y / lift);
	vec3 key = n * 7.31 + vec3(plane * 0.173, level * 1.37, plane * 0.29 + level * 0.61);
	return vec3(concrete_hash(key), concrete_hash(key + 17.0), concrete_hash(key + 41.0));
}
