shader_type spatial;
// An index card or a scrap of paper on the Project Lab's board (scripts/nordic/interiors/pin_board.gd): the paper's
// colour, faint ruled lines (or none), a red header rule on index cards, a little tooth and a darkened edge. UV spans the
// card; lines are counted down from its top.
render_mode cull_disabled;

uniform vec3 paper : source_color = vec3(0.95, 0.92, 0.84);
uniform float ruled = 1.0; // 0: plain paper
uniform float header = 1.0; // the red rule under the first line
uniform float lines = 7.0;
uniform float chalky = 0.0; // sample data: paler and greyer, as chalk on slate is

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = UV;
	vec3 col = paper;
	float rows = fract(uv.y * lines);
	float rule = smoothstep(0.0, 0.035, rows) * (1.0 - smoothstep(0.035, 0.07, rows));
	col = mix(col, vec3(0.55, 0.66, 0.82), rule * 0.45 * ruled * step(1.0 / lines, uv.y));
	float top = abs(uv.y - 1.0 / lines);
	col = mix(col, vec3(0.78, 0.22, 0.2), (1.0 - smoothstep(0.004, 0.009, top)) * header);
	col *= 0.96 + hash(floor(uv * vec2(160.0, 110.0))) * 0.05;
	float edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
	col *= 0.86 + 0.14 * smoothstep(0.0, 0.05, edge);
	col = mix(col, vec3(dot(col, vec3(0.33))) * 0.9 + 0.06, chalky * 0.6);
	ALBEDO = col;
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
}
