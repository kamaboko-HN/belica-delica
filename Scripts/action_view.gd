extends Node3D
class_name ActionView

## 行動キューの表示: 移動は駒から移動先へ、回転は駒の上に、陣営カラーの矢印で描く
## 登録済みの駒をクリックしたら、指示をキャンセルするボタンを出す

signal cancel_pressed(unit: Node3D)

const TEAM_COLORS := {
	"player1": Color(0.27, 0.42, 0.65),
	"player2": Color(0.65, 0.33, 0.27),
}
const MOVE_ARROW_HEIGHT := 0.5    # 移動矢印の高さ（駒の中央付近）
const ROTATE_ARROW_HEIGHT := MOVE_ARROW_HEIGHT # 回転矢印の高さは移動矢印と同じ
const FIRE_MARKER_HEIGHT := 0.5   # 射撃先のリングの高さ
const SHAFT_WIDTH := 0.08
const HEAD_RADIUS := 0.2
const HEAD_LENGTH := 0.3
const ROTATE_SWEEP := 270.0       # 回転矢印の円弧の角度（度）
const ROTATE_STEPS := 24

var _queue: ActionQueue
var _world_position_of: Callable  # Vector2i（グリッド座標）→ Vector3（ワールド座標）
var _current_player: Callable     # ターンプレイヤーの陣営（その陣営の登録だけを表示する）
var _arrows: Array[Node3D] = []

var _cancel_layer: CanvasLayer
var _cancel_button: Button
var _cancel_unit: Node3D = null

func setup(queue: ActionQueue, world_position_of: Callable, current_player: Callable) -> void:
	_queue = queue
	_world_position_of = world_position_of
	_current_player = current_player
	_queue.changed.connect(_rebuild)

	_cancel_layer = CanvasLayer.new()
	add_child(_cancel_layer)
	_cancel_button = Button.new()
	_cancel_button.text = "指示をキャンセル"
	_cancel_button.visible = false
	_cancel_button.pressed.connect(_on_cancel_button_pressed)
	_cancel_layer.add_child(_cancel_button)

## 表示を作り直す（ターンプレイヤーが変わったときなど）
func refresh() -> void:
	_rebuild()

## キューの内容から矢印を作り直す
func _rebuild() -> void:
	for arrow in _arrows:
		if is_instance_valid(arrow):
			arrow.queue_free()
	_arrows.clear()

	for entry in _queue.entries:
		var unit = entry["unit"]
		# 入力中の陣営（オンラインは自分、ローカルは手番）の指示だけを表示する。相手の指示は見せない
		if not is_instance_valid(unit) or unit.team != _current_player.call():
			continue
		var color: Color = TEAM_COLORS.get(unit.team, Color.WHITE)
		if entry["type"] == ActionQueue.Type.MOVE:
			var from: Vector3 = unit.global_position + Vector3.UP * MOVE_ARROW_HEIGHT
			var to: Vector3 = _world_position_of.call(entry["target"])
			to.y = from.y
			_arrows.append(_make_move_arrow(from, to, color))
		elif entry["type"] == ActionQueue.Type.ROTATE:
			var arrow := _make_rotate_arrow(entry["direction"] < 0, color)
			arrow.global_position = unit.global_position + Vector3.UP * ROTATE_ARROW_HEIGHT
			_arrows.append(arrow)
		else:
			_arrows.append(_make_fire_marker(entry["target"], color))

## 射撃先に表示する、陣営カラーのリング
func _make_fire_marker(target: Vector2i, color: Color) -> Node3D:
	var mi := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.3
	torus.outer_radius = 0.45
	mi.mesh = torus
	mi.material_override = _make_material(color)
	add_child(mi)
	var pos: Vector3 = _world_position_of.call(target)
	mi.global_position = pos + Vector3.UP * FIRE_MARKER_HEIGHT
	return mi

func _make_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.no_depth_test = true # 駒の陰に隠れないように手前に描く
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat

## 直線の移動矢印（from から to へ向かう）
func _make_move_arrow(from: Vector3, to: Vector3, color: Color) -> Node3D:
	var root := Node3D.new()
	add_child(root)
	root.global_position = from
	root.look_at(to, Vector3.UP) # ローカル -Z が移動先の方向になる
	var length := from.distance_to(to)
	var mat := _make_material(color)

	var shaft := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(SHAFT_WIDTH, SHAFT_WIDTH, length - HEAD_LENGTH)
	shaft.mesh = box
	shaft.material_override = mat
	shaft.position = Vector3(0, 0, -(length - HEAD_LENGTH) / 2.0)
	root.add_child(shaft)

	var head := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = HEAD_RADIUS
	cone.height = HEAD_LENGTH
	head.mesh = cone
	head.material_override = mat
	head.rotation_degrees.x = -90 # 円錐の先端（+Y）をローカル -Z（移動先）へ向ける
	head.position = Vector3(0, 0, -(length - HEAD_LENGTH / 2.0))
	root.add_child(head)

	return root

## 駒の上に出す回転矢印（円弧＋矢じり）。clockwise は右回転
func _make_rotate_arrow(clockwise: bool, color: Color) -> Node3D:
	var root := Node3D.new()
	add_child(root)

	var im := ImmediateMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	mi.material_override = _make_material(color)
	root.add_child(mi)

	var sign_dir := 1.0 if clockwise else -1.0
	var start_angle := deg_to_rad(-135.0)
	var sweep := deg_to_rad(ROTATE_SWEEP) * sign_dir
	var r_in := 0.25
	var r_out := 0.35
	var r_mid := (r_in + r_out) / 2.0

	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(ROTATE_STEPS):
		var a0 := start_angle + sweep * float(i) / ROTATE_STEPS
		var a1 := start_angle + sweep * float(i + 1) / ROTATE_STEPS
		var p0i := _arc_point(a0, r_in)
		var p0o := _arc_point(a0, r_out)
		var p1i := _arc_point(a1, r_in)
		var p1o := _arc_point(a1, r_out)
		im.surface_add_vertex(p0i)
		im.surface_add_vertex(p0o)
		im.surface_add_vertex(p1o)
		im.surface_add_vertex(p0i)
		im.surface_add_vertex(p1o)
		im.surface_add_vertex(p1i)

	# 矢じり: 円弧の終端から進行方向へ伸びる三角形
	var a_end := start_angle + sweep
	var tangent := Vector3(-sin(a_end), 0, cos(a_end)) * sign_dir
	var tip := _arc_point(a_end, r_mid) + tangent * 0.2
	im.surface_add_vertex(_arc_point(a_end, r_in - 0.1))
	im.surface_add_vertex(_arc_point(a_end, r_out + 0.1))
	im.surface_add_vertex(tip)
	im.surface_end()

	return root

func _arc_point(angle: float, radius: float) -> Vector3:
	return Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)

## 駒をクリックしたとき、その駒の登録をキャンセルするボタンを出す
func show_cancel_for(unit: Node3D) -> void:
	_cancel_unit = unit
	_cancel_button.visible = true

func hide_cancel() -> void:
	_cancel_unit = null
	_cancel_button.visible = false

func _process(_delta: float) -> void:
	if _cancel_unit == null:
		return
	if not is_instance_valid(_cancel_unit) or not _queue.has_action(_cancel_unit):
		hide_cancel()
		return

	var cam := get_viewport().get_camera_3d()
	if cam == null or cam.is_position_behind(_cancel_unit.global_position):
		_cancel_button.visible = false
		return
	_cancel_button.visible = true
	var screen := cam.unproject_position(_cancel_unit.global_position)
	_cancel_button.position = screen + Vector2(-_cancel_button.size.x / 2.0, -80.0)

func _on_cancel_button_pressed() -> void:
	var unit := _cancel_unit
	hide_cancel()
	cancel_pressed.emit(unit)
