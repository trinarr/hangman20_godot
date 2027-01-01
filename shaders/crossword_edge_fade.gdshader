shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
uniform vec2 edges;
uniform vec2 fade_pixels; // top, bottom
uniform float paper_dim = 0.0;

void fragment() {
	float y = SCREEN_UV.y / SCREEN_PIXEL_SIZE.y;
	vec2 distances = vec2(y - edges.x, edges.y - y);
	vec2 fade = (1.0 - smoothstep(vec2(0.0), max(fade_pixels, vec2(0.001)), distances))
		* step(vec2(0.001), fade_pixels);
	float opacity = max(fade.x, fade.y);
	if (opacity <= 0.0) {
		discard;
	}
	vec4 paper = textureLod(screen_texture, SCREEN_UV, 0.0);
	COLOR = vec4(paper.rgb * (1.0 - paper_dim) / max(paper.a, 0.0001), min(COLOR.a, paper.a) * opacity);
}
