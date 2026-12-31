shader_type spatial;

// パレットに絞り出した、つやのある油絵の具。COLOR: 絵の具の色（リニア）

#include "res://gfx/Canvas/canvas_common.gdshaderinc"

void fragment() {
	float swirl = vnoise(UV * vec2(5.0, 30.0));
	ALBEDO = COLOR.rgb * (0.86 + 0.28 * swirl);
	ROUGHNESS = 0.22 + 0.12 * swirl;
	SPECULAR = 0.55;
}
