shader_type canvas_item;
render_mode unshaded;

#include "res://shaders/whatman_grain.gdshaderinc"

uniform vec2 paper_pixel_size;
uniform vec4 paper_color : source_color = vec4(1.0);

void fragment() {
	vec3 paper = whatman_paper_color(paper_color.rgb, UV * paper_pixel_size, 1.0);
	COLOR = vec4(paper, COLOR.a);
}
