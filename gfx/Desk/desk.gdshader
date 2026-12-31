shader_type spatial;

// ダークブラウンの木の机。板を並べた天板と、キャンバスが落とす影を描く
// UV: 机の上の位置（ワールド単位の x, z）

#include "res://gfx/Canvas/canvas_common.gdshaderinc"

const float TILE = 12.0;        // 木目テクスチャ1枚分の大きさ
const float PLANK_WIDTH = 5.0;  // 板1枚の幅

uniform sampler2D wood_albedo : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D wood_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 canvas_rect;       // キャンバスの底面 (x, z, 幅, 奥行き)
uniform vec2 shadow_offset = vec2(0.0, -0.75); // 光の向きによる影のずれ

uniform sampler2D palette_outline : filter_linear, repeat_enable; // 角度ごとの、ふちまでの距離
uniform vec3 palette_place;     // パレットの (x, z, 回転)
uniform vec4 brush_lines[2];    // 筆の (柄の端, 穂先)
uniform vec2 brush_radii;

// パレットのふちからの距離（外側が正）
float palette_distance(vec2 p) {
	p -= palette_place.xy;
	float c = cos(palette_place.z);
	float s = sin(palette_place.z);
	p = vec2(c * p.x - s * p.y, s * p.x + c * p.y);
	float r = textureLod(palette_outline, vec2(atan(p.y, p.x) / 6.283185, 0.5), 0.0).r;
	return length(p) - r;
}

float line_distance(vec2 p, vec4 line) {
	vec2 along = line.zw - line.xy;
	float t = clamp(dot(p - line.xy, along) / dot(along, along), 0.0, 1.0);
	return length(p - line.xy - along * t);
}

float box_distance(vec2 p, vec2 lo, vec2 hi) {
	vec2 d = abs(p - (lo + hi) * 0.5) - (hi - lo) * 0.5;
	return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

void fragment() {
	vec2 p = UV;
	float px = max(length(dFdx(p)), length(dFdy(p)));
	float plank = floor(p.y / PLANK_WIDTH);
	float across = p.y - plank * PLANK_WIDTH;

	// 板ごとに木目の位置と色を変える
	vec2 offset = vec2(hash21(vec2(plank, 3.0)), hash21(vec2(plank, 8.0)));
	vec2 uv = p / TILE;
	vec2 gx = dFdx(uv);
	vec2 gy = dFdy(uv);
	vec3 col = textureGrad(wood_albedo, uv + offset, gx, gy).rgb;
	vec3 n = textureGrad(wood_normal, uv + offset, gx, gy).xyz * 2.0 - 1.0;
	// 木目の濃淡を少し抑え、全体を深い焦げ茶にする
	col = mix(vec3(0.105, 0.050, 0.026), col, 0.72) * vec3(0.60, 0.62, 0.66);
	float tone = hash21(vec2(plank, 21.0));
	col *= mix(0.80, 1.12, tone);
	col *= mix(vec3(1.0), vec3(1.06, 0.97, 0.90), hash21(vec2(plank, 34.0)));
	col *= 0.86 + 0.28 * fbm(p * 0.13 + 5.0); // 使い込んだ色むら

	// 板の継ぎ目: 細い溝と、面取りした縁
	float seam = min(across, PLANK_WIDTH - across);
	float width = max(px, 0.022);
	float groove = (1.0 - smoothstep(0.018, 0.018 + width, seam)) * min(1.0, 0.045 / max(px, 0.0001));
	col *= 1.0 - 0.80 * groove;
	float bevel = 1.0 - smoothstep(0.02, 0.10, seam);
	n.y += bevel * 0.35 * (across < PLANK_WIDTH * 0.5 ? 1.0 : -1.0);

	// 細かいすり傷
	float detail = 1.0 - smoothstep(0.012, 0.035, px);
	vec2 s = mat2(vec2(0.94, 0.34), vec2(-0.34, 0.94)) * p;
	float scratch = smoothstep(0.93, 0.99, vnoise(vec2(s.x * 1.1, s.y * 55.0))) * smoothstep(0.55, 0.75, vnoise(p * 0.8));
	col *= 1.0 + 0.30 * scratch * detail;

	// キャンバスの影: 光と反対側へ伸びる影と、接地面のまわりの暗がり
	vec2 lo = canvas_rect.xy;
	vec2 hi = canvas_rect.xy + canvas_rect.zw;
	float cast = box_distance(p, min(lo, lo + shadow_offset), max(hi, hi + shadow_offset));
	float contact = max(box_distance(p, lo, hi), 0.0);
	float light = mix(0.38, 1.0, smoothstep(-0.12, 0.22, cast));
	light *= 1.0 - 0.60 * exp(-contact * 5.0);
	light *= 1.0 - 0.28 * exp(-contact * 0.9);

	// 小物の影
	vec2 drop = shadow_offset * 0.5; // 高さ1あたりのずれ
	light *= mix(0.42, 1.0, smoothstep(-0.10, 0.14, palette_distance(p - drop * 0.30)));
	light *= 1.0 - 0.35 * exp(-max(palette_distance(p), 0.0) * 2.5);
	for (int i = 0; i < 2; i++) {
		float r = brush_radii[i];
		float d = line_distance(p - drop * r, brush_lines[i]);
		light *= mix(0.40, 1.0, smoothstep(r * 0.35, r * 1.7, d));
	}

	NORMAL_MAP = normalize(vec3(n.xy, sqrt(max(0.05, 1.0 - dot(n.xy, n.xy))))) * 0.5 + 0.5;
	ALBEDO = col * light;
	ROUGHNESS = 0.58 + 0.12 * vnoise(p * 1.7);
	SPECULAR = 0.35 * light;
}
