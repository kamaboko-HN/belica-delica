extends MeshInstance3D
class_name Desk

## キャンバスを乗せる木の机（見た目だけ。クリック判定は持たない）
## 大きさは、カメラが移動限界のどこにいても画面が机で埋まるように、カメラの設定から計算する

const DESK_SHADER := preload("res://gfx/Desk/desk.gdshader")
const WOOD_ALBEDO := preload("res://gfx/Desk/desk_wood.webp")
const WOOD_NORMAL := preload("res://gfx/Desk/desk_wood_normal.webp")

const MIN_ASPECT := 32.0 / 9.0  # これより横長の画面では、その縦横比に合わせてさらに広げる
const SPARE := 4.0              # 計算した範囲の外側に足す余裕
const MAX_REACH := 1000.0       # 視線が水平に近く、机と交わらないときの上限

@export var cameras: Array[Camera3D] = []
@export var light: DirectionalLight3D
@export var props: DeskProps

var _canvas_rect := Rect2()

func _ready() -> void:
	get_viewport().size_changed.connect(_update_size)

## canvas_rect: キャンバスの底面（x, z）, canvas_height: キャンバスの厚み
func build(canvas_rect: Rect2, canvas_height: float) -> void:
	_canvas_rect = canvas_rect
	var desk_material := ShaderMaterial.new()
	desk_material.shader = DESK_SHADER
	desk_material.set_shader_parameter("wood_albedo", WOOD_ALBEDO)
	desk_material.set_shader_parameter("wood_normal", WOOD_NORMAL)
	desk_material.set_shader_parameter("canvas_rect", Vector4(
			canvas_rect.position.x, canvas_rect.position.y, canvas_rect.size.x, canvas_rect.size.y))
	if is_instance_valid(light):
		var ray := -light.global_basis.z
		if ray.y < -0.1:
			desk_material.set_shader_parameter("shadow_offset", Vector2(ray.x, ray.z) / -ray.y * canvas_height)
	material_override = desk_material
	if is_instance_valid(props):
		props.build(canvas_rect, desk_material)
	_update_size()

func _update_size() -> void:
	if not _canvas_rect.has_area():
		return
	var rect := get_required_rect().grow(SPARE)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for corner in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
		var p: Vector2 = rect.position + rect.size * corner
		st.set_normal(Vector3.UP)
		st.set_tangent(Plane(1, 0, 0, 1))
		st.set_uv(p)
		st.add_vertex(Vector3(p.x, 0, p.y))
	for i in [0, 1, 2, 0, 2, 3]:
		st.add_index(i)
	mesh = st.commit()

## カメラの移動限界の四隅・最高高度で、画面の四隅が指す机の上の点をすべて含む範囲
func get_required_rect() -> Rect2:
	var screen := get_viewport().get_visible_rect().size
	var aspect := maxf(MIN_ASPECT, screen.x / maxf(screen.y, 1.0))
	var rect := _canvas_rect
	for camera in cameras:
		var limits: Rect2 = camera.get_move_limits()
		var height: float = camera.max_height - global_position.y
		var half_h := tan(deg_to_rad(camera.fov) / 2.0)
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				var dir: Vector3 = camera.global_basis * Vector3(sx * half_h * aspect, sy * half_h, -1.0)
				var flat := Vector2(dir.x, dir.z)
				var reach := MAX_REACH
				if dir.y < 0.0:
					reach = minf(MAX_REACH, flat.length() * height / -dir.y)
				var hit := flat.normalized() * reach
				rect = rect.expand(limits.position + hit).expand(limits.end + hit)
				rect = rect.expand(Vector2(limits.position.x, limits.end.y) + hit)
				rect = rect.expand(Vector2(limits.end.x, limits.position.y) + hit)
	return rect
