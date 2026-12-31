class_name BoardManager
extends Node

# ボードの初期配置関連
@export_group("References")
@export var grid_map: GridMap                           # シーン上の GridMap
@export var units_parent: Node3D                        # 生成したコマをまとめる親ノード (例: $Units)

@export_group("Stage Data")
# ★ インスペクターで JSON ファイル (.json) をドラッグ＆ドロップで指定
@export_file("*.json") var initial_board_json: String

@export_group("Unit Scenes")
# ★ ユニットの種類名 (文字列) と シーンファイル (.tscn) の紐付け
@export var unit_infantry: PackedScene
@export var unit_cavalry: PackedScene
@export var unit_artillery: PackedScene

var unit_scenes: Dictionary = {}

# 11x9 などの盤面データを管理（null なら空きマス、Unitノードが入っていればコマが存在）
var grid_data: Dictionary = {} # キー: Vector2i(x, z), 値: Unitノード
var board_size: Vector2i = Vector2i.ZERO

var highlighted_grids: Array[Vector2i]

enum GridStatus {
	Movable,
	ExistEnemyPushable,
	ExistEnemyNotPushable,
	ExistEnemyShootable,
	ExistEnemyPushableShootable,
	ExistEnemyDestroyable,
	ExistEnemyDestroyableShootable,
	ExistAlly,
	ExistAllyShootable,
	Shootable,
	MovableShootable
}

func _ready() -> void:
	unit_scenes = {
		"Infantry": unit_infantry,   # ※パスは実際のファイル位置に合わせてください
		"Cavalry": unit_cavalry,
		"Artillery": unit_artillery
	}
	# 射撃の実行は UnitController から通知される
	if is_instance_valid(units_parent) and units_parent.has_signal("fire_unit"):
		units_parent.fire_unit.connect(_on_units_fire_unit)
		# 追撃の機会を盤面の通知として UnitController に渡す（UnitController の _ready では盤面を参照できないため、こちらで接続）
		pursuit_offered.connect(units_parent._on_pursuit_offered)

	# ゲーム開始時にJSONから初期配置を実行
	if initial_board_json != "":
		setup_board_from_json(initial_board_json)
	else:
		push_warning("initial_board_json が指定されていません。")
		

###################################
## 初期セット関数					 ##
###################################

## Jsonから初期配置をロード
func setup_board_from_json(file_path: String) -> void:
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

	# 3. ボードサイズ情報の取得 (11x9)
	if data.has("board_size"):
		board_size = Vector2i(data["board_size"]["width"], data["board_size"]["height"])
		# 床（GridMap）も同じサイズで作り直す
		if grid_map and grid_map.has_method("generate_grid"):
			grid_map.call("generate_grid", board_size.x, board_size.y)

	# 4. コマの配置処理
	if data.has("units"):
		for unit_data in data["units"]:
			spawn_unit_from_data(unit_data)
			
	# 初期配置のマスを草原に塗る
	var canvas := _get_canvas()
	if canvas != null:
		var start_cells: Array[Vector2i] = []
		start_cells.assign(grid_data.keys())
		canvas.paint_meadow(start_cells)

	print(grid_data)

## 盤面の絵を描くキャンバス（無ければ null。絵は見た目だけなので、無くても対局はできる）
func _get_canvas() -> CanvasBoard:
	if grid_map == null or not is_instance_valid(grid_map.canvas_board):
		return null
	return grid_map.canvas_board

## JSON内の1コマ分の辞書データからインスタンス化して配置
func spawn_unit_from_data(unit_data: Dictionary) -> void:
	var type_name: String = unit_data["type"]
	var team_name: String = unit_data["team"]
	var grid_pos = Vector2i(unit_data["grid_pos"]["x"], unit_data["grid_pos"]["z"])
	var rot_y: float = unit_data.get("rotation_y", 0.0)

	# 作成した spawn_unit を呼び出すだけ！[cite: 3]
	spawn_unit(type_name, grid_pos, team_name, rot_y)

###################################
## 新規ユニットの登録関数			 ##
###################################

## コマを特定のマスの中心に設置し、辞書データに登録、シグナルを接続する関数
func register_unit_at(unit: Node, grid_pos: Vector2i) -> void:
	# コマ側に grid_pos 変数があれば保持させる
	if "grid_pos" in unit:
		unit.grid_pos = grid_pos

	# 辞書に登録
	set_unit_at(grid_pos, unit)
	
	# シグナル接続(重複検証)
	if is_instance_valid(units_parent):
		unit.clicked.connect(units_parent._on_unit_clicked)

	# 3Dワールド座標（マスの中心）に移動させる
	unit.global_position = get_world_position_for_unit(grid_pos)

##############################################
## ユニットの グリッド座標 <-> 空間座標 座標変換	##
##############################################

## グリッド座標 (x, z) から、コマを配置すべき 3D 空間のワールド座標を取得
func get_world_position_for_unit(grid_pos: Vector2i) -> Vector3:
	if grid_map == null:
		push_error("GridMapが指定されていません！")
		return Vector3.ZERO
	
	var cell_3d = Vector3i(grid_pos.x, 0, grid_pos.y) # 高さ(Y)は0とする
	var local_pos = grid_map.map_to_local(cell_3d)    # マスの中心座標を取得
	var world_pos = grid_map.to_global(local_pos)
	world_pos.y = grid_map.cell_size.y * 1
	
	return world_pos          # ワールド座標に変換

## 3D空間の交点座標から、グリッド座標 (x, z) を取得
func get_grid_pos_from_world(world_pos: Vector3) -> Vector2i:
	if grid_map == null:
		push_error("GridMapが指定されていません！")
		return Vector2i.ZERO
		
	var local_pos = grid_map.to_local(world_pos)
	var cell_3d = grid_map.local_to_map(local_pos)
	return Vector2i(cell_3d.x, cell_3d.z)

###################################
## ユニット管理関数				 ##
###################################

## マスにユニットをセット
func set_unit_at(grid_pos: Vector2i, unit: Node) -> void:
	grid_data[grid_pos] = unit

## マスのユニットを取得
func get_unit_at(grid_pos: Vector2i) -> Node:
	return grid_data.get(grid_pos, null)

## ユニットが盤面上で移動したことを通知（押し出しによる移動も含む）
signal unit_moved(unit: Node)
## 追撃の機会を通知（撃破した騎兵と、前進できる空きマス）
signal pursuit_offered(unit: Node, cell: Vector2i)

## ユニットを移動させる処理 ===============================================================================
func move_unit(unit: Node3D, target_grid_pos: Vector2i) -> void:
	# 1. 裏側データの更新
	set_unit_at(unit.grid_pos, null) # 元のマスを空に
	unit.grid_pos = target_grid_pos
	set_unit_at(target_grid_pos, unit) # 移動先にセット
	unit_moved.emit(unit)
	
	# 2. 見た目（3D位置）の移動（Tweenアニメーション）
	var target_world_pos = get_world_position_for_unit(target_grid_pos)
	
	# 高さ（Y軸）をコマの高さに合わせて固定
	target_world_pos.y = unit.global_position.y
	
	var tween = create_tween()
	# 0.3秒かけて指定座標へなめらかに移動
	tween.tween_property(unit, "global_position", target_world_pos, 0.3).set_trans(Tween.TRANS_SINE)

	# 駒の動きに合わせて、草原と移動の跡を描く
	var canvas := _get_canvas()
	if canvas != null:
		canvas.begin_trail(unit, unit.type)
		tween.finished.connect(func():
			if is_instance_valid(unit) and is_instance_valid(canvas):
				canvas.finish_trail(unit))
	
## 指定した条件でユニットを生成・配置する関数
func spawn_unit(type_name: String, grid_pos: Vector2i, team_name: String = "", rot_y: float = 0.0) -> Node:
	# 1. シーン（プレハブ）の存在確認
	if not unit_scenes.has(type_name) or unit_scenes[type_name] == null:
		push_error("未登録のユニットタイプです: " + type_name)
		return null

	# 2. インスタンス化と親ノードへの追加
	var unit_scene: PackedScene = unit_scenes[type_name]
	var unit_instance = unit_scene.instantiate()
	var parent_node = units_parent if units_parent != null else self
	parent_node.add_child(unit_instance)

	# 3. 向き（回転）と各種プロパティの設定
	unit_instance.rotation_degrees.y = rot_y
	if "team" in unit_instance and team_name != "":
		unit_instance.set_team(team_name)
	if "type" in unit_instance:
		unit_instance.type = type_name

	# 4. 盤面データへの登録・シグナル接続・3D位置の更新[cite: 3, 6]
	register_unit_at(unit_instance, grid_pos)
	
	return unit_instance

## ユニットの Y軸回転角度からグリッド上の「前方向ベクトル」を取得するヘルパー関数
func get_unit_forward_vector(unit: Node) -> Vector2i:
	var norm_angle = posmod(int(round(unit.rotation_degrees.y)), 360)
	match norm_angle:
		# unit_controller.rotate_grid_vector() で前方 (0, 1) を回転させた結果と一致させる
		0:
			return Vector2i(0, -1)  # 前 (-Z方向)
		90:
			return Vector2i(-1, 0)  # 右 (-X方向)[cite: 2]
		180:
			return Vector2i(0, 1)   # 後ろ (+Z方向)
		270:
			return Vector2i(1, 0)   # 左 (+X方向)[cite: 2]
		_:
			return Vector2i(0, 1)

## AのユニットとBのユニットが互いに「正面で向かい合っているか」を判定する関数
func is_facing_each_other(unit_a: Node, unit_b: Node) -> bool:
	if not is_instance_valid(unit_a) or not is_instance_valid(unit_b):
		return false
	
	var forward_a = get_unit_forward_vector(unit_a)
	var forward_b = get_unit_forward_vector(unit_b)
	
	# お互いの前方向ベクトルが真逆（ベクトルを足すと Vector2i.ZERO）であれば向かい合っている
	return (forward_a + forward_b) == Vector2i.ZERO

## 指定したユニットの背面のマスに別のユニットが存在するかどうかを検証する関数
func has_unit_behind(unit: Node) -> bool:
	if not is_instance_valid(unit):
		return false
		
	var forward = get_unit_forward_vector(unit)
	var back_pos = unit.grid_pos - forward # 背面のマス座標
	
	# 背面のマスが空でない（ユニットが存在する）かチェック
	return not is_empty(back_pos)

## 指定したチームの盤面上に残っているユニット数を数える関数
func count_units(team: String) -> int:
	var count = 0
	for unit in grid_data.values():
		if is_instance_valid(unit) and unit.team == team:
			count += 1
	return count

## 指定したマスが空いている（ユニットが存在しない）か判定する関数
func is_empty(grid_pos: Vector2i) -> bool:
	return not grid_data.has(grid_pos) or grid_data[grid_pos] == null

## 移動元から移動先までの直線経路上（両端を除く）にユニットが居るか判定する関数
## (0, 2) や (2, 2) のように同じ方向へ複数マス進むベクトルが対象。(1, 2) のような桂馬型は飛び越えとして扱う
func is_path_blocked(from_pos: Vector2i, to_pos: Vector2i) -> bool:
	var diff = to_pos - from_pos
	var steps = _gcd(absi(diff.x), absi(diff.y))
	if steps <= 1:
		return false

	var step = diff / steps # 1マス分の進行方向
	for i in range(1, steps):
		if not is_empty(from_pos + step * i):
			return true
	return false

## 最大公約数
func _gcd(a: int, b: int) -> int:
	while b != 0:
		var t = b
		b = a % b
		a = t
	return a

## 指定したマスが盤面内か判定する関数
func is_in_board(grid_pos: Vector2i) -> bool:
	return grid_pos.x >= 0 and grid_pos.x < board_size.x and grid_pos.y >= 0 and grid_pos.y < board_size.y

## ユニットを背面のマスへ押し出す関数（盤外へ押し出された場合は撃破）
func push_unit(unit: Node3D) -> void:
	var push_pos = unit.grid_pos - get_unit_forward_vector(unit)
	if is_in_board(push_pos):
		move_unit(unit, push_pos)
	else:
		destroy_unit(unit)

## ユニットが盤面から除去されたことを通知
signal unit_removed(unit: Node)

## ユニットを盤面から除去する関数
func destroy_unit(unit: Node3D) -> void:
	set_unit_at(unit.grid_pos, null)
	unit.queue_free()
	unit_removed.emit(unit)

###################################
## グリッドマップのハイライト		 ##
###################################

## ステータスに応じたメッシュIDを分岐して配置する応用パターン
func display_move_highlights_by_status(grid_status_dict: Dictionary, height: int = 0) -> void:
	if grid_map == null:
		return

	for grid_pos in grid_status_dict.keys():
		var status: GridStatus = grid_status_dict[grid_pos]
		var cell_3d = Vector3i(grid_pos.x, height, grid_pos.y)
		
		var item_id: int = 1 # デフォルト (メッシュライブラリ 01)
		
		# 移動できないマス（味方のマス・押し出し不可の敵）は、移動可能マスとして表示しない
		if status == GridStatus.ExistAlly or status == GridStatus.ExistEnemyNotPushable:
			continue

		match status:
			GridStatus.Movable:
				item_id = 1 # 空きマス用のメッシュ ID
			GridStatus.Shootable:
				item_id = 2
			GridStatus.ExistEnemyPushable:
				item_id = 1 # 押し出し可能な敵用メッシュ ID
			GridStatus.ExistEnemyNotPushable:
				item_id = 0 # 押し出し不可の敵用メッシュ ID
			GridStatus.ExistEnemyDestroyable:
				item_id = 1 # 撃破可能な敵用メッシュ ID
			GridStatus.ExistEnemyShootable:
				item_id = 2
			GridStatus.ExistAlly:
				item_id = 0 # 味方マス用メッシュ ID
			GridStatus.ExistAllyShootable:
				item_id = 2
			GridStatus.MovableShootable:
				item_id = 3
				
		grid_map.change_box(cell_3d, item_id)

## ハイライトをすべて消去
func clear_move_highlights(status_dict: Dictionary, height: int = 0) -> void:
	for grid_pos in status_dict.keys():
		var cell_3d = Vector3i(grid_pos.x, height, grid_pos.y)
		# INVALID_CELL_ITEM (-1) をセットすると指定マスのメッシュが消去されます[cite: 4]
		grid_map.change_box(cell_3d, 0)
		
func _on_units_clear_highlights(highlights_dict: Dictionary) -> void:
	clear_move_highlights(highlights_dict)

###################################
## コマが選択された時の処理          ##
###################################

## 選択されたユニットと移動可能座標リストを受け取り、マスごとの状態を判定した辞書を返す
func evaluate_move_positions(selected_unit: Node, valid_move_positions: Array[Vector2i], attack_with_move: bool) -> Dictionary:
	var move_status_dict: Dictionary = {} # キー: Vector2i (座標), 値: String (状態)
	
	if not is_instance_valid(selected_unit):
		return move_status_dict
		
	for target_pos in valid_move_positions:
		# 0. 手前のマスに他のユニットが居る場合は、そこから先へは移動できない（判定対象から除外）
		if is_path_blocked(selected_unit.grid_pos, target_pos):
			continue
		# 盤外へは移動できない（無限直進などで盤面の端を超える移動先を除外）
		if not is_in_board(target_pos):
			continue

		# 1. そのマスが空（ユニットがいない）場合
		if is_empty(target_pos):
			move_status_dict[target_pos] = GridStatus.Movable
			continue
			
		var target_unit = get_unit_at(target_pos)
		
		# 2. そのマスに味方ユニットが存在する場合
		if target_unit.team == selected_unit.team:
			move_status_dict[target_pos] = GridStatus.ExistAlly
			continue
			
		# 3. そのマスに敵ユニットが存在する場合
		if target_unit.team != selected_unit.team:
			move_status_dict[target_pos] = evaluate_enemy_contact(selected_unit, target_unit, attack_with_move)

	return move_status_dict

## 敵ユニットのマスへ移動攻撃した時の結果（押し出し / 撃破 / 移動不可）を判定する関数
func evaluate_enemy_contact(selected_unit: Node, target_unit: Node, attack_with_move: bool) -> GridStatus:
	# 移動攻撃不可の兵科（砲兵）は敵の居るマスへ移動できない
	if not attack_with_move:
		return GridStatus.ExistEnemyNotPushable

	# 攻撃を受ける面が、敵ユニット設定の撃破可能な面 (destroyable_side) に含まれていれば撃破
	var hit_side = get_hit_side(target_unit, selected_unit.grid_pos)
	var destroyable_sides: Array = units_parent.get_unit_data(target_unit).get("destroyable_side", []).duplicate()
	# 近接射撃: 自軍の砲兵は、正面からの歩兵・騎兵に撃破されない
	if selected_unit.type in ["Infantry", "Cavalry"] and target_unit.type == "Artillery" and units_parent.get_unit_data(target_unit).get("immune_frontal_infantry", false):
		destroyable_sides.erase("front")
	# 鉄騎兵の正面突破: 自軍の騎兵は、敵の騎兵を正面からでも撃破できる
	if selected_unit.type == "Cavalry" and target_unit.type == "Cavalry" and units_parent.get_unit_data(selected_unit).get("destroy_front_cavalry", false):
		destroyable_sides.append("front")
	if hit_side in destroyable_sides:
		return GridStatus.ExistEnemyDestroyable

	# 正面から攻撃した場合は押し出し。背面に別のユニットが存在すれば押し出し不可 (縦隊防御)[cite: 5]
	# 左右に歩兵がいる歩兵は押し出し不可 (戦列の整頓)
	if hit_side != "front" or has_unit_behind(target_unit) or _is_guarded_by_side_infantry(target_unit):
		return GridStatus.ExistEnemyNotPushable
	return GridStatus.ExistEnemyPushable

## 戦列の整頓: 左右どちらかに同じ陣営の歩兵がいる歩兵は押し出されない
func _is_guarded_by_side_infantry(unit: Node) -> bool:
	if unit.type != "Infantry" or not units_parent.get_unit_data(unit).get("no_push_with_infantry_neighbor", false):
		return false
	var forward = get_unit_forward_vector(unit)
	var right = Vector2i(-forward.y, forward.x)
	for side in [right, -right]:
		var neighbor = get_unit_at(unit.grid_pos + side)
		if is_instance_valid(neighbor) and neighbor.team == unit.team and neighbor.type == "Infantry":
			return true
	return false

## 攻撃元のマスから見て、ユニットのどの面に攻撃が当たるかを返す関数 ("front", "behind", "right", "left")
## 斜めからの攻撃は前後を優先する
func get_hit_side(unit: Node, attacker_pos: Vector2i) -> String:
	var diff = attacker_pos - unit.grid_pos
	var forward = get_unit_forward_vector(unit)
	var right = Vector2i(-forward.y, forward.x) # 前方向を時計回りに90度回したもの

	var forward_amount = diff.x * forward.x + diff.y * forward.y
	var right_amount = diff.x * right.x + diff.y * right.y

	if absi(forward_amount) >= absi(right_amount):
		return "front" if forward_amount > 0 else "behind"
	return "right" if right_amount > 0 else "left"

func evaluate_fire_coordinates(selected_unit: Node, valid_fire_positions: Array[Vector2i]) -> Dictionary:
	var shoot_status_dict: Dictionary = {}
	
	if valid_fire_positions == []:
		return shoot_status_dict
			
	if not is_instance_valid(selected_unit):
		return shoot_status_dict
		
	for line in trace_fire_lines(selected_unit, valid_fire_positions):
		# 弾が通過するマス（空きマス、曲射で飛び越える味方）
		for pos in line.path:
			shoot_status_dict[pos] = GridStatus.Shootable if is_empty(pos) else GridStatus.ExistAllyShootable

		# 弾が当たるマス（味方でも誤射で撃破される）
		if line.hit != null:
			var hit_unit = get_unit_at(line.hit)
			shoot_status_dict[line.hit] = GridStatus.ExistAllyShootable if hit_unit.team == selected_unit.team else GridStatus.ExistEnemyShootable

		# 弾は当たるが撃破できない敵（騎兵の機動回避など）。それより奥にも届かない
		if line.blocked != null:
			shoot_status_dict[line.blocked] = GridStatus.ExistEnemyNotPushable

	return shoot_status_dict

## 射線ごとの弾道を計算する
## 戻り値: 射線ごとの {"path": 弾が通過するマス, "hit": 撃破されるユニットのマス or null, "blocked": 弾を無効化したユニットのマス or null}
## 射線は射撃座標を射撃元からの方向でまとめたもの。各射線で最も手前のユニットに弾が当たる
func trace_fire_lines(shooter: Node, fire_positions: Array[Vector2i]) -> Array[Dictionary]:
	var shooter_data: Dictionary = units_parent.get_unit_data(shooter)
	var through_allies: bool = shooter_data.get("fire_through_allies", false)

	# 方向ごとに射撃座標をまとめ、近い順に並べる
	var lines: Dictionary = {} # キー: 方向, 値: [{pos, distance}, ...]
	for pos in fire_positions:
		var diff = pos - shooter.grid_pos
		var distance = _gcd(absi(diff.x), absi(diff.y))
		if distance == 0:
			continue
		var direction = diff / distance
		if not lines.has(direction):
			lines[direction] = []
		lines[direction].append({"pos": pos, "distance": distance})

	var results: Array[Dictionary] = []
	for direction in lines:
		var cells: Array = lines[direction]
		cells.sort_custom(func(a, b): return a.distance < b.distance)

		var result = {"path": [], "hit": null, "blocked": null}
		for cell in cells:
			if not is_in_board(cell.pos):
				break
			if is_empty(cell.pos):
				result.path.append(cell.pos)
				continue

			var unit = get_unit_at(cell.pos)
			# 曲射: 味方は撃破せずに飛び越える
			if unit.team == shooter.team and through_allies:
				result.path.append(cell.pos)
				continue
			# 機動回避: 一定以上離れた場所からの射撃を受け付けない / 二重隊列: 後ろに歩兵が居る歩兵は正面からの砲撃を受け付けない
			if unit.team != shooter.team and (is_fire_immune(unit, cell.distance) or _is_frontal_fire_blocked(unit, shooter)):
				result.blocked = cell.pos
				break
			result.hit = cell.pos
			break
		results.append(result)
	return results

## 二重隊列: 後ろに同じ陣営の歩兵が居る歩兵は、正面からの砲撃を受け付けない
func _is_frontal_fire_blocked(unit: Node, shooter: Node) -> bool:
	if unit.type != "Infantry" or not units_parent.get_unit_data(unit).get("frontal_artillery_immune_with_rear", false):
		return false
	if get_hit_side(unit, shooter.grid_pos) != "front":
		return false
	var rear = get_unit_at(unit.grid_pos - get_unit_forward_vector(unit))
	return is_instance_valid(rear) and rear.team == unit.team and rear.type == "Infantry"

## 指定した距離からの射撃を受け付けないユニットか（fire_immune_min_distance 以上離れていれば無効）
func is_fire_immune(unit: Node, distance: int) -> bool:
	var min_distance = units_parent.get_unit_data(unit).get("fire_immune_min_distance", 0)
	return min_distance > 0 and distance >= min_distance

func merge_evaluate_result(move_status_dict: Dictionary, shoot_status_dict: Dictionary) -> Dictionary:
	var merged_status_dict: Dictionary = {}
	
	for target_grid in shoot_status_dict:
		if target_grid in move_status_dict:
			
			if move_status_dict[target_grid] == GridStatus.Movable:
				merged_status_dict[target_grid] = GridStatus.MovableShootable
				
			elif move_status_dict[target_grid] == GridStatus.ExistAlly:
				merged_status_dict[target_grid] = GridStatus.ExistAllyShootable
				
			elif move_status_dict[target_grid] == GridStatus.ExistEnemyPushable:
				merged_status_dict[target_grid] = GridStatus.ExistEnemyPushableShootable
			elif move_status_dict[target_grid] == GridStatus.ExistEnemyDestroyable:
				merged_status_dict[target_grid] = GridStatus.ExistEnemyDestroyableShootable
			elif move_status_dict[target_grid] == GridStatus.ExistEnemyNotPushable:
				merged_status_dict[target_grid] = GridStatus.ExistEnemyShootable
		
		else:
			merged_status_dict[target_grid] = shoot_status_dict[target_grid]

	# 射程外の移動先もハイライトに含める
	for target_grid in move_status_dict:
		if not target_grid in merged_status_dict:
			merged_status_dict[target_grid] = move_status_dict[target_grid]

	return merged_status_dict

signal highlighted(move_status_dict: Dictionary, shoot_status_dict: Dictionary, merged_status_dict: Dictionary)

func _on_units_unit_selected(selected_unit: Node, valid_move_positions: Array[Vector2i], valid_fire_positions: Array[Vector2i], attack_with_move: bool = true) -> void:
	var move_status_dict = evaluate_move_positions(selected_unit, valid_move_positions, attack_with_move)
	if valid_fire_positions != []:
		var shoot_status_dict = evaluate_fire_coordinates(selected_unit, valid_fire_positions)
		var merged_status_dict = merge_evaluate_result(move_status_dict, shoot_status_dict)
		display_move_highlights_by_status(merged_status_dict)
		highlighted.emit(move_status_dict, shoot_status_dict, merged_status_dict)
	else:
		display_move_highlights_by_status(move_status_dict)
		highlighted.emit(move_status_dict, {}, {})
	
###############################
## ユニットの移動				 ##
###############################

func _on_units_move_unit(selected_unit: Node3D, target_pos: Vector2i) -> void:
	var from_pos: Vector2i = selected_unit.grid_pos
	var forward: Vector2i = get_unit_forward_vector(selected_unit)
	var mover_data: Dictionary = units_parent.get_unit_data(selected_unit)
	var target_was_empty: bool = is_empty(target_pos)
	var destroyed: bool = false

	# 移動先に敵ユニットが居る場合は、先に撃破または押し出してマスを空ける
	# (move_unit シグナルは移動攻撃可能な場合のみ届くため attack_with_move は true)
	if not target_was_empty:
		var target_unit = get_unit_at(target_pos)
		match evaluate_enemy_contact(selected_unit, target_unit, true):
			GridStatus.ExistEnemyDestroyable:
				destroy_unit(target_unit)
				destroyed = true
			GridStatus.ExistEnemyPushable:
				push_unit(target_unit)
	move_unit(selected_unit, target_pos)

	# 縦隊進軍: 前進する歩兵の後ろに同じ向きの歩兵がいれば、その歩兵も同時に1マス前進する
	if mover_data.get("column_march", false) and selected_unit.type == "Infantry" and target_was_empty and target_pos == from_pos + forward:
		var rear = get_unit_at(from_pos - forward)
		if is_instance_valid(rear) and rear.team == selected_unit.team and rear.type == "Infantry" and get_unit_forward_vector(rear) == forward:
			move_unit(rear, from_pos)

	# 追撃: 騎兵が撃破した直後、そのコマは1マス前進できる（任意。前進するかは選択側で決める）
	if destroyed and mover_data.get("pursuit", false):
		var ahead: Vector2i = target_pos + forward
		if is_in_board(ahead) and is_empty(ahead):
			pursuit_offered.emit(selected_unit, ahead)

###############################
## 射撃						 ##
###############################

## 射撃: 弾が当たったユニットを向きを問わず撃破する
## 通常は target_pos の1体のみ。fire_mode が "volley"（ぶどう弾）なら全射線を同時に撃つ
## linked_fire（大砲兵隊）なら、左右に隣接する味方砲兵も同時に射撃する
func _on_units_fire_unit(shooter: Node3D, target_pos: Vector2i) -> void:
	var targets: Array[Vector2i] = []
	var shooter_data: Dictionary = units_parent.get_unit_data(shooter)

	for line in trace_fire_lines(shooter, units_parent.get_selected_unit_valid_fire_positions(shooter)):
		if line.hit == null:
			continue
		if shooter_data.get("fire_mode", "line") == "volley" or line.hit == target_pos:
			targets.append(line.hit)

	if shooter_data.get("linked_fire", false):
		for pos in _get_linked_fire_targets(shooter):
			if not pos in targets:
				targets.append(pos)

	# 着弾した場所に跡を描く。何にも当たらない射撃は、狙ったマスに落ちる
	var canvas := _get_canvas()
	if canvas != null:
		for pos in targets if not targets.is_empty() else [target_pos]:
			canvas.paint_impact(pos, shooter.grid_pos)

	for pos in targets:
		var unit = get_unit_at(pos)
		if is_instance_valid(unit):
			destroy_unit(unit)

## 連続砲火: 射撃した砲兵の左右に隣接する味方砲兵の射撃先
## 「射撃してよい」効果のため、敵に当たる射線のみ撃つ（味方を誤射する射線は撃たない）
func _get_linked_fire_targets(shooter: Node3D) -> Array[Vector2i]:
	var targets: Array[Vector2i] = []
	var forward = get_unit_forward_vector(shooter)
	var right = Vector2i(-forward.y, forward.x)

	for side in [right, -right]:
		var neighbor = get_unit_at(shooter.grid_pos + side)
		if not is_instance_valid(neighbor) or neighbor.team != shooter.team or neighbor.type != shooter.type:
			continue
		for line in trace_fire_lines(neighbor, units_parent.get_selected_unit_valid_fire_positions(neighbor)):
			if line.hit != null and get_unit_at(line.hit).team != shooter.team:
				targets.append(line.hit)
	return targets
