// Shared wordmark sampling for Home and startup.
uniform sampler2D logo_texture : source_color, filter_linear, repeat_disable;

const vec2 TITLE_BOUNDS = vec2(490.0, 865.0) / 1254.0;
const vec2 TITLE_CENTER = vec2(0.5, (TITLE_BOUNDS.x + TITLE_BOUNDS.y) * 0.5);

vec2 title_edges(vec4 rect) {
	return rect.y + rect.w * TITLE_BOUNDS;
}

// Identical raster bounds keep the paper grain and title aligned on both screens.
float title_strip_y(float v, vec4 rect) {
	float margin = 8.0 * rect.z / 304.128 + 2.0;
	vec2 edges = title_edges(rect);
	float y = mix(edges.x, edges.y, v);
	return y + mix(-margin, margin, v);
}

vec4 sample_title(vec2 uv) {
	// Scale the wordmark about its center, independently of the paper.
	uv = TITLE_CENTER + (uv - TITLE_CENTER) / 1.089;
	if (all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0)))) {
		// Keep the animation in the original 1254-square canvas. The strip
		// has transparent padding for bilinear sampling outside the ink.
		return texture(logo_texture, (uv * 1254.0 - vec2(24.0, 580.0)) / vec2(1206.0, 196.0));
	}
	return vec4(0.0);
}
