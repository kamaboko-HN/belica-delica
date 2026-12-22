extends Control

# 対局の前に、カードツリー画面を使ってツリーを選んでもらう
# 起動時の画面（LobbyMenu）で準備ができたら begin() で始まる（それまでは隠しておく）
# ツリーの枠（カード以外）をクリックすると候補になり、下の「決定」で確定する
# ローカル（1台）: プレイヤー1 → プレイヤー2 の順に選ぶ
# オンライン: 自分の陣営のツリーだけを選び、相手が選ぶのを待つ
# 両者が選ぶと対局を開始する（match_begun で閉じる）。表示中は一時停止する

@export var game_main_script: Node3D

const PLAYER_LABELS := {"player1": "プレイヤー1", "player2": "プレイヤー2"}

var current_player: String = "player1"
var _candidate: String = ""

@onready var tree_view: Control = $TreeView
@onready var confirm_button: Button = $ConfirmButton
var _waiting_label: Label

func _ready() -> void:
	hide()
	tree_view.tree_chosen.connect(_on_tree_candidate)
	confirm_button.pressed.connect(_on_confirm_pressed)
	game_main_script.match_begun.connect(queue_free)

	_waiting_label = Label.new()
	_waiting_label.text = "相手がカードツリーを選ぶのを待っています…"
	_waiting_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_waiting_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_waiting_label.add_theme_font_size_override("font_size", 32)
	_waiting_label.add_theme_color_override("font_color", Color.BLACK)
	_waiting_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_waiting_label.hide()
	add_child(_waiting_label)

## 起動時の画面が終わったら、ツリー選択を始める
func begin() -> void:
	show()
	get_tree().paused = true
	current_player = NetworkSession.local_team if NetworkSession.is_online else "player1"
	tree_view.show()
	confirm_button.show()
	_waiting_label.hide()
	_start_selection()

## 現在の選択者のために、候補をリセットして選択画面を出す
func _start_selection() -> void:
	_candidate = ""
	confirm_button.disabled = true
	tree_view.enter_selection(PLAYER_LABELS[current_player])

## ツリーの枠がクリックされた（候補になった）
func _on_tree_candidate(tree_id: String) -> void:
	_candidate = tree_id
	confirm_button.disabled = false

## 決定: 候補を確定し、次のプレイヤーへ進む（両方そろえば対局を開始する）
func _on_confirm_pressed() -> void:
	if _candidate == "":
		return
	game_main_script.submit("select_tree", [current_player, _candidate])
	if game_main_script.match_started:
		return # 両方そろって対局が始まった（このメニューは match_begun で閉じる）

	if NetworkSession.is_online:
		# 相手の選択を待つ（相手の選択は通信で届き、両方そろうと対局が始まる）
		tree_view.hide()
		confirm_button.hide()
		_waiting_label.show()
	elif current_player == "player1":
		current_player = "player2"
		_start_selection()
