// Analytic circle or rounded rectangle used by the face and attention masks.
float button_face_distance(vec2 p, vec2 extent, bool round_shape, float radius_ratio) {
 float radius = min(extent.x, extent.y) * (round_shape ? 0.5 : radius_ratio);
 vec2 reach = round_shape ? vec2(0.0) : max(extent * 0.5 - vec2(radius), vec2(0.0));
 return length(p - clamp(p, -reach, reach)) - radius;
}
float button_distance(vec2 p, vec2 extent, bool round_shape) {
 return button_face_distance(p, extent, round_shape, 0.5);
}
vec2 button_edge_normal(vec2 p, vec2 extent, bool round_shape, float radius_ratio) {
 float radius = min(extent.x, extent.y) * (round_shape ? 0.5 : radius_ratio);
 vec2 reach = round_shape ? vec2(0.0) : max(extent * 0.5 - vec2(radius), vec2(0.0));
 vec2 delta = p - clamp(p, -reach, reach);
 return delta / max(length(delta), 0.0001);
}
