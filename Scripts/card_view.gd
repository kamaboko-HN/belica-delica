@tool
class_name CardView
extends Control

# CardData の内容をカードの見た目に反映するテンプレート (63x88 の比率、1mm = 10px で 630x880)
# @tool のため、エディタ上でも card_data の変更が即座にプレビューに反映される

@export var card_data: CardData:
	set(value):
		if card_data and card_data.changed.is_connected(_refresh):
			card_data.changed.disconnect(_refresh)
		card_data = value
		if card_data:
			card_data.changed.connect(_refresh)
		_refresh()

@onready var title_label: Label = %TitleLabel
@onready var rank_label: Label = %RankLabel
@onready var card_image: TextureRect = %CardImage
@onready var image_placeholder: Label = %ImagePlaceholder
@onready var usage_icon: TextureRect = %UsageIcon
@onready var target_icon: TextureRect = %TargetIcon
@onready var usage_label: Label = %UsageLabel
@onready var target_label: Label = %TargetLabel
@onready var formation_grid: GridContainer = %FormationGrid
@onready var description_label: Label = %DescriptionLabel
@onready var footer_label: Label = %FooterLabel

const FORMATION_CELL_SIZE := Vector2(48, 48)

# 種類・対象兵科のアイコン（対象が全兵科のときはアイコンなし）
const USAGE_ICONS := {
	CardData.Usage.PASSIVE: preload("res://gfx/Card/Icon_Passive.png"),
	CardData.Usage.ONE_TIME: preload("res://gfx/Card/Icon_One_Time.png"),
}
const TARGET_ICONS := {
	"Infantry": preload("res://gfx/Card/Effect_Icon_Infantry.png"),
	"Cavalry": preload("res://gfx/Card/Effect_Icon_Cavalry.png"),
	"Artillery": preload("res://gfx/Card/Effect_Icon_Artillery.png"),
}

func _ready() -> void:
	_refresh()

## card_data の内容を各ノードに反映
func _refresh() -> void:
	if not is_node_ready():
		return
	if card_data == null:
		_show_empty()
		return

	title_label.text = card_data.title
	rank_label.text = "Ⅰ" if card_data.rank == 1 else "Ⅱ"
	card_image.texture = card_data.image
	image_placeholder.visible = card_data.image == null
	usage_label.text = "永続パッシブ" if card_data.usage == CardData.Usage.PASSIVE else "使い切り"
	target_label.text = _unit_type_to_text(card_data.target_unit)
	usage_icon.texture = USAGE_ICONS.get(card_data.usage)
	target_icon.texture = TARGET_ICONS.get(card_data.target_unit)
	description_label.text = card_data.description
	footer_label.text = card_data.card_id
	_build_formation(card_data.formation)

func _show_empty() -> void:
	title_label.text = "カード名"
	rank_label.text = ""
	card_image.texture = null
	image_placeholder.visible = true
	usage_label.text = ""
	target_label.text = ""
	usage_icon.texture = null
	target_icon.texture = null
	description_label.text = "CardData が設定されていません"
	footer_label.text = ""
	_build_formation([])

## 3x3 の陣形図を作成（1行目が前列）
func _build_formation(formation: Array) -> void:
	for child in formation_grid.get_children():
		formation_grid.remove_child(child)
		child.queue_free()

	for index in range(9):
		var cell: int = formation[index] if index < formation.size() else CardData.FormationCell.NULL
		var cell_style := _formation_cell_style(cell)

		var label = Label.new()
		label.custom_minimum_size = FORMATION_CELL_SIZE
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.text = cell_style["text"]
		label.add_theme_font_size_override("font_size", 22)
		label.add_theme_color_override("font_color", Color.WHITE)

		var style_box = StyleBoxFlat.new()
		style_box.bg_color = cell_style["color"]
		style_box.set_corner_radius_all(6)
		style_box.set_border_width_all(2)
		style_box.border_color = Color(0.3, 0.22, 0.14, 0.6)
		label.add_theme_stylebox_override("normal", style_box)

		formation_grid.add_child(label)

## 陣形の各マスの表示文字と色
func _formation_cell_style(cell: int) -> Dictionary:
	match cell:
		CardData.FormationCell.EMPTY: return {"text": "空", "color": Color(0.85, 0.82, 0.75)}
		CardData.FormationCell.ALLIES_ANY_UNIT: return {"text": "任", "color": Color(0.55, 0.47, 0.3)}
		CardData.FormationCell.ALLIES_INFANTRY: return {"text": "歩", "color": Color(0.27, 0.42, 0.65)}
		CardData.FormationCell.ALLIES_CAVALRY: return {"text": "騎", "color": Color(0.65, 0.33, 0.27)}
		CardData.FormationCell.ALLIES_ARTILLERY: return {"text": "砲", "color": Color(0.33, 0.48, 0.28)}
		CardData.FormationCell.ENEMIES_ANY_UNIT: return {"text": "敵", "color": Color(0.25, 0.22, 0.2)}
		CardData.FormationCell.ENEMIES_INFANTRY: return {"text": "敵歩", "color": Color(0.25, 0.22, 0.2)}
		CardData.FormationCell.ENEMIES_CAVALRY: return {"text": "敵騎", "color": Color(0.25, 0.22, 0.2)}
		CardData.FormationCell.ENEMIES_ARTILLERY: return {"text": "敵砲", "color": Color(0.25, 0.22, 0.2)}
	return {"text": "", "color": Color(0, 0, 0, 0.08)} # NULL: 何があってもよい

func _unit_type_to_text(unit_type: String) -> String:
	match unit_type:
		"Infantry": return "対象：歩兵"
		"Cavalry": return "対象：騎兵"
		"Artillery": return "対象：砲兵"
	return "対象：全兵科"
