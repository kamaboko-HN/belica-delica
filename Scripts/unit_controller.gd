extends Node3D

@export var camera: Camera3D
@export var grid_map: GridMap
@export var board_manager: BoardManager
var selected_unit: Node3D
@export_file("*.json") var unit_moves_json: String

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	pass # Replace with function body.


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass

## コマの現在のグリッド位置と向き(Y軸回転角度)から、移動可能なマスのリストを返す
func get_valid_move_positions(current_pos: Vector2i, rotation_deg: float, move_vectors: Array) -> Array[Vector2i]:
	var valid_positions: Array[Vector2i] = []
	
	for move_dict in move_vectors:
		var local_move = Vector2i(move_dict["x"], move_dict["z"])
		
		# コマの向き(Y軸回転)に合わせてベクトルを回転させる
		var rotated_move = rotate_grid_vector(local_move, rotation_deg)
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
