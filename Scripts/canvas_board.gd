extends Node3D
class_name CanvasBoard

## 盤面の見た目: 木枠に張って、側面を釘で留めた白いキャンバス
## マスの管理とクリック判定は GridMap が受け持つ（GridMap 自体は非表示）。ここは描画だけを行う

const CLOTH_SHADER := preload("res://gfx/Canvas/canvas_cloth.gdshader")
const WOOD_SHADER := preload("res://gfx/Canvas/canvas_wood.gdshader")
const NAIL_SHADER := preload("res://gfx/Canvas/canvas_nail.gdshader")
const WEAVE_ALBEDO := preload("res://gfx/Canvas/canvas_weave.webp")
const WEAVE_NORMAL := preload("res://gfx/Canvas/canvas_weave_normal.webp")

## MeshLibrary のブロックID → マスに塗る絵の具の色（Base Plate は塗らない）
const PAINT_COLORS := {
	1: Color(0.10, 0.62, 0.34), # 移動できる
	2: Color(0.88, 0.20, 0.13), # 射撃できる
	3: Color(0.95, 0.66, 0.05), # 移動も射撃もできる
}

const MARGIN := 0.5          # マスの外側の余白
const EDGE_RADIUS := 0.12    # 天面から側面への折り目の丸み
const EDGE_STEPS := 6
const CLOTH_DROP := 1.65     # 側面の布の長さ（実際の裁ち端はシェーダーが切り取る）
const WOOD_INSET := 0.03     # 木枠は布の厚みの分だけ内側
const NAIL_SPACING := 1.0
const NAIL_DEPTH := 0.92     # 天面から釘までの距離

## キャンバスを乗せる机（なくてもよい）
@export var desk: Desk

var _paint_image: Image
var _paint_texture: ImageTexture
var _picture: BoardPaint # 草原・通り道・着弾跡を描き足していく層
var _cell_size := Vector2.ONE

## 盤面の大きさ（マス数）に合わせてキャンバスを作り直す
func build(cells: Vector2i, cell_size: Vector3) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()

	_paint_image = Image.create(cells.x, cells.y, false, Image.FORMAT_RGBA8)
	_paint_texture = ImageTexture.create_from_image(_paint_image)

	var size := Vector2(cells.x * cell_size.x, cells.y * cell_size.z)
	var outer := Rect2(Vector2.ZERO, size).grow(MARGIN)
	_cell_size = Vector2(cell_size.x, cell_size.z)
	_picture = BoardPaint.new()
	_picture.name = "Picture"
	add_child(_picture)
	_picture.setup(size, MARGIN, _cell_size)
	var nails := _place_nails(outer)

	var cloth_material := ShaderMaterial.new()
	cloth_material.shader = CLOTH_SHADER
	cloth_material.set_shader_parameter("weave_albedo", WEAVE_ALBEDO)
	cloth_material.set_shader_parameter("weave_normal", WEAVE_NORMAL)
	cloth_material.set_shader_parameter("cell_paint", _paint_texture)
	cloth_material.set_shader_parameter("picture", _picture.get_texture())
	cloth_material.set_shader_parameter("picture_rect", Vector4(outer.position.x, outer.position.y, outer.size.x, outer.size.y))
	cloth_material.set_shader_parameter("board_cells", Vector2(cells))
	cloth_material.set_shader_parameter("cell_size", Vector2(cell_size.x, cell_size.z))
	cloth_material.set_shader_parameter("nail_map", _make_nail_map(nails))
	cloth_material.set_shader_parameter("nail_counts",
			Vector4(nails[0].size(), nails[1].size(), nails[2].size(), nails[3].size()))
	cloth_material.set_shader_parameter("side_lengths",
			Vector4(outer.size.x, outer.size.y, outer.size.x, outer.size.y))
	_add_mesh("Cloth", _make_cloth_mesh(outer, cell_size.y), cloth_material)

	var wood_material := ShaderMaterial.new()
	wood_material.shader = WOOD_SHADER
	_add_mesh("Stretcher", _make_wood_mesh(outer.grow(-WOOD_INSET), cell_size.y), wood_material)

	_add_nails(nails, outer, cell_size.y)
	if is_instance_valid(desk):
		desk.build(outer, cell_size.y)

## マスの塗りを変える。item_id は GridMap のブロックID
func set_cell(cell: Vector2i, item_id: int) -> void:
	if _paint_image == null or not Rect2i(Vector2i.ZERO, _paint_image.get_size()).has_point(cell):
		return
	_paint_image.set_pixelv(cell, PAINT_COLORS.get(item_id, Color(0, 0, 0, 0)))
	_paint_texture.update(_paint_image)

######################################
## 盤面に描く絵						##
######################################

## 初期配置のマスを草原に塗る
func paint_meadow(cells: Array[Vector2i]) -> void:
	var rects: Array[Rect2] = []
	for cell in cells:
		rects.append(Rect2(Vector2(cell) * _cell_size, _cell_size))
	_picture.paint_meadow(rects)

## 移動中の駒の足元に、草原と移動の跡を描いていく
func begin_trail(unit: Node3D, type: String) -> void:
	_picture.begin_trail(unit, type)

func finish_trail(unit: Node3D) -> void:
	_picture.finish_trail(unit)

## 砲弾の着弾跡を描く。from は撃った駒のマス
func paint_impact(cell: Vector2i, from: Vector2i) -> void:
	_picture.paint_impact((Vector2(cell) + Vector2.ONE * 0.5) * _cell_size, Vector2(cell - from) * _cell_size)

######################################
## メッシュの作成					##
######################################

func _add_mesh(node_name: String, mesh: Mesh, material: Material) -> void:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.material_override = material
	add_child(instance)

## 側面の情報。0: -Z, 1: +X, 2: +Z, 3: -X
## start: 辺の始点の角, along: 辺に沿う向き（+X か +Z）, out: 外向き
func _side(rect: Rect2, index: int) -> Dictionary:
	match index:
		0: return {"start": rect.position, "along": Vector2.RIGHT, "out": Vector2.UP, "length": rect.size.x}
		1: return {"start": Vector2(rect.end.x, rect.position.y), "along": Vector2.DOWN, "out": Vector2.RIGHT, "length": rect.size.y}
		2: return {"start": Vector2(rect.position.x, rect.end.y), "along": Vector2.RIGHT, "out": Vector2.DOWN, "length": rect.size.x}
		_: return {"start": rect.position, "along": Vector2.DOWN, "out": Vector2.LEFT, "length": rect.size.y}

func _make_cloth_mesh(outer: Rect2, top: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var core := outer.grow(-EDGE_RADIUS)
	var index := 0

	# 天面
	st.set_color(Color(0, 0, 0))
	for corner in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
		var p: Vector2 = core.position + core.size * corner
		st.set_normal(Vector3.UP)
		st.set_tangent(Plane(1, 0, 0, 1))
		st.set_uv(p)
		st.set_uv2(Vector2.ZERO)
		st.add_vertex(Vector3(p.x, top, p.y))
	for i in [0, 1, 2, 0, 2, 3]:
		st.add_index(i)
	index = 4

	# 側面: 折り目の丸みから裁ち端まで。両端の角は隣の辺と45度ずつ分け合う
	for side_index in 4:
		var side := _side(core, side_index)
		var along: Vector2 = side.along
		var out: Vector2 = side.out
		var columns: Array[Vector3] = [] # (辺に沿った位置, 向きの角度, 布の上でのずれ)
		for i in EDGE_STEPS + 1:
			var a := deg_to_rad(45.0) * (float(i) / EDGE_STEPS - 1.0)
			columns.append(Vector3(0.0, a, a * EDGE_RADIUS))
		for i in EDGE_STEPS + 1:
			var a := deg_to_rad(45.0) * float(i) / EDGE_STEPS
			columns.append(Vector3(side.length, a, a * EDGE_RADIUS))

		var rows := EDGE_STEPS + 2
		for column in columns:
			var base: Vector2 = side.start + along * column.x
			var dir: Vector2 = out * cos(column.y) + along * sin(column.y)
			for row in rows:
				var bend := deg_to_rad(90.0) * minf(float(row) / EDGE_STEPS, 1.0)
				var drop := bend * EDGE_RADIUS # 布に沿って測った長さ
				var flat := base + dir * EDGE_RADIUS * sin(bend)
				var y := top - EDGE_RADIUS * (1.0 - cos(bend))
				if row == rows - 1:
					y = top - CLOTH_DROP
					drop += CLOTH_DROP - EDGE_RADIUS
				var normal := Vector3(dir.x * sin(bend), cos(bend), dir.y * sin(bend))
				# 接線は、布の U（+X）方向が折れ曲がった先の向き
				var tangent := Vector3(1, 0, 0)
				if absf(out.x) > 0.5:
					tangent = Vector3(dir.x * cos(bend), -sin(bend), dir.y * cos(bend)) * out.x
				tangent = (tangent - normal * normal.dot(tangent)).normalized()
				st.set_normal(normal)
				st.set_tangent(Plane(tangent, 1))
				st.set_color(Color(side_index / 4.0, 0, 0))
				st.set_uv(base + along * column.z + out * drop)
				st.set_uv2(Vector2(column.x + EDGE_RADIUS + column.z, top - y))
				st.add_vertex(Vector3(flat.x, y, flat.y))
		# 面の表裏は、辺に沿う向きと外向きの関係で決まる
		var flip := along.cross(out) > 0.0
		_add_grid_indices(st, index, columns.size(), rows, flip)
		index += columns.size() * rows
	return st.commit()

func _make_wood_mesh(rect: Rect2, height: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side_index in 4:
		var side := _side(rect, side_index)
		var out: Vector2 = side.out
		var normal := Vector3(out.x, 0, out.y)
		for s in [0.0, side.length]:
			var p: Vector2 = side.start + side.along * s
			for y in [height - EDGE_RADIUS * 2.0, 0.0]:
				st.set_normal(normal)
				st.set_tangent(Plane(Vector3.UP.cross(normal), 1))
				st.set_color(Color(side_index / 4.0, 0, 0))
				st.set_uv(Vector2(s, height - y))
				st.add_vertex(Vector3(p.x, y, p.y))
		_add_grid_indices(st, side_index * 4, 2, 2, side.along.cross(out) > 0.0)
	return st.commit()

func _add_grid_indices(st: SurfaceTool, first: int, columns: int, rows: int, flip: bool) -> void:
	for c in columns - 1:
		for r in rows - 1:
			var a := first + c * rows + r
			var b := a + rows
			var quad := [a, b, b + 1, a, b + 1, a + 1] if flip else [a, b + 1, b, a, a + 1, b + 1]
			for i in quad:
				st.add_index(i)

######################################
## 釘								##
######################################

## 各側面の釘の位置 (辺に沿った位置, 深さ)。手で打ったように少しずつずらす
func _place_nails(outer: Rect2) -> Array[PackedVector2Array]:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1815 # 毎回同じ見た目にする
	var result: Array[PackedVector2Array] = []
	for side_index in 4:
		var length: float = _side(outer, side_index).length
		var count := maxi(1, roundi(length / NAIL_SPACING))
		var points := PackedVector2Array()
		for i in count:
			points.append(Vector2(
					(i + 0.5) * length / count + rng.randf_range(-0.09, 0.09),
					NAIL_DEPTH + rng.randf_range(-0.05, 0.05)))
		result.append(points)
	return result

## 布のシェーダーが釘のまわりのしわと影を描くための位置表
func _make_nail_map(nails: Array[PackedVector2Array]) -> ImageTexture:
	var width := 1
	for points in nails:
		width = maxi(width, points.size())
	var image := Image.create(width, 4, false, Image.FORMAT_RGF)
	for side_index in 4:
		for i in nails[side_index].size():
			var p := nails[side_index][i]
			image.set_pixel(i, side_index, Color(p.x, p.y, 0))
	return ImageTexture.create_from_image(image)

func _add_nails(nails: Array[PackedVector2Array], outer: Rect2, top: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1816
	var transforms: Array[Transform3D] = []
	for side_index in 4:
		var side := _side(outer, side_index)
		var out := Vector3(side.out.x, 0, side.out.y)
		var along := Vector3(side.along.x, 0, side.along.y)
		for p in nails[side_index]:
			var pos := Vector3(side.start.x, top - p.y, side.start.y) + along * p.x
			# 釘の軸（+Y）を外向きにして、わずかに傾ける
			var axis := (out + along * rng.randf_range(-0.16, 0.16) + Vector3.UP * rng.randf_range(-0.06, 0.18)).normalized()
			var side_axis := axis.cross(Vector3.UP).normalized()
			var nail_basis := Basis(side_axis, axis, side_axis.cross(axis)).rotated(axis, rng.randf() * TAU)
			transforms.append(Transform3D(nail_basis, pos - axis * rng.randf_range(0.0, 0.03)))

	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = _make_nail_mesh()
	multimesh.instance_count = transforms.size()
	for i in transforms.size():
		multimesh.set_instance_transform(i, transforms[i])
		multimesh.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), 0, 0))

	var material := ShaderMaterial.new()
	material.shader = NAIL_SHADER
	var instance := MultiMeshInstance3D.new()
	instance.name = "Nails"
	instance.multimesh = multimesh
	instance.material_override = material
	add_child(instance)

## 釘1本: 断面を軸（+Y）のまわりに回して作る。胴が少し見えるように頭を浮かせる
func _make_nail_mesh() -> ArrayMesh:
	const SEGMENTS := 20
	var profile := PackedVector2Array([ # (半径, 高さ)
		Vector2(0.036, -0.05), Vector2(0.036, 0.075), Vector2(0.105, 0.084),
		Vector2(0.125, 0.092), Vector2(0.128, 0.102), Vector2(0.120, 0.116),
		Vector2(0.096, 0.130), Vector2(0.062, 0.140), Vector2(0.030, 0.145), Vector2(0.0, 0.146),
	])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s in SEGMENTS + 1:
		var a := TAU * s / SEGMENTS
		# 頭のふちは完全な円ではなく、わずかにいびつ
		var wobble := 1.0 + 0.035 * sin(a * 3.0 + 0.7) + 0.02 * sin(a * 5.0)
		for i in profile.size():
			var before := profile[maxi(i - 1, 0)]
			var after := profile[mini(i + 1, profile.size() - 1)]
			var slope := (after - before).normalized()
			var n := Vector2(slope.y, -slope.x)
			var r := profile[i].x * (wobble if i >= 2 else 1.0)
			st.set_normal(Vector3(cos(a) * n.x, n.y, sin(a) * n.x).normalized())
			st.add_vertex(Vector3(cos(a) * r, profile[i].y, sin(a) * r))
	_add_grid_indices(st, 0, SEGMENTS + 1, profile.size(), false)
	return st.commit()
