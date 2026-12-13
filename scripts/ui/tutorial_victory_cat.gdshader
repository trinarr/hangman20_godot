shader_type canvas_item;

uniform float fade : hint_range(0.0, 1.0) = 0.0;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec2 uv = vec2(UV.x * 0.5, UV.y);
	vec4 seated = texture(TEXTURE, uv);
	vec4 high_five = texture(TEXTURE, uv + vec2(0.5, 0.0));
	// Blend premultiplied colors so overlapping opaque areas stay opaque.
	float alpha = mix(seated.a, high_five.a, fade);
	vec3 rgb = mix(seated.rgb * seated.a, high_five.rgb * high_five.a, fade);
	COLOR = vec4(rgb / max(alpha, 0.00001), alpha) * tint;
}
