shader_type canvas_item;
render_mode unshaded;

#include "res://shaders/whatman_grain.gdshaderinc"

uniform vec2 paper_pixel_size;
uniform vec4 paper_color : source_color = vec4(1.0);
uniform bool use_grain_cache = false;
uniform sampler2D grain_cache : filter_nearest, repeat_disable;
uniform vec4 cache_rect;

void fragment() {
	vec3 paper;
	if (use_grain_cache) {
		vec2 pixel = cache_rect.xy + UV * cache_rect.zw;
		paper = texture(grain_cache, pixel / vec2(textureSize(grain_cache, 0))).rgb;
	} else {
		paper = whatman_paper_color(paper_color.rgb, UV * paper_pixel_size, 1.0);
	}
	COLOR = vec4(paper, COLOR.a);
}
