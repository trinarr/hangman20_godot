shader_type canvas_item;

// Coordinates in the two 887 px portraits. Each eye has its own local lid axis.
uniform float pose;
uniform float drop;
uniform vec2 gaze;
uniform float blink;
uniform vec4 ink : source_color;
uniform vec4 gold : source_color;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

// Local travel between matching marks in the two drawings. The cheek contour
// and the chest stay put while the expression changes.
vec2 feature_travel(vec2 p) {
	float forehead = 1.0 - smoothstep(78.0, 133.0, length(p - vec2(425.0, 235.0)));
	float muzzle = 1.0 - smoothstep(65.0, 115.0, length(p - vec2(440.0, 515.0)));
	bool left = p.x < 443.5;
	float whiskers = smoothstep(261.0, 291.0, abs(p.x - 443.5))
		* (1.0 - smoothstep(52.0, 155.0, abs(p.y - (left ? 557.0 : 503.0))));
	vec2 cheek = left ? vec2(11.0, 34.0) : vec2(clamp(0.31 * (p.y - 440.0), 0.0, 25.0), -89.0);
	return vec2(-18.0 - 0.22 * (p.y - 180.0), 0.0) * forehead
		+ vec2(-14.0 + 0.18 * (p.y - 480.0), 14.0 - 0.2 * (p.x - 440.0)) * muzzle
		+ cheek * whiskers;
}

void fragment() {
	// The bottom half stays behind the rim. The ears may overlap the top.
	float dist = length(UV - vec2(0.5));
	float mask = 0.408 + 0.23 * (1.0 - smoothstep(0.17, 0.48, UV.y));
	mask += 0.016 * (1.0 - smoothstep(0.62, 0.70, UV.y));
	float feather = max(fwidth(dist), 0.0005);
	vec2 p = ((UV - vec2(0.5, 0.49 + drop)) / 0.925 + 0.5) * 887.0;
	bool left = p.x < 443.5;
	vec2 calm = vec2(left ? 280.0 : 610.0, 400.0);
	vec2 sly = left ? vec2(263.0, 438.0) : vec2(578.0, 383.0);
	float angle = left ? -0.195 : -0.198;
	vec2 axis = vec2(cos(angle), sin(angle));
	mat2 tilt = mat2(axis, vec2(-axis.y, axis.x));
	vec2 center = mix(calm, sly, pose);
	vec2 direction = vec2(cos(angle * pose), sin(angle * pose));
	mat2 basis = mat2(direction, vec2(-direction.y, direction.x));
	vec2 q = (p - center) * basis;
	vec2 radius = vec2(112.0, mix(111.0, left ? 99.0 : 94.0, pose));
	float aa = max(0.8, fwidth(q.y) * 0.55);
	float oval = (length(q / radius) - 1.0) * radius.y;

	// Align both eye sockets during the dissolve, then draw a single pair of eyes.
	float align = 1.0 - smoothstep(124.0, 150.0, length(q));
	vec2 travel = feature_travel(p);
	vec2 a = mix(p - travel * pose, calm + q * vec2(1.0, 111.0 / radius.y), align);
	vec2 b = mix(p + travel * (1.0 - pose), sly + tilt * (q * vec2(1.0, (left ? 99.0 : 94.0) / radius.y)), align);
	// Replace any sliver of the old eye exposed by the moving cheek with fur.
	vec2 old_eye = (b - sly) * tilt;
	if (old_eye.y > -9.0 && length(old_eye / vec2(122.0, 104.0)) < 1.0) {
		b = sly + tilt * vec2(old_eye.x, -18.0);
	}
	if (a.y > calm.y - 9.0 && length(a - calm) < 122.0) {
		a.y = calm.y - 18.0;
	}
	b.x += 887.0;
	vec4 art = mix(texture(TEXTURE, a * TEXTURE_PIXEL_SIZE),
		texture(TEXTURE, b * TEXTURE_PIXEL_SIZE), pose);
	art.a *= 1.0 - smoothstep(mask - feather, mask + feather, dist);
	art.a *= step(0.0, p.y);

	float patch = max(max(oval - 13.0, -q.y - 14.0), abs(q.x) - 126.0);
	if (patch < 4.0) {
		vec2 above = vec2(q.x, -18.0 - abs(q.y) * 0.13);
		vec3 fur = mix(textureLod(TEXTURE, (calm + above) * TEXTURE_PIXEL_SIZE, 0.0).rgb,
			textureLod(TEXTURE, (sly + tilt * above + vec2(887.0, 0.0)) * TEXTURE_PIXEL_SIZE, 0.0).rgb, pose);
		vec2 look = gaze * basis;
		vec2 pupil = q - vec2(look.x * 50.0, 25.0 + look.y * 23.0);
		vec3 eye = mix(ink.rgb, gold.rgb, smoothstep(32.0 - aa, 32.0 + aa, length(pupil)));
		eye = mix(eye, vec3(1.0), 1.0 - smoothstep(5.5 - aa, 5.5 + aa, length(pupil + vec2(13.0, 6.0))));

		// The lid descends to a shallow arc, clipping both pupil and highlight.
		float lid = q.y - blink * (51.0 - 15.0 * q.x * q.x / (112.0 * 112.0));
		float opening = max(max(oval, lid - (1.0 - blink) * radius.y), -lid);
		eye = mix(ink.rgb, eye, 1.0 - smoothstep(-5.0 - aa, -5.0 + aa, opening));
		float edge = min(opening, length(vec2(max(abs(q.x) - 114.0, 0.0), lid)));
		float arc = length(vec2(max(abs(q.x) - 99.0, 0.0), lid));
		edge = mix(edge, arc, smoothstep(0.65, 1.0, blink));
		vec3 result = mix(eye, fur, smoothstep(5.5 - aa, 5.5 + aa, edge));
		art.rgb = mix(result, art.rgb, smoothstep(0.0, 4.0, patch));
	}
	COLOR = art * tint;
}
