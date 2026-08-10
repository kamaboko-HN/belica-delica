extends Node3D

@export var camera: Camera3D
@export var grid_map: GridMap
@export var board_manager: BoardManager
@export var game_main_script:Node3D

@export_file("*.json") var unit_settings_json: String

var player1_unit_data: Dictionary
var player2_unit_data: Dictionary

var selected_unit: Node3D

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	load_base_unit_settings(unit_settings_json)

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass

## コマの現在のグリッド位置と向き(Y軸回転角度)から、移動可能なマスのリストを返す
func get_valid_move_positions(current_pos: Vector2i, rotation_deg: float, move_vectors: Array[Vector2i]) -> Array[Vector2i]:
	var valid_positions: Array[Vector2i] = []
	
	for move_dict in move_vectors:
		# コマの向き(Y軸回転)に合わせてベクトルを回転させる
		var rotated_move = rotate_grid_vector(move_dict, rotation_deg)
		var target_pos = current_pos + rotated_move
		
		valid_positions.append(target_pos)
		
	return valid_positions

## グリッドベクトルを角度（0, 90, 180, 270度）に合わせて回転
func rotate_grid_vector(vec: Vector2i, angle_deg: float) -> Vector2i:
	var norm_angle = posmod(int(round(angle_deg)), 360)
	
	match norm_angle:
		0:
			return vec # そのまま（前＝+Z方向）
		90:
			return Vector2i(-vec.y, vec.x) # 右向き
		180:
			return Vector2i(-vec.x, -vec.y) # 後ろ向き
		270:
			return Vector2i(vec.y, -vec.x) # 左向き
		_:
			return vec

## ユニットのセッティングをJSONファイルから読み込み
func load_base_unit_settings(file_path: String) -> void:
	if not FileAccess.file_exists(file_path):
		push_error("JSONファイルが見つかりません: " + file_path)
		return

	# 1. ファイルを開いてテキストとして読み込む
	var file = FileAccess.open(file_path, FileAccess.READ)
	var json_text = file.get_as_text()
	file.close()

	# 2. JSONをパース（解析）
	var json = JSON.new()
	var error = json.parse(json_text)
	if error != OK:
		push_error("JSONのパースに失敗しました (Error code: %d): %s" % [error, json.get_error_message()])
		return

	var data = json.data
	
	# 各プレイヤーのユニットセッティング辞書に登録
	if data.has("Basic_Unit_Settings"):
		player1_unit_data = data["Basic_Unit_Settings"].duplicate()
		player2_unit_data = data["Basic_Unit_Settings"].duplicate()

## ユニットデータ(セッティング)のmove_vectorを配列(Vector2i)に変換
func move_vectors_dict_to_array(player_unit_data: Dictionary, unit_type: String) -> Array[Vector2i]:
	var move_vector: Array[Vector2i] = []
	
	if not player_unit_data.has(unit_type):
		return move_vector

	var move_vectors_dict: Dictionary = player_unit_data[unit_type].get("move_vectors", {})
	# キー（Basic, カード名など）でループし、配列ごとまとめて追加
	for key in move_vectors_dict.keys():
		var vector_list: Array = move_vectors_dict[key]
		for dict_vec in vector_list:
			var vec = Vector2i(dict_vec["x"], dict_vec["z"])
			
			if not move_vector.has(vec):
				move_vector.append(vec) # 配列同士を合体！
			
	return move_vector
			
	
#######################################
# ユニット選択							  #
#######################################
## クリックされたユニットをチェックし、ターンプレイヤーのものなら selected_unit に代入する
func select_unit(clicked_unit: Node) -> void:
	var current_turn_player = game_main_script.get_current_turn_player()
	# クリック先が空（null）だった場合は選択解除
	if clicked_unit == null:
		deselect_unit()
		return

	# コマ側に "team" 変数が定義されているか確認して比較
	if "team" in clicked_unit and clicked_unit.team == current_turn_player:
		selected_unit = clicked_unit
		print("ユニットを選択しました: ", selected_unit.name, " (所有: ", selected_unit.team, ")")
		
		# (任意) 選択時の見た目演出や移動範囲表示などをここで呼ぶ
		# highlight_move_range(selected_unit)
	else:
		print("自分のユニットではありません (現在: ", current_turn_player, " / 対象: ", clicked_unit.get("team"), ")")

## 選択解除処理
func deselect_unit() -> void:
	if selected_unit != null:
		print("選択解除: ", selected_unit.name)
		selected_unit = null
