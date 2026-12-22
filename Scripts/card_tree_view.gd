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
const GLOW_COLOR := Color(1.0, 0.82, 0.3, 0.9) # 選んだツリーの枠を光らせる色
const FRAME_GLOW_SIZE := 16 # ツリーの枠の光の大きさ
const TEAM_GLOW_COLORS := {"player1": Color(0.27, 0.42, 0.65, 1.0), "player2": Color(0.65, 0.33, 0.27, 1.0)}

## 選択モードで、ツリーの枠がクリックされた（候補にしたツリーID）
signal tree_chosen(tree_id: String)

var card_manager: CardManager
var game_main: Node
var frames: Dictionary = {} # ツリーID → 枠（PanelContainer）
var _frame_base: Dictionary = {} # ツリーID → 枠の元のスタイル（光らせた後に戻すため）
var _selecting := false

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

		# 対局中は、各プレイヤーが選んだツリーだけを表示する（どのターンでも両方のツリーが見える）
		var tree_owner := _owner_of_tree(tree_id)
		if _is_match_running() and tree_owner == "":
			(tree_node as CanvasItem).hide()
			var box_node := find_child(tree_id.capitalize() + "Box", true, false) as CanvasItem
			if box_node:
				box_node.hide()
			continue

		# 選択モードでは、ツリーの枠内（カード以外）をクリックするとそのツリーを候補にする
		# ツリー枠（カード以外）と、その外側の箱（ツリー名・説明を含む）のどちらのクリックでも選べる
		var frame := tree_node as PanelContainer
		frame.mouse_filter = Control.MOUSE_FILTER_STOP
		frame.gui_input.connect(_on_frame_gui_input.bind(tree_id))
		var box := find_child(tree_id.capitalize() + "Box", true, false) as PanelContainer
		if box:
			box.mouse_filter = Control.MOUSE_FILTER_STOP
			box.gui_input.connect(_on_frame_gui_input.bind(tree_id))
			frames[tree_id] = box
		else:
			frames[tree_id] = frame
		# 元のスタイルを覚えておく（光らせるとき・止めるときに、枠の大きさを変えないため）
		_frame_base[tree_id] = frames[tree_id].get_theme_stylebox("panel")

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
				slot.modulate = Color.WHITE if _is_unlocked(card_id, tree_owner) else LOCKED_TINT
				# 獲得済みのカードは、取得したプレイヤーの色で光らせる（上半分P1・下半分P2）
				var halves := _acquired_halves(card_id)
				var glow := slot.find_child("Glow", false, false) as CardSlotGlow
				if glow and halves.size() == 2:
					glow.set_colors(halves[0], halves[1])
				_set_card_tier(slot, str(tier.get("level", "")))
			# カードが無い枠は空欄のまま残す（I〜III は2枠、Last は1枠）
			var expected := 1 if str(tier.get("level", "")) == "Last" else 2
			for _blank in range(maxi(0, expected - tier.get("cards", []).size())):
				tier_node.add_child(slot_scene.instantiate())

## カードの右上に段の表示を入れる（Last は Ex）
func _set_card_tier(slot: Node, level: String) -> void:
	var holder := slot.find_child("Holder", false, false) as Control
	if holder == null:
		return
	for child in holder.get_children():
		if child is CardView:
			(child as CardView).tier_text = _tier_text(level)

## 段のIDから表示する文字（ローマ数字。最終段は Ex）
func _tier_text(level: String) -> String:
	match level:
		"I": return "Ⅰ"
		"II": return "Ⅱ"
		"III": return "Ⅲ"
		"Last": return "Ex"
	return ""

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
	_selecting = true
	set_candidate("")

## ツリーの枠（カード以外）がクリックされた（選択モード中だけ有効）
func _on_frame_gui_input(event: InputEvent, tree_id: String) -> void:
	if not _selecting:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		set_candidate(tree_id)
		tree_chosen.emit(tree_id)

## 候補のツリーの枠を光らせる（"" で候補なし）
## 光らせるときも止めるときも、元の枠のスタイルを使い、枠の大きさが変わらないようにする
func set_candidate(tree_id: String) -> void:
	for id in frames:
		var frame: PanelContainer = frames[id]
		if id == tree_id:
			frame.add_theme_stylebox_override("panel", _glow_style(_frame_base[id]))
		else:
			frame.add_theme_stylebox_override("panel", _frame_base[id])

## 枠を外向きに光らせるスタイル（元の枠の余白・枠線・角丸をそのまま引き継ぎ、色と影だけ変える）
func _glow_style(base: StyleBox, glow_size: int = FRAME_GLOW_SIZE, glow_color: Color = GLOW_COLOR) -> StyleBoxFlat:
	var style: StyleBoxFlat
	if base is StyleBoxFlat:
		style = (base as StyleBoxFlat).duplicate()
	else:
		style = StyleBoxFlat.new()
		style.bg_color = Color(0.12, 0.12, 0.14, 0.9)
	style.border_color = glow_color
	style.shadow_color = glow_color
	style.shadow_size = glow_size
	return style

## 獲得済みカードの光の色（上半分・下半分）。取得していなければ空の配列
## 片方だけが取得した場合は、上下とも取得したプレイヤーの色。両方が取得した場合は上がP1、下がP2
func _acquired_halves(card_id: String) -> Array[Color]:
	var result: Array[Color] = []
	if card_manager == null or game_main == null or not game_main.match_started:
		return result
	var real_id: String = card_manager.card_id_by_key.get(card_id.to_lower(), "")
	if real_id == "":
		return result
	var owners: Array[String] = []
	for player in ["player1", "player2"]:
		if card_manager.has_acquired(player, real_id):
			owners.append(player)
	if owners.size() == 1:
		result.append(TEAM_GLOW_COLORS[owners[0]])
		result.append(TEAM_GLOW_COLORS[owners[0]])
	elif owners.size() == 2:
		result.append(TEAM_GLOW_COLORS["player1"])
		result.append(TEAM_GLOW_COLORS["player2"])
	return result

## このツリーを選んだプレイヤーが、このカードを獲得できる段まで開いているか
func _is_unlocked(card_id: String, team_owner: String) -> bool:
	# 対局前（ツリー選択中）は、すべてのカードを通常の色で表示する
	if not _is_match_running() or card_manager == null or team_owner == "":
		return true
	return card_manager.is_card_unlocked(team_owner, card_id)

## 対局が始まっているか
func _is_match_running() -> bool:
	return game_main != null and game_main.match_started

## このツリーを選んだプレイヤー（選んでいなければ空文字）
func _owner_of_tree(tree_id: String) -> String:
	if game_main == null:
		return ""
	for player in ["player1", "player2"]:
		if game_main.selected_trees.get(player, "") == tree_id:
			return player
	return ""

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
