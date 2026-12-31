shader_type spatial;

// 布の下からのぞく木枠。UV: (辺に沿った位置, 天面からの深さ) / COLOR.r: 側面の番号 / 4

#include "canvas_common.gdshaderinc"

float grain_height(vec2 p) {
	float bend = (fbm(p * vec2(0.35, 1.4)) - 0.5) * 1.1;
	float rings = fract((p.y + bend) * 7.0);
	return smoothstep(0.0, 0.75, rings) * (1.0 - smoothstep(0.86, 1.0, rings));
}

void fragment() {
	float side = floor(COLOR.r * 4.0 + 0.5);
	vec2 p = UV + vec2(side * 37.0, side * 5.0);
	float px = max(length(dFdx(UV)), length(dFdy(UV)));
	float detail = 1.0 - smoothstep(0.02, 0.07, px);

	float rings = mix(0.5, grain_height(p), detail);
	float fibre = mix(0.5, vnoise(p * vec2(3.0, 95.0)), detail);
	float pores = smoothstep(0.80, 0.95, vnoise(p * vec2(6.0, 60.0) + 31.0)) * detail;

	vec3 col = mix(vec3(0.62, 0.43, 0.25), vec3(0.42, 0.26, 0.13), rings * 0.75);
	col *= 0.84 + 0.30 * fibre;
	col *= 1.0 - 0.35 * pores;
	col *= 0.86 + 0.28 * fbm(p * vec2(0.3, 1.1) + 3.0);

	// 布の端が木に落とす影と、底の角の欠け・汚れ
	float under = UV.y - hem_depth(UV.x, side);
	col *= mix(0.42, 1.0, smoothstep(-0.02, 0.13, under));
	col *= mix(0.72, 1.0, smoothstep(0.0, 0.10, 2.0 - UV.y + (vnoise(vec2(p.x * 5.0, 1.0)) - 0.5) * 0.06));

	float e = max(0.006, px);
	vec2 slope = vec2(grain_height(p + vec2(e, 0.0)) - grain_height(p),
			grain_height(p + vec2(0.0, e)) - grain_height(p)) / e * 0.006 * detail;
	NORMAL_MAP = normalize(vec3(-slope.x, slope.y, 1.0)) * 0.5 + 0.5;
	ALBEDO = col;
	ROUGHNESS = 0.78;
	SPECULAR = 0.3;
}
