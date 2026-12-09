extends Control

# カード獲得ボタン・カード選択パネル・所持カード / 未獲得カードの引き出し・カード拡大表示
# カードの見た目は Scenes/card_view.tscn (CardView) を縮小して使う

@export var game_main_script: Node3D
@export var card_manager: CardManager

const CARD_VIEW_SCENE = preload("res://Scenes/card_view.tscn")
const SLIDE_DRAWER_SCENE = preload("res://Scenes/slide_drawer.tscn")
const CARD_SIZE := Vector2(630, 880)
const CHOICE_SCALE := 0.4   # 獲得パネルのカード (252x352)
const MAX_CHOICE_COLUMNS := 4 # 獲得パネルで横に並べる最大枚数
const PREVIEW_SCALE := 0.75 # 拡大表示のカード (約473x660)
# CP 表示の背景に敷くチームカラーの透かし（半透明）。色は仮。モデルの色に合わせて変更する
const TEAM_WATERMARK_COLORS := {
	"player1": Color(0.27, 0.42, 0.65, 0.85),
	"player2": Color(0.65, 0.33, 0.27, 0.85),
}

# 引き出し（SlideDrawer）
const UNACQUIRED_DRAWER_WIDTH := 380.0
const UNACQUIRED_SCALE := 0.25 # 未獲得カード一覧のカード (約158x220)
const OWNED_DRAWER_HEIGHT := 240.0
const OWNED_SCALE := 0.2       # 所持カード一覧のカード (126x176)
const OWNED_TAB_POSITION := 0.25 # 所持カードの引き出しボタンの位置（画面左から 25%）

var acquire_button: Button
# var end_turn_button: Button # 「カードを獲得せずにターン終了」ボタン（コメントアウト中）
var cp_label: Label
var card_panel: PanelContainer
var card_list: GridContainer
var preview_layer: Control
var preview_holder: Control

var unacquired_drawer: SlideDrawer # 画面右: 未獲得カード
var own_drawer: SlideDrawer        # 画面下: ターンプレイヤー（自分）の所持カード
var opponent_drawer: SlideDrawer   # 画面上: 相手の所持カード

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE # 自身は盤面のクリックを邪魔しない
	_build_ui()

	card_manager.available_cards_changed.connect(_on_available_cards_changed)
	card_manager.card_acquired.connect(_on_card_acquired)
	game_main_script.game_won.connect(_on_game_won)
	# game_main_script.turn_end_waiting_changed.connect(_on_turn_end_waiting_changed) # ターン終了ボタンはコメントアウト中
	game_main_script.turn_changed.connect(_on_turn_changed)
	game_main_script.control_point_changed.connect(_on_control_point_changed)
	_update_owned_cards()
	_update_unacquired_cards()
	_refresh_cp_label()

	for drawer in [unacquired_drawer, own_drawer, opponent_drawer]:
		drawer.open_changed.connect(_on_drawer_open_changed)

######################################
## UIの構築							##
######################################

func _build_ui() -> void:
	# 陣形が成立している間だけ表示する獲得ボタン（画面上部中央）
	acquire_button = Button.new()
	add_child(acquire_button)
	acquire_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	acquire_button.grow_horizontal = Control.GROW_DIRECTION_BOTH
	acquire_button.pressed.connect(_open_card_panel)
	acquire_button.hide()
	acquire_button.position.y += 40 # 残りCP の表示（画面上部中央）の下に置く

	# ターンプレイヤーの残りCP（画面上部中央、獲得ボタンより上）
	cp_label = Label.new()
	add_child(cp_label)
	cp_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	cp_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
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
	header.text = "獲得するカードを選択（1ターンに1枚）"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(header)

	card_list = GridContainer.new()
	card_list.add_theme_constant_override("h_separation", 16)
	card_list.add_theme_constant_override("v_separation", 16)
	vbox.add_child(card_list)

	var close_button = Button.new()
	close_button.text = "閉じる"
	close_button.pressed.connect(card_panel.hide)
	vbox.add_child(close_button)

	add_child(card_panel)
	card_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	card_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	card_panel.hide()

	# 引き出し（右: 未獲得カード, 下: 自分の所持カード, 上: 相手の所持カード）
	unacquired_drawer = _create_drawer(SlideDrawer.Edge.RIGHT, UNACQUIRED_DRAWER_WIDTH, "未獲得カード", 0.5)
	own_drawer = _create_drawer(SlideDrawer.Edge.BOTTOM, OWNED_DRAWER_HEIGHT, "自分の所持カード", OWNED_TAB_POSITION)
	opponent_drawer = _create_drawer(SlideDrawer.Edge.TOP, OWNED_DRAWER_HEIGHT, "相手の所持カード", OWNED_TAB_POSITION)

	# カードの拡大表示（画面全体を暗くして中央に表示、クリックで閉じる）
	preview_layer = ColorRect.new()
	preview_layer.color = Color(0, 0, 0, 0.6)
	add_child(preview_layer)
	preview_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	preview_layer.gui_input.connect(_on_preview_layer_input)
	preview_holder = CenterContainer.new()
	preview_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_layer.add_child(preview_holder)
	preview_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	preview_layer.hide()

func _create_drawer(edge: SlideDrawer.Edge, panel_size: float, tab_text: String, tab_position: float) -> SlideDrawer:
	var drawer: SlideDrawer = SLIDE_DRAWER_SCENE.instantiate()
	add_child(drawer)
	drawer.setup(edge, panel_size, tab_text, tab_position)
	return drawer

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

######################################
## 引き出しの中身						##
######################################

## 自分（ターンプレイヤー）と相手の所持カードを並べ直す（カードは全公開、クリックで拡大）
func _update_owned_cards() -> void:
	var player: String = game_main_script.get_current_turn_player()
	var opponent: String = "player2" if player == "player1" else "player1"
	_fill_owned_drawer(own_drawer, player, "自分")
	_fill_owned_drawer(opponent_drawer, opponent, "相手")

func _fill_owned_drawer(drawer: SlideDrawer, player: String, who: String) -> void:
	var owned = card_manager.get_owned_cards(player)
	drawer.set_header("プレイヤー%s（%s）の所持カード（%d枚）" % [player.trim_prefix("player"), who, owned.size()])
	drawer.set_tab_text("%sの所持カード（%d）" % [who, owned.size()])

	drawer.clear_items()
	if owned.is_empty():
		var none_label = Label.new()
		none_label.text = "なし"
		drawer.add_item(none_label)
	for card_id in owned:
		drawer.add_item(_create_card_button(card_id, OWNED_SCALE, _show_preview.bind(card_id)))

## 未獲得のカードを並べ直す（クリックで拡大表示）
func _update_unacquired_cards() -> void:
	var unacquired: Array[String] = []
	for card_id in card_manager.cards.keys():
		if not card_manager.acquired_cards.has(card_id):
			unacquired.append(card_id)

	unacquired_drawer.set_header("未獲得カード（%d / %d）" % [unacquired.size(), card_manager.cards.size()])
	unacquired_drawer.clear_items()
	for card_id in unacquired:
		unacquired_drawer.add_item(_create_card_button(card_id, UNACQUIRED_SCALE, _show_preview.bind(card_id)))

######################################
## カードの拡大表示					##
######################################

func _show_preview(card_id: String) -> void:
	for child in preview_holder.get_children():
		child.queue_free()

	# CenterContainer は scale を考慮しないため、縮小後のサイズを持つ枠に入れる
	var frame = Control.new()
	frame.custom_minimum_size = CARD_SIZE * PREVIEW_SCALE
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(_create_card_view(card_id, PREVIEW_SCALE))
	preview_holder.add_child(frame)
	preview_layer.show()

func _on_preview_layer_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		preview_layer.hide()

######################################
## シグナル処理						##
######################################

func _on_available_cards_changed(_player: String, card_ids: Array[String]) -> void:
	acquire_button.text = "カード獲得可能（%d）" % card_ids.size()
	acquire_button.visible = not card_ids.is_empty()

	# パネルを開いている間に盤面やターンが変わった場合は一覧を更新
	if card_panel.visible:
		if card_ids.is_empty():
			card_panel.hide()
		else:
			_rebuild_card_list(card_ids)

func _open_card_panel() -> void:
	_rebuild_card_list(card_manager.available_cards)
	card_panel.show()

func _on_card_chosen(card_id: String) -> void:
	card_manager.acquire_card(game_main_script.get_current_turn_player(), card_id)
	card_panel.hide()

func _on_card_acquired(_player: String, _card_id: String) -> void:
	_update_owned_cards()
	_update_unacquired_cards()

## ターンが変わると「自分」と「相手」が入れ替わる
func _on_turn_changed(_player: String) -> void:
	_update_owned_cards()
	_refresh_cp_label()

## ターンプレイヤーの残りCP を表示する
func _refresh_cp_label() -> void:
	var player: String = game_main_script.get_current_turn_player()
	var point: int = game_main_script.unit_controll_point.get(player, 0)
	cp_label.text = "残りCP: %d" % point

	# 背景にターンプレイヤーのチームカラーの透かしを敷く（文字が読めるよう余白を付ける）
	var watermark := StyleBoxFlat.new()
	watermark.bg_color = TEAM_WATERMARK_COLORS.get(player, Color(0, 0, 0, 0))
	watermark.set_corner_radius_all(6)
	watermark.content_margin_left = 12
	watermark.content_margin_right = 12
	watermark.content_margin_top = 4
	watermark.content_margin_bottom = 4
	cp_label.add_theme_stylebox_override("normal", watermark)

func _on_control_point_changed(_player: String, _point: int) -> void:
	_refresh_cp_label()

# func _on_turn_end_waiting_changed(waiting: bool) -> void: # ターン終了ボタンはコメントアウト中
# 	end_turn_button.visible = waiting
#
# func _on_end_turn_button_pressed() -> void: # ターン終了ボタンはコメントアウト中
# 	card_panel.hide()
# 	game_main_script.end_turn()

######################################
## 引き出しと重なるボタンの一時非表示	##
######################################

## 引き出しが開閉したら、重なっているボタン・ラベルを透明にする（閉じたら戻す）
func _on_drawer_open_changed(_open: bool) -> void:
	_refresh_drawer_overlap()

func _refresh_drawer_overlap() -> void:
	var open_rects: Array[Rect2] = []
	for drawer in [unacquired_drawer, own_drawer, opponent_drawer]:
		if drawer.is_open:
			open_rects.append(drawer.get_open_rect())

	var targets: Array[Control] = [acquire_button, cp_label]
	var hud = get_node_or_null("../Control")
	if hud:
		for child in hud.get_children():
			if child is Control:
				targets.append(child)

	for target in targets:
		var covered := false
		for rect in open_rects:
			if rect.intersects(target.get_global_rect()):
				covered = true
				break
		# visible は他のスクリプトが設定するため、透明度だけを変える
		target.modulate.a = 0.0 if covered else 1.0

func _on_game_won(_winner: String) -> void:
	acquire_button.hide()
	# end_turn_button.hide() # ターン終了ボタンはコメントアウト中
	card_panel.hide()
	preview_layer.hide()
