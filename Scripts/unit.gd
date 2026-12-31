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

func _ready() -> void:
	# 読み込んだモデルの見た目を、木の駒に置き換える（U1 が player1、U2 が player2）
	if is_instance_valid(U1):
		UnitModel.apply(U1, "player1", type)
	if is_instance_valid(U2):
		UnitModel.apply(U2, "player2", type)

## ユニットモデルをチームカラーに変更
func set_team(new_team: String) -> void:
	team = new_team
	
	# 【安全対策】インスペクターでU1/U2のアタッチを忘れていた場合のNullエラー防止
	if not is_instance_valid(U1) or not is_instance_valid(U2):
		push_warning("U1 または U2 ノードがインスペクターで割り当てられていません")
		return
	
	if new_team == "player1":
		U1.show()
		U2.hide()
	elif new_team == "player2":
		U1.hide()
		U2.show()

## 自身がクリックされたことを通知
signal clicked(unit: Node3D)

func _on_area_3d_input_event(camera: Node, event: InputEvent, position: Vector3, normal: Vector3, shape_idx: int) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		# GameManagerを直接知る必要はなく、叫ぶだけでOK
		print("【デバッグ】Unit側でクリックを検知しました！")
		clicked.emit(self)
