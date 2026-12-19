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
var free_rotation_after_move: Dictionary = {"player1": {}, "player2": {}} # 今ターン、移動後に無消費で回転できる兵科 -> 回数（-1 は無制限）
var free_fire_artillery: Dictionary = {"player1": false, "player2": false} # 今ターン、砲兵の射撃が0CPか（連続射撃）
var free_move_types: Dictionary = {"player1": [], "player2": []} # 今ターン、移動が0CPになる兵科（全軍前進）
var forced_march_types: Dictionary = {"player1": {}, "player2": {}} # 今ターン、前方へ直進できる最大マス数（兵科 -> マス数。強行軍）
var pursuit_unit: Node3D = null # 追撃の機会がある騎兵（撃破直後の1回だけ）
var pursuit_cell: Vector2i = Vector2i.ZERO # 追撃で前進できる空きマス

var action_queue := ActionQueue.new() # 登録された行動（ターン終了時に登録順に解決する）
var action_view: ActionView # 行動の矢印と、キャンセルボタンの表示
const ACTION_INTERVAL := 0.3 # 行動の解決で、1つの行動と次の行動の間隔（秒）

enum DictType {
	MoveVector,
	FiringCoordinates
}

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	load_base_unit_settings(unit_settings_json)

	action_view = ActionView.new()
	add_child(action_view)
	action_view.setup(action_queue, get_world_position_of, get_turn_player)
	action_view.cancel_pressed.connect(_on_action_cancel_pressed)
	if is_instance_valid(game_main_script):
		game_main_script.resolving_actions.connect(_on_resolving_actions)
	if is_instance_valid(grid_map):
		grid_map.connect("background_clicked", _on_background_clicked)

## グリッド座標からワールド座標を取得（行動の矢印の表示用）
func get_world_position_of(grid_pos: Vector2i) -> Vector3:
	return game_main_script.board_manager.get_world_position_for_unit(grid_pos)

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
	# 強行軍: 今ターン、前方へ指定マス数まで直進できる（途中の駒による遮りは評価側で判定）
	var march_cells: int = forced_march_types.get(unit.team, {}).get(unit.type, 0)
	for k in range(1, march_cells + 1):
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
	
	var valid_move_positions: Array[Vector2i] = _exclude_targeted_by_team(get_selected_unit_valid_move_positions(), unit)
	var valid_fire_positions: Array[Vector2i] = get_selected_unit_valid_fire_positions()
	unit_selected.emit(unit, valid_move_positions, valid_fire_positions, get_selected_unit_attackable_with_move())

## 同じ陣営が既に移動先に登録したマスは、後から選んだ駒の移動可能マスから外す
func _exclude_targeted_by_team(positions: Array[Vector2i], unit: Node) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for pos in positions:
		if not action_queue.is_cell_targeted(pos, unit.team):
			result.append(pos)
	return result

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
	if not game_main_script.can_act_locally() or _choice_pending:
		return
	# 追撃の機会は、別のユニットを選んだ時点で取り消す
	if is_pursuit_pending():
		_clear_pursuit()
	if game_main_script.is_game_over:
		return
	# 同じクリックで撃破された（削除待ちの）ユニットは選択しない
	if clicked_unit.is_queued_for_deletion():
		return

	# 行動を登録済みの駒は選択せず、指示をキャンセルするボタンを出す
	action_view.hide_cancel()
	if action_queue.has_action(clicked_unit) and clicked_unit.team == game_main_script.get_current_turn_player():
		if is_instance_valid(selected_unit):
			send_clear_highlights()
			deselect_unit()
		action_view.show_cancel_for(clicked_unit)
		return

	last_clicked_unit = clicked_unit
	print("クリックされたユニット: ", clicked_unit.type, " (チーム: ", clicked_unit.team, ")")
	debug_label.text = "クリックされたユニット: " + str(clicked_unit.type) + " (チーム: " + str(clicked_unit.team) + ")"

	# CP が無い駒は行動できないので選択しない（ただし 0CP で行動できる効果（全軍前進・連続射撃）がある駒は除く）
	if not game_main_script.has_unit_controll_point(clicked_unit.team) and not has_free_move(clicked_unit) and not has_free_fire(clicked_unit):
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
	if not game_main_script.can_act_locally() or _choice_pending:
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
	# 射撃可能なマス（射線上で最も手前の敵ユニット、または空きマス）をクリックしたら射撃（移動より優先）
	# 手前に味方が居る場合、その味方のクリックは選択の切り替えとして扱う（射撃の対象にしない）
	var shoot_status = selected_unit_shoot_status_dict.get(grid_pos)
	# 空きマスも射撃先にできる（弾が落ちるだけ）。ただし移動先にもなるマスは移動を優先する
	var is_move_here: bool = selected_unit_move_status_dict.get(grid_pos) in [
		BoardManager.GridStatus.Movable,
		BoardManager.GridStatus.ExistEnemyPushable,
		BoardManager.GridStatus.ExistEnemyDestroyable,
	] and grid_pos in get_selected_unit_valid_move_positions()
	# 移動先にも射撃先にもなる空きマスは、移動か射撃かを選ばせる
	if shoot_status == BoardManager.GridStatus.Shootable and is_move_here:
		_choose_move_or_fire(grid_pos)
		return
	if shoot_status == BoardManager.GridStatus.ExistEnemyShootable or shoot_status == BoardManager.GridStatus.Shootable:
		_register_fire(grid_pos)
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
		_register_move(grid_pos)

	# 何もないマス（行動の対象でなく、駒も無いマス）をクリックしたら選択を解除する
	# 駒が居るマスは駒のクリック処理（_on_unit_clicked）が選択を扱うので、ここでは何もしない
	if is_instance_valid(selected_unit) and game_main_script.board_manager.get_unit_at(grid_pos) == null:
		send_clear_highlights()
		deselect_unit()

## 盤面の外（何もない場所）をクリックしたら、選択と登録済みの行動の表示を解除する
func _on_background_clicked() -> void:
	if game_main_script.is_resolving:
		return
	action_view.hide_cancel()
	if is_instance_valid(selected_unit):
		send_clear_highlights()
		deselect_unit()

######################################
## ユニットの回転						##
######################################

## 選択中のユニットを回転させる (direction: 1 = 左回転, -1 = 右回転)
func rotate_selected_unit(direction: int) -> void:
	_clear_pursuit()
	if not is_instance_valid(selected_unit) or not game_main_script.can_act_locally():
		return
	# 回転は登録のみ。実際の回転はターン終了時に行動キューを解決して行う（相手にも同じ登録を送る）
	if not game_main_script.submit("rotate", [selected_unit.grid_pos, direction]):
		return

	# 1駒1行動のため選択を解除
	send_clear_highlights()
	deselect_unit()

## 回転の登録を盤面に適用する（自分の操作・相手の操作のどちらも。適用できたら true）
func apply_rotate(grid_pos: Vector2i, direction: int) -> bool:
	var unit: Node3D = game_main_script.board_manager.get_unit_at(grid_pos)
	if not is_instance_valid(unit) or unit.team != get_turn_player():
		return false
	return try_register_rotate(unit, direction)

## 回転を登録する。回転にCPを使う駒は、CP が足りなければ登録しない
func try_register_rotate(unit: Node3D, direction: int) -> bool:
	var unit_data: Dictionary = get_unit_data(unit)
	if not unit_data.get("can_rotate", false):
		print("このユニットは回転できません")
		return false
	# 回転にCPを使わない砲兵（機動砲兵）は CP を消費しない（移動後の回転は解決時に別に確認する）
	var cost: int = 0 if not unit_data.get("rotation_costs_cp", true) else 1
	if cost > 0 and not game_main_script.has_unit_controll_point(unit.team):
		return false
	if not action_queue.add_rotate(unit, direction, cost):
		return false
	if cost > 0:
		game_main_script.consume_unit_controll_point(unit.team)
	return true

######################################
## ターンチェンジ						##
######################################

func _on_main_game_turn_changed(player: String) -> void:
	# 相手の登録済みの矢印・キャンセルは見せない（ターンプレイヤーの登録だけを表示する）
	action_view.hide_cancel()
	action_view.refresh()
	if selected_unit_move_status_dict != null or selected_unit_move_status_dict != {}:
		send_clear_highlights()
		selected_unit_move_status_dict = {}
	deselect_unit()
	# 移動後の無消費回転・0CP射撃は、ターンをまたいで持ち越さない
	free_rotation_after_move = {"player1": {}, "player2": {}}
	free_fire_artillery = {"player1": false, "player2": false}
	free_move_types = {"player1": [], "player2": []}
	forced_march_types = {"player1": {}, "player2": {}}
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

## 連続射撃の効果: 指定プレイヤーの砲兵の射撃を、今ターン 0CP にする
func grant_free_fire(player: String) -> void:
	if free_fire_artillery.has(player):
		free_fire_artillery[player] = true

## 移動後の無消費回転の効果: 指定プレイヤーの指定兵科が、今ターン移動した後に回転できる回数を設定する（-1 は無制限）
func grant_free_rotation_after_move(player: String, unit_type: String, count: int) -> void:
	if free_rotation_after_move.has(player):
		free_rotation_after_move[player][unit_type] = count

## 全軍前進の効果: 指定プレイヤーの指定兵科の移動を、今ターン 0CP にする
func grant_free_move(player: String, unit_type: String) -> void:
	if free_move_types.has(player) and not unit_type in free_move_types[player]:
		free_move_types[player].append(unit_type)

## 強行軍の効果: 指定プレイヤーの指定兵科が、今ターン前方へ count マスまで直進できるようにする
func grant_forced_march(player: String, unit_type: String, count: int) -> void:
	if forced_march_types.has(player):
		forced_march_types[player][unit_type] = count

######################################
## 行動キューの解決					##
######################################

## キャンセルボタンが押された: 登録を取り消し、消費していた CP を返す
func _on_action_cancel_pressed(unit: Node3D) -> void:
	if not game_main_script.can_act_locally():
		return
	game_main_script.submit("cancel", [unit.grid_pos])

## 登録された行動の取り消しを盤面に適用する（自分の操作・相手の操作のどちらも。適用できたら true）
func apply_cancel(grid_pos: Vector2i) -> bool:
	var unit: Node3D = game_main_script.board_manager.get_unit_at(grid_pos)
	if not is_instance_valid(unit):
		return false
	var entry: Dictionary = action_queue.cancel(unit)
	if entry.is_empty():
		return false
	var cost: int = entry["cost"]
	if cost > 0:
		game_main_script.refund_unit_controll_point(unit.team, cost)
	return true

## 両プレイヤーがターン終了したとき: 登録された行動を登録順に解決する
func _on_resolving_actions() -> void:
	resolve_action_queue()

## 現在のターンプレイヤーの陣営（矢印や登録の表示範囲に使う）
func get_turn_player() -> String:
	return game_main_script.get_current_turn_player()

## 行動キューを登録順に解決する。各行動は解決の直前に、その時点の盤面で検証する
func resolve_action_queue() -> void:
	var entries: Array = action_queue.interleaved_entries()
	action_queue.clear()
	for entry in entries:
		if game_main_script.is_game_over:
			break
		var unit = entry["unit"]
		if not is_instance_valid(unit) or unit.is_queued_for_deletion():
			continue
		# 撃破の加点先を判定できるよう、行動する陣営を記録しておく
		game_main_script.acting_player = unit.team
		if entry["type"] == ActionQueue.Type.MOVE:
			await _execute_move(unit, entry["offset"])
		elif entry["type"] == ActionQueue.Type.ROTATE:
			_execute_rotate(unit, entry["direction"])
		else:
			_execute_fire(unit, entry["target"])
		game_main_script.acting_player = ""
		# 1つの行動が見えるように、次の行動まで間隔を空ける
		await get_tree().create_timer(ACTION_INTERVAL).timeout
	game_main_script.acting_player = ""
	_clear_pursuit()
	game_main_script.is_resolving = false

## 登録された移動を実行する（移動先が今も有効なときだけ）
func _execute_move(unit: Node3D, offset: Vector2i) -> void:
	# 登録時の移動量で移動先を求める。押し出された駒は、押された地点から同じ移動量で動く
	var target: Vector2i = unit.grid_pos + offset
	var valid_moves: Array[Vector2i] = get_selected_unit_valid_move_positions(unit)
	if not valid_moves.has(target):
		return
	var status = game_main_script.board_manager.evaluate_move_positions(unit, valid_moves, true).get(target)
	var can_enter: bool = status in [
		BoardManager.GridStatus.Movable,
		BoardManager.GridStatus.ExistEnemyPushable,
		BoardManager.GridStatus.ExistEnemyDestroyable,
	]
	if not can_enter:
		return
	move_unit.emit(unit, target)
	await _after_move(unit)

## 登録された回転を実行する（CP は登録時に消費済み）
func _execute_rotate(unit: Node3D, direction: int) -> void:
	var unit_data: Dictionary = get_unit_data(unit)
	if not unit_data.get("can_rotate", false):
		return
	var step: float = unit_data.get("rotation_step", 90)
	unit.rotation_degrees.y = posmod(int(round(unit.rotation_degrees.y + step * direction)), 360)

## 登録された射撃を実行する（射撃先が今も敵の射撃対象のときだけ）
func _execute_fire(unit: Node3D, target: Vector2i) -> void:
	var fire_positions: Array[Vector2i] = get_selected_unit_valid_fire_positions(unit)
	if fire_positions.is_empty():
		return
	var status = game_main_script.board_manager.evaluate_fire_coordinates(unit, fire_positions).get(target)
	# 敵に当たるマス、または空きマス（弾が落ちるだけ）への射撃を実行する
	if status != BoardManager.GridStatus.ExistEnemyShootable and status != BoardManager.GridStatus.Shootable:
		return
	fire_unit.emit(unit, target)

## 選択中の駒の移動を登録する（移動先が有効なときだけ）
func _register_move(grid_pos: Vector2i) -> void:
	print("移動を登録します -> ", grid_pos)
	# 移動は登録のみ（実際の移動はターン終了時）。相手にも同じ登録を送る
	if not game_main_script.submit("move", [selected_unit.grid_pos, grid_pos]):
		return
	send_clear_highlights()
	deselect_unit()

## 登録された移動を盤面に適用する（自分の操作・相手の操作のどちらも。適用できたら true）
func apply_move(from_pos: Vector2i, target: Vector2i) -> bool:
	var mover: Node3D = game_main_script.board_manager.get_unit_at(from_pos)
	if not is_instance_valid(mover) or mover.team != get_turn_player():
		return false
	return try_register_move(mover, target)

## 移動を登録する。移動先が今の盤面で移動できる（空き・押し出し・撃破）ときだけ登録する
func try_register_move(mover: Node3D, target: Vector2i) -> bool:
	var valid_moves: Array[Vector2i] = get_selected_unit_valid_move_positions(mover)
	var attack_with_move: bool = get_selected_unit_attackable_with_move(mover) == true
	var status = game_main_script.board_manager.evaluate_move_positions(mover, valid_moves, attack_with_move).get(target)
	var can_enter: bool = status in [
		BoardManager.GridStatus.Movable,
		BoardManager.GridStatus.ExistEnemyPushable,
		BoardManager.GridStatus.ExistEnemyDestroyable,
	]
	if not can_enter:
		return false
	# 全軍前進の効果がある兵科の移動は 0CP
	var move_cost: int = 0 if has_free_move(mover) else 1
	if move_cost > 0 and not game_main_script.has_unit_controll_point(mover.team):
		return false
	if not action_queue.add_move(mover, target, move_cost):
		return false
	if move_cost > 0:
		game_main_script.consume_unit_controll_point(mover.team)
	return true

## 選択中の駒の射撃を登録する（連続射撃の0CP射撃は CP を消費しない）
func _register_fire(grid_pos: Vector2i) -> void:
	print("射撃を登録します -> ", grid_pos)
	# 射撃は登録のみ。実際の射撃はターン終了時に行動キューを解決して行う。相手にも同じ登録を送る
	if not game_main_script.submit("fire", [selected_unit.grid_pos, grid_pos]):
		return
	send_clear_highlights()
	deselect_unit()

## 登録された射撃を盤面に適用する（自分の操作・相手の操作のどちらも。適用できたら true）
func apply_fire(from_pos: Vector2i, target: Vector2i) -> bool:
	var shooter: Node3D = game_main_script.board_manager.get_unit_at(from_pos)
	if not is_instance_valid(shooter) or shooter.team != get_turn_player():
		return false
	return try_register_fire(shooter, target)

## 射撃を登録する。射撃先が今の盤面で撃てる（敵に当たる・空きマス）ときだけ登録する
func try_register_fire(shooter: Node3D, target: Vector2i) -> bool:
	var fire_positions: Array[Vector2i] = get_selected_unit_valid_fire_positions(shooter)
	var status = game_main_script.board_manager.evaluate_fire_coordinates(shooter, fire_positions).get(target)
	if status != BoardManager.GridStatus.ExistEnemyShootable and status != BoardManager.GridStatus.Shootable:
		return false
	# 連続射撃で残っている0CP射撃なら、行動（CP）を消費しない
	var free_fire: bool = has_free_fire(shooter)
	var fire_cost: int = 0 if free_fire else 1
	if fire_cost > 0 and not game_main_script.has_unit_controll_point(shooter.team):
		return false
	if not action_queue.add_fire(shooter, target, fire_cost, free_fire):
		return false
	if not free_fire:
		game_main_script.consume_unit_controll_point(shooter.team)
	return true

## 空きマスが移動先にも射撃先にもなるとき、選択肢を出して移動か射撃かを選ばせる
func _choose_move_or_fire(grid_pos: Vector2i) -> void:
	if _choice_pending:
		return
	_choice_pending = true
	var chooser: Node3D = selected_unit
	var choice: int = await _ask_move_or_fire(_cell_screen_position(grid_pos))
	_choice_pending = false
	# 選択肢を出している間に選択が変わっていたら何もしない
	if not is_instance_valid(chooser) or chooser != selected_unit:
		return
	if choice == 0:
		_register_move(grid_pos)
	else:
		_register_fire(grid_pos)

## 連続射撃の効果で、この砲兵の射撃が0CPか
func has_free_fire(shooter: Node3D) -> bool:
	return shooter.type == "Artillery" and free_fire_artillery.get(shooter.team, false)

## 全軍前進の効果で、この駒の移動が0CPか
func has_free_move(mover: Node3D) -> bool:
	return free_move_types.get(mover.team, []).has(mover.type)

## 移動の後: 追撃の前進と、移動後の無消費回転を、行動する陣営に確認しながら行う
func _after_move(mover: Node3D) -> void:
	# 追撃: 撃破した騎兵を1マス前進させるか（前進先が空いているときだけ確認する）
	if is_pursuit_pending() and pursuit_unit == mover:
		var pursuer: Node3D = pursuit_unit
		var cell: Vector2i = pursuit_cell
		pursuit_unit = null
		var board = game_main_script.board_manager
		if is_instance_valid(pursuer) and not pursuer.is_queued_for_deletion() and board.is_in_board(cell) and board.is_empty(cell):
			var choice: int = await _ask_choice("追撃: 騎兵を1マス前進させますか？", ["前進する", "前進しない"])
			if choice == 0 and is_instance_valid(pursuer) and board.is_empty(cell):
				board.move_unit(pursuer, cell)
	_clear_pursuit()

	# 移動後の無消費回転: 回転する/しないを選ぶ。回数が有限ならその回数まで、無制限（-1）なら「回転しない」を選ぶまで
	# 左回転か右回転を選ぶと、その1回で選択は終わる。「回転しない」なら何もしない
	if not is_instance_valid(mover) or mover.is_queued_for_deletion():
		return
	var free_count: int = free_rotation_after_move.get(mover.team, {}).get(mover.type, 0)
	if free_count == 0 and get_unit_data(mover).get("free_rotations_after_move", 0) == 0:
		return
	var choice_rotate: int = await _ask_choice("移動後の回転（CPは消費しません）", ["左回転", "右回転", "回転しない"])
	if choice_rotate == 2 or not is_instance_valid(mover) or mover.is_queued_for_deletion():
		return
	_execute_rotate(mover, 1 if choice_rotate == 0 else -1)

signal _choice_made(index: int)
var _choice_pending: bool = false # 入力中の選択肢（移動か射撃か）を待っている間は、盤面の操作を受け付けない
var _choice_panel: PanelContainer
var _choice_label: Label
var _choice_box: VBoxContainer

## 行動する陣営に選択肢を出し、選ばれた番号を返す（解決はこの間待つ）
func _ask_choice(title: String, options: Array) -> int:
	# 解決中は行動する陣営、入力中はターンプレイヤーの陣営を表示する
	var team: String = game_main_script.acting_player if game_main_script.acting_player != "" else get_turn_player()
	# オンラインで相手の陣営の選択は、相手側の画面で選ばれるのを待つ
	if NetworkSession.is_online and not NetworkSession.is_local_team(team):
		return await NetworkSession.wait_remote_choice()
	if _choice_panel == null:
		_build_choice_ui()
	var who: String = "プレイヤー" + team.trim_prefix("player")
	_choice_label.text = who + "　" + title
	for child in _choice_box.get_children():
		_choice_box.remove_child(child)
		child.queue_free()
	for i in range(options.size()):
		var button := Button.new()
		button.text = options[i]
		button.custom_minimum_size = Vector2(240, 40)
		button.pressed.connect(_on_choice_pressed.bind(i))
		_choice_box.add_child(button)
	_choice_panel.show()
	var index: int = await _choice_made
	_choice_panel.hide()
	# 相手の陣営の画面にも、選んだ番号を届ける
	NetworkSession.send_choice(index)
	return index

## 移動と射撃の選択ボタンを、マスの画面上の座標に対して配置する（移動は左上、射撃は右上）
const MOVE_FIRE_MARGIN := 8.0
var _mf_move_button: Button
var _mf_fire_button: Button
signal _mf_chosen(index: int)

func _ask_move_or_fire(anchor_pos: Vector2) -> int:
	if _mf_move_button == null:
		_build_move_or_fire_ui()
	var screen: Vector2 = get_viewport().get_visible_rect().size
	var anchor: Vector2 = anchor_pos if anchor_pos.x >= 0.0 else screen * 0.5
	var move_size: Vector2 = _mf_move_button.get_combined_minimum_size()
	var fire_size: Vector2 = _mf_fire_button.get_combined_minimum_size()
	_mf_move_button.position = anchor + Vector2(-move_size.x - MOVE_FIRE_MARGIN, -move_size.y - MOVE_FIRE_MARGIN)
	_mf_fire_button.position = anchor + Vector2(MOVE_FIRE_MARGIN, -fire_size.y - MOVE_FIRE_MARGIN)
	_mf_move_button.show()
	_mf_fire_button.show()
	var index: int = await _mf_chosen
	_mf_move_button.hide()
	_mf_fire_button.hide()
	return index

func _build_move_or_fire_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_mf_move_button = Button.new()
	_mf_move_button.text = "移動"
	_mf_move_button.custom_minimum_size = Vector2(96, 40)
	_mf_move_button.pressed.connect(_on_mf_pressed.bind(0))
	layer.add_child(_mf_move_button)
	_mf_fire_button = Button.new()
	_mf_fire_button.text = "射撃"
	_mf_fire_button.custom_minimum_size = Vector2(96, 40)
	_mf_fire_button.pressed.connect(_on_mf_pressed.bind(1))
	layer.add_child(_mf_fire_button)
	_mf_move_button.hide()
	_mf_fire_button.hide()

func _on_mf_pressed(index: int) -> void:
	_mf_chosen.emit(index)

## マスの画面上の座標（画面の裏側なら (-1, -1)）
func _cell_screen_position(grid_pos: Vector2i) -> Vector2:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector2(-1.0, -1.0)
	var world: Vector3 = get_world_position_of(grid_pos)
	if cam.is_position_behind(world):
		return Vector2(-1.0, -1.0)
	return cam.unproject_position(world)

func _on_choice_pressed(index: int) -> void:
	_choice_made.emit(index)

func _build_choice_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_choice_panel = PanelContainer.new()
	_choice_panel.set_anchors_preset(Control.PRESET_CENTER)
	_choice_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_choice_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	layer.add_child(_choice_panel)
	var vbox := VBoxContainer.new()
	_choice_panel.add_child(vbox)
	_choice_label = Label.new()
	_choice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_choice_label)
	_choice_box = VBoxContainer.new()
	vbox.add_child(_choice_box)
	_choice_panel.hide()
