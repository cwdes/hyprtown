shader_type spatial;
// The Nordic world's gulls (scripts/nordic/birds.gd): one small mesh drawn many times (a MultiMesh), each bird's wings
// moved here from its own numbers (INSTANCE_CUSTOM): x its wingbeat's phase, y how hard it flaps (0 a glide: wings
// held out with a slight lift at the tips; 1 full beats), z how far its wings are folded (1 perched), w its size.
// The wing bends at the elbow, the hand lagging the arm, as a gull's does. Herring-gull colours: white body and
// underwing, a pale grey back and upper wing, black wingtips. Nature: a gull stands for nothing.
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/nordic_wind.gdshaderinc"

uniform vec3 white : source_color = vec3(0.86, 0.87, 0.86);
uniform vec3 mantle : source_color = vec3(0.56, 0.59, 0.62);
uniform vec3 tip : source_color = vec3(0.08, 0.08, 0.09);
uniform vec3 bill : source_color = vec3(0.85, 0.72, 0.25);
// A common gull (its size passed negative, scripts/nordic/birds.gd): a darker grey back and a greenish-yellow bill.
uniform vec3 common_mantle : source_color = vec3(0.45, 0.48, 0.52);
uniform vec3 common_bill : source_color = vec3(0.76, 0.78, 0.36);
// Wingbeats a second, and how far a full beat swings the arm and the hand (radians).
uniform float beat = 2.8;
uniform float arm_swing = 0.75;
uniform float hand_swing = 0.55;
// Where the wing bends (metres out from the body's axis).
uniform float elbow = 0.3;

varying float v_tip;
varying float v_part;
varying float v_common;

vec2 turn(vec2 p, float a) {
	return vec2(p.x * cos(a) - p.y * sin(a), p.x * sin(a) + p.y * cos(a));
}

void vertex() {
	// COLOR.r: how far out along the wing (0 at the body, 1 at the tip); COLOR.g: 1 on the wings, 0 on the body;
	// COLOR.b: 1 on the bill.
	v_tip = COLOR.r;
	v_part = COLOR.g + COLOR.b * 2.0;
	vec4 custom = INSTANCE_CUSTOM;
	v_common = custom.w < 0.0 ? 1.0 : 0.0;
	custom.w = abs(custom.w);
	if (COLOR.g > 0.5) {
		float side = sign(VERTEX.x);
		float phase = nordic_time * beat * 6.2832 + custom.x * 6.2832;
		float flap = custom.y;
		// A glide: arms a touch up, hands a touch down (a gull's gull-wing); a beat: down hard, up softer.
		float down = sin(phase);
		float arm = 0.1 + flap * arm_swing * (down > 0.0 ? down : down * 0.7);
		float hand = -0.08 + flap * hand_swing * sin(phase - 0.7);
		vec2 xy = vec2(abs(VERTEX.x), VERTEX.y);
		vec2 bend = vec2(elbow, 0.0);
		if (xy.x <= elbow) {
			xy = turn(xy, arm);
		} else {
			xy = turn(bend, arm) + turn(xy - bend, arm + hand);
		}
		vec3 open = vec3(xy.x * side, xy.y, VERTEX.z);
		// Folded on the back: the wing laid along the body, its tip past the tail.
		float out_along = abs(VERTEX.x);
		vec3 folded = vec3(side * (0.055 + 0.01 * out_along), 0.04 + 0.02 * out_along, VERTEX.z * 0.4 + out_along * 0.55);
		VERTEX = mix(open, folded, clamp(custom.z, 0.0, 1.0));
	}
	VERTEX *= custom.w;
}

void fragment() {
	vec3 colour = white;
	if (v_part > 1.5) {
		colour = mix(bill, common_bill, v_common);
	} else if (v_part > 0.5) {
		// The upper wing is the mantle's grey, the underwing white; the hand's tip black on both.
		colour = FRONT_FACING ? mix(mantle, common_mantle, v_common) : white;
		colour = mix(colour, tip, smoothstep(0.8, 0.9, v_tip));
	}
	ALBEDO = colour;
	ROUGHNESS = 0.85;
	SPECULAR = 0.3;
}
