extends Node

## オンライン対戦（リッスンサーバー）の通信を担当する Autoload
## ホストが player1、参加者が player2 を操作する。対戦は1手番ずつ交互に進むので、
## 手番の人が行った操作（行動の登録・獲得・ターン終了など）を相手にも送り、両側で同じ順序で適用する。
## 両側の盤面は同じ操作列から同じ結果になる（決定的）。乱数は使わない。

const DEFAULT_PORT := 7777
const MAX_CLIENTS := 1 # 対戦は2人。参加者は1人だけ受け付ける

## 相手と接続できた（ホストは参加者が入ったとき、参加者はホストへ接続できたとき）
signal session_started
## 接続に失敗した
signal session_failed(reason: String)
## 対戦中に相手が切断した
signal peer_lost
## 相手が選んだ選択肢（カードの移動・追撃など）が届いた
signal _choice_arrived

## オンライン対戦中か（オフラインの1台対戦では false）
var is_online: bool = false
## このマシンが操作する陣営（オンラインのみ）。オフラインでは空（両陣営をこのマシンで操作する）
var local_team: String = ""

var _remote_choices: Array[int] = []
## 受け取った操作を適用する先（game_manager）
var _game: Node = null
# UPnP（ルーターのポート自動開放）。ホスト時に使い、終了時に開放したポートを閉じる
var _upnp: UPNP = null
var _mapped_port: int = -1

func _ready() -> void:
	# ツリー選択などで一時停止中も、通信の受信と切断の検知は止めない
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

## 受け取った操作を適用する game_manager を登録する（game_manager の _ready から呼ぶ）
func bind_game(game: Node) -> void:
	_game = game

## ホストとして待ち受ける（この側は player1）
func host(port: int = DEFAULT_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	is_online = true
	local_team = "player1"
	return OK

## 参加者としてホストへ接続する（この側は player2）。接続の結果は session_started / session_failed で届く
func join(address: String, port: int = DEFAULT_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	is_online = true
	local_team = "player2"
	return OK

## 接続を閉じて、オフラインの状態に戻す
func close() -> void:
	_remove_port_mapping()
	is_online = false
	local_team = ""
	_remote_choices.clear()
	multiplayer.multiplayer_peer = null

## ルーターの UPnP で、ポート（UDP）を自動で開放する。成功すると外部IPアドレスを返す（失敗時は空文字と理由）
## 数秒かかるため、呼び出し側は表示を出してから呼ぶ
func open_port_mapping(port: int) -> Dictionary:
	_remove_port_mapping()
	_upnp = UPNP.new()
	var discover_result := _upnp.discover(2000, 2, "InternetGatewayDevice")
	if discover_result != UPNP.UPNP_RESULT_SUCCESS:
		return {"ok": false, "address": "", "reason": "ルーターが見つかりません（UPnP が無効の可能性）"}
	var gateway := _upnp.get_gateway()
	if gateway == null or not gateway.is_valid_gateway():
		return {"ok": false, "address": "", "reason": "UPnP 対応のルーターが見つかりません"}
	var map_result := _upnp.add_port_mapping(port, port, "belica-delica", "UDP", 0)
	if map_result != UPNP.UPNP_RESULT_SUCCESS:
		return {"ok": false, "address": "", "reason": "ポートの開放に失敗しました（エラー %d）" % map_result}
	_mapped_port = port
	return {"ok": true, "address": _upnp.query_external_address(), "reason": ""}

## 開放したポートを閉じる（ホストを終了したとき）
func _remove_port_mapping() -> void:
	if _upnp != null and _mapped_port >= 0:
		_upnp.delete_port_mapping(_mapped_port, "UDP")
	_mapped_port = -1

## この陣営の操作を、このマシンでできるか（オフラインなら常に true）
func is_local_team(team: String) -> bool:
	return not is_online or team == local_team

## 操作を相手に送る（接続中のオンラインのときだけ）
func send_command(cmd: String, args: Array) -> void:
	if not _is_connected():
		return
	rpc("_receive_command", cmd, args)

## 選ばれた選択肢（移動か射撃か、追撃の前進、回転など）の番号を相手に送る
func send_choice(index: int) -> void:
	if not _is_connected():
		return
	rpc("_receive_choice", index)

## 相手が選んだ番号が届くまで待つ（届いていれば、そのまま受け取る）
func wait_remote_choice() -> int:
	while _remote_choices.is_empty():
		await _choice_arrived
	return _remote_choices.pop_front()

func _is_connected() -> bool:
	return is_online and multiplayer.multiplayer_peer != null \
		and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

@rpc("any_peer", "call_remote", "reliable")
func _receive_command(cmd: String, args: Array) -> void:
	if _game == null:
		push_error("受け取った操作を適用できません（game_manager が未登録）: " + cmd)
		return
	var ok = _game.apply_command(cmd, args)
	if ok == false:
		# 両側の盤面がずれている可能性がある（同じ操作で同じ結果になるはず）
		push_error("相手の操作を適用できませんでした（盤面のずれの可能性）: " + cmd + " " + str(args))

@rpc("any_peer", "call_remote", "reliable")
func _receive_choice(index: int) -> void:
	_remote_choices.append(index)
	_choice_arrived.emit()

func _on_peer_connected(_id: int) -> void:
	# ホストは参加者が入ったときに、対局の準備を始める（参加者は接続完了の通知で始める）
	if is_online and multiplayer.is_server():
		session_started.emit()

func _on_connected_to_server() -> void:
	if is_online:
		session_started.emit()

func _on_connection_failed() -> void:
	if is_online:
		close()
		session_failed.emit("接続できませんでした")

func _on_peer_disconnected(_id: int) -> void:
	if is_online:
		peer_lost.emit()

func _on_server_disconnected() -> void:
	if is_online:
		peer_lost.emit()
