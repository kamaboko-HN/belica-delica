shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

// 駒の下に敷く、柔らかい影。座標は駒のモデル空間

uniform vec2 light_slope = vec2(0.0, -0.376); // 高さ1あたりの影のずれ（ワールドの x, z）

varying vec2 pos;
varying vec2 drop;

float box(vec2 p, vec2 lo, vec2 hi) {
	vec2 d = abs(p - (lo + hi) * 0.5) - (hi - lo) * 0.5;
	return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

float piece(vec2 p) {
	return min(box(p, vec2(-0.3, -1.0), vec2(0.7, 1.0)), box(p, vec2(0.6, -0.5), vec2(1.2, 0.5)));
}

void vertex() {
	pos = VERTEX.xz;
	drop = (inverse(MODEL_MATRIX) * vec4(light_slope.x, 0.0, light_slope.y, 0.0)).xz;
}

void fragment() {
	float cast = min(piece(pos - drop * 0.35), piece(pos - drop * 0.15));
	float shade = 0.42 * (1.0 - smoothstep(-0.10, 0.12, cast));
	shade = max(shade, 0.50 * exp(-max(piece(pos), 0.0) * 13.0));
	ALBEDO = vec3(0.09, 0.06, 0.04);
	ALPHA = shade * (1.0 - smoothstep(0.22, 0.38, piece(pos)));
}
