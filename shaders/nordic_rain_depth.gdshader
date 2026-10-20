shader_type spatial;
// The rain map's one full-screen pass (scripts/nordic/rain_map.gd): seen from straight above by an orthographic
// camera, each pixel writes the height of the highest surface under it (whatever stood in the depth buffer: a roof, a
// table top, a crown, a deck), so a wet surface lower than it there lies in that surface's shelter. r: height / SCALE
// (nothing wet lies below the sea), 0 where the camera saw nothing; small heights keep the half float's finest steps.
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
const float SCALE = 100.0;

void vertex() {
	// A quad covering the screen, whatever the camera.
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}

void fragment() {
	float depth = texture(depth_texture, SCREEN_UV).r;
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec4 world = INV_VIEW_MATRIX * INV_PROJECTION_MATRIX * ndc;
	world.xyz /= world.w;
	// Reversed depth: 0 is the far plane, where nothing was drawn.
	ALBEDO = vec3(depth > 0.0 ? max(world.y, 0.0) / SCALE : 0.0, 0.0, 0.0);
}
