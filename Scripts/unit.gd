extends Node3D
class_name Unit

# --------------------------------------------------
# プロパティ宣言
# --------------------------------------------------
# spawn_unit_from_data から代入される変数
@export_enum("player1", "player2")
var team: String = ""       # 例: "player1", "player2"
@export_enum("Infantry", "Cavalry", "Artillery")
var type: String = ""       # 例: "Infantry", "Cavalry", "Artillery"

@export var U1: Node3D
@export var U2: Node3D

# 盤面管理用
var grid_pos: Vector2i = Vector2i.ZERO

# ユニットモデルをチームカラーに変更
func set_team(new_team: String) -> void:
	team = new_team
	if new_team == "player1":
		U1.show()
		U2.hide()
	elif team == "player2":
		U1.hide()
		U2.show()
