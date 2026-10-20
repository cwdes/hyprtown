shader_type particles;
// A raindrop's splash (scripts/nordic/rain.gd): emitted by a drop or a drip where it strikes
// (shaders/nordic_rain_drops.gdshader emit_subparticle(), its place and whether it fell on water), it lives a third of
// a second and is drawn by shaders/nordic_rain.gdshader as a crown of droplets. CUSTOM: x on water (1) or not, y its
// age (0 to 1), z its own random size and shape.
render_mode disable_velocity, disable_force;

void start() {
	CUSTOM.y = 0.0;
	uint v = INDEX * 747796405u + RANDOM_SEED;
	v = ((v >> ((v >> 28u) + 4u)) ^ v) * 277803737u;
	CUSTOM.z = float((v >> 22u) ^ v) / 4294967295.0;
	COLOR = vec4(1.0);
}

void process() {
	CUSTOM.y = min(CUSTOM.y + DELTA / LIFETIME, 1.0);
}
