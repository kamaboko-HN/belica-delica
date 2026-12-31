extends Node3D
class_name ActionView

## 行動キューの表示: 移動は駒から移動先へ、回転は駒の上に、陣営カラーの筆で描いた矢印で示す
## 登録済みの駒をクリックしたら、指示をキャンセルするボタンを出す

signal cancel_pressed(unit: Node3D)

const TEAM_COLORS := {
	"player1": Color(0.13, 0.27, 0.58),
	"player2": Color(0.50, 0.08, 0.06),
}
const MOVE_ARROW_HEIGHT := 0.5    # 移動矢印の高さ（駒の中央付近）
const ROTATE_ARROW_HEIGHT := MOVE_ARROW_HEIGHT # 回転矢印の高さは移動矢印と同じ
const FIRE_MARKER_HEIGHT := 0.5   # 射撃先のリングの高さ
const ROTATE_SWEEP := 270.0       # 回転矢印の円弧の角度（度）

const STROKE_SHADER := preload("res://gfx/Paint/brush_stroke.gdshader")
const STROKE_WIDTH := 0.33        # 移動矢印の筆の太さ
const HEAD_LENGTH := 0.85         # 矢じりの1画の長さ
const HALO_SCALE := 1.45          # 下塗りの分だけ帯を太くする割合（シェーダーと同じ値）
const POINT_SPACING := 0.06       # 筆の線を作る点の間隔
const DRAW_SPEED := 14.0          # 筆が進む速さ（1秒あたりの長さ）
const MIN_DRAW_TIME := 0.10       # 1画を描く最短の秒数

var _queue: ActionQueue
var _world_position_of: Callable  # Vector2i（グリッド座標）→ Vector3（ワールド座標）
var _current_player: Callable     # ターンプレイヤーの陣営（その陣営の登録だけを表示する）
var _arrows: Array[Node3D] = []
var _drawn: Dictionary = {}       # 描き終えた（描いている）指示 → 描き始めた時刻（ミリ秒）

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

	var still_drawn: Dictionary = {}
	for entry in _queue.entries:
		var unit = entry["unit"]
		# 入力中の陣営（オンラインは自分、ローカルは手番）の指示だけを表示する。相手の指示は見せない
		if not is_instance_valid(unit) or unit.team != _current_player.call():
			continue
		# 新しい指示だけを、筆で描いていくように見せる。既にある指示は作り直しても描き直さない
		var key := [unit.get_instance_id(), entry["type"], entry["target"], entry["direction"]]
		still_drawn[key] = _drawn.get(key, Time.get_ticks_msec())
		var elapsed: float = (Time.get_ticks_msec() - still_drawn[key]) / 1000.0
		_arrows.append(_make_arrow(entry, unit, elapsed, hash(key)))
	_drawn = still_drawn

## 1つの指示の表示を作る。elapsed: 描き始めてからの秒数, shape_seed: 線のゆれとかすれ方を決める値
func _make_arrow(entry: Dictionary, unit: Node3D, elapsed: float, shape_seed: int) -> Node3D:
	var color: Color = TEAM_COLORS.get(unit.team, Color.WHITE)
	var rng := RandomNumberGenerator.new()
	rng.seed = shape_seed
	var root := Node3D.new()
	add_child(root)

	var strokes: Array[Dictionary] = [] # {"points", "width"} を描く順に並べる
	if entry["type"] == ActionQueue.Type.MOVE:
		root.global_position = unit.global_position + Vector3.UP * MOVE_ARROW_HEIGHT
		var to: Vector3 = _world_position_of.call(entry["target"]) - unit.global_position
		strokes = _move_strokes(Vector2(to.x, to.z), rng)
	elif entry["type"] == ActionQueue.Type.ROTATE:
		root.global_position = unit.global_position + Vector3.UP * ROTATE_ARROW_HEIGHT
		strokes = _rotate_strokes(entry["direction"] < 0, rng)
	else:
		root.global_position = _world_position_of.call(entry["target"]) + Vector3.UP * FIRE_MARKER_HEIGHT
		strokes = _fire_strokes(rng)

	var start := 0.0
	for stroke in strokes:
		start += _add_stroke(root, stroke.points, stroke.width, color, rng.randf(), start - elapsed)
	return root

######################################
## 指示ごとの筆の運び				##
######################################

## 移動: 駒から移動先へ引く1画と、矢じりの2画
func _move_strokes(to: Vector2, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var direction := to.normalized()
	var bow := to.orthogonal() * rng.randf_range(0.02, 0.045) * (1.0 if rng.randf() < 0.5 else -1.0)
	var shaft := _curve(Vector2.ZERO, to / 2.0 + bow * 2.0, to - direction * 0.12)
	var strokes: Array[Dictionary] = [{"points": shaft, "width": STROKE_WIDTH}]
	strokes.append_array(_head_strokes(to, shaft[-1] - shaft[-3], HEAD_LENGTH, STROKE_WIDTH * 0.9, rng))
	return strokes

## 回転: 駒の上を回る円弧の1画と、矢じりの2画。clockwise は右回転
func _rotate_strokes(clockwise: bool, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var sweep := deg_to_rad(ROTATE_SWEEP) * (1.0 if clockwise else -1.0)
	var arc := _arc(deg_to_rad(-135.0), sweep, 0.44, 0.47, rng)
	var tip := arc[-1] + (arc[-1] - arc[-2]).normalized() * 0.14
	var strokes: Array[Dictionary] = [{"points": arc, "width": 0.22}]
	strokes.append_array(_head_strokes(tip, arc[-1] - arc[-3], 0.52, 0.20, rng))
	return strokes

## 射撃: 射撃先を一筆で囲む円。描き終わりは描き始めに少し重なる
func _fire_strokes(rng: RandomNumberGenerator) -> Array[Dictionary]:
	return [{"points": _arc(rng.randf_range(-2.4, -1.8), TAU * 1.06, 0.50, 0.56, rng), "width": 0.25}]

## 矢じり: 先端に筆を置き、後ろの両側へ払う2画
func _head_strokes(tip: Vector2, heading: Vector2, length: float, width: float, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var strokes: Array[Dictionary] = []
	for side: float in [-1.0, 1.0]:
		var back := -heading.normalized().rotated(side * deg_to_rad(rng.randf_range(34.0, 42.0)))
		var from := tip + back * length * rng.randf_range(0.95, 1.12)
		var middle := (from + tip) / 2.0 + back.orthogonal() * side * -0.03
		strokes.append({"points": _curve(tip - back * 0.08, middle, from), "width": width})
	return strokes

## from から to へ、control に引かれて曲がる線
func _curve(from: Vector2, control: Vector2, to: Vector2) -> PackedVector2Array:
	var count := maxi(6, ceili(from.distance_to(to) / POINT_SPACING))
	var points := PackedVector2Array()
	for i in count + 1:
		var t := float(i) / count
		points.append(from.lerp(control, t).lerp(control.lerp(to, t), t))
	return points

## 半径が r0 から r1 へ少しずつ変わる円弧。手で回したように、わずかにゆがませる
func _arc(start: float, sweep: float, r0: float, r1: float, rng: RandomNumberGenerator) -> PackedVector2Array:
	var phase := rng.randf() * TAU
	var count := ceili(absf(sweep) * r1 / POINT_SPACING)
	var points := PackedVector2Array()
	for i in count + 1:
		var t := float(i) / count
		var angle := start + sweep * t
		points.append(Vector2.from_angle(angle) * lerpf(r0, r1, t) * (1.0 + 0.03 * sin(angle * 2.0 + phase)))
	return points

######################################
## 筆の線の描画						##
######################################

## 点の列に沿った1画を加える。delay 秒後に描き始める（負なら、もうその分だけ描き進んでいる）
## 戻り値: この1画を描くのにかかる秒数
func _add_stroke(root: Node3D, points: PackedVector2Array, width: float, color: Color, stroke_seed: float, delay: float) -> float:
	var length := 0.0
	for i in range(1, points.size()):
		length += points[i].distance_to(points[i - 1])
	var duration := maxf(MIN_DRAW_TIME, length / DRAW_SPEED)
	var mesh := _make_ribbon(points, width * HALO_SCALE / 2.0, length)

	for is_halo: bool in [true, false]:
		var material := ShaderMaterial.new()
		material.shader = STROKE_SHADER
		material.render_priority = 10 if is_halo else 11 # 下塗りをすべて描いてから、絵の具を重ねる
		material.set_shader_parameter("paint_color", color)
		material.set_shader_parameter("is_halo", is_halo)
		material.set_shader_parameter("seed", stroke_seed)
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.material_override = material
		root.add_child(instance)

		var done := clampf(-delay / duration, 0.0, 1.0)
		material.set_shader_parameter("progress", done)
		if done < 1.0:
			var tween := instance.create_tween()
			if delay > 0.0:
				tween.tween_interval(delay)
			tween.tween_property(material, "shader_parameter/progress", 1.0, duration * (1.0 - done))
	return duration

## 点の列に沿った、水平な帯のメッシュ
func _make_ribbon(points: PackedVector2Array, half_width: float, length: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var distance := 0.0
	for i in points.size():
		if i > 0:
			distance += points[i].distance_to(points[i - 1])
		var tangent := points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]
		var normal := tangent.normalized().orthogonal() * half_width
		for side: float in [-1.0, 1.0]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(distance, side))
			st.set_uv2(Vector2(length, 0))
			var p: Vector2 = points[i] + normal * side
			st.add_vertex(Vector3(p.x, 0, p.y))
	for i in points.size() - 1:
		for index: int in [i * 2, i * 2 + 1, i * 2 + 2, i * 2 + 1, i * 2 + 3, i * 2 + 2]:
			st.add_index(index)
	return st.commit()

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
