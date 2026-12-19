shader_type canvas_item;
render_mode unshaded;

// Independent Home background, rendered once before its content is cleared.
uniform sampler2D home_texture : source_color, repeat_disable, filter_linear;
uniform vec2 canvas_size = vec2(480.0, 800.0);
uniform vec4 logo_rect = vec4(0.0);
uniform bool destination_ready = false;
uniform float rim_opacity : hint_range(0.0, 1.0) = 1.0;
uniform float gather_distance = 6.0;
uniform float gather : hint_range(0.0, 1.0) = 0.0;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float lower_stop_y = -1.0;
uniform float lower_opacity : hint_range(0.0, 1.0) = 1.0;
#include "res://shaders/paper_edge.gdshaderinc"
#include "res://shaders/home_torn_blue_edge.gdshaderinc"
#include "res://shaders/portrait_paper.gdshaderinc"

void fragment() {
	float opacity = COLOR.a;
	vec2 pixel = UV * canvas_size;
	float unit = max(0.01, logo_rect.z / 304.128);
	float original_top = logo_rect.y + logo_rect.w * (490.0 / 1254.0);
	float original_bottom = logo_rect.y + logo_rect.w * (865.0 / 1254.0);
	// Translate each blue piece rigidly, retaining the existing torn silhouette.
	float anticipation = gather_distance * unit * gather;
	// The upper blue piece reaches the physical top, including the safe area.
	float upper_shift = max(0.0, original_top + 16.0 * unit) * progress - anticipation;
	float lower_destination = lower_stop_y >= 0.0 ? lower_stop_y : canvas_size.y + 16.0 * unit;
	float lower_shift = (lower_destination - original_bottom) * progress - anticipation;
	vec4 edges = home_visible_edges(pixel, unit,
		vec2(original_top - upper_shift, original_bottom + lower_shift), 0.0);
	float top = edges.x;
	float bottom = lower_stop_y >= 0.0 ? min(edges.w, lower_stop_y) : edges.w;
	float aa = max(0.65, fwidth(pixel.y));
	float upper_blue = 1.0 - smoothstep(top - aa, top + aa, pixel.y);
	float lower_blue = smoothstep(bottom - aa, bottom + aa, pixel.y);
	float opening = (1.0 - upper_blue) * (1.0 - lower_blue);
	float source_y = pixel.y + (pixel.y < top ? upper_shift : -lower_shift);
	// The texture contains the full-height backdrop. HUD controls are rendered
	// separately, so they cannot leak into either moving blue piece.
	float half_texel = 0.5 / float(textureSize(home_texture, 0).y);
	float body_top = half_texel;
	float body_bottom = 1.0 - half_texel;
	float body_span = max(half_texel, body_bottom - body_top);
	float reflected_y = mod(source_y / canvas_size.y - body_top, 2.0 * body_span);
	reflected_y = body_top + body_span - abs(reflected_y - body_span);
	vec3 blue = texture(home_texture, vec2(UV.x, reflected_y)).rgb;
	// The same exposed paper rim as Home, translated without changing thickness.
	float fiber = home_torn_fiber_mask(pixel.y, edges, aa);
	vec3 fiber_rgb = home_torn_fiber_rgb(pixel, edges, unit);
	float shadow = home_torn_fiber_shadow(pixel.y, edges, unit);
	if (!destination_ready) {
		// Retain Home paper while the foreground fades, before navigation.
		vec3 face = blue;
		if (opening > 0.0) {
			vec3 paper = portrait_paper(pixel) * (1.0 - shadow);
			face = mix(blue, mix(paper, fiber_rgb, fiber), opening);
		}
		COLOR = vec4(face, opacity);
	} else {
		// Fade the paper rims and their shadows together during separation.
		float blue_alpha = upper_blue + (1.0 - upper_blue) * lower_blue * lower_opacity;
		float fiber_alpha = opening * fiber * rim_opacity;
		float shadow_alpha = opening * (1.0 - fiber) * shadow * rim_opacity;
		float alpha = blue_alpha + fiber_alpha + shadow_alpha;
		vec3 premultiplied = blue * blue_alpha + fiber_rgb * fiber_alpha;
		COLOR = vec4(premultiplied / max(alpha, 0.00001), opacity * alpha);
	}
}
