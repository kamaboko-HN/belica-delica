class_name HandCard
extends Control

# 手札1枚分。縮小したカードの見た目と、クリックを受け付けるボタンを持つ

signal clicked

@onready var view: CardView = $View
@onready var click_area: Button = $ClickArea

func _ready() -> void:
	click_area.pressed.connect(clicked.emit)

## カードの内容を設定する（add_child の後に呼ぶ）
func setup(card: CardData, enabled: bool) -> void:
	view.card_data = card
	set_enabled(enabled)

## 発動できない間は暗く表示し、クリックを受け付けない
func set_enabled(enabled: bool) -> void:
	click_area.disabled = not enabled
	modulate = Color.WHITE if enabled else Color(0.45, 0.45, 0.45, 1.0)
