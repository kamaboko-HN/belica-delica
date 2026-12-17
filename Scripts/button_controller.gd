extends Control
@export_category("Game Script")
@export var game_main_script:Node3D

@export_category("Buttons")
@export var exit_button:Button
@export var change_player_button:Button
@export var rotate_left_button:Button
@export var rotate_right_button:Button

@export_category("Labels")
@export var remaining_count_label:Label

@export_category("Unit Controller")
@export var unit_controller:Node3D

## 回転ボタンを表示する対象（選択中の駒）。ボタンはこの駒の画面上の座標に追従する
var _rotate_target: Node3D = null

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	exit_button.pressed.connect(_on_exit_button_pressed)
	change_player_button.pressed.connect(_on_change_player_button_pressed)
	rotate_left_button.pressed.connect(_on_rotate_left_button_pressed)
	rotate_right_button.pressed.connect(_on_rotate_right_button_pressed)

	# 回転ボタンはユニット選択中のみ表示
	unit_controller.unit_selected.connect(_on_unit_selected)
	unit_controller.unit_deselected.connect(_on_unit_deselected)
	# 回転ボタンは画面上の座標で配置するため、左上基準にそろえる
	rotate_left_button.set_anchors_preset(Control.PRESET_TOP_LEFT)
	rotate_right_button.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_set_rotate_buttons_visible(false)

	# 残存兵数がチェックされるたびに（ターンチェンジ・駒の排除時）表示を更新
	# 初回はゲーム開始時に MainGame の _ready から通知される
	game_main_script.remaining_unit_count_changed.connect(_on_remaining_unit_count_changed)

	# 勝利条件達成時のメッセージ表示
	game_main_script.game_won.connect(_on_game_won)

	# デバッグビルド（エディタからの実行）でのみデバッグ用ボタンを表示
	if OS.is_debug_build():
		_create_debug_remove_button()
		_create_debug_all_acquirable_button()

	# オンライン対戦では、手番の切り替え・デバッグ用の操作（相手と同期しない）を出さない
	game_main_script.match_begun.connect(_on_match_begun)


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(_delta: float) -> void:
	if _rotate_target == null:
		return
	if not is_instance_valid(_rotate_target):
		_rotate_target = null
		_set_rotate_buttons_visible(false)
		return

	# 駒が画面の裏側にある間は隠す。それ以外は駒の画面上の座標に合わせて左下・右下に配置する
	var cam := get_viewport().get_camera_3d()
	var show: bool = cam != null and not cam.is_position_behind(_rotate_target.global_position)
	if rotate_left_button.visible != show:
		_set_rotate_buttons_visible(show)
	if not show:
		return
	_place_rotate_buttons(cam.unproject_position(_rotate_target.global_position))
	
func _on_match_begun() -> void:
	if not NetworkSession.is_online:
		return
	change_player_button.hide()
	for child in get_children():
		if child is Button and child.text.begins_with("[DEBUG]"):
			child.hide()

func _on_exit_button_pressed() -> void:
	# ゲーム（アプリケーション）を終了する
	get_tree().quit()
	
func _on_change_player_button_pressed() -> void:
	#プレイヤーを変える
	game_main_script.change_turn_player()

func _on_rotate_left_button_pressed() -> void:
	unit_controller.rotate_selected_unit(1)

func _on_rotate_right_button_pressed() -> void:
	unit_controller.rotate_selected_unit(-1)

func _on_unit_selected(unit: Node, _valid_move_positions: Array[Vector2i], _valid_fire_positions: Array[Vector2i], _attack_with_move: bool) -> void:
	_rotate_target = unit
	_set_rotate_buttons_visible(true)

## 回転ボタンを、駒の画面上の座標の左下・右下に配置する
func _place_rotate_buttons(unit_screen_pos: Vector2) -> void:
	const MARGIN := 8.0
	var left_width := maxf(rotate_left_button.size.x, rotate_left_button.get_combined_minimum_size().x)
	rotate_left_button.position = unit_screen_pos + Vector2(-left_width - MARGIN, MARGIN)
	rotate_right_button.position = unit_screen_pos + Vector2(MARGIN, MARGIN)

func _on_unit_deselected() -> void:
	_rotate_target = null
	_set_rotate_buttons_visible(false)

## ターンプレイヤー（自軍）の残存兵数をラベルに表示
func _on_remaining_unit_count_changed(remaining_unit_count: Dictionary) -> void:
	var player = game_main_script.get_current_turn_player()
	remaining_count_label.text = "残存兵数：%d" % remaining_unit_count.get(player, 0)

## 勝利したプレイヤーを画面中央に表示し、操作用のボタンを無効化
func _on_game_won(winner: String) -> void:
	_rotate_target = null
	_set_rotate_buttons_visible(false)
	change_player_button.disabled = true
	_show_center_message("プレイヤー%sWIN" % winner.trim_prefix("player"))

## 画面中央にメッセージを表示
func _show_center_message(message: String) -> void:
	var label = Label.new()
	label.text = message
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 64)
	label.add_theme_constant_override("outline_size", 12)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

######################################
## デバッグ用						##
######################################

## 最後にクリックした駒を削除するボタンを画面右上に作成
func _create_debug_remove_button() -> void:
	var button = Button.new()
	button.text = "[DEBUG] 駒を削除"
	add_child(button)
	button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	button.pressed.connect(_on_debug_remove_button_pressed)

## 陣営を問わず最後にクリックした駒を盤面から削除（残存兵数・勝利条件のチェックも走る）
func _on_debug_remove_button_pressed() -> void:
	var unit = unit_controller.last_clicked_unit
	if not is_instance_valid(unit) or game_main_script.is_game_over:
		return

	# 選択中の駒だった場合は、ハイライトと選択を解除してから削除
	if unit == unit_controller.selected_unit:
		unit_controller.send_clear_highlights()
		unit_controller.deselect_unit()

	unit_controller.last_clicked_unit = null
	game_main_script.board_manager.destroy_unit(unit)

## 全カードを獲得可能にする切り替えボタンを、駒削除ボタンの下（右上）に作成
func _create_debug_all_acquirable_button() -> void:
	var button = Button.new()
	button.toggle_mode = true
	button.text = "[DEBUG] 全カード獲得可能: OFF"
	add_child(button)
	button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	# 駒削除ボタンと「プレイヤー交代」ボタン（右上 y=40〜71）の下に置く
	button.offset_top += 80.0
	button.offset_bottom += 80.0
	button.toggled.connect(_on_debug_all_acquirable_toggled.bind(button))

## 切り替えに合わせて、獲得判定の全開放モードを変える
func _on_debug_all_acquirable_toggled(enabled: bool, button: Button) -> void:
	button.text = "[DEBUG] 全カード獲得可能: " + ("ON" if enabled else "OFF")
	var card_manager := get_tree().get_first_node_in_group("card_manager") as CardManager
	if card_manager != null:
		card_manager.set_debug_all_acquirable(enabled)

func _set_rotate_buttons_visible(show_buttons: bool) -> void:
	rotate_left_button.visible = show_buttons
	rotate_right_button.visible = show_buttons
