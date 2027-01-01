shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
uniform vec2 edges;
uniform vec2 sides;
uniform vec4 fade_pixels; // left, top, right, bottom

void fragment() {
	vec2 pixel = SCREEN_UV / SCREEN_PIXEL_SIZE;
	// Cover rounding at all four clip boundaries.
	vec4 distances = vec4(pixel - vec2(sides.x, edges.x), vec2(sides.y, edges.y) - pixel);
	vec4 fade = (1.0 - smoothstep(vec4(0.0), max(fade_pixels, vec4(0.001)), distances))
		* step(vec4(0.001), fade_pixels);
	float opacity = max(max(fade.x, fade.y), max(fade.z, fade.w));
	if (opacity <= 0.0) {
		discard;
	}
	vec4 paper = textureLod(screen_texture, SCREEN_UV, 0.0);
	COLOR = vec4(paper.rgb / max(paper.a, 0.0001), min(COLOR.a, paper.a) * opacity);
}
