shader_type canvas_item;
render_mode unshaded;

#include "res://shaders/colored_icon_outline.gdshaderinc"

uniform vec4 fill_color : source_color;
#define ICON_SOURCE_RGB fill_color.rgb
varying vec4 canvas_modulate;

void vertex() {
	canvas_modulate = COLOR;
	VERTEX = icon_outline_vertex(VERTEX, UV, MODEL_MATRIX, CANVAS_MATRIX);
}

void fragment() {
	#include "res://shaders/colored_icon_outline_fragment.gdshaderinc"
	COLOR = icon_color * canvas_modulate;
}
