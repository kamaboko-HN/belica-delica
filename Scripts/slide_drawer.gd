class_name SlideDrawer
extends Control

# 画面の端から引き出すパネル（引き出しボタン付き）
# 見た目とノード構成は Scenes/slide_drawer.tscn で決める。このスクリプトは配置・開閉・中身の出し入れを担当する
# 使い方: シーンを instantiate して add_child() した後に setup() を呼び、add_item() で中身を追加する

enum Edge { RIGHT, TOP, BOTTOM }

const SLIDE_TIME := 0.2
const TAB_THICKNESS := 36.0 # 引き出しボタンの厚み（パネルからはみ出す量）

signal open_changed(open: bool)

var edge: Edge = Edge.RIGHT
var panel_size: float = 300.0 # 引き出す方向のパネルの大きさ
var is_open: bool = false

var header: Label
var list: Container # RIGHT: 2列のグリッド, TOP / BOTTOM: 横1列
var tab_button: Button
var _tab_text: String = ""
var _tween: Tween

## edge: 引き出す画面端, size: パネルの大きさ, tab_position: ボタンの位置（画面端に沿った 0〜1 の割合）
func setup(p_edge: Edge, p_size: float, tab_text: String, tab_position: float = 0.5) -> void:
	edge = p_edge
	panel_size = p_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	match edge:
		Edge.RIGHT:
			anchor_left = 1.0; anchor_right = 1.0; anchor_top = 0.0; anchor_bottom = 1.0
		Edge.TOP:
			anchor_left = 0.0; anchor_right = 1.0; anchor_top = 0.0; anchor_bottom = 0.0
		Edge.BOTTOM:
			anchor_left = 0.0; anchor_right = 1.0; anchor_top = 1.0; anchor_bottom = 1.0
	_set_shown(0.0)

	header = $Panel/Margin/VBox/Header
	_setup_list()
	_setup_tab(tab_position)
	set_tab_text(tab_text)

## 方向に合わせて使うリストを選び、使わないほうは取り除く
func _setup_list() -> void:
	var scroll: ScrollContainer = $Panel/Margin/VBox/Scroll
	var grid: GridContainer = $Panel/Margin/VBox/Scroll/GridList
	var row: HBoxContainer = $Panel/Margin/VBox/Scroll/RowList

	if edge == Edge.RIGHT:
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		list = grid
		row.queue_free()
	else:
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		list = row
		grid.queue_free()

## パネルの外側にはみ出して置く引き出しボタン（パネルと一緒にスライドする）
func _setup_tab(tab_position: float) -> void:
	tab_button = $Tab
	match edge:
		Edge.RIGHT: # パネルの左側
			tab_button.anchor_top = tab_position; tab_button.anchor_bottom = tab_position
			tab_button.offset_left = -TAB_THICKNESS; tab_button.offset_right = 0
			tab_button.offset_top = -90; tab_button.offset_bottom = 90
		Edge.TOP: # パネルの下側
			tab_button.anchor_left = tab_position; tab_button.anchor_right = tab_position
			tab_button.anchor_top = 1.0; tab_button.anchor_bottom = 1.0
			tab_button.offset_left = -110; tab_button.offset_right = 110
			tab_button.offset_top = 0; tab_button.offset_bottom = TAB_THICKNESS
		Edge.BOTTOM: # パネルの上側
			tab_button.anchor_left = tab_position; tab_button.anchor_right = tab_position
			tab_button.offset_left = -110; tab_button.offset_right = 110
			tab_button.offset_top = -TAB_THICKNESS; tab_button.offset_bottom = 0
	tab_button.pressed.connect(toggle)

######################################
## 中身の操作						##
######################################

func set_header(text: String) -> void:
	header.text = text

func set_tab_text(text: String) -> void:
	_tab_text = text
	_update_tab_button()

func clear_items() -> void:
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()

func add_item(item: Control) -> void:
	list.add_child(item)

######################################
## 開閉								##
######################################

func toggle() -> void:
	set_open(not is_open)

func set_open(open: bool) -> void:
	if is_open == open:
		return
	is_open = open
	_update_tab_button()
	open_changed.emit(is_open)

	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_method(_set_shown, _get_shown(), panel_size if is_open else 0.0, SLIDE_TIME).set_trans(Tween.TRANS_SINE)

## shown: 画面内に出ている大きさ（0 = 閉じている, panel_size = 全開）
func _set_shown(shown: float) -> void:
	match edge:
		Edge.RIGHT:
			offset_left = -shown
			offset_right = panel_size - shown
		Edge.TOP:
			offset_top = shown - panel_size
			offset_bottom = shown
		Edge.BOTTOM:
			offset_top = -shown
			offset_bottom = panel_size - shown

## 全開したときにパネルが占める画面上の矩形
func get_open_rect() -> Rect2:
	var vp := get_viewport_rect().size
	match edge:
		Edge.RIGHT: return Rect2(vp.x - panel_size, 0, panel_size, vp.y)
		Edge.TOP: return Rect2(0, 0, vp.x, panel_size)
		Edge.BOTTOM: return Rect2(0, vp.y - panel_size, vp.x, panel_size)
	return Rect2()

func _get_shown() -> float:
	match edge:
		Edge.RIGHT: return -offset_left
		Edge.TOP: return offset_bottom
		Edge.BOTTOM: return -offset_top
	return 0.0

## 開閉の向きを示す矢印付きでボタンの文字を更新
func _update_tab_button() -> void:
	if tab_button == null:
		return
	match edge:
		Edge.RIGHT:
			# 縦書き風に1文字ずつ改行
			var chars: Array[String] = ["▶" if is_open else "◀"]
			for c in _tab_text:
				chars.append(c)
			tab_button.text = "\n".join(chars)
		Edge.TOP:
			tab_button.text = ("▲ " if is_open else "▼ ") + _tab_text
		Edge.BOTTOM:
			tab_button.text = ("▼ " if is_open else "▲ ") + _tab_text
