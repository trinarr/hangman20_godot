shader_type canvas_item;

// Coordinates in the two 887 px portraits. Each eye has its own local lid axis.
uniform float pose;
uniform float drop;
uniform vec2 gaze;
uniform vec2 rest_gaze;
uniform float blink;
uniform vec4 ink : source_color;
uniform vec4 gold : source_color;
varying vec4 tint;

void vertex() {
	tint = COLOR;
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

	// Replace the painted eye before drawing the live pupil and eyelid.
	vec2 source = p;
	if (pose > 0.5) {
		if (q.y > -9.0 && length(q / vec2(122.0, 104.0)) < 1.0) {
			source = sly + tilt * vec2(q.x, -18.0);
		}
		source.x += 887.0;
	} else if (q.y > -9.0 && length(q) < 122.0) {
		source.y = calm.y - 18.0;
	}
	vec4 art = texture(TEXTURE, source * TEXTURE_PIXEL_SIZE);
	art.a *= 1.0 - smoothstep(mask - feather, mask + feather, dist);
	art.a *= step(0.0, p.y);

	float patch = max(max(oval - 13.0, -q.y - 14.0), abs(q.x) - 126.0);
	if (patch < 4.0) {
		vec2 above = vec2(q.x, -18.0 - abs(q.y) * 0.13);
		vec2 fur_source = pose > 0.5 ? sly + tilt * above + vec2(887.0, 0.0) : calm + above;
		vec3 fur = textureLod(TEXTURE, fur_source * TEXTURE_PIXEL_SIZE, 0.0).rgb;
		vec2 rest_look = rest_gaze * basis;
		vec2 pupil_offset = vec2(rest_look.x * 50.0, 25.0 + rest_look.y * 23.0);
		// Apply motion in portrait axes even when the eyes are tilted.
		pupil_offset += ((gaze - rest_gaze) * vec2(50.0, 23.0)) * basis;
		vec2 pupil = q - pupil_offset;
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
