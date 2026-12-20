shader_type canvas_item;
render_mode unshaded;

uniform vec2 canvas_size = vec2(480.0, 800.0);
uniform vec4 logo_rect = vec4(87.936, 142.8, 304.128, 304.128);
#include "res://shaders/paper_edge.gdshaderinc"
#include "res://shaders/home_torn_blue_edge.gdshaderinc"
#include "res://shaders/portrait_paper.gdshaderinc"
#include "res://shaders/home_logo_ink.gdshaderinc"

void vertex() {
	VERTEX.y = title_strip_y(UV.y, logo_rect);
	UV.y = VERTEX.y / canvas_size.y;
}

void fragment() {
	float opacity = COLOR.a;
	vec2 pixel = UV * canvas_size;
	float unit = max(0.01, logo_rect.z / 304.128);
	vec2 edge_bases = title_edges(logo_rect);
	vec4 edges = home_torn_blue_edges(pixel.x, unit, edge_bases);
	float aa = max(0.65, fwidth(pixel.y));
	float sheet_mask = smoothstep(edges.x - aa, edges.x + aa, pixel.y)
		* (1.0 - smoothstep(edges.w - aa, edges.w + aa, pixel.y));
	vec2 logo_uv = (pixel - logo_rect.xy) / logo_rect.zw;
	vec4 layer = vec4(0.0);
	if (sheet_mask > 0.0) {
		vec3 paper = portrait_paper(pixel);
		paper *= 1.0 - home_torn_fiber_shadow(pixel.y, edges, unit);
		vec4 ink = sample_title(logo_uv);
		vec3 result = mix(paper, ink.rgb, ink.a);
		float fiber = home_torn_fiber_mask(pixel.y, edges, aa);
		result = mix(result, home_torn_fiber_rgb(pixel, edges, unit), fiber);
		layer = vec4(result, sheet_mask);
	}
	COLOR = vec4(layer.rgb, layer.a * opacity);
}
