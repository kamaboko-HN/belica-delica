extends Control
@export_category("Game Script")
@export var game_main_script:Node3D

@export_category("Buttons")
@export var exit_button:Button
@export var change_player_button:Button
@export var rotate_left_button:Button
@export var rotate_right_button:Button

@export_category("Unit Controller")
@export var unit_controller:Node3D

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	exit_button.pressed.connect(_on_exit_button_pressed)
	change_player_button.pressed.connect(_on_change_player_button_pressed)
	rotate_left_button.pressed.connect(_on_rotate_left_button_pressed)
	rotate_right_button.pressed.connect(_on_rotate_right_button_pressed)

	# 回転ボタンはユニット選択中のみ表示
	unit_controller.unit_selected.connect(_on_unit_selected)
	unit_controller.unit_deselected.connect(_on_unit_deselected)
	_set_rotate_buttons_visible(false)


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass
	
func _on_exit_button_pressed() -> void:
	# ゲーム（アプリケーション）を終了する
	get_tree().quit()
	
func _on_change_player_button_pressed() -> void:
	#プレイヤーを変える
	game_main_script.change_turn_player()

func _on_rotate_left_button_pressed() -> void:
	unit_controller.rotate_selected_unit(1)

func _on_rotate_right_button_pressed() -> void:
	unit_controller.rotate_selected_unit(-1)

func _on_unit_selected(_unit: Node, _valid_move_positions: Array[Vector2i], _valid_fire_positions: Array[Vector2i], _attack_with_move: bool) -> void:
	_set_rotate_buttons_visible(true)

func _on_unit_deselected() -> void:
	_set_rotate_buttons_visible(false)

func _set_rotate_buttons_visible(show_buttons: bool) -> void:
	rotate_left_button.visible = show_buttons
	rotate_right_button.visible = show_buttons
