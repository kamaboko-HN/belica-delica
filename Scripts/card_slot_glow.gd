class_name CardSlotGlow
extends Control

# 獲得済みカードの光。上半分と下半分を、それぞれの取得プレイヤーの色で枠の外側へ光らせる
# 色は card_tree_view.gd が set_colors() で渡す（取得していなければ透明のまま）

const GLOW_WIDTH := 8.0 # 光の広がり（px）
const GLOW_STEPS := 4   # 外側へ向けて薄くしていく段数
const LINE_WIDTH := 3.0

var top_color := Color(0, 0, 0, 0)
var bottom_color := Color(0, 0, 0, 0)

func set_colors(top: Color, bottom: Color) -> void:
	top_color = top
	bottom_color = bottom
	queue_redraw()

func _draw() -> void:
	var w := size.x
	var h := size.y
	var mid := h / 2.0
	for step in range(GLOW_STEPS):
		var grow := GLOW_WIDTH * float(step + 1) / GLOW_STEPS
		var fade := 1.0 - float(step) / GLOW_STEPS
		# 上半分: 中央の高さから、上の辺を回って中央の高さまで
		_draw_path(PackedVector2Array([
			Vector2(-grow, mid), Vector2(-grow, -grow), Vector2(w + grow, -grow), Vector2(w + grow, mid),
		]), top_color, fade)
		# 下半分: 中央の高さから、下の辺を回って中央の高さまで
		_draw_path(PackedVector2Array([
			Vector2(-grow, mid), Vector2(-grow, h + grow), Vector2(w + grow, h + grow), Vector2(w + grow, mid),
		]), bottom_color, fade)

func _draw_path(path: PackedVector2Array, color: Color, fade: float) -> void:
	if color.a <= 0.0:
		return
	var c := color
	c.a = color.a * fade
	draw_polyline(path, c, LINE_WIDTH)
