shader_type spatial;
// A display panel in the world (scripts/browser/world_screen.gd): the page the browser drew, as emitted light, under
// a dark, lightly glossy glass that picks up the room's lamps and windows. Off (no page yet), it is that glass alone.
// The page's texture has a full chain of mipmaps, remade on the GPU for what changed (browser/extension/src/gpu.rs,
// DECISIONS 106): sampled trilinearly and anisotropically, a page seen smaller than it is drawn, or from the side, is
// averaged rather than picked from, so text and fine lines hold still instead of shimmering.
render_mode cull_back;

uniform sampler2D page : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// 0 off .. 1 on: the picture fades in rather than popping.
uniform float on = 0.0;
// The panel's brightness over what shows a page's colours as themselves (1).
uniform float brightness = 1.0;
// The scene's tone-mapping exposure (world_screen.gd keeps it): the panel's light is divided by it, so a page looks
// the same under any of the world's lights.
uniform float exposure = 1.0;
// How much of the tone curve's shoulder is given back: 0.5 shows a white page at about 229 of 255 (213 without, 242
// at 1, where the room's glow starts to wash the page's colours and soften its text).
uniform float highlight = 0.5;
// A little sharper than the plain average: the difference from the next, blurrier mip level added back (an unsharp
// mask). Both are averaged, so it holds still where leaning to a finer level (a negative bias) shimmers.
uniform float sharpen : hint_range(0.0, 2.0) = 0.4;
uniform vec3 glass_tint : source_color = vec3(0.012, 0.013, 0.015);
// 1: the glass catches the room (switched off, or seen across the room); 0: in use, the page alone, as a matte panel
// shows it (no lamp glare across the text).
uniform float gloss = 1.0;

// The light that the room's tone mapping (AgX) and grade show as the page's own colour, measured on the office screen
// (DECISIONS 106: tests/fixtures/browser/ramp.html's greys, displayed against emitted): the mid-tones pass as they are,
// the highlights get some of the lift the tone curve's shoulder takes away (`highlight`: a white page shows nearly
// white rather than 213 grey) and the darkest greys the lift its toe takes (a dark page's panels stay apart). The gain
// follows the colour's luminance, not each channel, so saturated colours keep their saturation.
vec3 shown(vec3 c) {
	float y = dot(c, vec3(0.2126, 0.7152, 0.0722));
	vec3 lift = 0.035 * c / (c + 0.012) * exp(-c / 0.08);
	return c * (1.0 + highlight * y * y) + lift;
}

void fragment() {
	ALBEDO = glass_tint;
	ROUGHNESS = mix(0.7, 0.16, gloss);
	SPECULAR = 0.4 * gloss;
	METALLIC = 0.0;
	if (on > 0.0) {
		vec3 sharp = texture(page, UV).rgb;
		float level = textureQueryLod(page, UV).y;
		vec3 soft = textureLod(page, UV, level + 1.0).rgb;
		vec3 picture = clamp(sharp + (sharp - soft) * sharpen, 0.0, 1.0);
		EMISSION = shown(picture) * brightness / max(exposure, 0.01) * on;
	}
}
