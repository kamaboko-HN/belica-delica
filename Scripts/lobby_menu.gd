class_name LobbyMenu
extends Control

## 起動時の画面: ローカル対戦（1台で両方操作）・ホストする（リッスンサーバー）・参加する（IPアドレス指定）
## 対局の準備ができたら session_ready を出す（ローカルは押した時点、オンラインは相手と接続できた時点は NetworkSession.session_started）
## 入力中は盤面を操作させないため、全面に敷いた Control で入力を受け止める

signal session_ready

const DEFAULT_PORT := 7777

var _panel: PanelContainer
var _port_edit: LineEdit
var _address_edit: LineEdit
var _status: Label
var _menu_box: VBoxContainer
var _cancel_button: Button
var _finished := false # 対局の準備へ進んだか（二重に進まないように）

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	_panel = PanelContainer.new()
	add_child(_panel)
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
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

	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_status)

	_cancel_button = _make_button("キャンセル")
	_cancel_button.pressed.connect(_on_cancel_pressed)
	_cancel_button.hide()
	root.add_child(_cancel_button)

	NetworkSession.session_started.connect(_on_session_started)
	NetworkSession.session_failed.connect(_on_session_failed)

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
	_status.text = "参加者を待っています\nIPアドレス: %s\nポート: %d" % [_local_addresses_text(), port]
	_show_waiting()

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

func _on_cancel_pressed() -> void:
	NetworkSession.close()
	_status.text = ""
	_menu_box.show()
	_cancel_button.hide()

func _on_session_failed(reason: String) -> void:
	_status.text = reason
	_menu_box.show()
	_cancel_button.hide()

## 接続待ち・接続中の表示（ほかのボタンは押せないようにする）
func _show_waiting() -> void:
	_menu_box.hide()
	_cancel_button.show()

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

## このマシンのIPv4アドレス（ホストが参加者に伝える用）
func _local_addresses_text() -> String:
	var shown := ""
	for ip in IP.get_local_addresses():
		if ip.contains(":") or ip.begins_with("127.") or ip.begins_with("169.254."):
			continue
		shown += ("" if shown == "" else ", ") + ip
	return shown if shown != "" else "不明（ipconfig で確認）"
