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
@onready var tier_label: Label = %TierLabel

## 段の表示（Ⅰ / Ⅱ / Ⅲ / Ex）。カードツリーの枠から渡す。ほかの場所では空
var tier_text: String = "":
	set(value):
		tier_text = value
		_refresh()
@onready var card_image: TextureRect = %CardImage
@onready var image_placeholder: Label = %ImagePlaceholder
@onready var usage_icon: TextureRect = %UsageIcon
@onready var target_icon: TextureRect = %TargetIcon
@onready var usage_label: Label = %UsageLabel
@onready var target_label: Label = %TargetLabel
const FORMATION_CELL_BROWN := Color(0.42, 0.28, 0.16)

@onready var formation_grid: GridContainer = %FormationGrid
@onready var description_label: Label = %DescriptionLabel
@onready var footer_label: Label = %FooterLabel

const FORMATION_CELL_SIZE := Vector2(48, 48)

# 陣形の兵科の絵柄（味方・敵の共通）
const ICON_INFANTRY := "res://gfx/Card/Icon_Infantry.png"
const ICON_CAVALRY := "res://gfx/Card/Icon_Cavalry.png"
const ICON_ARTILLERY := "res://gfx/Card/Icon_Artillery.png"
const ICON_ANYTHING := "res://gfx/Card/Icon_anything.png"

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
	tier_label.text = tier_text
	card_image.texture = card_data.image
	image_placeholder.visible = card_data.image == null
	usage_label.text = "永続パッシブ" if card_data.usage == CardData.Usage.PASSIVE else "使い切り"
	target_label.text = _unit_type_to_text(card_data.target_unit)
	usage_icon.texture = USAGE_ICONS.get(card_data.usage)
	target_icon.texture = TARGET_ICONS.get(card_data.target_unit)
	description_label.text = card_data.description
	footer_label.text = card_data.card_id
	_build_formation(card_data.formation, card_data.formation_facing)

func _show_empty() -> void:
	title_label.text = "カード名"
	tier_label.text = ""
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
func _build_formation(formation: Array, facings: Array = []) -> void:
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
		# 味方・敵のマスには、要求する駒の向きを添える（null と empty は向きなし）
		var has_facing := cell != CardData.FormationCell.NULL and cell != CardData.FormationCell.EMPTY
		var facing: int = facings[index] if index < facings.size() else CardData.Facing.FRONT
		var icon_path := _formation_icon_path(cell)
		if icon_path != "":
			# 兵科は絵柄だけで示す。向きは絵柄の回転で表す（絵柄の上が「前」）
			label.text = ""
			var icon := TextureRect.new()
			icon.texture = load(icon_path)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.set_anchors_preset(Control.PRESET_FULL_RECT)
			icon.offset_left = 4.0
			icon.offset_top = 4.0
			icon.offset_right = -4.0
			icon.offset_bottom = -4.0
			icon.pivot_offset_ratio = Vector2(0.5, 0.5)
			icon.rotation = _facing_radians(facing)
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			label.add_child(icon)
		else:
			label.text = cell_style["text"] + ("\n" + _facing_text(facing) if has_facing else "")
			label.add_theme_font_size_override("font_size", 22)
		label.add_theme_color_override("font_color", Color.WHITE)

		var style_box = StyleBoxFlat.new()
		# 陣形のマスの背景はブラウン（兵科の絵柄も、この背景の上に載せる）
		style_box.bg_color = FORMATION_CELL_BROWN
		style_box.set_corner_radius_all(6)
		style_box.set_border_width_all(2)
		style_box.border_color = Color(0.3, 0.22, 0.14, 0.6)
		label.add_theme_stylebox_override("normal", style_box)

		formation_grid.add_child(label)

## 駒の向きを絵柄の回転角（ラジアン）にする。絵柄の上が「前」、右回りが「右」
func _facing_radians(facing: int) -> float:
	match facing:
		CardData.Facing.RIGHT: return PI / 2.0
		CardData.Facing.BACK: return PI
		CardData.Facing.LEFT: return -PI / 2.0
	return 0.0

## 駒の向きの表示文字（絵柄を使わないマス用）
func _facing_text(facing: int) -> String:
	match facing:
		CardData.Facing.BACK: return "後"
		CardData.Facing.LEFT: return "左"
		CardData.Facing.RIGHT: return "右"
	return "前"

## 兵科の味方・敵のマスに表示する絵柄のパス（絵柄を使わないマスは空文字）
func _formation_icon_path(cell: int) -> String:
	match cell:
		CardData.FormationCell.ALLIES_INFANTRY, CardData.FormationCell.ENEMIES_INFANTRY: return ICON_INFANTRY
		CardData.FormationCell.ALLIES_CAVALRY, CardData.FormationCell.ENEMIES_CAVALRY: return ICON_CAVALRY
		CardData.FormationCell.ALLIES_ARTILLERY, CardData.FormationCell.ENEMIES_ARTILLERY: return ICON_ARTILLERY
		CardData.FormationCell.ALLIES_ANY_UNIT, CardData.FormationCell.ENEMIES_ANY_UNIT: return ICON_ANYTHING
	return ""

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
