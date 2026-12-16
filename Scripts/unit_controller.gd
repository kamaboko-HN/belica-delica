extends Node3D

@export var camera: Camera3D
@export var grid_map: GridMap
@export var game_main_script: Node3D
@export var debug_label: Label

@export_file("*.json") var unit_settings_json: String

var player1_unit_data: Dictionary
var player2_unit_data: Dictionary

var selected_unit: Node3D
var last_clicked_unit: Node3D # デバッグ用：陣営を問わず最後にクリックされたユニット
var selected_unit_move_status_dict: Dictionary
var selected_unit_shoot_status_dict: Dictionary
var selected_unit_merged_status_dict: Dictionary

const MAX_STRAIGHT_RANGE := 20 # 無限直進の判定に使う最大距離（盤面の端で打ち切られる）
var free_rotations_left: Dictionary = {} # 移動したユニット -> 0CPで回転できる残り回数（-1 は無制限）
var free_fire_remaining: Dictionary = {"player1": 0, "player2": 0} # 0CPで射撃できる残り回数（連続射撃）
var pursuit_unit: Node3D = null # 追撃の機会がある騎兵（撃破直後の1回だけ）
var pursuit_cell: Vector2i = Vector2i.ZERO # 追撃で前進できる空きマス

enum DictType {
	MoveVector,
	FiringCoordinates
}

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	load_base_unit_settings(unit_settings_json)

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass

## コマの現在のグリッド位置と向き(Y軸回転角度)から、移動可能なマスのリストを返す
func get_valid_positions(current_pos: Vector2i, rotation_deg: float, vectors: Array[Vector2i]) -> Array[Vector2i]:
	var valid_positions: Array[Vector2i] = []
	
	for dict in vectors:
		# コマの向き(Y軸回転)に合わせてベクトルを回転させる
		var rotated_move = rotate_grid_vector(dict, rotation_deg)
		var target_pos = current_pos + rotated_move
		
		valid_positions.append(target_pos)
		
	return valid_positions

## グリッドベクトルを角度（0, 90, 180, 270度）に合わせて回転
func rotate_grid_vector(vec: Vector2i, angle_deg: float) -> Vector2i:
	var norm_angle = posmod(int(round(angle_deg)), 360)
	
	match norm_angle:
		0:
			return Vector2i(-vec.x, -vec.y) # そのまま（前＝+Z方向）
		90:
			return Vector2i(-vec.y, vec.x) # 右向き
		180:
			return vec # 後ろ向き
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
	# カード効果でプレイヤーごとに書き換えるため、中の辞書・配列まで含めて複製 (deep copy)
	if data.has("Basic_Unit_Settings"):
		player1_unit_data = data["Basic_Unit_Settings"].duplicate(true)
		player2_unit_data = data["Basic_Unit_Settings"].duplicate(true)

## プレイヤーのユニットセッティング辞書を取得（カード効果の適用先）
func get_player_unit_data(player: String) -> Dictionary:
	if player == "player1":
		return player1_unit_data
	elif player == "player2":
		return player2_unit_data
	push_warning("未知のチームです: " + player)
	return {}

## ユニットのチーム・兵科に対応する設定辞書を取得
func get_unit_data(unit: Node) -> Dictionary:
	var player_data: Dictionary = {}
	if unit.team == "player1":
		player_data = player1_unit_data
	elif unit.team == "player2":
		player_data = player2_unit_data
	else:
		push_warning("未知のチームです: " + str(unit.team))
		return {}

	return player_data.get(unit.type, {})

## ユニットデータ(セッティング)のmove_vectorを配列(Vector2i)に変換
func vectors_dict_to_array(player_unit_data: Dictionary, unit_type: String, dict_type: DictType = DictType.MoveVector) -> Array[Vector2i]:
	var vector: Array[Vector2i] = []
	
	if not player_unit_data.has(unit_type):
		return vector
	
	var vectors_dict = {}
	match dict_type:
		DictType.MoveVector:
			vectors_dict = player_unit_data[unit_type].get("move_vectors", {})
			
		DictType.FiringCoordinates:
			# 射撃範囲を置き換えるカード効果（ぶどう弾など）があれば、通常の射撃範囲の代わりに使う
			if player_unit_data[unit_type].has("override_firing_coordinates"):
				vectors_dict = player_unit_data[unit_type]["override_firing_coordinates"]
			else:
				vectors_dict = player_unit_data[unit_type].get("firing_coordinates", {})
	# キー（Basic, カード名など）でループし、配列ごとまとめて追加
	for key in vectors_dict.keys():
		var vector_list: Array = vectors_dict[key]
		for dict_vec in vector_list:
			var vec = Vector2i(dict_vec["x"], dict_vec["z"])
			
			if not vector.has(vec):
				vector.append(vec) # 配列同士を合体！
			
	return vector
			
## 選択中（または指定された）ユニットが移動可能なマスのリスト（絶対座標）を取得
func get_selected_unit_valid_move_positions(target_unit: Node3D = null) -> Array[Vector2i]:
	# 引数が指定されていなければ、現在選択中の selected_unit を使用
	var unit = target_unit if target_unit != null else selected_unit
	
	# ユニットが選択されていない場合は空の配列を返す
	if not is_instance_valid(unit):
		return []
	
	# 1. ユニットのチームに合わせて設定辞書を選択
	var player_data: Dictionary = {}
	if unit.team == "player1":
		player_data = player1_unit_data
	elif unit.team == "player2":
		player_data = player2_unit_data
	else:
		push_warning("未知のチームです: " + str(unit.team))
		return []

	# 2. ユニットの兵種から相対移動ベクトルの配列を取得
	var move_vectors: Array[Vector2i] = vectors_dict_to_array(player_data, unit.type, DictType.MoveVector)
	# 無限直進（全力突撃）: 前方へ盤面の端まで移動できる（途中の駒による遮りは評価側で判定）
	if player_data[unit.type].get("unlimited_straight", false):
		for k in range(1, MAX_STRAIGHT_RANGE + 1):
			if not move_vectors.has(Vector2i(0, k)):
				move_vectors.append(Vector2i(0, k))
	if move_vectors.is_empty():
		return []

	# 3. ユニットの現在位置とY軸回転角度を取得
	var current_pos: Vector2i = unit.grid_pos
	var rotation_deg: float = unit.rotation_degrees.y

	# 4. 回転を考慮した移動先の絶対座標リストを計算して返す
	return get_valid_positions(current_pos, rotation_deg, move_vectors)

## 選択中（または指定された）ユニットが射撃可能なマスのリスト（絶対座標）を取得
func get_selected_unit_valid_fire_positions(target_unit:Node3D = null) -> Array[Vector2i]:
	# 引数が指定されていなければ、現在選択中の selected_unit を使用
	var unit = target_unit if target_unit != null else selected_unit
	
	# ユニットが選択されていない場合は空の配列を返す
	if not is_instance_valid(unit):
		return []
	
	# 1. ユニットのチームに合わせて設定辞書を選択
	var player_data: Dictionary = {}
	if unit.team == "player1":
		player_data = player1_unit_data
	elif unit.team == "player2":
		player_data = player2_unit_data
	else:
		push_warning("未知のチームです: " + str(unit.team))
		return []
	
	if player_data[unit.type].get("can_fire") == false:
		return []

	# 2. ユニットの兵種から相対射撃座標の配列を取得
	var fire_coordinates: Array[Vector2i] = vectors_dict_to_array(player_data, unit.type, DictType.FiringCoordinates)
	if fire_coordinates.is_empty():
		return []
		
	# 3. ユニットの現在位置とY軸回転角度を取得
	var current_pos: Vector2i = unit.grid_pos
	var rotation_deg: float = unit.rotation_degrees.y

	# 4. 回転を考慮した移動先の絶対座標リストを計算して返す
	return get_valid_positions(current_pos, rotation_deg, fire_coordinates)

func get_selected_unit_attackable_with_move(target_unit:Node3D = null) -> bool:
	var unit = target_unit if target_unit != null else selected_unit
	
	# ユニットが選択されていない場合は空の配列を返す
	if not is_instance_valid(unit):
		return false
	
	# 1. ユニットのチームに合わせて設定辞書を選択
	var player_data: Dictionary = {}
	if unit.team == "player1":
		player_data = player1_unit_data
	elif unit.team == "player2":
		player_data = player2_unit_data
	else:
		push_warning("未知のチームです: " + str(unit.team))
		return false
	
	return player_data[unit.type].get("attack_with_move")
	
#######################################
## ユニット選択						 ##
#######################################

signal unit_selected(unit: Node, valid_move_positions: Array[Vector2i], valid_fire_positions: Array[Vector2i], attack_with_move: bool)

func set_select_unit(unit: Node3D) -> void:
	selected_unit = unit
	
	var valid_move_positions: Array[Vector2i] = get_selected_unit_valid_move_positions()
	var valid_fire_positions: Array[Vector2i] = get_selected_unit_valid_fire_positions()
	unit_selected.emit(unit, valid_move_positions, valid_fire_positions, get_selected_unit_attackable_with_move())

func get_selected_unit() -> Node3D:
	return	selected_unit

signal unit_deselected

## ユニットの選択を解除
func deselect_unit() -> void:
	selected_unit = null
	unit_deselected.emit()

## 選択中のユニットの移動・射撃範囲を再計算してハイライトを更新（カード効果の適用後など）
func refresh_selected_unit() -> void:
	if not is_instance_valid(selected_unit):
		return
	send_clear_highlights()
	set_select_unit(selected_unit)

## ユニットがクリックされたら選択中のユニットを設定
func _on_unit_clicked(clicked_unit: Node3D) -> void:
	if not game_main_script.match_started:
		return
	# 追撃の機会は、別のユニットを選んだ時点で取り消す
	if is_pursuit_pending():
		_clear_pursuit()
	if game_main_script.is_game_over:
		return
	# 同じクリックで撃破された（削除待ちの）ユニットは選択しない
	if clicked_unit.is_queued_for_deletion():
		return

	last_clicked_unit = clicked_unit
	print("クリックされたユニット: ", clicked_unit.type, " (チーム: ", clicked_unit.team, ")")
	debug_label.text = "クリックされたユニット: " + str(clicked_unit.type) + " (チーム: " + str(clicked_unit.team) + ")"
	# CPが0（カード獲得のためにターン終了を待っている間など）は選択できない
	if not game_main_script.has_unit_controll_point(clicked_unit.team):
		return

	# 手番の確認
	if clicked_unit.team == game_main_script.get_current_turn_player():
		if selected_unit_move_status_dict != null  or selected_unit_move_status_dict != {}:
			send_clear_highlights()
		
		set_select_unit(clicked_unit)
		
	else:
		print("相手ターンのため選択できません")

######################## ハイライトシグナル帰還
func _on_board_manager_highlighted(move_status_dict: Dictionary, shoot_status_dict: Dictionary = {}, merged_status_dict: Dictionary = {}) -> void:
	selected_unit_move_status_dict = move_status_dict
	selected_unit_shoot_status_dict = shoot_status_dict
	selected_unit_merged_status_dict = merged_status_dict
		
######################## ハイライトリセットシグナル
signal clear_highlights(highlight_dict: Dictionary)

func send_clear_highlights() -> void:
	if selected_unit_merged_status_dict != {}:
		clear_highlights.emit(selected_unit_merged_status_dict)
	elif selected_unit_move_status_dict != {}:
		clear_highlights.emit(selected_unit_move_status_dict)
	else:
		print("status_dict not found")

######################################
## マス目の選択後						##
######################################

## マスがクリックされた時の処理
signal move_unit(selected_unit: Node3D, target_pos: Vector2i)
## 射撃の実行を通知（BoardManager が対象を撃破）
signal fire_unit(selected_unit: Node3D, target_pos: Vector2i)

func _on_grid_map_cell_clicked(grid_pos: Vector2i) -> void:
	if not game_main_script.match_started:
		return
	# 追撃の機会があるときは、前進先をクリックしたら0CPで前進する。それ以外のクリックは追撃を取り消す
	if is_pursuit_pending():
		var pursuer: Node3D = pursuit_unit
		var advance: bool = grid_pos == pursuit_cell and not game_main_script.is_game_over
		_clear_pursuit()
		send_clear_highlights()
		deselect_unit()
		if advance:
			game_main_script.board_manager.move_unit(pursuer, grid_pos)
		return

	# ユニットが選択されていない、またはゲーム終了後は何もしない
	if not is_instance_valid(selected_unit) or game_main_script.is_game_over:
		return
	if not game_main_script.has_unit_controll_point(selected_unit.team):
		return

	# 射線上で最も手前の敵ユニットのマスをクリックしたら射撃（移動より優先）
	# 手前に味方が居る場合、その味方のクリックは選択の切り替えとして扱う（射撃の対象にしない）
	var shoot_status = selected_unit_shoot_status_dict.get(grid_pos)
	if shoot_status == BoardManager.GridStatus.ExistEnemyShootable:
		print("選択中のユニットが射撃します -> ", grid_pos)
		var shooter_team: String = selected_unit.team
		var shooter: Node3D = selected_unit
		# 連続射撃で残っている0CP射撃なら、行動（CP）を消費しない
		var free_fire: bool = try_use_free_fire(shooter)
		send_clear_highlights()
		deselect_unit()
		fire_unit.emit(shooter, grid_pos)

		# 射撃は移動とは別の1行動を消費
		if not free_fire:
			game_main_script.consume_unit_controll_point(shooter_team)
		return

	# 移動可能範囲のリストを取得（または selected_unit_move_status_dict を参照）
	var valid_moves = get_selected_unit_valid_move_positions()
	
	# 移動できるのは空きマスか、押し出し / 撃破可能な敵が居るマスのみ
	var status = selected_unit_move_status_dict.get(grid_pos)
	var can_enter = status in [
		BoardManager.GridStatus.Movable,
		BoardManager.GridStatus.ExistEnemyPushable,
		BoardManager.GridStatus.ExistEnemyDestroyable,
	]

	# クリックされたマスが移動可能範囲に含まれているか確認
	if grid_pos in valid_moves and can_enter:
		print("選択中のユニットを移動します -> ", grid_pos)
		var team: String = selected_unit.team
		var mover: Node3D = selected_unit
		# BoardManager などを通じて移動処理を実行
		move_unit.emit(mover, grid_pos)

		# 移動後に回転できる効果（機動機術・急速回転）があれば、その回数を記録
		var free_rotations: int = get_unit_data(mover).get("free_rotations_after_move", 0)
		if free_rotations != 0:
			free_rotations_left[mover] = free_rotations

		# 移動は1行動を消費（1手番につき移動または回転）
		game_main_script.consume_unit_controll_point(team)

		# ハイライト解除。追撃できる場合は同じユニットを選択したまま、前進先だけを表示する
		send_clear_highlights()
		if is_pursuit_pending():
			game_main_script.board_manager.display_move_highlights_by_status({pursuit_cell: BoardManager.GridStatus.Movable})
		else:
			deselect_unit()

######################################
## ユニットの回転						##
######################################

## 選択中のユニットを回転させる (direction: 1 = 左回転, -1 = 右回転)
func rotate_selected_unit(direction: int) -> void:
	_clear_pursuit()
	if not is_instance_valid(selected_unit) or game_main_script.is_game_over:
		return
	if not game_main_script.has_unit_controll_point(selected_unit.team):
		return

	# 1. ユニットの設定を取得
	var unit_data: Dictionary = get_unit_data(selected_unit)
	if not unit_data.get("can_rotate", false):
		print("このユニットは回転できません")
		return

	# 2. rotation_step 分だけ回転 (Y軸の正回転 = 上から見て反時計回り = ユニットから見て左)
	var step: float = unit_data.get("rotation_step", 90)
	selected_unit.rotation_degrees.y = posmod(int(round(selected_unit.rotation_degrees.y + step * direction)), 360)

	# 3. 回転の行動を消費（移動後の無消費回転、または回転にCPを使わない砲兵（機動砲兵）は消費しない）
	var free_left: int = free_rotations_left.get(selected_unit, 0)
	var is_free: bool = free_left != 0
	if is_free and free_left > 0:
		free_rotations_left[selected_unit] = free_left - 1
	if not is_free and unit_data.get("rotation_costs_cp", true):
		game_main_script.consume_unit_controll_point(selected_unit.team)

	# 4. 向きが変わったのでハイライトを更新（行動が残っていなければ選択解除）
	send_clear_highlights()
	if game_main_script.unit_controll_point[selected_unit.team] > 0:
		set_select_unit(selected_unit)
	else:
		deselect_unit()

######################################
## ターンチェンジ						##
######################################

func _on_main_game_turn_changed(player: String) -> void:
	if selected_unit_move_status_dict != null or selected_unit_move_status_dict != {}:
		send_clear_highlights()
		selected_unit_move_status_dict = {}
	deselect_unit()
	# 移動後の無消費回転・0CP射撃は、ターンをまたいで持ち越さない
	free_rotations_left.clear()
	free_fire_remaining = {"player1": 0, "player2": 0}
	_clear_pursuit()

## 追撃: 騎兵が撃破した直後の前進の機会を受け取り、前進先を表示する
func _on_pursuit_offered(unit: Node, cell: Vector2i) -> void:
	pursuit_unit = unit
	pursuit_cell = cell

func is_pursuit_pending() -> bool:
	return is_instance_valid(pursuit_unit)

## 追撃の機会を消す（前進先のハイライトも消す）
func _clear_pursuit() -> void:
	if is_pursuit_pending():
		game_main_script.board_manager.clear_move_highlights({pursuit_cell: true})
	pursuit_unit = null

## 連続射撃の効果: 指定プレイヤーの砲兵が、今ターン 0CP で射撃できる回数を追加
func grant_free_fire(player: String, count: int) -> void:
	if player in free_fire_remaining.keys():
		free_fire_remaining[player] += count

## 射撃するユニットが、0CP射撃の残りを使うか判定し、使う場合は残り回数を1減らす
func try_use_free_fire(shooter: Node3D) -> bool:
	if shooter.type != "Artillery":
		return false
	var remaining: int = free_fire_remaining.get(shooter.team, 0)
	if remaining <= 0:
		return false
	free_fire_remaining[shooter.team] = remaining - 1
	return true
