extends Control

# 発動型カードの手札を画面下部に扇形（ババ抜きの手札のように）に並べる
# クリックすると、そのカードを発動する。手札1枚は Scenes/hand_card.tscn（HandCard）

@export var game_main_script: Node3D
@export var card_manager: CardManager
@export var hand_card_scene: PackedScene

const FAN_ANGLE_STEP := 8.0   # 隣のカードとの角度（度）
const CARD_SPACING := 62.0    # 隣のカードとの間隔（px）
const CARD_SIZE := Vector2(126, 176) # 630x880 のカードを 0.2 倍したサイズ

const HEAD_PX := 40.0 # 手札を隠している時に見せる高さ（カードの頭）
const FAN_TOP_SHOWN := -236.0 # 手札を全体表示した時の上端（offset）
const FAN_BOTTOM_SHOWN := -60.0 # 手札を全体表示した時の下端（offset）
const KEEP_OPEN_PX := 250.0 # 手札が出ている間、この範囲にカーソルがあれば閉じない

var _hand_enabled := true
var _expanded := false
var _slide: Tween

@onready var fan: Control = $Fan
@onready var confirm_dialog: ConfirmationDialog = $ConfirmDialog
var _pending_card_id := ""

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_set_expanded(false, true)
	game_main_script.turn_changed.connect(_on_turn_changed)
	game_main_script.control_point_changed.connect(_on_control_point_changed)
	game_main_script.game_won.connect(_on_game_won)
	card_manager.card_acquired.connect(_on_card_changed)
	card_manager.card_activated.connect(_on_card_changed)
	confirm_dialog.confirmed.connect(_on_use_confirmed)
	confirm_dialog.canceled.connect(_on_use_canceled)
	_rebuild.call_deferred()

func _on_turn_changed(_player: String) -> void:
	_hand_enabled = true
	fan.show()
	_rebuild()

func _on_control_point_changed(_player: String, _point: int) -> void:
	_rebuild()

func _on_card_changed(_player: String, _card_id: String) -> void:
	_rebuild()

func _on_game_won(_winner: String) -> void:
	_hand_enabled = false
	fan.hide()

## 普段はカードの頭だけ見せ、画面下辺にカーソルを寄せると全体を出す
func _process(_delta: float) -> void:
	if not _hand_enabled:
		fan.hide()
		return
	var mouse_y: float = get_viewport().get_mouse_position().y
	var bottom: float = get_viewport_rect().size.y
	if _expanded:
		_set_expanded(mouse_y >= bottom - KEEP_OPEN_PX)
	else:
		_set_expanded(mouse_y >= bottom - HEAD_PX)

## 手札を全体表示と、カードの頭だけの表示（画面下端に寄せる）で切り替える
func _set_expanded(expanded: bool, instant: bool = false) -> void:
	_expanded = expanded
	var top: float = FAN_TOP_SHOWN if expanded else -HEAD_PX
	var bottom_offset: float = FAN_BOTTOM_SHOWN if expanded else -HEAD_PX + (FAN_BOTTOM_SHOWN - FAN_TOP_SHOWN)
	if instant:
		fan.offset_top = top
		fan.offset_bottom = bottom_offset
		return
	if _slide:
		_slide.kill()
	_slide = create_tween().set_parallel(true)
	_slide.tween_property(fan, "offset_top", top, 0.15)
	_slide.tween_property(fan, "offset_bottom", bottom_offset, 0.15)

## ターンプレイヤーが所持する発動型カードを、扇形に並べ直す
func _rebuild() -> void:
	for child in fan.get_children():
		fan.remove_child(child)
		child.queue_free()

	var player: String = game_main_script.get_current_turn_player()
	var card_ids: Array[String] = card_manager.get_owned_activation_cards(player)
	var center_index: float = (card_ids.size() - 1) / 2.0
	var center_x: float = fan.size.x / 2.0

	for i in range(card_ids.size()):
		var card_id: String = card_ids[i]
		var hand_card: HandCard = hand_card_scene.instantiate()
		fan.add_child(hand_card)

		# 中央のカードほど手前、両端ほど左右に倒れる。回転の支点は手札の下側
		var offset: float = i - center_index
		hand_card.position = Vector2(center_x + offset * CARD_SPACING - CARD_SIZE.x / 2.0, 0)
		hand_card.pivot_offset = Vector2(CARD_SIZE.x / 2.0, CARD_SIZE.y * 3.0)
		hand_card.rotation_degrees = offset * FAN_ANGLE_STEP

		var enabled: bool = card_manager.can_activate_card(player, card_id) and game_main_script.can_act_locally()
		hand_card.setup(card_manager.get_card_view_data(card_id), enabled)
		hand_card.clicked.connect(_on_card_clicked.bind(card_id))

## 手札のカードを押したら、使用するかを確認する
func _on_card_clicked(card_id: String) -> void:
	if not game_main_script.can_act_locally():
		return
	_pending_card_id = card_id
	var data: CardData = card_manager.get_card_view_data(card_id)
	var title: String = data.title if data else card_id
	confirm_dialog.dialog_text = "「%s」を使用しますか？" % title
	confirm_dialog.popup_centered()

## 確認で「使用する」が押された
func _on_use_confirmed() -> void:
	var card_id := _pending_card_id
	_pending_card_id = ""
	if card_id == "" or not game_main_script.can_act_locally():
		return
	game_main_script.submit("activate", [game_main_script.get_current_turn_player(), card_id])

## 確認で「やめる」が押された
func _on_use_canceled() -> void:
	_pending_card_id = ""
