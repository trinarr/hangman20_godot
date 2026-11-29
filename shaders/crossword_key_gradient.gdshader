shader_type canvas_item;
render_mode unshaded;

uniform vec4 corner_color : source_color;
uniform vec2 face_size;
uniform float reveal : hint_range(0.0, 1.0) = 1.0;
varying vec2 local_position;

void vertex() {
	local_position = VERTEX;
}

void fragment() {
	vec2 corner = vec2(face_size.x, 0.0);
	float distance_ratio = distance(local_position, corner) / max(length(face_size), 1.0);
	COLOR.rgb *= mix(vec3(1.0), corner_color.rgb, reveal * (1.0 - clamp(distance_ratio, 0.0, 1.0)));
}
