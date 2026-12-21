shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
uniform vec2 edges;
uniform vec2 sides;
uniform vec2 fade_pixels;

void fragment() {
	vec2 pixel = SCREEN_UV / SCREEN_PIXEL_SIZE;
	// The clip can round its origin and height separately. Cover the outer
	// pixels with paper while keeping the gradient at the exact grid edges.
	if (pixel.x < sides.x || pixel.x >= sides.y || pixel.y < edges.x - 2.0 || pixel.y >= edges.y + 2.0) {
		discard;
	}
	float top = fade_pixels.x > 0.0 ? 1.0 - smoothstep(0.0, fade_pixels.x, pixel.y - edges.x) : 0.0;
	float bottom = fade_pixels.y > 0.0 ? 1.0 - smoothstep(0.0, fade_pixels.y, edges.y - pixel.y) : 0.0;
	float opacity = max(top, bottom);
	if (opacity <= 0.0) {
		discard;
	}
	vec4 paper = textureLod(screen_texture, SCREEN_UV, 0.0);
	COLOR = vec4(paper.rgb / max(paper.a, 0.0001), min(COLOR.a, paper.a) * opacity);
}
