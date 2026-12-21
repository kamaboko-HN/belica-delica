class_name LobbyMenu
extends Control

## 起動時の画面: ローカル対戦（1台で両方操作）・ホストする（リッスンサーバー）・参加する（IPアドレス指定）
## 対局の準備ができたら session_ready を出す（ローカルは押した時点、オンラインは相手と接続できた時点は NetworkSession.session_started）
## 入力中は盤面を操作させないため、全面に敷いた Control で入力を受け止める

signal session_ready

const DEFAULT_PORT := 7777
const TITLE_SCENE := "res://Scenes/title_screen.tscn"

var _panel: PanelContainer
var _port_edit: LineEdit
var _address_edit: LineEdit
var _status: Label
var _ip_row: VBoxContainer # ホストのIPアドレス（ラベルの下に入力欄。選択してコピーできる）
var _ip_lines: VBoxContainer # IPアドレスの行（左にラベル、右に選んでコピーできる読み取り専用の入力欄）
var _menu_box: VBoxContainer
var _cancel_button: Button
var _finished := false # 対局の準備へ進んだか（二重に進まないように）
var allow_local := true # ローカル対戦のボタンを出すか（タイトルからマルチプレイへ来たときは出さない）

func _ready() -> void:
	# CanvasLayer 直下の Control は親の大きさを持たないため、画面サイズに合わせて自分で広げ、中央に置く
	mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim = dim
	add_child(dim)

	_panel = PanelContainer.new()
	add_child(_panel)
	_panel.custom_minimum_size = Vector2(460, 0)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	_panel.add_child(root)

	var title := Label.new()
	title.text = "belica-delica"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	root.add_child(title)

	_menu_box = VBoxContainer.new()
	_menu_box.add_theme_constant_override("separation", 10)
	root.add_child(_menu_box)

	var local_button := _make_button("ローカル対戦（1台で両方操作）")
	local_button.pressed.connect(_on_local_pressed)
	_menu_box.add_child(local_button)
	local_button.visible = allow_local

	var host_row := HBoxContainer.new()
	var host_button := _make_button("ホストする")
	host_button.pressed.connect(_on_host_pressed)
	host_row.add_child(host_button)
	host_row.add_child(_make_label("ポート"))
	_port_edit = LineEdit.new()
	_port_edit.text = str(DEFAULT_PORT)
	_port_edit.custom_minimum_size = Vector2(90, 0)
	host_row.add_child(_port_edit)
	_menu_box.add_child(host_row)

	var join_row := HBoxContainer.new()
	var join_button := _make_button("参加する")
	join_button.pressed.connect(_on_join_pressed)
	join_row.add_child(join_button)
	_address_edit = LineEdit.new()
	_address_edit.placeholder_text = "ホストのIPアドレス（例 192.168.1.10）"
	_address_edit.custom_minimum_size = Vector2(240, 0)
	_address_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_row.add_child(_address_edit)
	_menu_box.add_child(join_row)

	var back_button := _make_button("戻る")
	back_button.pressed.connect(_on_back_pressed)
	_menu_box.add_child(back_button)

	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_status)

	# IPアドレスは入力欄で表示し、マウスで選んで Ctrl+C でコピーできるようにする（入力はできないよう、変更されたら元に戻す）
	_ip_row = VBoxContainer.new()
	_ip_row.add_child(_make_label("IPアドレス"))
	_ip_lines = VBoxContainer.new()
	_ip_lines.add_theme_constant_override("separation", 6)
	_ip_row.add_child(_ip_lines)
	_ip_row.hide()
	root.add_child(_ip_row)

	_cancel_button = _make_button("キャンセル")
	_cancel_button.pressed.connect(_on_cancel_pressed)
	_cancel_button.hide()
	root.add_child(_cancel_button)

	NetworkSession.session_started.connect(_on_session_started)
	NetworkSession.session_failed.connect(_on_session_failed)
	get_viewport().size_changed.connect(_fit_to_viewport)
	_fit_to_viewport()

var _dim: ColorRect

## 画面全体を覆い、パネルを中央に置く（サイズ変更にも追従）
func _fit_to_viewport() -> void:
	position = Vector2.ZERO
	size = get_viewport_rect().size
	_dim.position = Vector2.ZERO
	_dim.size = size
	_panel.position = (size - _panel.get_combined_minimum_size()) / 2.0

func _make_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 40)
	return button

func _make_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label

func _on_local_pressed() -> void:
	NetworkSession.close()
	_finish()

func _on_host_pressed() -> void:
	var port := _read_port()
	if port < 0:
		_status.text = "ポートは 1024〜65535 の数字で入力してください"
		return
	var err := NetworkSession.host(port)
	if err != OK:
		_status.text = "ホストを開始できませんでした（ポート %d / エラー %d）" % [port, err]
		return
	_status.text = "ポートを自動で開放しています…"
	_show_waiting()
	# 表示を先に更新してから、数秒かかる UPnP の処理を行う
	await get_tree().process_frame
	var mapping := NetworkSession.open_port_mapping(port)
	var lines := _local_address_list()
	if mapping["ok"]:
		lines.push_front(["外部IP", mapping["address"]])
		_status.text = "参加者を待っています\nポート %d を自動で開放しました" % port
	else:
		_status.text = "参加者を待っています\nポート %d（自動開放できませんでした：%s）" % [port, mapping["reason"]]
	_show_ip_lines(lines)
	_ip_row.show()

func _on_join_pressed() -> void:
	var address := _address_edit.text.strip_edges()
	if address == "":
		_status.text = "ホストのIPアドレスを入力してください"
		return
	var port := _read_port()
	if port < 0:
		_status.text = "ポートは 1024〜65535 の数字で入力してください"
		return
	var err := NetworkSession.join(address, port)
	if err != OK:
		_status.text = "接続を開始できませんでした（エラー %d）" % err
		return
	_status.text = "ホストに接続しています…"
	_show_waiting()

func _on_back_pressed() -> void:
	NetworkSession.close()
	get_tree().change_scene_to_file(TITLE_SCENE)

func _on_cancel_pressed() -> void:
	NetworkSession.close()
	_status.text = ""
	_ip_row.hide()
	_menu_box.show()
	_cancel_button.hide()

func _on_session_failed(reason: String) -> void:
	_status.text = reason
	_ip_row.hide()
	_menu_box.show()
	_cancel_button.hide()

## 接続待ち・接続中の表示（ほかのボタンは押せないようにする）
func _show_waiting() -> void:
	_menu_box.hide()
	_cancel_button.show()

## 入力欄の内容を変えられても、IPアドレスに戻す（コピーだけできるようにする）
func _on_session_started() -> void:
	_finish()

## 対局の準備へ進む（この画面を閉じる。一度だけ）
func _finish() -> void:
	if _finished:
		return
	_finished = true
	session_ready.emit()
	queue_free()

## ポート番号を読む（不正なら -1）
func _read_port() -> int:
	var text := _port_edit.text.strip_edges()
	if not text.is_valid_int():
		return -1
	var port := text.to_int()
	return port if port >= 1024 and port <= 65535 else -1

## このマシンのIPv4アドレス（ホストが参加者に伝える用）。[ラベル, IP] の配列で返す
func _local_address_list() -> Array:
	var result: Array = []
	for ip in IP.get_local_addresses():
		if ip.contains(":") or ip.begins_with("127.") or ip.begins_with("169.254."):
			continue
		result.append([_address_label(ip), ip])
	if result.is_empty():
		result.append(["ローカル", "不明（ipconfig で確認）"])
	return result

## IPアドレスを「ラベル：」と入力欄の行で並べる（入力欄は読み取り専用。選んでコピーできる）
func _show_ip_lines(lines: Array) -> void:
	for child in _ip_lines.get_children():
		child.queue_free()
	for line in lines:
		var row := HBoxContainer.new()
		var label := _make_label("%s：" % line[0])
		label.custom_minimum_size = Vector2(110, 0)
		row.add_child(label)
		var edit := LineEdit.new()
		edit.text = line[1]
		edit.editable = false
		edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(edit)
		_ip_lines.add_child(row)

## IPv4 アドレスの種類を、番号から推定する（確実ではない目安）
func _address_label(ip: String) -> String:
	if ip.begins_with("192.168.") or ip.begins_with("10."):
		return "ローカル"
	if ip.begins_with("172."):
		var second := ip.split(".")[1].to_int()
		if second >= 16 and second <= 31:
			return "仮想・VPN"
	if ip.begins_with("100."):
		return "VPN"
	return "その他"
