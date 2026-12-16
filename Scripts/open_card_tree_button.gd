extends Button

# 押すと、カードツリーの画面を最前面のレイヤーに重ねて開く

const OVERLAY_LAYER := 10

@export var tree_view_scene: PackedScene

func _ready() -> void:
	pressed.connect(_on_pressed)

func _on_pressed() -> void:
	if tree_view_scene == null:
		push_error("tree_view_scene が設定されていません")
		return

	var overlay := CanvasLayer.new()
	overlay.layer = OVERLAY_LAYER
	get_tree().root.add_child(overlay)
	overlay.add_child(tree_view_scene.instantiate())
