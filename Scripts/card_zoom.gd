extends CanvasLayer

# カードの拡大表示。画面のどこを押しても閉じる（Close ボタンが全面を覆う）

@onready var card: CardView = $Card

func _ready() -> void:
	$Close.pressed.connect(queue_free)

func show_card(card_data: CardData) -> void:
	card.card_data = card_data
