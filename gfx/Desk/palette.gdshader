shader_type spatial;
render_mode cull_disabled;

// 木のパレット。UV: パレット上の位置（ワールド単位） / UV2.x: 天面なら 1

#include "res://gfx/Canvas/canvas_common.gdshaderinc"

const int MAX_BLOBS = 12;

uniform sampler2D wood_albedo : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 hole;                 // 親指の穴 (中心, 半径)
uniform vec4 blobs[MAX_BLOBS];     // 絵の具 (中心, 半径, 0)
uniform vec4 blob_colors[MAX_BLOBS] : source_color;
uniform int blob_count = 0;

// 筆で伸ばした絵の具。a から b への帯の濃さ
float smear(vec2 p, vec2 a, vec2 b, float width, float id) {
	vec2 dir = normalize(b - a);
	vec2 q = vec2(dot(p - a, dir), dot(p - a, vec2(-dir.y, dir.x)));
	float t = q.x / length(b - a);
	q.y += sin(t * 5.0 + id) * 0.16 + (vnoise(p * 1.7 + id) - 0.5) * 0.30;
	float hairs = vnoise(vec2(q.x * 0.8 + id * 5.0, q.y * 26.0));
	float body = 1.0 - smoothstep(width * 0.75, width, abs(q.y) + 0.10 * hairs);
	float ends = smoothstep(-0.10, 0.12, t + 0.12 * hairs) * (1.0 - smoothstep(0.55, 1.10, t + 0.45 * hairs));
	return body * ends;
}

vec4 mixed_paint(vec2 p) {
	vec4 c = vec4(0.0);
	float m;
	m = smear(p, vec2(-3.3, -0.9), vec2(-0.7, 0.9), 0.55, 1.0);
	c = mix(c, vec4(0.60, 0.42, 0.14, 1.0), m);
	m = smear(p, vec2(-2.9, 1.7), vec2(0.3, 1.9), 0.48, 2.0);
	c = mix(c, vec4(0.34, 0.09, 0.05, 1.0), m);
	m = smear(p, vec2(-0.9, -1.3), vec2(1.7, -0.1), 0.60, 3.0);
	c = mix(c, vec4(0.10, 0.20, 0.42, 1.0), m);
	m = smear(p, vec2(0.7, -1.5), vec2(3.4, -1.0), 0.42, 4.0);
	c = mix(c, vec4(0.12, 0.26, 0.15, 1.0), m);
	m = smear(p, vec2(-1.6, 0.2), vec2(1.0, 0.9), 0.36, 5.0);
	c = mix(c, vec4(0.62, 0.58, 0.50, 1.0), m);
	return c;
}

void fragment() {
	vec2 p = UV;
	bool top = UV2.x > 0.5;
	vec2 h = (p - hole.xy) / hole.zw;
	float hole_r = length(h);
	if (top && hole_r < 1.0) {
		discard;
	}
	vec3 col = texture(wood_albedo, p / 12.0 + vec2(0.31, 0.62)).rgb;
	// 机より明るい、飴色に使い込んだ木
	col = pow(col, vec3(0.62)) * vec3(0.98, 0.74, 0.46);
	col *= 0.82 + 0.30 * fbm(p * 0.6);
	float gloss = 0.42;
	vec2 slope = vec2(0.0);

	if (top) {
		// 洗い残しの古い絵の具のしみ
		float old = smoothstep(0.50, 0.75, fbm(p * 0.9 + 13.0));
		vec3 tint = mix(vec3(0.20, 0.10, 0.06), vec3(0.11, 0.12, 0.13), vnoise(p * 0.7));
		col = mix(col, tint, old * 0.32);

		vec4 paint = mixed_paint(p);
		float streak = vnoise(p * vec2(9.0, 24.0)) - 0.5;
		col = mix(col, paint.rgb * paint.rgb * 1.25 * (1.0 + 0.55 * streak), paint.a * 0.94);
		gloss = mix(gloss, 0.26, paint.a);
		slope += vec2(dFdx(streak), dFdy(streak)) * paint.a * 0.4;

		for (int i = 0; i < blob_count; i++) {
			float d = length(p - blobs[i].xy) - blobs[i].z;
			// 絞り出した絵の具の下の油じみと影
			col = mix(col, col * mix(vec3(0.62), blob_colors[i].rgb, 0.35), exp(-max(d + 0.05, 0.0) * 5.0) * 0.75);
		}
		col *= mix(0.60, 1.0, smoothstep(1.0, 1.16, hole_r));
	}
	NORMAL_MAP = normalize(vec3(slope, 1.0)) * 0.5 + 0.5;
	ALBEDO = col;
	ROUGHNESS = gloss;
	SPECULAR = 0.4;
}
