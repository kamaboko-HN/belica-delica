shader_type spatial;

// 鉄の釘（鋲）。INSTANCE_CUSTOM: (乱数, 錆の量, 0, 0)

#include "canvas_common.gdshaderinc"

varying vec3 local_pos;
varying flat vec2 seed;

void vertex() {
	local_pos = VERTEX;
	seed = INSTANCE_CUSTOM.xy;
}

void fragment() {
	vec2 p = local_pos.xz + seed.x * 40.0;
	float rust = smoothstep(0.62 - seed.y * 0.30, 0.80, fbm(p * 26.0) + 0.25 * smoothstep(0.075, 0.105, length(local_pos.xz)));
	float dents = vnoise(p * 60.0);
	float scratch = smoothstep(0.82, 0.95, vnoise(vec2(p.x * 190.0 + p.y * 60.0, p.y * 22.0)));
	vec3 steel = mix(vec3(0.46, 0.47, 0.50), vec3(0.72, 0.73, 0.75), dents * 0.6 + scratch * 0.5);
	vec3 oxide = mix(vec3(0.30, 0.13, 0.06), vec3(0.50, 0.25, 0.11), vnoise(p * 80.0));
	ALBEDO = mix(steel, oxide, rust);
	METALLIC = mix(0.20, 0.0, rust);
	ROUGHNESS = mix(0.36 + 0.15 * dents, 0.9, rust);
	SPECULAR = 0.6;
}
