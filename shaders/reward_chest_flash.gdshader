shader_type canvas_item;
render_mode unshaded;
#include "res://shaders/colored_icon_outline.gdshaderinc"
uniform float flash : hint_range(0.0, 1.0) = 0.0;
varying vec4 canvas_modulate;

void vertex() {
	canvas_modulate = COLOR;
	VERTEX = icon_outline_vertex(VERTEX, UV, MODEL_MATRIX, CANVAS_MATRIX);
}

void fragment() {
	#include "res://shaders/colored_icon_outline_fragment.gdshaderinc"
	// Composite the white silhouette over the face, including translucent edges.
	float white = flash * icon_color.a;
	float base = icon_color.a * (1.0 - white);
	float alpha = base + white;
	COLOR = vec4((icon_color.rgb * base + vec3(white)) / max(alpha, 0.0001), alpha) * canvas_modulate;
}
