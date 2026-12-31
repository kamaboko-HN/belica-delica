shader_type spatial;

// 寄せ木の駒: 左右・中央・先頭のブロックを、それぞれ染めた木で描く
// 座標は駒のモデル空間（+X が前、±Z が左右、±Y が上下）

#include "res://gfx/Canvas/canvas_common.gdshaderinc"

uniform sampler2D wood_grain : repeat_enable, filter_linear_mipmap_anisotropic; // 机と同じ木目。濃淡だけを使う
uniform vec3 wing_color : source_color = vec3(0.3, 0.5, 0.8);   // 左右
uniform vec3 center_color : source_color = vec3(0.3, 0.5, 0.8); // 中央
uniform vec3 head_color : source_color = vec3(0.3, 0.5, 0.8);   // 先頭
uniform vec3 bare_color : source_color = vec3(0.80, 0.60, 0.37); // 塗りがはげた所の木地
instance uniform float seed = 0.0; // 駒ごとに木目とはげ方を変える

varying vec3 pos;
varying vec3 nrm;

float box(vec2 p, vec2 lo, vec2 hi) {
	vec2 d = abs(p - (lo + hi) * 0.5) - (hi - lo) * 0.5;
	return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

void vertex() {
	pos = VERTEX;
	nrm = NORMAL;
}

void fragment() {
	vec3 a = abs(nrm);
	bool head = pos.x > 0.7;
	bool wing = !head && abs(pos.z) > 0.5;
	float block = head ? 3.0 : (wing ? (pos.z > 0.0 ? 1.0 : 2.0) : 0.0);
	vec3 stain = head ? head_color : (wing ? wing_color : center_color);

	// 木目の向き: 左右のブロックは横、中央と先頭は前後
	float along = wing ? pos.z : pos.x;
	float across = wing ? pos.x : pos.z;
	float facing_along = wing ? a.z : a.x;
	float px = max(length(dFdx(pos)), length(dFdy(pos)));
	vec2 shift = vec2(hash21(vec2(seed * 91.0, block + 1.0)), hash21(vec2(block + 7.0, seed * 57.0)));

	float grain;
	if (a.y < 0.6 && facing_along > 0.6) {
		// 木口: 同心円の年輪
		float r = length(vec2(across + shift.x * 0.5 - 0.25, pos.y + 0.55 + shift.y * 0.3));
		r += 0.03 * (vnoise(vec2(across, pos.y) * 7.0 + shift * 9.0) - 0.5);
		float ring = fract(r * 15.0);
		grain = 0.55 + 0.75 * mix(0.5, 1.0 - smoothstep(0.2, 0.9, ring) * (1.0 - smoothstep(0.92, 1.0, ring)), 1.0 - smoothstep(0.012, 0.035, px));
	} else {
		vec2 uv = vec2(along, a.y >= 0.6 ? across : pos.y + 0.8) * vec2(0.20, 0.30) + shift;
		vec2 scale_x = dFdx(vec2(along, across + pos.y)) * vec2(0.20, 0.30);
		vec2 scale_y = dFdy(vec2(along, across + pos.y)) * vec2(0.20, 0.30);
		grain = textureGrad(wood_grain, uv, scale_x, scale_y).r / 0.40;
	}
	grain = clamp(grain, 0.25, 1.5);
	float fibre = vnoise(vec2(along * 5.0, (across + pos.y) * 110.0) + shift * 40.0);
	fibre = mix(fibre, 0.5, smoothstep(0.004, 0.015, px));

	// 染料は年輪の濃い所に深くしみ込む
	vec3 col = stain * mix(0.24, 1.20, smoothstep(0.40, 1.10, grain));
	col = mix(col, bare_color * 0.55 * grain * grain, 0.20); // 染料の下に透ける木の色
	col *= 0.90 + 0.20 * fibre;
	col *= 0.90 + 0.20 * hash21(vec2(seed * 33.0, block + 3.0));

	// ブロックの継ぎ目
	float seam = abs(pos.x - 0.7);
	if (abs(pos.z) > 0.52) {
		seam = 1.0;
	}
	if (pos.x < 0.7) {
		seam = min(seam, abs(abs(pos.z) - 0.5));
	}
	float seam_soft = max(px, 0.006);
	float groove = (1.0 - smoothstep(0.007, 0.007 + seam_soft, seam)) * min(1.0, 0.020 / max(px, 0.0001));
	col *= 1.0 - 0.72 * groove;

	// 手ずれ: ふちの塗りがはげて木地が見える
	float outline = -min(box(pos.xz, vec2(-0.3, -1.0), vec2(0.7, 1.0)), box(pos.xz, vec2(0.6, -0.5), vec2(1.2, 0.5)));
	float rim = length(vec2(max(outline, 0.0), 0.25 - abs(pos.y)));
	float wear_noise = fbm(pos.xz * 5.0 + pos.y * 4.0 + seed * 71.0) + 0.35 * (fibre - 0.5);
	float wear = 1.0 - smoothstep(0.0, 0.035, rim - 0.020 - 0.055 * smoothstep(0.50, 0.80, wear_noise));
	wear *= step(0.0, pos.y);
	col = mix(col, bare_color * (0.45 + 0.60 * grain) * (0.85 + 0.3 * fibre), wear * 0.62);

	// 底のまわりは暗く
	col *= mix(0.62, 1.0, smoothstep(-0.25, -0.05, pos.y));

	ALBEDO = col;
	ROUGHNESS = mix(0.44, 0.75, wear) + 0.10 * (1.0 - fibre);
	SPECULAR = 0.40;
}
