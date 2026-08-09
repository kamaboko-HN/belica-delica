extends Node3D

@export_category("Game Settings")
@export var turn_player: Dictionary = {"player1": true, "player2": false}

# カメラもプレイヤー名をキーにして辞書で管理するとスッキリします
@onready var player_cameras: Dictionary = {
	"player1": $Player1Camera, # または @export var で指定したカメラ
	"player2": $Player2Camera
}

## ターンを切り替える関数
func change_turn_player() -> void:
	# 現在のプレイヤーを見つけ、反転させる
	var player_names = turn_player.keys() # ["player1", "player2"]
	var current_index = -1
	
	for i in range(player_names.size()):
		if turn_player[player_names[i]] == true:
			current_index = i
			break
			
	if current_index != -1:
		# 現在のプレイヤーを false に
		turn_player[player_names[current_index]] = false
		
		# 次のプレイヤー（最後のプレイヤーなら最初に戻る % 演算子を活用）
		var next_index = (current_index + 1) % player_names.size()
		turn_player[player_names[next_index]] = true
		
	_change_player_camera_to_turn_player()

## カメラを現在のターンプレイヤーに合わせる関数
func _change_player_camera_to_turn_player() -> void:
	for player_name in turn_player:
		# ターン中のプレイヤーのカメラだけを true にし、それ以外を false に設定
		if player_cameras.has(player_name):
			player_cameras[player_name].current = turn_player[player_name]
		
			
