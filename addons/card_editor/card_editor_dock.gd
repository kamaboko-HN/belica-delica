@tool
extends VBoxContainer

# カードエディタ本体。Data/Cards の CardData(.tres) を一覧から開き、フォームで編集して保存する。
# 陣形は 3x3 のマスとして表示し、マスの種類（色）と向きをその場で変えられる。

const CARDS_DIR := "res://Data/Cards"
const USAGE_ITEMS := ["PASSIVE（永続）", "ONE_TIME（使い切り）", "ACTIVATION（発動型）"]
const TARGET_ITEMS := ["Infantry", "Cavalry", "Artillery", "All"]
# CardData.FormationCell と同じ並び（保存データは番号なので順序を変えないこと）
const CELL_ITEMS := [
	"Null（何でも可）", "Empty（空き）",
	"味方・任意", "味方・歩兵", "味方・騎兵", "味方・砲兵",
	"敵・任意", "敵・歩兵", "敵・騎兵", "敵・砲兵",
]
# CardData.Facing と同じ並び
const FACING_ITEMS := ["前 Front", "後 Back", "左 Left", "右 Right"]
# 陣形プレビューは card_view.gd と同じ描画（茶色の地に兵科の絵柄、向きは絵柄の回転）
const ICON_INFANTRY := "res://gfx/Card/Icon_Infantry.png"
const ICON_CAVALRY := "res://gfx/Card/Icon_Cavalry.png"
const ICON_ARTILLERY := "res://gfx/Card/Icon_Artillery.png"
const ICON_ANYTHING := "res://gfx/Card/Icon_anything.png"
const FORMATION_CELL_BROWN := Color(0.42, 0.28, 0.16)
const FORMATION_CELL_PX := 72.0
# 向きを時計回りに回すときの順（CardData.Facing の値: 0=前, 1=後, 2=左, 3=右）
const ROTATE_ORDER := [0, 3, 1, 2]
# パレットの配置（行ごとの駒の種類）と、そのボタンの文字
const PALETTE_ROWS := [[0, 1], [2, 3, 4, 5], [6, 7, 8, 9]]
const PALETTE_TEXT := ["何でも", "空き", "任意", "歩兵", "騎兵", "砲兵", "任意", "歩兵", "騎兵", "砲兵"]
const FACING_LABELS := ["前", "後", "左", "右"]

var _all_paths: Array[String] = []
var _shown_paths: Array[String] = []
var _selected_path := ""
var _card: CardData = null
var _dirty := false
var _loading := false

var _status: Label
var _search: LineEdit
var _list: ItemList
var _form: VBoxContainer
var _title_label: Label
var _card_id: LineEdit
var _title: LineEdit
var _desc: TextEdit
var _rank: SpinBox
var _usage: OptionButton
var _target: OptionButton
var _acquired: CheckBox
var _no_formation: CheckBox
var _grid_root: GridContainer
var _cell_buttons: Array[Button] = []
var _cell_types: Array[int] = []
var _cell_facings: Array[int] = []
var _palette_buttons: Array[Button] = []
var _facing_buttons: Array[Button] = []
var _brush_box: VBoxContainer
var _brush_type := 0
var _brush_facing := 0
var _effects: TextEdit
var _save_btn: Button
var _revert_btn: Button


func _ready() -> void:
	name = "Card Editor"
	custom_minimum_size = Vector2(360, 300)
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	_build_ui()
	_set_form_enabled(false)
	_refresh_list()


func _build_ui() -> void:
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	var reload_btn := Button.new()
	reload_btn.text = "一覧再読込"
	reload_btn.pressed.connect(_refresh_list)
	toolbar.add_child(reload_btn)
	var new_btn := Button.new()
	new_btn.text = "新規作成"
	new_btn.pressed.connect(_create_card)
	toolbar.add_child(new_btn)
	_save_btn = Button.new()
	_save_btn.text = "保存"
	_save_btn.pressed.connect(_save)
	toolbar.add_child(_save_btn)
	_revert_btn = Button.new()
	_revert_btn.text = "元に戻す"
	_revert_btn.pressed.connect(_revert)
	toolbar.add_child(_revert_btn)
	_status = Label.new()
	_status.size_flags_horizontal = SIZE_EXPAND_FILL
	_status.clip_text = true
	toolbar.add_child(_status)

	var split := HSplitContainer.new()
	split.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(split)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(150, 0)
	split.add_child(left)
	_search = LineEdit.new()
	_search.placeholder_text = "検索（ID・名前）"
	_search.text_changed.connect(func(_t: String) -> void: _populate_list())
	left.add_child(_search)
	_list = ItemList.new()
	_list.size_flags_vertical = SIZE_EXPAND_FILL
	_list.item_selected.connect(_on_item_selected)
	left.add_child(_list)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	split.add_child(scroll)
	_form = VBoxContainer.new()
	_form.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(_form)
	_build_form()


func _build_form() -> void:
	_title_label = Label.new()
	_form.add_child(_title_label)

	var grid := GridContainer.new()
	grid.columns = 2
	_form.add_child(grid)

	_card_id = LineEdit.new()
	_card_id.text_changed.connect(_mark_dirty_text)
	_row(grid, "card_id", _card_id)
	_title = LineEdit.new()
	_title.text_changed.connect(_mark_dirty_text)
	_row(grid, "title（名前）", _title)
	_rank = SpinBox.new()
	_rank.min_value = 1
	_rank.max_value = 2
	_rank.step = 1
	_rank.value_changed.connect(_mark_dirty_num)
	_row(grid, "rank", _rank)
	_usage = OptionButton.new()
	for item in USAGE_ITEMS:
		_usage.add_item(item)
	_usage.item_selected.connect(_mark_dirty_int)
	_row(grid, "usage", _usage)
	_target = OptionButton.new()
	for item in TARGET_ITEMS:
		_target.add_item(item)
	_target.item_selected.connect(_mark_dirty_int)
	_row(grid, "target_unit", _target)
	_acquired = CheckBox.new()
	_acquired.text = "対局開始時から取得済み"
	_acquired.toggled.connect(_mark_dirty_bool)
	_row(grid, "starts_acquired", _acquired)

	_desc = TextEdit.new()
	_desc.custom_minimum_size = Vector2(0, 70)
	_desc.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_desc.text_changed.connect(_mark_dirty_text_edit)
	_form.add_child(_section_label("description（説明）"))
	_form.add_child(_desc)

	_form.add_child(_section_label("陣形（3x3・左上から。1行目が前列）"))
	_no_formation = CheckBox.new()
	_no_formation.text = "陣形なし（獲得不可）"
	_no_formation.toggled.connect(_on_no_formation_toggled)
	_form.add_child(_no_formation)

	_build_brush_rows()
	_grid_root = GridContainer.new()
	_grid_root.columns = 3
	_grid_root.add_theme_constant_override("h_separation", 6)
	_grid_root.add_theme_constant_override("v_separation", 6)
	_form.add_child(_grid_root)
	for i in range(9):
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(FORMATION_CELL_PX, FORMATION_CELL_PX)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_stylebox_override("normal", _cell_style(FORMATION_CELL_BROWN))
		btn.add_theme_stylebox_override("hover", _cell_style(FORMATION_CELL_BROWN.lightened(0.12)))
		btn.add_theme_stylebox_override("pressed", _cell_style(FORMATION_CELL_BROWN.darkened(0.1)))
		btn.add_theme_stylebox_override("disabled", _cell_style(FORMATION_CELL_BROWN))
		btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		btn.gui_input.connect(_on_cell_gui_input.bind(i))
		_grid_root.add_child(btn)
		_cell_buttons.append(btn)
		_cell_types.append(0)
		_cell_facings.append(0)

	_form.add_child(_section_label("effects（JSON 配列）"))
	_effects = TextEdit.new()
	_effects.custom_minimum_size = Vector2(0, 160)
	_effects.text_changed.connect(_mark_dirty_text_edit)
	_form.add_child(_effects)


func _row(grid: GridContainer, label_text: String, control: Control) -> void:
	var l := Label.new()
	l.text = label_text
	grid.add_child(l)
	control.size_flags_horizontal = SIZE_EXPAND_FILL
	grid.add_child(control)


func _section_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", Color(0.9, 0.8, 0.5))
	return l


# ---------- 一覧 ----------

func _refresh_list() -> void:
	_all_paths.clear()
	var dir := DirAccess.open(CARDS_DIR)
	if dir == null:
		_set_status("フォルダを開けません: " + CARDS_DIR)
		return
	for file_name in dir.get_files():
		if file_name.ends_with(".tres"):
			_all_paths.append(CARDS_DIR.path_join(file_name))
	_all_paths.sort()
	_populate_list()
	_set_status("%d 枚読み込み" % _all_paths.size())


func _populate_list() -> void:
	var query := _search.text.strip_edges().to_lower()
	_list.clear()
	_shown_paths.clear()
	for path in _all_paths:
		var label := path.get_file().get_basename()
		var res := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as CardData
		if res:
			label = "%s  %s" % [res.card_id, res.title]
		if not query.is_empty() and not label.to_lower().contains(query):
			continue
		_shown_paths.append(path)
		_list.add_item(label)
	if not _selected_path.is_empty():
		var idx := _shown_paths.find(_selected_path)
		if idx >= 0:
			_list.select(idx)


func _on_item_selected(index: int) -> void:
	var path := _shown_paths[index]
	if path == _selected_path:
		return
	if _dirty:
		# 未保存の変更を失わないよう、選択を元に戻す
		var prev := _shown_paths.find(_selected_path)
		if prev >= 0:
			_list.select(prev)
		_set_status("未保存の変更があります。保存か元に戻すを先に行ってください")
		return
	_open_card(path)


# ---------- 読み込み・保存 ----------

func _open_card(path: String) -> void:
	# CACHE_MODE_IGNORE で新しいインスタンスを読む（ゲーム側のキャッシュを直接書き換えないため）
	var res := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if !(res is CardData):
		_set_status("CardData ではありません: " + path.get_file())
		return
	_card = res
	_selected_path = path
	_fill_form()
	_set_dirty(false)
	_set_form_enabled(true)
	_set_status("開きました: " + path.get_file())


func _fill_form() -> void:
	_loading = true
	_title_label.text = _selected_path.get_file()
	_card_id.text = _card.card_id
	_title.text = _card.title
	_desc.text = _card.description
	_rank.value = _card.rank
	_usage.select(int(_card.usage))
	_target.select(maxi(TARGET_ITEMS.find(_card.target_unit), 0))
	_acquired.button_pressed = _card.starts_acquired
	_no_formation.button_pressed = _card.formation.is_empty()
	for i in range(9):
		_cell_types[i] = int(_card.formation[i]) if i < _card.formation.size() else 0
		_cell_facings[i] = int(_card.formation_facing[i]) if i < _card.formation_facing.size() else 0
		_refresh_cell(i)
	_grid_root.visible = !_no_formation.button_pressed
	_brush_box.visible = !_no_formation.button_pressed
	_effects.text = JSON.stringify(_card.effects, "  ")
	_loading = false


func _save() -> bool:
	if _card == null:
		return false
	var card_id := _card_id.text.strip_edges()
	if card_id.is_empty():
		_set_status("card_id が空です")
		return false

	var effects_text := _effects.text.strip_edges()
	var effects_value: Variant = [] if effects_text.is_empty() else JSON.parse_string(effects_text)
	if typeof(effects_value) != TYPE_ARRAY:
		_set_status("effects は JSON の配列にしてください")
		return false
	var effects: Array[Dictionary] = []
	for entry in effects_value:
		if typeof(entry) != TYPE_DICTIONARY:
			_set_status("effects の要素は辞書（{...}）にしてください")
			return false
		effects.append(entry)

	var formation: Array[CardData.FormationCell] = []
	var facings: Array[CardData.Facing] = []
	if !_no_formation.button_pressed:
		for i in range(9):
			formation.append(_cell_types[i])
			facings.append(_cell_facings[i])

	_card.card_id = card_id
	_card.title = _title.text
	_card.description = _desc.text
	_card.rank = int(_rank.value)
	_card.usage = _usage.selected
	_card.target_unit = TARGET_ITEMS[_target.selected]
	_card.starts_acquired = _acquired.button_pressed
	_card.formation = formation
	_card.formation_facing = facings
	_card.effects = effects

	var err := ResourceSaver.save(_card, _selected_path)
	if err != OK:
		_set_status("保存に失敗: " + error_string(err))
		return false
	_set_dirty(false)
	_set_status("保存しました: " + _selected_path.get_file())
	_populate_list()
	return true


## 新しいカード（.tres）を作成して、すぐ編集できるように開く
func _create_card() -> void:
	if _dirty:
		_set_status("未保存の変更があります。先に保存するか「元に戻す」してください")
		return
	var n := 1
	var path := ""
	while true:
		path = "%s/New_Card_%d.tres" % [CARDS_DIR, n]
		if not FileAccess.file_exists(path):
			break
		n += 1
	var card := CardData.new()
	card.card_id = "new_card_%d" % n
	card.title = "新しいカード"
	card.description = ""
	card.rank = 1
	card.usage = 0
	card.target_unit = "Infantry"
	card.starts_acquired = false
	# 陣形は 3x3 すべて Null（何でも可）、向きは前で初期化する
	for i in range(9):
		card.formation.append(0)
		card.formation_facing.append(0)
	var err := ResourceSaver.save(card, path)
	if err != OK:
		_set_status("作成に失敗: " + error_string(err))
		return
	_refresh_list()
	_open_card(path)
	_set_status("作成しました: " + path.get_file())

func _revert() -> void:
	if _selected_path.is_empty():
		return
	_open_card(_selected_path)
	_populate_list()


# ---------- 編集イベント ----------

func _on_no_formation_toggled(pressed: bool) -> void:
	_grid_root.visible = !pressed
	_brush_box.visible = !pressed
	_mark_dirty_bool(pressed)


## パレットで選んだ駒を、マスに置く（左クリック）／向きを回す（右クリック）
func _on_cell_gui_input(event: InputEvent, index: int) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or !mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_LEFT:
		_paint_cell(index, _brush_type, _brush_facing)
	elif mb.button_index == MOUSE_BUTTON_RIGHT:
		_rotate_cell(index)


func _paint_cell(i: int, cell: int, facing: int) -> void:
	_cell_types[i] = cell
	_cell_facings[i] = facing if _cell_has_facing(cell) else CardData.Facing.FRONT
	_refresh_cell(i)
	_set_dirty(true)


func _rotate_cell(i: int) -> void:
	if !_cell_has_facing(_cell_types[i]):
		return
	var idx := ROTATE_ORDER.find(_cell_facings[i])
	_cell_facings[i] = ROTATE_ORDER[(idx + 1) % ROTATE_ORDER.size()]
	_refresh_cell(i)
	_set_dirty(true)


func _on_brush_type_selected(cell: int) -> void:
	_brush_type = cell


func _on_brush_facing_selected(facing: int) -> void:
	_brush_facing = facing


## マスの中身を、card_view.gd と同じ見た目で描き直す
func _refresh_cell(i: int) -> void:
	var btn := _cell_buttons[i]
	for child in btn.get_children():
		btn.remove_child(child)
		child.queue_free()
	var cell := _cell_types[i]
	var icon_path := _cell_icon_path(cell)
	if icon_path != "":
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
		icon.rotation = _facing_radians(_cell_facings[i])
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(icon)
	elif cell == CardData.FormationCell.EMPTY:
		var label := Label.new()
		label.text = "空"
		label.set_anchors_preset(Control.PRESET_FULL_RECT)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 22)
		label.add_theme_color_override("font_color", Color.WHITE)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(label)


func _cell_has_facing(cell: int) -> bool:
	return cell != CardData.FormationCell.NULL and cell != CardData.FormationCell.EMPTY


func _cell_icon_path(cell: int) -> String:
	match cell:
		CardData.FormationCell.ALLIES_INFANTRY, CardData.FormationCell.ENEMIES_INFANTRY: return ICON_INFANTRY
		CardData.FormationCell.ALLIES_CAVALRY, CardData.FormationCell.ENEMIES_CAVALRY: return ICON_CAVALRY
		CardData.FormationCell.ALLIES_ARTILLERY, CardData.FormationCell.ENEMIES_ARTILLERY: return ICON_ARTILLERY
		CardData.FormationCell.ALLIES_ANY_UNIT, CardData.FormationCell.ENEMIES_ANY_UNIT: return ICON_ANYTHING
	return ""


func _facing_radians(facing: int) -> float:
	match facing:
		CardData.Facing.RIGHT: return PI / 2.0
		CardData.Facing.BACK: return PI
		CardData.Facing.LEFT: return -PI / 2.0
	return 0.0


func _cell_style(bg: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(6)
	sb.set_border_width_all(2)
	sb.border_color = Color(0.3, 0.22, 0.14, 0.6)
	return sb


## 駒の選択（パレット）と向きの選択を組み立てる
func _build_brush_rows() -> void:
	_brush_box = VBoxContainer.new()
	_form.add_child(_brush_box)
	_brush_box.add_child(_section_label("駒を選ぶ（左クリックで置く・右クリックで向きを回す）"))
	var type_group := ButtonGroup.new()
	for row in PALETTE_ROWS:
		var line := HBoxContainer.new()
		_brush_box.add_child(line)
		var head := Label.new()
		head.custom_minimum_size = Vector2(36, 0)
		head.text = "味方" if row[0] >= 2 and row[0] <= 5 else ("敵" if row[0] >= 6 else "")
		line.add_child(head)
		for cell in row:
			var btn := Button.new()
			btn.text = PALETTE_TEXT[cell]
			btn.toggle_mode = true
			btn.button_group = type_group
			btn.focus_mode = Control.FOCUS_NONE
			btn.size_flags_horizontal = SIZE_EXPAND_FILL
			var icon_path := _cell_icon_path(cell)
			if icon_path != "":
				btn.icon = load(icon_path)
				btn.expand_icon = true
			btn.pressed.connect(_on_brush_type_selected.bind(cell))
			line.add_child(btn)
			_palette_buttons.append(btn)
	_palette_buttons[0].button_pressed = true

	var facing_group := ButtonGroup.new()
	var facing_line := HBoxContainer.new()
	_brush_box.add_child(facing_line)
	var facing_head := Label.new()
	facing_head.custom_minimum_size = Vector2(36, 0)
	facing_head.text = "向き"
	facing_line.add_child(facing_head)
	for facing in range(FACING_LABELS.size()):
		var fb := Button.new()
		fb.text = FACING_LABELS[facing]
		fb.toggle_mode = true
		fb.button_group = facing_group
		fb.focus_mode = Control.FOCUS_NONE
		fb.size_flags_horizontal = SIZE_EXPAND_FILL
		fb.pressed.connect(_on_brush_facing_selected.bind(facing))
		facing_line.add_child(fb)
		_facing_buttons.append(fb)
	_facing_buttons[0].button_pressed = true


func _mark_dirty_text(_t: String) -> void:
	_set_dirty(true)


func _mark_dirty_text_edit() -> void:
	_set_dirty(true)


func _mark_dirty_num(_v: float) -> void:
	_set_dirty(true)


func _mark_dirty_int(_i: int) -> void:
	_set_dirty(true)


func _mark_dirty_bool(_b: bool) -> void:
	_set_dirty(true)


func _set_dirty(value: bool) -> void:
	if _loading:
		return
	_dirty = value
	if _card != null:
		_title_label.text = _selected_path.get_file() + (" *（未保存）" if _dirty else "")
	_save_btn.disabled = !_dirty
	_revert_btn.disabled = !_dirty


func _set_form_enabled(enabled: bool) -> void:
	_save_btn.disabled = !enabled
	_revert_btn.disabled = !enabled
	for c in [_card_id, _title, _desc, _effects]:
		c.editable = enabled
	_rank.editable = enabled
	for c in [_usage, _target, _acquired, _no_formation]:
		c.disabled = !enabled
	for b in _cell_buttons + _palette_buttons + _facing_buttons:
		b.disabled = !enabled


func _set_status(text: String) -> void:
	if _status:
		_status.text = text
