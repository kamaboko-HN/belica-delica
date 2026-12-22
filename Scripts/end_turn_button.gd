extends Button

# CPが0になったら、画面下部中央にポップ表示されるターン終了ボタン

@export var game_main_script: Node3D

func _ready() -> void:
	hide()
	game_main_script.turn_end_waiting_changed.connect(_on_turn_end_waiting_changed)
	game_main_script.game_won.connect(_on_game_won)
	pressed.connect(_on_pressed)

func _on_turn_end_waiting_changed(waiting: bool) -> void:
	# 相手の手番（オンライン）の間は、ターン終了ボタンを出さない
	if waiting and game_main_script.can_act_locally():
		_pop_in()
	else:
		hide()

## 小さく・透明な状態から、少し跳ねるように大きくして表示する
func _pop_in() -> void:
	show()
	pivot_offset = size / 2.0
	scale = Vector2(0.4, 0.4)
	modulate.a = 0.0
	var tween := create_tween().set_parallel(true)
	tween.tween_property(self, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "modulate:a", 1.0, 0.2)

func _on_pressed() -> void:
	if game_main_script.can_act_locally():
		# 先に隠してから送る（ローカルの2人目の手番では、送った直後に次の手番として再び出す）
		hide()
		game_main_script.submit("end_turn", [game_main_script.input_team()])

func _on_game_won(_winner: String) -> void:
	hide()
