extends Control

# 対局の前に、カードツリー画面を使ってツリーを選んでもらう
# プレイヤー1 → プレイヤー2 の順に、ツリー名（選択用ボタン）を押して決める
# 両者が選ぶと対局を開始する。表示中は一時停止する

@export var game_main_script: Node3D

const PLAYER_LABELS := {"player1": "プレイヤー1", "player2": "プレイヤー2"}

var chosen: Dictionary = {"player1": "", "player2": ""}
var current_player: String = "player1"

@onready var tree_view: Node = $TreeView

func _ready() -> void:
	get_tree().paused = true
	tree_view.tree_chosen.connect(_on_tree_chosen)
	tree_view.enter_selection(PLAYER_LABELS[current_player])

func _on_tree_chosen(tree_id: String) -> void:
	chosen[current_player] = tree_id
	if current_player == "player1":
		current_player = "player2"
		tree_view.enter_selection(PLAYER_LABELS[current_player])
	else:
		game_main_script.start_match(chosen)
		# 解放すると、ツリー画面の _exit_tree でカメラの操作停止も解除される
		queue_free()
