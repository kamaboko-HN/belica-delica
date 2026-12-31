// キャンバス関連のシェーダーで共有する関数

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
			mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	return vnoise(p) * 0.5 + vnoise(p * 2.03 + 17.0) * 0.3 + vnoise(p * 4.1 + 41.0) * 0.2;
}

// 側面の布の裁ち端の深さ（天面からの距離）。s は辺に沿った位置
float hem_depth(float s, float side) {
	return 1.42 + (vnoise(vec2(s * 0.55, side * 7.0)) - 0.5) * 0.16
			+ (vnoise(vec2(s * 3.1, side * 7.0 + 3.0)) - 0.5) * 0.05;
}
