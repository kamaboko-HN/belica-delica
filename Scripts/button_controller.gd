extends Control
@export_category("Game Script")
@export var game_main_script:Node3D

@export_category("Buttons")
@export var exit_button:Button
@export var change_player_button:Button

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	exit_button.pressed.connect(_on_exit_button_pressed)
	change_player_button.pressed.connect(_on_change_player_button_pressed)


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass
	
func _on_exit_button_pressed() -> void:
	# ゲーム（アプリケーション）を終了する
	get_tree().quit()
	
func _on_change_player_button_pressed() -> void:
	#プレイヤーを変える
	game_main_script.change_turn_player()
