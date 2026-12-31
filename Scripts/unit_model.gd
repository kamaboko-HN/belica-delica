extends RefCounted
class_name UnitModel

## 木の駒の見た目を作る。読み込んだ駒モデル（T字型）と同じ大きさで、角を丸めた寄せ木の駒に置き換える
## 兵種は色分けで見分ける: 歩兵は全体が陣営色、騎兵は左右が黒檀、砲兵は中央が黒檀で先頭が黄楊（つげ）

const WOOD_SHADER := preload("res://gfx/Unit/unit_wood.gdshader")
const SHADOW_SHADER := preload("res://gfx/Unit/unit_shadow.gdshader")
const WOOD_GRAIN := preload("res://gfx/Desk/desk_wood.webp")

const TEAM_STAIN := {
	"player1": Color(0.27, 0.44, 0.68), # 青く染めた木
	"player2": Color(0.71, 0.21, 0.16), # 赤く染めた木
}
const EBONY := Color(0.21, 0.18, 0.165)
const BOXWOOD := Color(0.90, 0.72, 0.40)

const HALF_HEIGHT := 0.25
const BEVEL := 0.045         # 上下のふちの丸み
const CORNER_RADIUS := 0.09  # 上から見た出っ張った角の丸み
const INNER_RADIUS := 0.02   # 上から見たへこんだ角の丸み
const CORNER_STEPS := 6
const BEVEL_STEPS := 4

## 上から見た輪郭 (x: 前, y: 右)。元のモデルと同じ寸法
const OUTLINE: Array[Vector2] = [
	Vector2(-0.3, -1.0), Vector2(0.7, -1.0), Vector2(0.7, -0.5), Vector2(1.2, -0.5),
	Vector2(1.2, 0.5), Vector2(0.7, 0.5), Vector2(0.7, 1.0), Vector2(-0.3, 1.0),
]

# 同じ見た目の駒どうしで使い回す
static var _mesh: ArrayMesh
static var _shadow_mesh: PlaneMesh
static var _shadow_material: ShaderMaterial
static var _materials: Dictionary = {}
static var _count := 0

## model（読み込んだ駒モデル）の見た目を、team と type に合った木の駒に置き換える
static func apply(model: Node3D, team: String, type: String) -> void:
	var instance := _find_mesh_instance(model)
	if instance == null:
		push_warning("駒モデルに MeshInstance3D がありません: " + model.name)
		return
	if _mesh == null:
		_mesh = _make_mesh()
	instance.mesh = _mesh
	instance.material_override = _get_material(team, type)
	_count += 1
	instance.set_instance_shader_parameter("seed", fmod(_count * 0.61803, 1.0))
	_add_shadow(instance)

static func _find_mesh_instance(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node
	for child in node.get_children():
		var found := _find_mesh_instance(child)
		if found != null:
			return found
	return null

static func _get_material(team: String, type: String) -> ShaderMaterial:
	var key := team + "/" + type
	if not _materials.has(key):
		var stain: Color = TEAM_STAIN.get(team, Color.WHITE)
		var material := ShaderMaterial.new()
		material.shader = WOOD_SHADER
		material.set_shader_parameter("wood_grain", WOOD_GRAIN)
		material.set_shader_parameter("wing_color", EBONY if type == "Cavalry" else stain)
		material.set_shader_parameter("center_color", EBONY if type == "Artillery" else stain)
		material.set_shader_parameter("head_color", BOXWOOD if type == "Artillery" else stain)
		_materials[key] = material
	return _materials[key]

static func _add_shadow(instance: MeshInstance3D) -> void:
	if instance.has_node("Shadow"):
		return
	if _shadow_mesh == null:
		_shadow_mesh = PlaneMesh.new()
		_shadow_mesh.size = Vector2(2.4, 2.9)
		_shadow_mesh.center_offset = Vector3(0.45, 0, 0)
		_shadow_material = ShaderMaterial.new()
		_shadow_material.shader = SHADOW_SHADER
	var shadow := MeshInstance3D.new()
	shadow.name = "Shadow"
	shadow.mesh = _shadow_mesh
	shadow.material_override = _shadow_material
	shadow.position.y = -HALF_HEIGHT + 0.015
	instance.add_child(shadow)

######################################
## メッシュの作成					##
######################################

## 輪郭を inset だけ内側へ縮めた点と、外向きの法線を順に返す
static func _ring(inset: float) -> Array[Array]:
	var points: Array[Array] = []
	for i in OUTLINE.size():
		var corner := OUTLINE[i]
		var before := (corner - OUTLINE[i - 1]).normalized()
		var after := (OUTLINE[(i + 1) % OUTLINE.size()] - corner).normalized()
		var convex := before.cross(after) > 0.0
		var from := Vector2(before.y, -before.x) # 手前の辺の外向き
		var to := Vector2(after.y, -after.x)     # 次の辺の外向き
		var radius := CORNER_RADIUS if convex else INNER_RADIUS
		var center := corner - (from + to) * radius * (1.0 if convex else -1.0)
		for k in CORNER_STEPS + 1:
			var normal := from.slerp(to, float(k) / CORNER_STEPS)
			var p := center + normal * (radius - inset) if convex else center - normal * (radius + inset)
			points.append([p, normal])
	return points

static func _make_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# ふちから側面: (内側への縮み, 高さ, 法線の傾き) を上から下へ
	var rows: Array[Vector3] = []
	for k in BEVEL_STEPS + 1:
		var bend := deg_to_rad(90.0) * k / BEVEL_STEPS
		rows.append(Vector3(BEVEL * (1.0 - sin(bend)), HALF_HEIGHT - BEVEL * (1.0 - cos(bend)), bend))
	for k in BEVEL_STEPS + 1:
		var bend := deg_to_rad(90.0) * (1.0 + float(k) / BEVEL_STEPS)
		rows.append(Vector3(BEVEL * (1.0 - sin(bend)), -HALF_HEIGHT + BEVEL * (1.0 + cos(bend)), bend))
	var columns := OUTLINE.size() * (CORNER_STEPS + 1)
	for row in rows:
		for point in _ring(row.x):
			var p: Vector2 = point[0]
			var n: Vector2 = point[1]
			st.set_normal(Vector3(n.x * sin(row.z), cos(row.z), n.y * sin(row.z)))
			st.add_vertex(Vector3(p.x, row.y, p.y))
	for r in rows.size() - 1:
		for c in columns:
			var a := r * columns + c
			var b := r * columns + (c + 1) % columns
			for i in [a, a + columns, b, b, a + columns, b + columns]:
				st.add_index(i)

	# 天面（底は見えないので張らない）
	var top := PackedVector2Array()
	for point in _ring(BEVEL):
		top.append(point[0])
	var first := rows.size() * columns
	for p in top:
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3(p.x, HALF_HEIGHT, p.y))
	var triangles := Geometry2D.triangulate_polygon(top)
	for t in range(0, triangles.size(), 3):
		var a := triangles[t]
		var b := triangles[t + 1]
		var c := triangles[t + 2]
		# 上から見て表になる向きにそろえる
		if (top[b] - top[a]).cross(top[c] - top[a]) < 0.0:
			var swap := b
			b = c
			c = swap
		for i in [a, b, c]:
			st.add_index(first + i)
	return st.commit()
