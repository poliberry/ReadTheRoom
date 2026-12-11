shader_type canvas_item;
// Softly blurs what's drawn behind it (the menus' moving 3D table), like the web's filter: blur().
// A spiral of taps from a lower mip of the screen: smooth, and cheap enough to run every frame.

uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform float radius = 14.0;  // in pixels
uniform float dim = 0.85;     // brightness

void fragment() {
	vec2 px = SCREEN_PIXEL_SIZE * radius;
	vec3 sum = textureLod(screen, SCREEN_UV, 2.0).rgb;
	float n = 1.0;
	for (int i = 1; i < 24; i++) {
		float r = sqrt(float(i) / 24.0);
		float a = float(i) * 2.39996;
		sum += textureLod(screen, SCREEN_UV + vec2(cos(a), sin(a)) * r * px, 2.0).rgb;
		n += 1.0;
	}
	COLOR = vec4(sum / n * dim, 1.0);
}
