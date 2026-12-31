shader_type spatial;

// 絵筆。UV: (まわりの位置 0-1, 根元からの長さ) / UV2.x: 0 柄, 1 口金, 2 穂 / UV2.y: 部位の中での位置 0-1

#include "res://gfx/Canvas/canvas_common.gdshaderinc"

uniform vec3 handle_color : source_color = vec3(0.7, 0.5, 0.25);
uniform vec3 paint_color : source_color = vec3(0.1, 0.2, 0.6);

void fragment() {
	float around = UV.x * 6.2832;
	vec2 ring = vec2(cos(around), sin(around)); // 継ぎ目が出ないよう円周上の点で模様を作る
	float t = UV2.y;
	vec3 col;
	if (UV2.x < 0.5) {
		// 塗装した柄: うっすら木目が透け、手元と端は塗りがはげている
		float grain = vnoise(vec2(ring.x * 9.0 + UV.y * 0.25, ring.y * 9.0 + 4.0));
		col = handle_color * (0.86 + 0.24 * grain);
		float chip = smoothstep(0.66, 0.72, vnoise(ring * 2.6 + 6.0) * vnoise(vec2(UV.y * 1.7, 2.5)) * 1.15
				+ 0.22 * smoothstep(0.06, 0.0, t) + 0.12 * smoothstep(0.90, 1.0, t));
		col = mix(col, vec3(0.42, 0.26, 0.13) * (0.7 + 0.5 * grain), chip);
		// 乾いた絵の具のはね
		col = mix(col, paint_color * 0.9, smoothstep(0.84, 0.87, vnoise(vec2(ring.x * 4.0, ring.y * 4.0 + UV.y * 4.0) + 9.0)) * smoothstep(0.55, 0.8, t));
		ROUGHNESS = mix(0.28, 0.75, chip);
		SPECULAR = 0.5;
	} else if (UV2.x < 1.5) {
		// 金属の口金: 2か所の締め跡と細かい傷
		float marks = vnoise(vec2(UV.y * 60.0, ring.x * 3.0 + ring.y * 2.0));
		col = mix(vec3(0.52, 0.50, 0.46), vec3(0.78, 0.76, 0.70), marks);
		col *= 0.75 + 0.35 * smoothstep(-0.6, 0.9, ring.y);
		float crimp = min(abs(t - 0.22), abs(t - 0.36));
		col *= mix(0.45, 1.0, smoothstep(0.0, 0.045, crimp));
		METALLIC = 0.25;
		ROUGHNESS = 0.30 + 0.15 * marks;
		SPECULAR = 0.7;
	} else {
		// 穂: 毛の1本ずつの筋。先へ行くほど絵の具を含む
		float hairs = vnoise(vec2(ring.x * 34.0 + ring.y * 5.0, ring.y * 34.0 + UV.y * 0.6));
		float fine = vnoise(vec2(ring.x * 80.0, ring.y * 80.0 + UV.y * 1.2));
		vec3 hair = mix(vec3(0.26, 0.15, 0.07), vec3(0.66, 0.48, 0.27), hairs * 0.6 + fine * 0.4);
		float loaded = smoothstep(0.34, 0.60, t + (hairs - 0.5) * 0.45);
		col = mix(hair, paint_color * (0.70 + 0.55 * hairs), loaded);
		ROUGHNESS = mix(0.70, 0.28, loaded);
		SPECULAR = 0.5;
	}
	ALBEDO = col;
}
