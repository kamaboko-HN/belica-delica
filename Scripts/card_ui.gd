extends Control

# カード獲得ボタン・カード選択パネル・残りCP表示
# カードの見た目は Scenes/card_view.tscn (CardView) を縮小して使う

@export var game_main_script: Node3D
@export var card_manager: CardManager

const CARD_VIEW_SCENE = preload("res://Scenes/card_view.tscn")
const CARD_SIZE := Vector2(630, 880)
const CHOICE_SCALE := 0.4   # 獲得パネルのカード (252x352)
const MAX_CHOICE_COLUMNS := 4 # 獲得パネルで横に並べる最大枚数
const PANEL_MAX_WIDTH_RATIO := 0.9 # 獲得パネルの最大横幅（画面幅に対する割合）
const PANEL_MAX_HEIGHT_RATIO := 0.85 # 獲得パネルの最大高さ（画面高さに対する割合）
const PANEL_RESERVED_HEIGHT := 140.0 # 見出し・閉じるボタン・余白の高さ（スクロール領域から除く）
# CP 表示の背景に敷くチームカラーの透かし（半透明）。色は仮。モデルの色に合わせて変更する
const TEAM_WATERMARK_COLORS := {
	"player1": Color(0.27, 0.42, 0.65, 0.85),
	"player2": Color(0.65, 0.33, 0.27, 0.85),
}

# var end_turn_button: Button # 「カードを獲得せずにターン終了」ボタン（コメントアウト中）
var cp_label: Label
var cp_row: HBoxContainer
var count_label_left: Label
var count_label_right: Label
var card_panel: PanelContainer
var card_list: GridContainer
var card_scroll: ScrollContainer
var header_label: Label

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE # 自身は盤面のクリックを邪魔しない
	_build_ui()
	get_viewport().size_changed.connect(_fit_card_scroll)

	card_manager.available_cards_changed.connect(_on_available_cards_changed)
	game_main_script.game_won.connect(_on_game_won)
	# game_main_script.turn_end_waiting_changed.connect(_on_turn_end_waiting_changed) # ターン終了ボタンはコメントアウト中
	game_main_script.turn_changed.connect(_on_turn_changed)
	game_main_script.control_point_changed.connect(_on_control_point_changed)
	game_main_script.remaining_unit_count_changed.connect(_on_remaining_unit_count_changed)
	_refresh_cp_label()

######################################
## UIの構築							##
######################################

func _build_ui() -> void:
	# ターンプレイヤーの残りCP（画面上部中央、獲得ボタンより上）
	cp_row = HBoxContainer.new()
	add_child(cp_row)
	cp_row.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	cp_row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	cp_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cp_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	count_label_left = _make_count_label()
	cp_row.add_child(count_label_left)
	cp_label = Label.new()
	cp_row.add_child(cp_label)
	count_label_right = _make_count_label()
	cp_row.add_child(count_label_right)
	cp_label.add_theme_font_size_override("font_size", 24)
	cp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# CPが0でもカードを獲得できるときに表示するターン終了ボタン（獲得ボタンの下）
	# end_turn_button = Button.new()
	# end_turn_button.text = "カードを獲得せずにターン終了"
	# add_child(end_turn_button)
	# end_turn_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	# end_turn_button.grow_horizontal = Control.GROW_DIRECTION_BOTH
	# end_turn_button.position.y += 80
	# end_turn_button.pressed.connect(_on_end_turn_button_pressed)
	# end_turn_button.hide()

	# 獲得するカードを選ぶパネル（画面中央）
	card_panel = PanelContainer.new()
	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	card_panel.add_child(vbox)

	var header = Label.new()
	header_label = header
	header.text = "獲得するカードを選択（1ターンに1枚）"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(header)

	# カード一覧は縦横にスクロールできる。表示の大きさは画面サイズを超えないように制限する
	card_scroll = ScrollContainer.new()
	card_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	card_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	vbox.add_child(card_scroll)

	card_list = GridContainer.new()
	card_list.add_theme_constant_override("h_separation", 16)
	card_list.add_theme_constant_override("v_separation", 16)
	card_scroll.add_child(card_list)

	var close_button = Button.new()
	close_button.text = "閉じる"
	close_button.pressed.connect(card_panel.hide)
	vbox.add_child(close_button)

	add_child(card_panel)
	card_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	card_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	card_panel.hide()

## 縮小したカードをボタンとして作成（クリックすると on_pressed を呼ぶ）
func _create_card_button(card_id: String, card_scale: float, on_pressed: Callable) -> Button:
	var button = Button.new()
	button.flat = true
	button.custom_minimum_size = CARD_SIZE * card_scale
	button.pressed.connect(on_pressed)

	var view = _create_card_view(card_id, card_scale)
	button.add_child(view)
	return button

## 指定サイズに縮小したカードの見た目（クリックは受け付けない）
func _create_card_view(card_id: String, card_scale: float) -> CardView:
	var view: CardView = CARD_VIEW_SCENE.instantiate()
	view.card_data = card_manager.get_card_view_data(card_id)
	view.scale = Vector2(card_scale, card_scale)
	_ignore_mouse_recursive(view)
	return view

func _ignore_mouse_recursive(node: Node) -> void:
	if node is Control:
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		_ignore_mouse_recursive(child)

## 獲得可能なカードを並べ直す
func _rebuild_card_list(card_ids: Array[String]) -> void:
	for child in card_list.get_children():
		card_list.remove_child(child)
		child.queue_free()

	# 横に並べるのは最大4枚まで、それ以上は折り返す
	card_list.columns = clampi(card_ids.size(), 1, MAX_CHOICE_COLUMNS)
	for card_id in card_ids:
		card_list.add_child(_create_card_button(card_id, CHOICE_SCALE, _on_card_chosen.bind(card_id)))
	call_deferred("_fit_card_scroll")

## 獲得パネルのスクロール領域を、カード一覧の大きさと画面サイズの両方から決める（画面を超える分はスクロール）
func _fit_card_scroll() -> void:
	var screen := get_viewport_rect().size
	var content := card_list.get_combined_minimum_size()
	card_scroll.custom_minimum_size = Vector2(
		minf(content.x, screen.x * PANEL_MAX_WIDTH_RATIO),
		minf(content.y, screen.y * PANEL_MAX_HEIGHT_RATIO - PANEL_RESERVED_HEIGHT)
	)

######################################
## シグナル処理						##
######################################

func _on_available_cards_changed(_player: String, card_ids: Array[String]) -> void:
	# パネルを開いている間に盤面やターンが変わった場合は一覧を更新
	if card_panel.visible:
		if card_ids.is_empty():
			card_panel.hide()
		else:
			_rebuild_card_list(card_ids)

## 獲得ボタン: 今ターンに獲得できるカードを一覧で表示する
func _on_acquire_button_pressed() -> void:
	# 相手の手番（オンライン）や解決中は、獲得の一覧を開かない
	if not game_main_script.can_act_locally():
		return
	var ids: Array[String] = card_manager.available_cards
	if ids.is_empty():
		header_label.text = "今は獲得できるカードがありません（CP・陣形・段の開放を確認）"
	else:
		header_label.text = "獲得するカードを選択（1ターンに1枚）"
	_rebuild_card_list(ids)
	card_panel.show()

func _on_card_chosen(card_id: String) -> void:
	if not game_main_script.can_act_locally():
		return
	game_main_script.submit("acquire", [game_main_script.get_current_turn_player(), card_id])
	card_panel.hide()

## ターンが変わったら残りCPの表示を更新する
func _on_turn_changed(_player: String) -> void:
	_refresh_cp_label()

## ターンプレイヤーの残りCP を表示する
func _refresh_cp_label() -> void:
	# オンラインでは自分の陣営のCPに固定する（手番に関係なく）
	var player: String = game_main_script.get_viewer_team()
	var point: int = game_main_script.unit_controll_point.get(player, 0)
	cp_label.text = "残りCP: %d" % point

	# 背景に表示する陣営のチームカラーの透かしを敷く（文字が読めるよう余白を付ける）
	var watermark := StyleBoxFlat.new()
	watermark.bg_color = TEAM_WATERMARK_COLORS.get(player, Color(0, 0, 0, 0))
	watermark.set_corner_radius_all(6)
	watermark.content_margin_left = 12
	watermark.content_margin_right = 12
	watermark.content_margin_top = 4
	watermark.content_margin_bottom = 4
	cp_label.add_theme_stylebox_override("normal", watermark)

	# 残存数: 左がプレイヤー1、右がプレイヤー2
	var remaining: Dictionary = game_main_script.remaining_unit_count
	count_label_left.text = "プレイヤー1: %d" % remaining.get("player1", 0)
	count_label_right.text = "プレイヤー2: %d" % remaining.get("player2", 0)

## 残存数の表示（残りCPの左右に置く）
func _make_count_label() -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", 20)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _on_remaining_unit_count_changed(_counts: Dictionary) -> void:
	_refresh_cp_label()

func _on_control_point_changed(_player: String, _point: int) -> void:
	_refresh_cp_label()

# func _on_turn_end_waiting_changed(waiting: bool) -> void: # ターン終了ボタンはコメントアウト中
# 	end_turn_button.visible = waiting
#
# func _on_end_turn_button_pressed() -> void: # ターン終了ボタンはコメントアウト中
# 	card_panel.hide()
# 	game_main_script.end_turn()

func _on_game_won(_winner: String) -> void:
	# end_turn_button.hide() # ターン終了ボタンはコメントアウト中
	card_panel.hide()
