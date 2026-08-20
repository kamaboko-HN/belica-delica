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

func _ready() -> void:
	unit_scenes = {
		"Infantry": unit_infantry,   # ※パスは実際のファイル位置に合わせてください
		"Cavalry": unit_cavalry,
		"Artillery": unit_artillery
	}
	# ゲーム開始時にJSONから初期配置を実行
	if initial_board_json != "":
		setup_board_from_json(initial_board_json)
	else:
		push_warning("initial_board_json が指定されていません。")
		
	

## Jsonから初期配置をロード ==========================================================================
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

	# 4. コマの配置処理
	if data.has("units"):
		for unit_data in data["units"]:
			spawn_unit_from_data(unit_data)
			
	print(grid_data)

## JSON内の1コマ分の辞書データからインスタンス化して配置
func spawn_unit_from_data(unit_data: Dictionary) -> void:
	var type_name: String = unit_data["type"]
	var team_name: String = unit_data["team"]
	var grid_pos = Vector2i(unit_data["grid_pos"]["x"], unit_data["grid_pos"]["z"])
	var rot_y: float = unit_data.get("rotation_y", 0.0)

	# 登録されているシーン（プレハブ）があるかチェック
	if not unit_scenes.has(type_name) or unit_scenes[type_name] == null:
		push_error("未登録のユニットタイプです: " + type_name)
		return

	# コマのインスタンス化
	var unit_scene: PackedScene = unit_scenes[type_name]
	var unit_instance = unit_scene.instantiate()

	# 生成先の親ノードを指定（指定がなければ自分自身）
	var parent_node = units_parent if units_parent != null else self
	parent_node.add_child(unit_instance)

	# 向き（Y軸回転）を適用
	unit_instance.rotation_degrees.y = rot_y

	# コマ側に team や type などのプロパティがあれば代入（任意）
	if "team" in unit_instance:
		unit_instance.set_team(team_name)
	if "type" in unit_instance:
		unit_instance.type = type_name

	# 盤面データへの登録と3D位置の更新
	register_unit_at(unit_instance, grid_pos)

## コマを特定のマスの中心に設置し、辞書データに登録、シグナルを接続する関数
func register_unit_at(unit: Node, grid_pos: Vector2i) -> void:
	# コマ側に grid_pos 変数があれば保持させる
	if "grid_pos" in unit:
		unit.grid_pos = grid_pos

	# 辞書に登録
	grid_data[grid_pos] = unit
	if is_instance_valid(units_parent):
		unit.unit_clicked.connect(units_parent._on_unit_clicked)

	# 3Dワールド座標（マスの中心）に移動させる
	unit.global_position = get_world_position_for_unit(grid_pos)

## コマ座標 <-> グリッド上座標 の変換関数 ==============================================================
# グリッド座標 (x, z) から、コマを配置すべき 3D 空間のワールド座標を取得
func get_world_position_for_unit(grid_pos: Vector2i) -> Vector3:
	if grid_map == null:
		push_error("GridMapが指定されていません！")
		return Vector3.ZERO
	
	var cell_3d = Vector3i(grid_pos.x, 0, grid_pos.y) # 高さ(Y)は0とする
	var local_pos = grid_map.map_to_local(cell_3d)    # マスの中心座標を取得
	var world_pos = grid_map.to_global(local_pos)
	world_pos.y = grid_map.cell_size.y * 1
	
	return world_pos          # ワールド座標に変換

# 3D空間の交点座標から、グリッド座標 (x, z) を取得
func get_grid_pos_from_world(world_pos: Vector3) -> Vector2i:
	if grid_map == null:
		push_error("GridMapが指定されていません！")
		return Vector2i.ZERO
		
	var local_pos = grid_map.to_local(world_pos)
	var cell_3d = grid_map.local_to_map(local_pos)
	return Vector2i(cell_3d.x, cell_3d.z)

## コマの座標関連の関数 ===============================================================================

# マスにコマをセット
func set_unit_at(grid_pos: Vector2i, unit: Node) -> void:
	grid_data[grid_pos] = unit

# マスのコマを取得
func get_unit_at(grid_pos: Vector2i) -> Node:
	return grid_data.get(grid_pos, null)

# マスが空いているか
func is_empty(grid_pos: Vector2i) -> bool:
	return not grid_data.has(grid_pos) or grid_data[grid_pos] == null
	
## コマを移動させる処理 ===============================================================================
func move_unit(unit: Node, target_grid_pos: Vector2i) -> void:
	# 1. 裏側データの更新
	set_unit_at(unit.grid_pos, null) # 元のマスを空に
	unit.grid_pos = target_grid_pos
	set_unit_at(target_grid_pos, unit) # 移動先にセット
	
	# 2. 見た目（3D位置）の移動（Tweenアニメーション）
	var target_world_pos = get_world_position_for_unit(target_grid_pos)
	
	# 高さ（Y軸）をコマの高さに合わせて固定
	target_world_pos.y = unit.global_position.y
	
	var tween = create_tween()
	# 0.3秒かけて指定座標へなめらかに移動
	tween.tween_property(unit, "global_position", target_world_pos, 0.3).set_trans(Tween.TRANS_SINE)
	
## 指定したグリッド座標 (x, z) にコマを配置する関数 =====================================================
func spawn_unit(unit_scene: PackedScene, grid_pos: Vector2i) -> Node:
	# 1. コマのインスタンス（実体）を生成
	var unit = unit_scene.instantiate()
	
	# 2. コマを入れる親ノード（例: $Units）に追加
	$Units.add_child(unit)
	
	# 3. コマのグリッド座標（データ）を更新
	unit.grid_pos = grid_pos
	
	# 4. マスの中心のワールド座標を取得してコマの位置をセット
	var world_pos = get_world_position_for_unit(grid_pos)
	unit.global_position = world_pos
	
	# 5. board_data（辞書データ）に登録
	grid_data[grid_pos] = unit
	
	return unit
