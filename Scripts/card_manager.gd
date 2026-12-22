class_name CardManager
extends Node

# 陣形（絵画）によるカードの獲得と効果の適用を管理

@export_group("References")
@export var game_main_script: Node3D
@export var board_manager: BoardManager
@export var unit_controller: Node3D

var cards: Dictionary = {}          # キー: カードID, 値: CardData
var acquired_cards: Dictionary = {"player1": {}, "player2": {}} # プレイヤーごとの取得済みカード。キー: プレイヤー, 値: {カードID: {"turn": 獲得したターン数}}
var available_cards: Array[String] = [] # 現在のターンプレイヤーが獲得可能なカードID
var acquired_this_turn: Dictionary = {"player1": false, "player2": false} # プレイヤーごとに、今ターン獲得済みか（1ターン1枚）
var debug_all_acquirable: bool = false # デバッグ用: 段の開放と陣形の条件を無視して全カードを獲得可能にする
var activated_this_turn: Dictionary = {"player1": {}, "player2": {}} # プレイヤーごとに、今ターン発動済みの発動型カードID
const ACTIVATE_CP_COST := 1 # 発動型カードを発動するのに消費するCP（敵を撃破して得る CP のプールから払う）
const CARD_RESOURCE_DIR = "res://Data/Cards/"
const TREE_DATA_PATH = "res://Data/card_trees.json"
var tree_card_ids: Dictionary = {} # キー: ツリーID, 値: そのツリーのカードID（小文字）の配列
var tree_tiers: Dictionary = {} # キー: ツリーID, 値: 段ごとのカードID（小文字）の配列（段Ⅰ, Ⅱ, Ⅲ, ラスト の順）
var card_id_by_key: Dictionary = {} # キー: 小文字のカードID, 値: カードID

## 獲得可能なカードの一覧が更新されたことを通知
signal available_cards_changed(player: String, card_ids: Array[String])
## カードを獲得したことを通知
signal card_acquired(player: String, card_id: String)
## 発動型カードを発動したことを通知
signal card_activated(player: String, card_id: String)

func _ready() -> void:
	add_to_group("card_manager")
	load_cards()
	load_trees()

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

## Data/Cards/ の .tres をすべて読み込む
func load_cards() -> void:
	cards.clear()
	for file_name in DirAccess.get_files_at(CARD_RESOURCE_DIR):
		# エクスポート後は .tres が .tres.remap の名前で並ぶので、.remap を外して読む
		var base_name: String = file_name.trim_suffix(".remap")
		if not base_name.ends_with(".tres"):
			continue
		var card: CardData = load(CARD_RESOURCE_DIR + base_name)
		if card == null:
			push_error("カードデータを読み込めません: " + base_name)
			continue
		cards[card.card_id] = card
		card_id_by_key[card.card_id.to_lower()] = card.card_id

## カードツリーの定義（Data/card_trees.json）を読み、ツリーIDごとのカードIDの一覧を作る
func load_trees() -> void:
	tree_card_ids.clear()
	var file = FileAccess.open(TREE_DATA_PATH, FileAccess.READ)
	var json = JSON.new()
	if json.parse(file.get_as_text()) != OK:
		push_error("カードツリーのJSONを読み込めません: " + TREE_DATA_PATH)
		return
	for tree in json.data["trees"]:
		var tiers: Array = []
		var ids: Array[String] = []
		for tier in tree["tiers"]:
			var tier_ids: Array[String] = []
			for card in tier["cards"]:
				tier_ids.append(card["id"])
				ids.append(card["id"])
			tiers.append(tier_ids)
		tree_tiers[tree["id"]] = tiers
		tree_card_ids[tree["id"]] = ids

## 指定プレイヤーが選んだツリーに、そのカードが含まれているか
## JSON のIDは card_id を小文字にしたもの（例: Light_Infantry_Deployment -> light_infantry_deployment）
func is_card_in_player_tree(player: String, card_id: String) -> bool:
	var tree_id: String = game_main_script.selected_trees.get(player, "")
	return tree_id != "" and card_id.to_lower() in tree_card_ids.get(tree_id, [])

## 段の開放: 段Ⅰは常に開いている。次の段は、前の段のカードを両方とも、そのプレイヤーが取得すると開く
func is_card_unlocked(player: String, card_id: String) -> bool:
	var tree_id: String = game_main_script.selected_trees.get(player, "")
	if tree_id == "":
		return false
	var key := card_id.to_lower()
	var tiers: Array = tree_tiers.get(tree_id, [])
	for t in range(tiers.size()):
		if not key in tiers[t]:
			continue
		if t == 0:
			return true
		for prev_key in tiers[t - 1]:
			if not _is_acquired_by(player, prev_key):
				return false
		return true
	return false

## 指定プレイヤーが、キー（小文字のカードID）のカードを取得済みか
func _is_acquired_by(player: String, key: String) -> bool:
	var card_id: String = card_id_by_key.get(key, "")
	return has_acquired(player, card_id)

## 指定プレイヤーが、そのカードを取得済みか
func has_acquired(player: String, card_id: String) -> bool:
	return acquired_cards.get(player, {}).has(card_id)

## カード表示用の CardData を取得（存在しなければ null）
func get_card_view_data(card_id: String) -> CardData:
	return cards.get(card_id)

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
## 向きの指定（例: "AlliesInfantry:Front"）がある場合は、駒の向きも合う必要がある（null・empty は向きを問わない）
func _matches_formation_cell(token: String, unit: Node, player: String) -> bool:
	var parts := token.split(":")
	var base: String = parts[0]
	var facing: String = parts[1] if parts.size() > 1 else ""
	if base == "Empty":
		return unit == null
	if unit == null:
		return false

	var unit_type: String
	if base.begins_with("Allies"):
		if unit.team != player:
			return false
		unit_type = base.trim_prefix("Allies")
	elif base.begins_with("Enemies"):
		if unit.team == player:
			return false
		unit_type = base.trim_prefix("Enemies")
	else:
		push_warning("未知の陣形指定です: " + base)
		return false

	if not (unit_type == "AnyUnit" or unit.type == unit_type):
		return false
	if facing == "":
		return true
	return board_manager.get_unit_forward_vector(unit) == _facing_vector(player, facing)

## 陣営から見た向き（"Front" など）を、盤面上の前方向ベクトルに変換
## player1 は前が -Z・左が -X、player2 は前が +Z・左が +X（_formation_offset と同じ向き）
func _facing_vector(player: String, facing: String) -> Vector2i:
	var front := Vector2i(0, -1) if player == "player1" else Vector2i(0, 1)
	var left := Vector2i(-1, 0) if player == "player1" else Vector2i(1, 0)
	match facing:
		"Back":
			return -front
		"Left":
			return left
		"Right":
			return -left
	return front

###################################
## カードの獲得					 ##
###################################

## 入力する陣営（オンラインは自分の陣営、オフラインは手番の陣営）が獲得可能なカードを再計算して通知
func refresh_available_cards() -> void:
	var player: String = game_main_script.input_team()
	available_cards = []
	for card_id in cards.keys():
		if can_acquire(player, card_id):
			available_cards.append(card_id)
	available_cards_changed.emit(player, available_cards)

## このプレイヤーが、今このカードを獲得できるか（1ターン1枚・未取得・段の開放・陣形を満たす）
func can_acquire(player: String, card_id: String) -> bool:
	if not cards.has(card_id) or game_main_script.is_game_over:
		return false
	if acquired_this_turn.get(player, true):
		return false
	if has_acquired(player, card_id):
		return false
	if debug_all_acquirable:
		return true
	if not is_card_unlocked(player, card_id):
		return false
	return has_formation(player, cards[card_id].get_formation_tokens())

## デバッグ用: 段の開放と陣形の条件を無視して、未獲得の全カードを獲得可能にするかを切り替える（1ターン1枚の制限は残す）
func set_debug_all_acquirable(enabled: bool) -> void:
	debug_all_acquirable = enabled
	refresh_available_cards()

## 現在のターンプレイヤーが今すぐ獲得できるカードがあるか
func has_acquirable_card() -> bool:
	return not available_cards.is_empty()

## カードを獲得（1ターンに1枚まで。CP は使わない）
func acquire_card(player: String, card_id: String) -> void:
	# 獲得できるのはターンプレイヤーが、現在陣形が成立しているカードのみ
	if not can_acquire(player, card_id):
		return

	acquired_cards[player][card_id] = {"turn": game_main_script.turn_count}
	acquired_this_turn[player] = true

	# 永続パッシブは獲得した瞬間から効果を発揮（使い切りは使用時に発動）
	if cards[card_id].usage == CardData.Usage.PASSIVE:
		apply_card_effects(player, card_id)

	card_acquired.emit(player, card_id)
	refresh_available_cards()

## 対局開始時に、選んだツリーの starts_acquired カードを取得済みにする（CP は使わず、効果は最初から有効）
func grant_starting_cards() -> void:
	for player in ["player1", "player2"]:
		var tree_id: String = game_main_script.selected_trees.get(player, "")
		for key in tree_card_ids.get(tree_id, []):
			var card_id: String = card_id_by_key.get(key, "")
			if card_id == "" or not cards[card_id].starts_acquired or has_acquired(player, card_id):
				continue
			acquired_cards[player][card_id] = {"turn": 0}
			apply_card_effects(player, card_id)

## プレイヤーが所持しているカードIDの一覧
func get_owned_cards(player: String) -> Array[String]:
	var owned: Array[String] = []
	for card_id in acquired_cards.get(player, {}).keys():
		owned.append(card_id)
	return owned

## プレイヤーが所持している発動型カードのID一覧（手札に並べる用）
func get_owned_activation_cards(player: String) -> Array[String]:
	var owned: Array[String] = []
	for card_id in acquired_cards.get(player, {}).keys():
		if cards[card_id].usage == CardData.Usage.ACTIVATION:
			owned.append(card_id)
	return owned

## 使い切りカードが使用可能か（獲得した次のターンから使用可能）
func can_use_one_time_card(player: String, card_id: String) -> bool:
	if not has_acquired(player, card_id):
		return false
	if cards[card_id].usage != CardData.Usage.ONE_TIME:
		return false
	return game_main_script.turn_count > acquired_cards[player][card_id]["turn"]

## 発動型カードを、CPを消費して発動する（1ターンに1回まで）
func can_activate_card(player: String, card_id: String) -> bool:
	if game_main_script.is_game_over:
		return false
	if not has_acquired(player, card_id):
		return false
	if cards[card_id].usage != CardData.Usage.ACTIVATION or activated_this_turn[player].has(card_id):
		return false
	return game_main_script.unit_controll_point.get(player, 0) >= ACTIVATE_CP_COST

func activate_card(player: String, card_id: String) -> void:
	if not can_activate_card(player, card_id):
		return

	activated_this_turn[player][card_id] = true
	game_main_script.consume_unit_controll_point(player, ACTIVATE_CP_COST)

	for effect in cards[card_id].effects:
		match effect.get("type", ""):
			"advance_all_units":
				_advance_all_units(player, effect.get("target_unit", ""))
			"grant_free_fire":
				unit_controller.grant_free_fire(player)
			"grant_free_rotation_after_move":
				unit_controller.grant_free_rotation_after_move(player, effect.get("target_unit", ""), effect.get("count", 0))
			"grant_forced_march":
				# 強行軍: 直進できるマス数を設定し、その兵科の移動を 0CP にする（全軍前進と同じ扱い）
				unit_controller.grant_forced_march(player, effect.get("target_unit", ""), effect.get("count", 0))
				unit_controller.grant_free_move(player, effect.get("target_unit", ""))
			_:
				push_warning("未実装の発動効果です: " + str(effect.get("type", "")))

	unit_controller.refresh_selected_unit()
	card_activated.emit(player, card_id)
	refresh_available_cards()

## 全軍前進: 指定した兵科の味方の移動を、今ターン 0CP にする（回転は含まない）
func _advance_all_units(player: String, unit_type: String) -> void:
	unit_controller.grant_free_move(player, unit_type)

func _on_turn_changed(_player: String) -> void:
	acquired_this_turn = {"player1": false, "player2": false}
	activated_this_turn = {"player1": {}, "player2": {}}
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

	for effect in cards[card_id].effects:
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
