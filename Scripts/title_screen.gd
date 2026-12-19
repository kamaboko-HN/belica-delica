class_name TitleScreen
extends Control

## タイトル画面: チュートリアル・ローカルプレイ・マルチプレイ・終了
## ローカル / マルチは、対局画面（main.tscn）へ start_mode を渡して移る
## start_mode: "local" はローカル対戦（起動時の画面を省く）、"multi" はオンライン（ローカル対戦のボタンを出さない）、"" は従来どおり両方出す

const MAIN_SCENE := "res://Scenes/main.tscn"

static var start_mode := ""

@onready var local_button: Button = %LocalButton
@onready var multi_button: Button = %MultiButton
@onready var quit_button: Button = %QuitButton


func _ready() -> void:
	local_button.pressed.connect(_start.bind("local"))
	multi_button.pressed.connect(_start.bind("multi"))
	quit_button.pressed.connect(func() -> void: get_tree().quit())


func _start(mode: String) -> void:
	start_mode = mode
	get_tree().change_scene_to_file(MAIN_SCENE)
