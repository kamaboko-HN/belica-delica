shader_type spatial;
render_mode cull_disabled;

// 白いキャンバス布: 天面・折り返し・側面をまとめて描く
// UV: 布の上の位置（ワールド単位） / UV2: 側面での (辺に沿った位置, 天面からの深さ)
// COLOR.r: 側面の番号 / 4（天面では使わない）

#include "canvas_common.gdshaderinc"

const float WEAVE_TILE = 4.0;     // 織り目テクスチャ1枚分の大きさ
const float THREADS = 16.0;       // 1単位あたりの糸の本数
const float HEAD_RADIUS = 0.128;  // 釘の頭の半径

uniform sampler2D weave_albedo : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D weave_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D cell_paint : filter_nearest, repeat_disable; // 1マス1画素。a が 0 なら塗りなし
uniform sampler2D nail_map : filter_nearest, repeat_disable;   // 釘の (辺に沿った位置, 深さ)
uniform sampler2D picture : filter_linear, repeat_disable;     // 描き足した絵（色はアルファ乗算済み）
uniform vec4 picture_rect;  // 絵の範囲 (x, z, 幅, 奥行き)
uniform vec4 nail_counts;   // 各側面の釘の本数
uniform vec4 side_lengths;  // 各側面の長さ
uniform vec2 board_cells = vec2(17.0, 11.0);
uniform vec2 cell_size = vec2(2.0, 2.0);
uniform vec3 pencil_color : source_color = vec3(0.30, 0.29, 0.29);
uniform float pencil_strength : hint_range(0.0, 1.0) = 0.62;

// 布全体のゆるやかなうねり（高さ）
float sag(vec2 p) {
	return vnoise(p * 0.35) * 0.055 + vnoise(p * 0.9 + 17.0) * 0.022;
}

// 側面の布のしわ（高さ）: 釘に引っ張られた筋と、角の折り込み
float side_relief(vec2 q, int side) {
	float len = side_lengths[side];
	float count = nail_counts[side];
	float guess = floor(q.x / len * count);
	float h = 0.0;
	for (float k = -1.0; k <= 1.0; k += 1.0) {
		float i = guess + k;
		if (i < 0.0 || i >= count) {
			continue;
		}
		vec2 nail = texelFetch(nail_map, ivec2(int(i), side), 0).xy;
		vec2 d = q - nail;
		float r = length(d);
		// 釘のまわりのくぼみ
		h -= 0.016 * exp(-r * r / 0.030);
		// 釘から折り目へ向かって広がる放射状の張りじわ
		float a = atan(d.x, -d.y);
		float rays = sin(a * 5.0 + 1.2 * sin(a * 2.0) + hash21(vec2(i, float(side))) * 6.28);
		h += 0.020 * rays * smoothstep(0.06, 0.34, r) * exp(-r * 2.4) * smoothstep(1.5, 0.3, abs(a));
	}
	// 角の折り込み: 短い側（side 0, 2）の両端に、布を畳んだ斜めの段差
	if (side == 0 || side == 2) {
		float e = min(q.x, len - q.x);
		float fold = e - (0.10 + q.y * 0.42);
		h += 0.035 * (1.0 - smoothstep(-0.012, 0.012, fold));
		h += 0.010 * exp(-abs(fold + 0.05) * 30.0);
	}
	return h;
}

// 側面の布にできる影（釘の下・折り目の下・端の近く）
float side_shade(vec2 q, int side) {
	float len = side_lengths[side];
	float count = nail_counts[side];
	float guess = floor(q.x / len * count);
	float shade = 1.0;
	for (float k = -1.0; k <= 1.0; k += 1.0) {
		float i = guess + k;
		if (i < 0.0 || i >= count) {
			continue;
		}
		vec2 nail = texelFetch(nail_map, ivec2(int(i), side), 0).xy;
		// 頭の真下の接地影と、下へ落ちる影
		shade *= 1.0 - 0.55 * (1.0 - smoothstep(HEAD_RADIUS * 0.8, HEAD_RADIUS * 1.7, length(q - nail)));
		vec2 d = (q - nail - vec2(0.02, 0.10)) * vec2(1.0, 0.75);
		shade *= 1.0 - 0.38 * (1.0 - smoothstep(0.04, 0.16, length(d)));
	}
	if (side == 0 || side == 2) {
		float e = min(q.x, len - q.x);
		float fold = e - (0.10 + q.y * 0.42);
		shade *= 1.0 - 0.40 * exp(-max(fold, 0.0) * 22.0) * step(0.0, fold);
	}
	return shade;
}

// 絵の具の層。rgb は色（リニア）、a は濃さ
vec4 picture_at(vec2 p) {
	vec4 c = textureLod(picture, (p - picture_rect.xy) / picture_rect.zw, 0.0);
	vec3 rgb = c.rgb / max(c.a, 0.004);
	return vec4(pow(rgb, vec3(2.2)), c.a);
}

// 鉛筆の線。d: 線からの距離, along: 線に沿った位置, id: 線ごとの番号
float pencil(float d, float along, float id, float px) {
	d += (vnoise(vec2(along * 0.6, id * 9.7)) - 0.5) * 0.030; // 手描きのわずかなゆれ
	float width = 0.020 + 0.008 * vnoise(vec2(along * 2.0, id * 3.1 + 5.0));
	float soft = max(px, 0.006);
	float cover = clamp((width + soft - abs(d)) / soft, 0.0, 1.0);
	cover *= min(1.0, 2.0 * width / max(px, 0.0001)); // 遠くでは細さの分だけ薄くする
	float press = 0.65 + 0.35 * vnoise(vec2(along * 1.4, id * 5.3 + 11.0));
	return cover * press;
}

void fragment() {
	bool on_side = UV2.y > 0.0001;
	vec2 weave_uv = UV / WEAVE_TILE;
	vec3 base = texture(weave_albedo, weave_uv).rgb;
	vec3 n = texture(weave_normal, weave_uv).xyz * 2.0 - 1.0;
	n.z = sqrt(max(0.0, 1.0 - dot(n.xy, n.xy)));
	float px = max(length(dFdx(UV)), length(dFdy(UV)));
	// 糸の高さの近似。鉛筆や絵の具は、糸の盛り上がった所によく乗る
	float ridge = smoothstep(0.55, 0.86, base.g);

	// 下地のむら: 地塗りの刷毛目と、わずかな黄ばみ
	float brush = vnoise(vec2(UV.x * 0.9, UV.y * 14.0)) * 0.5 + vnoise(vec2(UV.x * 11.0, UV.y * 0.8)) * 0.5;
	float stain = fbm(UV * 0.22 + 7.0);
	base *= mix(vec3(1.0), vec3(0.985, 0.970, 0.935), stain);
	base *= 0.975 + 0.04 * brush;

	float eps = max(0.012, px);
	float level = sag(UV);
	vec2 slope = vec2(sag(UV + vec2(eps, 0.0)) - level, sag(UV + vec2(0.0, eps)) - level) / eps;

	if (on_side) {
		int side = int(COLOR.r * 4.0 + 0.5);
		vec2 q = UV2;

		// 裁ち端: 縦糸が1本ずつ違う長さでほつれる
		float hem = hem_depth(q.x, float(side));
		float thread = floor(q.x * THREADS * 2.0);
		float in_thread = abs(fract(q.x * THREADS * 2.0) - 0.5) * 2.0;
		float fray = pow(hash21(vec2(thread, float(side) + 2.0)), 3.0) * 0.12;
		if (q.y > hem && (q.y > hem + fray || in_thread > 0.62)) {
			discard;
		}

		// 側面に沿った傾き (右向き, 下向き) を求め、UV の向きに直す
		float h0 = side_relief(q, side);
		float hs = side_relief(q + vec2(eps, 0.0), side) - h0;
		float hd = side_relief(q + vec2(0.0, eps), side) - h0;
		vec2 g = vec2(hs, hd) / eps;
		float fade = smoothstep(0.02, 0.2, q.y);
		g *= fade;
		if (side == 0) {        // -Z 側: v は上向きに増える
			slope += vec2(g.x, -g.y);
		} else if (side == 1) { // +X 側: u は下向きに増える
			slope += vec2(g.y, g.x);
		} else if (side == 2) { // +Z 側: v は下向きに増える
			slope += vec2(g.x, g.y);
		} else {                // -X 側: u は上向きに増える
			slope += vec2(-g.y, g.x);
		}
		base *= mix(1.0, side_shade(q, side), fade);
		// 側面は地塗りが薄く、下へ行くほど生成りの布地が見える
		float raw = smoothstep(0.55, 1.25, q.y + (fbm(vec2(q.x * 2.2, q.y * 3.0) + float(side) * 9.0) - 0.5) * 0.7);
		base *= mix(vec3(1.0), vec3(0.86, 0.77, 0.62), raw);
		base *= 1.0 - 0.18 * smoothstep(hem - 0.06, hem, q.y);
	} else {
		vec2 cell = UV / cell_size;
		vec2 id = floor(cell);
		bool inside = id.x >= 0.0 && id.y >= 0.0 && id.x < board_cells.x && id.y < board_cells.y;

		// 描き足した絵。輪郭を細かく揺らし、薄い所は糸の山にだけ絵の具を乗せる
		vec4 art = picture_at(UV);
		if (art.a > 0.004) { // 白いままの所では何もしない
			vec2 wobble = (vec2(vnoise(UV * 34.0), vnoise(UV * 34.0 + 50.0)) - 0.5) * 0.022;
			art = picture_at(UV + wobble);
			float cover = smoothstep(0.10, 0.62, art.a + (ridge - 0.5) * 0.45 * (1.0 - art.a * 0.75));
			float bristle = vnoise(vec2(UV.x * 14.0 + UV.y * 5.0, UV.y * 70.0 - UV.x * 9.0));
			float fine = 1.0 - smoothstep(0.012, 0.035, px);
			vec3 pigment = art.rgb * (1.0 + (bristle - 0.5) * 0.26 * fine);
			// 絵の具の下にも布目が残る
			pigment *= mix(1.0, clamp(base.g / 0.80, 0.55, 1.12), 0.60);
			// 選べるマスでは絵を薄くして、ハイライトの色を見やすくする
			if (inside && texelFetch(cell_paint, ivec2(id), 0).a > 0.0) {
				cover *= 0.30;
			}
			base = mix(base, pigment, cover);
			// 絵の具の厚み
			float lift = 0.022;
			vec4 right = picture_at(UV + wobble + vec2(lift, 0.0));
			vec4 down = picture_at(UV + wobble + vec2(0.0, lift));
			float here = art.g * art.a;
			slope += vec2(right.g * right.a - here, down.g * down.a - here) * 0.9 * cover;
		}

		// 移動・射撃できるマス: 水彩のように布へにじませる
		if (inside) {
			vec4 paint = texelFetch(cell_paint, ivec2(id), 0);
			if (paint.a > 0.0) {
				vec2 f = (cell - id) * cell_size;
				vec2 to_edge = min(f, cell_size - f);
				float edge = min(to_edge.x, to_edge.y);
				edge += (fbm(UV * 3.5) - 0.5) * 0.10 + (vnoise(UV * 19.0) - 0.5) * 0.025;
				float area = smoothstep(0.055, 0.085 + px, edge);
				float rim = area * (1.0 - smoothstep(0.10, 0.24, edge)); // 縁にたまった濃い絵の具
				float wash = 0.60 + 0.24 * (fbm(UV * 1.6 + 23.0) - 0.5) + 0.10 * (brush - 0.5);
				float density = clamp(area * wash + rim * 0.42, 0.0, 0.95);
				density *= mix(1.12, 0.90, ridge); // 糸の谷に絵の具がたまる
				base = mix(base, base * paint.rgb * 1.15, clamp(density, 0.0, 1.0) * paint.a);
			}
		}

		// マスの境目: うすい鉛筆の下書き線
		vec2 line = floor(cell + 0.5);
		vec2 d = UV - line * cell_size;
		vec2 size = board_cells * cell_size;
		float over = 0.10; // 線の端は少しはみ出す
		float mark = 0.0;
		if (line.x >= 0.0 && line.x <= board_cells.x && UV.y > -over && UV.y < size.y + over) {
			mark = max(mark, pencil(d.x, UV.y, line.x + 1.0, px));
		}
		if (line.y >= 0.0 && line.y <= board_cells.y && UV.x > -over && UV.x < size.x + over) {
			mark = max(mark, pencil(d.y, UV.x, line.y + 51.0, px));
		}
		// 黒鉛は糸の山にだけ付く。遠くでは平均の濃さになる
		float grain = mix(0.35 + 0.85 * ridge * (0.6 + 0.6 * vnoise(UV * 90.0)), 0.85, smoothstep(0.01, 0.04, px));
		base = mix(base, pencil_color, clamp(mark * grain * pencil_strength, 0.0, 1.0));
	}

	n.xy *= 0.85;
	n.xy += vec2(-slope.x, slope.y);
	NORMAL_MAP = normalize(n) * 0.5 + 0.5;
	ALBEDO = min(base * vec3(1.13, 1.14, 1.17), vec3(0.96));
	ROUGHNESS = 0.96;
	SPECULAR = 0.15;
}
