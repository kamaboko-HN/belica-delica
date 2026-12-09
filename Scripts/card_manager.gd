class_name CardManager
extends Node

# 陣形（絵画）によるカードの獲得と効果の適用を管理

@export_group("References")
@export var game_main_script: Node3D
@export var board_manager: BoardManager
@export var unit_controller: Node3D

@export_group("Card Data")
@export_file("*.json") var card_data_json: String

var cards: Dictionary = {}          # キー: カードID, 値: カードデータ
var acquired_cards: Dictionary = {} # キー: カードID, 値: {"player": 獲得プレイヤー, "turn": 獲得したターン数}
var available_cards: Array[String] = [] # 現在のターンプレイヤーが獲得可能なカードID
var has_acquired_this_turn: bool = false # 1ターンに獲得できるカードは1枚まで
const ACQUIRE_CP_COST := 1 # カード1枚を獲得するのに消費するCP

## 獲得可能なカードの一覧が更新されたことを通知
signal available_cards_changed(player: String, card_ids: Array[String])
## カードを獲得したことを通知
signal card_acquired(player: String, card_id: String)

func _ready() -> void:
	load_card_data(card_data_json)

	# 盤面が変わるたび・ターンが変わるたびに陣形をチェック
	game_main_script.turn_changed.connect(_on_turn_changed)
	game_main_script.control_point_changed.connect(_on_control_point_changed)
	board_manager.unit_moved.connect(_on_board_changed)
	board_manager.unit_removed.connect(_on_board_changed)

	# 全ノードの _ready（UIのシグナル接続）が終わってから初回チェック
	refresh_available_cards.call_deferred()

###################################
## カードデータの読み込み			 ##
###################################

## カードデータをJSONファイルから読み込み
func load_card_data(file_path: String) -> void:
	if not FileAccess.file_exists(file_path):
		push_error("JSONファイルが見つかりません: " + file_path)
		return

	var file = FileAccess.open(file_path, FileAccess.READ)
	var json_text = file.get_as_text()
	file.close()

	var json = JSON.new()
	var error = json.parse(json_text)
	if error != OK:
		push_error("JSONのパースに失敗しました (Error code: %d): %s" % [error, json.get_error_message()])
		return

	var data = json.data
	if data.has("Card_Data"):
		cards = data["Card_Data"]

## カード表示用の CardData を取得
## Data/Cards/<card_id>.tres があればそれを使い、無ければ Card_Data.json の内容から作成
func get_card_view_data(card_id: String) -> CardData:
	var tres_path = CARD_RESOURCE_DIR + card_id + ".tres"
	if ResourceLoader.exists(tres_path):
		return load(tres_path)

	var card: Dictionary = cards.get(card_id, {})
	var data = CardData.new()
	data.card_id = card_id
	data.title = card.get("title", card_id)
	data.description = card.get("desc", "")
	data.rank = int(card.get("rank", 1))
	data.usage = CardData.Usage.ONE_TIME if card.get("usage", "passive") == "one_time" else CardData.Usage.PASSIVE
	var effects: Array = card.get("effects", [])
	data.target_unit = effects[0].get("target_unit", "All") if not effects.is_empty() else "All"

	var formation: Array[CardData.FormationCell] = []
	for row in card.get("require_formation", []):
		for token in row:
			formation.append(CardData.token_to_formation_cell(token))
	data.formation = formation
	return data

const CARD_RESOURCE_DIR = "res://Data/Cards/"

###################################
## 陣形の判定						 ##
###################################

## 指定プレイヤーの陣形が盤面上のどこかに成立しているか判定
## 陣形の1行目が前列、1列目が左列（プレイヤーから見た向き）。陣形の回転は考慮しない
func has_formation(player: String, formation: Array) -> bool:
	if formation.is_empty():
		return false

	# 端の "Null" マスが盤外にはみ出す配置も判定できるよう、基準マスは盤面の外側2マスまで走査
	var board_size: Vector2i = board_manager.board_size
	for x in range(-2, board_size.x + 2):
		for z in range(-2, board_size.y + 2):
			if _matches_formation_at(player, formation, Vector2i(x, z)):
				return true
	return false

## 基準マス (陣形の前列・左端) を anchor としたときに陣形が成立しているか判定
func _matches_formation_at(player: String, formation: Array, anchor: Vector2i) -> bool:
	for row in range(formation.size()):
		for col in range(formation[row].size()):
			var token: String = formation[row][col]
			if token == "Null": # 何があってもよいマス
				continue

			var grid_pos = anchor + _formation_offset(player, row, col)
			if not board_manager.is_in_board(grid_pos):
				return false
			if not _matches_formation_cell(token, board_manager.get_unit_at(grid_pos), player):
				return false
	return true

## 陣形内の位置 (行, 列) を盤面上のオフセットに変換
## player1 は -Z が前・-X が左、player2 は +Z が前・+X が左 (player1 の陣形を180度回転)
func _formation_offset(player: String, row: int, col: int) -> Vector2i:
	if player == "player2":
		return Vector2i(-col, -row)
	return Vector2i(col, row)

## 陣形の1マス分の指定 (例: "AlliesInfantry", "AlliesAnyUnit", "EnemiesCavalry", "Empty") に合致するか判定
## 駒の向きは問わない
func _matches_formation_cell(token: String, unit: Node, player: String) -> bool:
	if token == "Empty":
		return unit == null
	if unit == null:
		return false

	var unit_type: String
	if token.begins_with("Allies"):
		if unit.team != player:
			return false
		unit_type = token.trim_prefix("Allies")
	elif token.begins_with("Enemies"):
		if unit.team == player:
			return false
		unit_type = token.trim_prefix("Enemies")
	else:
		push_warning("未知の陣形指定です: " + token)
		return false

	return unit_type == "AnyUnit" or unit.type == unit_type

###################################
## カードの獲得					 ##
###################################

## ターンプレイヤーが獲得可能なカードを再計算して通知
func refresh_available_cards() -> void:
	var player = game_main_script.get_current_turn_player()
	available_cards = []

	var cp: int = game_main_script.unit_controll_point.get(player, 0)
	if not has_acquired_this_turn and not game_main_script.is_game_over and cp >= ACQUIRE_CP_COST:
		for card_id in cards.keys():
			# 各カードはゲーム中に双方合わせて1枚のみ
			if acquired_cards.has(card_id):
				continue
			if has_formation(player, cards[card_id].get("require_formation", [])):
				available_cards.append(card_id)

	available_cards_changed.emit(player, available_cards)

## 現在のターンプレイヤーが今すぐ獲得できるカードがあるか
func has_acquirable_card() -> bool:
	return not available_cards.is_empty()

## カードを獲得（ACQUIRE_CP_COST のCPを消費）
func acquire_card(player: String, card_id: String) -> void:
	# 獲得できるのはターンプレイヤーが、現在陣形が成立しているカードのみ
	if player != game_main_script.get_current_turn_player() or not card_id in available_cards:
		return

	acquired_cards[card_id] = {"player": player, "turn": game_main_script.turn_count}
	has_acquired_this_turn = true
	game_main_script.consume_unit_controll_point(player, ACQUIRE_CP_COST)

	# 永続パッシブは獲得した瞬間から効果を発揮（使い切りは使用時に発動）
	if cards[card_id].get("usage", "passive") == "passive":
		apply_card_effects(player, card_id)

	card_acquired.emit(player, card_id)
	refresh_available_cards()

## プレイヤーが所持しているカードIDの一覧
func get_owned_cards(player: String) -> Array[String]:
	var owned: Array[String] = []
	for card_id in acquired_cards.keys():
		if acquired_cards[card_id]["player"] == player:
			owned.append(card_id)
	return owned

## 使い切りカードが使用可能か（獲得した次のターンから使用可能）
func can_use_one_time_card(player: String, card_id: String) -> bool:
	if not acquired_cards.has(card_id) or acquired_cards[card_id]["player"] != player:
		return false
	if cards[card_id].get("usage", "passive") != "one_time":
		return false
	return game_main_script.turn_count > acquired_cards[card_id]["turn"]

func _on_turn_changed(_player: String) -> void:
	has_acquired_this_turn = false
	refresh_available_cards()

func _on_board_changed(_unit: Node) -> void:
	refresh_available_cards()

## CPが変わると獲得できるか（CPが足りるか）が変わるので再計算
func _on_control_point_changed(_player: String, _point: int) -> void:
	refresh_available_cards()

###################################
## カード効果の適用				 ##
###################################

## カードの効果をプレイヤーのユニットセッティングに適用
func apply_card_effects(player: String, card_id: String) -> void:
	var player_unit_data: Dictionary = unit_controller.get_player_unit_data(player)

	for effect in cards[card_id].get("effects", []):
		match effect.get("type", ""):
			"add_move_vectors":
				_add_vectors(player_unit_data, effect, "move_vectors", card_id)
			"add_firing_coordinates":
				_add_vectors(player_unit_data, effect, "firing_coordinates", card_id)
			"override_firing_coordinates":
				_add_vectors(player_unit_data, effect, "override_firing_coordinates", card_id)
			"set_unit_flag":
				_set_unit_flag(player_unit_data, effect)
			_:
				push_warning("未実装のカード効果です: " + str(effect.get("type", "")))

	# 選択中のユニットがあれば、新しい移動範囲でハイライトを更新
	unit_controller.refresh_selected_unit()

## ユニット設定に項目を追加・上書き（fire_through_allies, linked_fire, fire_mode, fire_immune_min_distance など）
func _set_unit_flag(player_unit_data: Dictionary, effect: Dictionary) -> void:
	var unit_type: String = effect.get("target_unit", "")
	if not player_unit_data.has(unit_type):
		push_warning("カード効果の対象ユニットが見つかりません: " + unit_type)
		return
	player_unit_data[unit_type][effect.get("flag", "")] = effect.get("value")

## move_vectors / firing_coordinates にカードIDをキーとしてベクトルを追加
func _add_vectors(player_unit_data: Dictionary, effect: Dictionary, key: String, card_id: String) -> void:
	var unit_type: String = effect.get("target_unit", "")
	if not player_unit_data.has(unit_type):
		push_warning("カード効果の対象ユニットが見つかりません: " + unit_type)
		return

	var unit_data: Dictionary = player_unit_data[unit_type]
	if not unit_data.has(key):
		unit_data[key] = {}
	unit_data[key][card_id] = effect.get("vectors", [])
