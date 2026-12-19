class_name InGameMenu
extends Control

## 左上のハンバーガーボタンで開く、ゲーム中のメニュー（降参・タイトルへ戻る・ゲームを終了）
## 枠は左から展開する。枠の外（暗い部分）を押すと閉じる

const TITLE_SCENE := "res://Scenes/title_screen.tscn"
const MENU_WIDTH := 300.0
const SLIDE_SEC := 0.18

@onready var dim: ColorRect = $Dim
@onready var panel: PanelContainer = $Panel
@onready var surrender_button: Button = %SurrenderButton
@onready var to_title_button: Button = %ToTitleButton
@onready var quit_button: Button = %QuitButton
@onready var debug_separator: HSeparator = %DebugSeparator
@onready var debug_toggle_button: Button = %DebugToggleButton

var _tween: Tween


func _ready() -> void:
	hide()
	dim.gui_input.connect(_on_dim_gui_input)
	surrender_button.pressed.connect(_on_surrender_pressed)
	to_title_button.pressed.connect(_on_to_title_pressed)
	quit_button.pressed.connect(func() -> void: get_tree().quit())
	debug_toggle_button.pressed.connect(_on_debug_toggle_pressed)
	_refresh_debug_section()


func open_menu() -> void:
	show()
	_refresh_debug_section()
	panel.position.x = -MENU_WIDTH
	_slide_to(0.0)


func close_menu() -> void:
	_slide_to(-MENU_WIDTH, true)


func _slide_to(x: float, hide_after := false) -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(panel, "position:x", x, SLIDE_SEC)
	if hide_after:
		_tween.tween_callback(hide)


func _on_dim_gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		close_menu()


func _on_surrender_pressed() -> void:
	close_menu()
	var game := get_tree().get_first_node_in_group("game_main")
	if game != null:
		game.surrender()


## デバッグ用のボタン（グループ debug_ui）の表示を切り替える
## デバッグビルド以外と、オンライン対戦中は出さない（相手と同期しないため）
func _refresh_debug_section() -> void:
	var available := OS.is_debug_build() and not NetworkSession.is_online
	debug_separator.visible = available
	debug_toggle_button.visible = available
	debug_toggle_button.text = "デバッグボタンを隠す" if _is_debug_shown() else "デバッグボタンを表示"


func _is_debug_shown() -> bool:
	for node in get_tree().get_nodes_in_group("debug_ui"):
		if node is CanvasItem and node.visible:
			return true
	return false


func _on_debug_toggle_pressed() -> void:
	var want_show := not _is_debug_shown()
	for node in get_tree().get_nodes_in_group("debug_ui"):
		if node is CanvasItem:
			node.visible = want_show
	_refresh_debug_section()


func _on_to_title_pressed() -> void:
	NetworkSession.close()
	get_tree().paused = false
	get_tree().change_scene_to_file(TITLE_SCENE)
