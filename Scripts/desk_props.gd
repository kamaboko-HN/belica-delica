extends Node3D
class_name DeskProps

## 机の上の小物: キャンバスの左にパレット、右に大小2本の筆（player1 側から見た左右）
## 見た目だけで、クリック判定は持たない

const PALETTE_SHADER := preload("res://gfx/Desk/palette.gdshader")
const PAINT_SHADER := preload("res://gfx/Desk/paint.gdshader")
const BRUSH_SHADER := preload("res://gfx/Desk/brush.gdshader")
const WOOD_ALBEDO := preload("res://gfx/Desk/desk_wood.webp")

const PALETTE_GAP := 7.6            # キャンバスの左端からパレットの中心まで
const PALETTE_ANGLE := -12.0        # パレットの向き（度）
const PALETTE_THICKNESS := 0.30
const PALETTE_BEVEL := 0.09
const PALETTE_HOLE_CENTER := Vector2(3.35, 1.25)
const PALETTE_HOLE_RADIUS := Vector2(0.66, 0.52)
const OUTLINE_POINTS := 128

const PAINT_COLORS: Array[Color] = [
	Color(0.93, 0.92, 0.87), # 白
	Color(0.96, 0.78, 0.10), # 黄
	Color(0.76, 0.50, 0.14), # 黄土
	Color(0.87, 0.24, 0.10), # 朱
	Color(0.58, 0.05, 0.12), # 深紅
	Color(0.10, 0.18, 0.60), # 群青
	Color(0.05, 0.40, 0.30), # 緑
	Color(0.30, 0.16, 0.09), # 焦茶
	Color(0.07, 0.07, 0.08), # 黒
]

## 筆の寸法。gap: キャンバスの右端からの距離, shift: 奥行き方向のずれ
const BRUSHES := [
	{"name": "BrushLarge", "gap": 3.4, "shift": 1.0, "angle": 5.0, "handle": 11.5, "ferrule": 2.3, "hair": 2.5,
		"radius": 0.42, "tip_width": 0.62, "flat": 0.42, "point": 0.80,
		"handle_color": Color(0.80, 0.56, 0.26), "paint": Color(0.10, 0.18, 0.60)},
	{"name": "BrushSmall", "gap": 6.3, "shift": 2.4, "angle": -7.0, "handle": 8.6, "ferrule": 1.3, "hair": 1.25,
		"radius": 0.21, "tip_width": 0.20, "flat": 1.0, "point": 0.06,
		"handle_color": Color(0.12, 0.38, 0.40), "paint": Color(0.87, 0.24, 0.10)},
]

## 小物を並べ、机のシェーダーが影を描くための情報を desk_material に渡す
func build(canvas_rect: Rect2, desk_material: ShaderMaterial) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()

	var middle := canvas_rect.get_center().y
	_add_palette(Vector2(canvas_rect.position.x - PALETTE_GAP, middle), desk_material)

	var shadows := PackedVector4Array()
	var radii := PackedFloat32Array()
	for spec in BRUSHES:
		var length: float = spec.handle + spec.ferrule + spec.hair
		var brush := _add_brush(spec)
		brush.position = Vector3(canvas_rect.end.x + spec.gap, 0, middle + spec.shift + length / 2.0)
		brush.rotation_degrees.y = spec.angle
		var from := brush.transform * Vector3.ZERO
		var to := brush.transform * Vector3(0, 0, -length)
		shadows.append(Vector4(from.x, from.z, to.x, to.z))
		radii.append(spec.radius)
	desk_material.set_shader_parameter("brush_lines", shadows)
	desk_material.set_shader_parameter("brush_radii", Vector2(radii[0], radii[1]))

######################################
## パレット							##
######################################

## 中心から見た角度 angle（+X から +Z へ）でのふちまでの距離
func _palette_radius(angle: float) -> float:
	var c := absf(cos(angle)) / 5.7
	var s := absf(sin(angle)) / 4.2
	var r := pow(pow(c, 2.3) + pow(s, 2.3), -1.0 / 2.3)
	# 手前側の、指をかけるくぼみ
	r *= 1.0 - 0.27 * exp(-pow(angle_difference(deg_to_rad(66.0), angle) / 0.27, 2.0))
	return r * (1.0 + 0.025 * sin(angle * 2.0 + 0.6))

func _add_palette(center: Vector2, desk_material: ShaderMaterial) -> void:
	var root := Node3D.new()
	root.name = "Palette"
	add_child(root)
	root.position = Vector3(center.x, 0, center.y)
	root.rotation_degrees.y = PALETTE_ANGLE

	# 奥側のふちに沿って絵の具を並べる
	var blobs := PackedVector4Array()
	var colors := PackedVector4Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1816
	for i in PAINT_COLORS.size():
		var angle := deg_to_rad(lerpf(158.0, 352.0, float(i) / (PAINT_COLORS.size() - 1)))
		var p := Vector2.from_angle(angle) * _palette_radius(angle) * 0.77
		blobs.append(Vector4(p.x, p.y, rng.randf_range(0.46, 0.62) * (1.2 if i == 0 else 1.0), 0))
		var color := PAINT_COLORS[i]
		colors.append(Vector4(color.r, color.g, color.b, 1))
	var count := blobs.size()
	blobs.resize(12)
	colors.resize(12)

	var material := ShaderMaterial.new()
	material.shader = PALETTE_SHADER
	material.set_shader_parameter("wood_albedo", WOOD_ALBEDO)
	material.set_shader_parameter("hole", Vector4(PALETTE_HOLE_CENTER.x, PALETTE_HOLE_CENTER.y,
			PALETTE_HOLE_RADIUS.x, PALETTE_HOLE_RADIUS.y))
	material.set_shader_parameter("blobs", blobs)
	material.set_shader_parameter("blob_colors", colors)
	material.set_shader_parameter("blob_count", count)
	_add_mesh(root, "Board", _make_palette_mesh(), material)

	var paint_material := ShaderMaterial.new()
	paint_material.shader = PAINT_SHADER
	_add_mesh(root, "Paint", _make_paint_mesh(blobs, count), paint_material)

	# 影用: ふちまでの距離を角度ごとに並べた表
	var outline := Image.create(256, 1, false, Image.FORMAT_RF)
	for i in 256:
		outline.set_pixel(i, 0, Color(_palette_radius(TAU * (i + 0.5) / 256.0), 0, 0))
	desk_material.set_shader_parameter("palette_outline", ImageTexture.create_from_image(outline))
	desk_material.set_shader_parameter("palette_place",
			Vector3(center.x, center.y, deg_to_rad(PALETTE_ANGLE)))

func _make_palette_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var outline := PackedVector2Array()
	for i in OUTLINE_POINTS:
		var a := TAU * i / OUTLINE_POINTS
		outline.append(Vector2.from_angle(a) * _palette_radius(a))
	var normals := PackedVector2Array()
	for i in OUTLINE_POINTS:
		var t := outline[(i + 1) % OUTLINE_POINTS] - outline[i - 1]
		normals.append(Vector2(t.y, -t.x).normalized())

	# 天面（親指の穴はシェーダーで抜く）
	_palette_vertex(st, Vector2.ZERO, PALETTE_THICKNESS, Vector3.UP, 1.0)
	for i in OUTLINE_POINTS:
		_palette_vertex(st, outline[i] - normals[i] * PALETTE_BEVEL, PALETTE_THICKNESS, Vector3.UP, 1.0)
	for i in OUTLINE_POINTS:
		for v in [0, 1 + i, 1 + (i + 1) % OUTLINE_POINTS]:
			st.add_index(v)

	# 丸めたふちと側面
	const ROWS := 5
	var first := 1 + OUTLINE_POINTS
	for i in OUTLINE_POINTS:
		for row in ROWS:
			var bend := deg_to_rad(90.0) * minf(float(row) / (ROWS - 2), 1.0)
			var p := outline[i] - normals[i] * PALETTE_BEVEL * (1.0 - sin(bend))
			var y := PALETTE_THICKNESS - PALETTE_BEVEL * (1.0 - cos(bend))
			if row == ROWS - 1:
				y = 0.0
			_palette_vertex(st, p, y, Vector3(normals[i].x * sin(bend), cos(bend), normals[i].y * sin(bend)), 0.0)
	_add_ring_indices(st, first, OUTLINE_POINTS, ROWS)

	# 穴の内側の壁
	const HOLE_POINTS := 40
	first += OUTLINE_POINTS * ROWS
	for i in HOLE_POINTS:
		var dir := Vector2.from_angle(TAU * i / HOLE_POINTS)
		for y in [PALETTE_THICKNESS, 0.0]:
			_palette_vertex(st, PALETTE_HOLE_CENTER + dir * PALETTE_HOLE_RADIUS, y, Vector3(-dir.x, 0, -dir.y), 0.0)
	_add_ring_indices(st, first, HOLE_POINTS, 2)
	return st.commit()

func _palette_vertex(st: SurfaceTool, p: Vector2, y: float, normal: Vector3, is_top: float) -> void:
	var tangent := Vector3(1, 0, 0) if absf(normal.x) < 0.9 else Vector3(0, 0, 1)
	st.set_normal(normal)
	st.set_tangent(Plane((tangent - normal * normal.dot(tangent)).normalized(), 1))
	st.set_uv(p)
	st.set_uv2(Vector2(is_top, 0))
	st.add_vertex(Vector3(p.x, y, p.y))

## 絞り出した絵の具: 渦を巻いた山と、つんと立った先端
func _make_paint_mesh(blobs: PackedVector4Array, count: int) -> ArrayMesh:
	const SEGMENTS := 56
	const RINGS := 22
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	for b in count:
		var center := Vector2(blobs[b].x, blobs[b].y)
		var radius := blobs[b].z
		var phase := b * 2.4
		var lean := Vector2.from_angle(phase * 1.7) * 0.22 * radius # 先端が倒れる向き
		st.set_color(PAINT_COLORS[b].srgb_to_linear())
		for i in SEGMENTS:
			var a := TAU * i / SEGMENTS
			var edge := radius * (1.0 + 0.10 * sin(a * 2.0 + phase) + 0.06 * sin(a * 3.0 - phase * 2.0) + 0.025 * sin(a * 7.0 + phase))
			for ring in RINGS:
				var r := 1.0 - float(ring) / (RINGS - 1) # 外側から中心へ
				var dome := sqrt(maxf(0.0, 1.0 - pow(r, 2.6)))
				var spiral := sin(r * 15.0 + a + phase)
				var h := radius * (0.36 * dome + 0.055 * spiral * dome * minf(1.0, r * 4.0) + 0.34 * exp(-r * r * 22.0))
				var p := center + Vector2.from_angle(a) * edge * r + lean * exp(-r * r * 9.0)
				st.set_uv(Vector2(b + r * 0.4 + sin(a) * 0.2, r + cos(a) * 0.1))
				st.add_vertex(Vector3(p.x, PALETTE_THICKNESS - 0.01 + h, p.y))
		_add_ring_indices(st, b * SEGMENTS * RINGS, SEGMENTS, RINGS, true)
	st.generate_normals()
	return st.commit()

######################################
## 筆								##
######################################

## 原点が柄の端、穂先が -Z（奥）を向く筆
func _add_brush(spec: Dictionary) -> Node3D:
	var material := ShaderMaterial.new()
	material.shader = BRUSH_SHADER
	material.set_shader_parameter("handle_color", spec.handle_color)
	material.set_shader_parameter("paint_color", spec.paint)
	return _add_mesh(self, spec.name, _make_brush_mesh(spec), material)

func _make_brush_mesh(spec: Dictionary) -> ArrayMesh:
	const SEGMENTS := 48
	const STEPS := 28
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var start := 0.0
	for part in 3:
		var length: float = [spec.handle, spec.ferrule, spec.hair][part]
		for i in SEGMENTS + 1:
			var a := TAU * i / SEGMENTS
			for k in STEPS + 1:
				var t := float(k) / STEPS
				var size := _brush_section(spec, part, t)
				var slope := (_brush_section(spec, part, minf(t + 0.01, 1.0)) - _brush_section(spec, part, maxf(t - 0.01, 0.0))) / (0.02 * length)
				# 穂先はまっすぐ切りそろえず、毛の長さを少しばらつかせる
				var along := start + length * t
				if part == 2:
					along += length * 0.05 * t * (sin(a * 9.0) + 0.6 * sin(a * 17.0 + 1.0))
				st.set_normal(Vector3(cos(a) * size.y, sin(a) * size.x,
						(absf(cos(a)) * slope.x * size.y + absf(sin(a)) * slope.y * size.x)).normalized())
				st.set_uv(Vector2(float(i) / SEGMENTS, along))
				st.set_uv2(Vector2(part, t))
				st.add_vertex(Vector3(cos(a) * size.x, spec.radius + sin(a) * size.y, -along))
		var first := part * (SEGMENTS + 1) * (STEPS + 1)
		for i in SEGMENTS:
			for k in STEPS:
				var v := first + i * (STEPS + 1) + k
				var w := v + STEPS + 1
				for index in [v, w, v + 1, w, w + 1, v + 1]:
					st.add_index(index)
		start += length
	return st.commit()

## 部位 part の位置 t (0-1) での断面の半径 (横, 縦)
func _brush_section(spec: Dictionary, part: int, t: float) -> Vector2:
	var r: float = spec.radius
	var neck := r * 0.62
	var tip := Vector2(spec.tip_width, spec.tip_width * spec.flat)
	match part:
		0: # 柄: 端は丸く細く、口金の少し手前がいちばん太い
			var body := lerpf(0.34, 1.0, smoothstep(0.0, 0.80, t)) * r
			body = lerpf(body, neck, smoothstep(0.82, 1.0, t))
			body *= sqrt(clampf(1.0 - pow(1.0 - minf(t / 0.03, 1.0), 2.0), 0.0, 1.0))
			return Vector2(body, body)
		1: # 口金: 丸い根元から、穂の形へ変わる
			var base := Vector2(neck, neck) * 1.07
			var section := base.lerp(tip, smoothstep(0.35, 1.0, t))
			var crimp := exp(-pow((t - 0.22) / 0.03, 2.0)) + exp(-pow((t - 0.36) / 0.03, 2.0))
			return section * (1.0 - 0.06 * crimp)
		_: # 穂: 少しふくらんでから、先へすぼまる
			var width := tip.x * lerpf(0.96 + 0.16 * sin(t * PI * 0.9), spec.point, smoothstep(0.35, 1.0, t))
			var thick := tip.y * lerpf(0.96 + 0.20 * sin(t * PI * 0.9), 0.06, smoothstep(0.30, 1.0, t))
			var close := sqrt(maxf(0.0, 1.0 - pow(t, 14.0)))
			return Vector2(width, thick) * close

######################################
## 共通								##
######################################

func _add_mesh(parent: Node3D, node_name: String, mesh: Mesh, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.material_override = material
	parent.add_child(instance)
	return instance

## まわりを1周する帯の面を張る（各列に rows 個の頂点が、外から順に並ぶ）
func _add_ring_indices(st: SurfaceTool, first: int, columns: int, rows: int, flip: bool = false) -> void:
	for c in columns:
		for r in rows - 1:
			var a := first + c * rows + r
			var b := first + ((c + 1) % columns) * rows + r
			var quad := [a, b, a + 1, b, b + 1, a + 1] if flip else [a, a + 1, b, b, a + 1, b + 1]
			for i in quad:
				st.add_index(i)
