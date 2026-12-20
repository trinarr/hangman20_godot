shader_type canvas_item;

uniform vec4 shadow_color : source_color;
uniform float shadow_opacity : hint_range(0.0, 1.0) = 0.0;
uniform vec4 outline_color : source_color;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

float paw_alpha(float alpha) {
	// Suppress the faint matte while keeping the mipmapped edge soft.
	return clamp((alpha - 0.16) / 0.84, 0.0, 1.0);
}

void fragment() {
	vec4 paw = texture(TEXTURE, UV);
	paw.a = paw_alpha(paw.a);
	// The cream and orange fills both have a high red channel. Expand the blue
	// strokes on both sides, including the lines between the toes.
	const float radius = 0.0022;
	vec4 left = texture(TEXTURE, UV - vec2(radius, 0.0));
	vec4 right = texture(TEXTURE, UV + vec2(radius, 0.0));
	vec4 top = texture(TEXTURE, UV - vec2(0.0, radius));
	vec4 bottom = texture(TEXTURE, UV + vec2(0.0, radius));
	float outer = max(max(left.a, right.a), max(top.a, bottom.a));
	float red = min(min(left.r, right.r), min(top.r, bottom.r));
	float ink = clamp((paw.r - red) / max(paw.r - outline_color.r, 0.001), 0.0, 1.0);
	paw.rgb = mix(paw.rgb, outline_color.rgb, ink);
	paw.a = max(paw.a, paw_alpha(outer));
	// Screen-space down keeps the shadow underneath the pointer at every rotation.
	vec2 down = normalize(dFdy(UV));
	vec2 side = normalize(dFdx(UV));
	vec2 center = UV - down * 0.038;
	vec2 blur_x = side * 0.021;
	vec2 blur_y = down * 0.021;
	float shadow = 0.4 * paw_alpha(texture(TEXTURE, center).a);
	shadow += 0.15 * paw_alpha(texture(TEXTURE, center - blur_x - blur_y).a);
	shadow += 0.15 * paw_alpha(texture(TEXTURE, center + blur_x - blur_y).a);
	shadow += 0.15 * paw_alpha(texture(TEXTURE, center - blur_x + blur_y).a);
	shadow += 0.15 * paw_alpha(texture(TEXTURE, center + blur_x + blur_y).a);
	float behind_paw = shadow * shadow_color.a * shadow_opacity * (1.0 - paw.a);
	float alpha = paw.a + behind_paw;
	vec3 color = (paw.rgb * paw.a + shadow_color.rgb * behind_paw) / max(alpha, 0.0001);
	COLOR = vec4(color, alpha) * tint;
}
