shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled;

// 指示の矢印: 筆の1ストローク。UV: (描き始めからの長さ, 幅方向 -1〜1) / UV2.x: ストローク全体の長さ
// is_halo のときは、盤面や駒の色に埋もれないよう、同じ形の下塗りを白っぽく太めに描く

#include "res://gfx/Canvas/canvas_common.gdshaderinc"

uniform vec3 paint_color : source_color = vec3(0.3, 0.4, 0.7);
uniform vec3 halo_color : source_color = vec3(0.97, 0.94, 0.87);
uniform bool is_halo = false;
uniform float seed = 0.0;
uniform float progress = 1.0; // 描き進んだ割合

void fragment() {
	float d = UV.x;
	float total = UV2.x;
	// 帯は下塗りの分だけ太い。絵の具の幅を 1 とした位置に直す
	float v = UV.y * 1.45;
	vec2 offset = vec2(seed * 13.0, seed * 57.0);

	float hairs = vnoise(vec2(d * 1.6, v * 7.0) + offset);         // 毛束
	float fine = vnoise(vec2(d * 3.5, v * 21.0) + offset.yx);      // 毛の1本ずつ
	float bristle = hairs * 0.55 + fine * 0.45;
	float ragged = vnoise(vec2(d * 7.0, sign(v) * 4.0) + offset) - 0.5;

	// 筆を置いた所は太く、抜く所は細くかすれる
	float t = clamp(d / total, 0.0, 1.0);
	float width = mix(1.0, 0.82, smoothstep(0.45, 1.0, t)) * (0.90 + 0.10 * smoothstep(0.35, 0.0, d));
	width += ragged * 0.16;
	float reach = is_halo ? width + 0.34 : width;
	float px = max(fwidth(v), 0.01);
	float a = 1.0 - smoothstep(reach - 0.10 - px, reach + px, abs(v) + (fine - 0.5) * 0.16);

	float tip = is_halo ? 0.0 : 0.05;
	a *= smoothstep(0.0, 0.05, d - tip - 0.07 * hairs - 0.05 * v * v);
	a *= smoothstep(0.0, 0.05, total - d - tip - 0.16 * bristle * min(total, 1.0));

	// 描いている途中の筆先
	a *= smoothstep(0.0, 0.05, progress * (total + 0.2) - d - 0.12 * bristle);

	if (is_halo) {
		ALBEDO = halo_color;
		ALPHA = a * 0.80;
	} else {
		// 絵の具が切れてくるとかすれる
		float dry = smoothstep(0.35, 1.0, t) * 0.52 + 0.10;
		a *= mix(0.10, 1.0, smoothstep(dry - 0.12, dry + 0.08, bristle));
		vec3 col = paint_color * (0.72 + 0.56 * bristle);
		// 筆の両側に寄った、絵の具の濃い縁
		col *= 1.0 - 0.28 * smoothstep(0.55, 0.95, abs(v) / width);
		ALBEDO = col;
		ALPHA = a * 0.96;
	}
}
