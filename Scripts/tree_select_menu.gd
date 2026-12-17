extends Control

# 対局の前に、カードツリー画面を使ってツリーを選んでもらう
# 起動時の画面（LobbyMenu）で準備ができたら begin() で始まる（それまでは隠しておく）
# ローカル（1台）: プレイヤー1 → プレイヤー2 の順に選ぶ
# オンライン: 自分の陣営のツリーだけを選び、相手が選ぶのを待つ
# 両者が選ぶと対局を開始する（match_begun で閉じる）。表示中は一時停止する

@export var game_main_script: Node3D

const PLAYER_LABELS := {"player1": "プレイヤー1", "player2": "プレイヤー2"}

var current_player: String = "player1"

@onready var tree_view: Control = $TreeView
var _waiting_label: Label

func _ready() -> void:
	hide()
	tree_view.tree_chosen.connect(_on_tree_chosen)
	game_main_script.match_begun.connect(queue_free)

	_waiting_label = Label.new()
	_waiting_label.text = "相手がカードツリーを選ぶのを待っています…"
	_waiting_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_waiting_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_waiting_label.add_theme_font_size_override("font_size", 32)
	_waiting_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_waiting_label.hide()
	add_child(_waiting_label)

## 起動時の画面が終わったら、ツリー選択を始める
func begin() -> void:
	show()
	get_tree().paused = true
	current_player = NetworkSession.local_team if NetworkSession.is_online else "player1"
	tree_view.show()
	_waiting_label.hide()
	tree_view.enter_selection(PLAYER_LABELS[current_player])

func _on_tree_chosen(tree_id: String) -> void:
	game_main_script.submit("select_tree", [current_player, tree_id])
	if game_main_script.match_started:
		return # 両方そろって対局が始まった（このメニューは match_begun で閉じる）

	if NetworkSession.is_online:
		# 相手の選択を待つ（相手の選択は通信で届き、両方そろうと対局が始まる）
		tree_view.hide()
		_waiting_label.show()
	elif current_player == "player1":
		current_player = "player2"
		tree_view.enter_selection(PLAYER_LABELS[current_player])
