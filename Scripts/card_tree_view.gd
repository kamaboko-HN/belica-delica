extends Control

# card_trees.json を読み、各ツリーの段ごとにスロットを動的に生成し、カードを配置する
# 枠（ツリーと段のノード）はシーンに置いてあり、スロットとカードだけをここで追加する
# 対応: ツリー "rococo" → ノード "RococoTree"、段 "Last" → ノード "TierLast"
# カード: ツリーのID "light_infantry_deployment" → Data/Cards/Light_Infantry_Deployment.tres

const TREE_DATA_PATH := "res://Data/card_trees.json"
const CARD_RESOURCE_DIR := "res://Data/Cards/"
const CARD_VIEW_SCENE := preload("res://Scenes/card_view.tscn")
const CARD_SIZE := Vector2(630, 880) # カードの原寸
const CARD_SCALE := 0.19 # スロットに収まるサイズへの縮小率（119.7 x 167.2）
const CARD_ZOOM_SCENE := preload("res://Scenes/card_zoom.tscn")

@export var slot_scene: PackedScene

const LOCKED_TINT := Color(0.4, 0.4, 0.4, 1.0) # 開いていない段のカードの色

## 選択モードでツリー名が押された（ツリーID）
signal tree_chosen(tree_id: String)

var card_manager: CardManager
var game_main: Node

@onready var close_button: Button = $CloseButton

func _ready() -> void:
	close_button.pressed.connect(_on_close_pressed)
	_set_camera_input_blocked(true)
	card_manager = get_tree().get_first_node_in_group("card_manager") as CardManager
	game_main = get_tree().get_first_node_in_group("game_main")

	if slot_scene == null:
		push_error("slot_scene が設定されていません")
		return

	var data := _load_tree_data()
	for tree in data.get("trees", []):
		var tree_id := str(tree.get("id", ""))
		var tree_node := find_child(tree_id.capitalize() + "Tree", true, false)
		if tree_node == null:
			push_warning("ツリーの枠が見つかりません: " + tree_id)
			continue

		# 選択モードでのツリー名ボタン（普段は隠れている）
		var title_button := tree_node.find_child("TitleButton", true, false) as Button
		if title_button:
			title_button.pressed.connect(_on_title_pressed.bind(tree_id))

		for tier in tree.get("tiers", []):
			var tier_node := tree_node.find_child("Tier" + str(tier.get("level", "")), true, false)
			if tier_node == null:
				push_warning("段の枠が見つかりません: %s / %s" % [tree_id, tier.get("level", "")])
				continue

			# 段のカード数だけスロットを追加し、対応するカードを置く
			for card in tier.get("cards", []):
				var card_id := str(card.get("id", ""))
				var slot: Node = slot_scene.instantiate()
				tier_node.add_child(slot)
				_fill_slot(slot, card_id)
				# 開いていない段のカードは暗く表示する（ターンプレイヤーの基準）
				slot.modulate = Color.WHITE if _is_unlocked(card_id) else LOCKED_TINT

## スロットにカードの見た目を入れる
func _fill_slot(slot: Node, tree_card_id: String) -> void:
	var holder := slot.find_child("Holder", false, false) as Control
	var card_data := _load_card_data(tree_card_id)
	if holder == null or card_data == null:
		return

	var view: CardView = CARD_VIEW_SCENE.instantiate()
	holder.add_child(view)
	view.card_data = card_data
	view.scale = Vector2(CARD_SCALE, CARD_SCALE)
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# スロットを押すと、そのカードを拡大表示する
	var click_area := slot.find_child("ClickArea", false, false) as Button
	if click_area:
		click_area.pressed.connect(_on_card_clicked.bind(card_data))

## 選択モードに切り替える: ツリー名を選択用のボタンにし、どのプレイヤーの選択かを表示する
func enter_selection(player_label: String) -> void:
	$SelectionPrompt.text = "%s：使用するカードツリーを選んでください" % player_label
	$SelectionPrompt.show()
	close_button.hide()
	for tree_node in $Margin/Scroll/Trees.get_children():
		var title := tree_node.find_child("Title", true, false) as Control
		var title_button := tree_node.find_child("TitleButton", true, false) as Control
		if title:
			title.hide()
		if title_button:
			title_button.show()

## ツリー名ボタンが押された（選択モード中）
func _on_title_pressed(tree_id: String) -> void:
	tree_chosen.emit(tree_id)

## ターンプレイヤーが、このカードを獲得できる段まで開いているか
func _is_unlocked(card_id: String) -> bool:
	# 対局前（ツリー選択中）は、すべてのカードを通常の色で表示する
	if card_manager == null or game_main == null or not game_main.match_started:
		return true
	return card_manager.is_card_unlocked(game_main.get_current_turn_player(), card_id)

func _on_card_clicked(card_data: CardData) -> void:
	var zoom := CARD_ZOOM_SCENE.instantiate()
	add_child(zoom)
	zoom.show_card(card_data)

## 表示中はカメラの操作（ホイールなど）を止める / 戻す
func _set_camera_input_blocked(blocked: bool) -> void:
	for camera in get_tree().get_nodes_in_group("camera_controllers"):
		camera.input_blocked = blocked

func _exit_tree() -> void:
	_set_camera_input_blocked(false)

## ツリーのカードIDから、カードデータ（.tres）を読む
func _load_card_data(tree_card_id: String) -> CardData:
	var path := CARD_RESOURCE_DIR + _to_resource_name(tree_card_id) + ".tres"
	if not ResourceLoader.exists(path):
		push_warning("カードデータがありません: " + path)
		return null
	return load(path) as CardData

## "light_infantry_deployment" → "Light_Infantry_Deployment"
func _to_resource_name(tree_card_id: String) -> String:
	var parts := PackedStringArray()
	for part in tree_card_id.split("_"):
		parts.append(part.capitalize())
	return "_".join(parts)

## 閉じるボタン: 重ねて開かれた場合は、そのレイヤーごと消す
func _on_close_pressed() -> void:
	var host: Node = get_parent() if get_parent() is CanvasLayer else self
	host.queue_free()

func _load_tree_data() -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(TREE_DATA_PATH))
	if parsed is Dictionary:
		return parsed
	push_error("ツリーデータを読み込めません: " + TREE_DATA_PATH)
	return {}
