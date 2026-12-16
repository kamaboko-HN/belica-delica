extends SceneTree

## オンライン対戦の動作確認用（ヘッドレスで2プロセス起動する）
## 実行例（2つのターミナルで、ホストを先に起動する）:
##   godot --headless --path . --script res://tests/net_smoke_test.gd -- host
##   godot --headless --path . --script res://tests/net_smoke_test.gd -- join
## 接続 → ツリー選択 → 1手目（player1の移動）→ 2手目（player2の移動）→ 解決後の盤面を両側で比べる。
## 両側の "DIGEST" の行が同じなら、盤面は同期できている。

const PORT := 7788
const TIMEOUT := 40.0

var _role := "join"
var _game: Node
var _step := 0
var _timer := 0.0
var _tree_id := ""
var _done := false
var _net: Node # オートロードの NetworkSession（--script では名前で直接参照できないので取得する）

func _initialize() -> void:
	_role = "host" if "host" in OS.get_cmdline_user_args() else "join"
	var main: Node = load("res://Scenes/main.tscn").instantiate()
	root.add_child(main)
	_net = root.get_node("NetworkSession")

	var trees: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://Data/card_trees.json"))
	_tree_id = trees["trees"][0]["id"]
	print("[%s] start" % _role)

func _process(delta: float) -> bool:
	if _game == null:
		var found := get_nodes_in_group("game_main")
		if found.is_empty():
			return false
		_game = found[0]
	if _done:
		return true
	_timer += delta
	if _timer > TIMEOUT:
		print("[%s] TIMEOUT at step %d" % [_role, _step])
		quit(1)
		return true

	match _step:
		0: # 接続（少し待ってから、ホストは待ち受け・参加者は接続）
			if _timer < 1.0:
				return false
			var err: int = _net.host(PORT) if _role == "host" else _net.join("127.0.0.1", PORT)
			print("[%s] connect err=%d" % [_role, err])
			_step = 1
		1: # ツリー選択が始まったら、自分の陣営のツリーを選ぶ
			if not _game.tree_menu.visible:
				return false
			_game.submit("select_tree", [_net.local_team, _tree_id])
			print("[%s] selected tree (%s)" % [_role, _net.local_team])
			_step = 2
		2: # 両方のツリーがそろうと対局が始まる
			if not _game.match_started:
				return false
			print("[%s] match started, turn=%s" % [_role, _game.get_current_turn_player()])
			_step = 3
		3: # player1 の手番: ホストが移動を登録し、ターン終了
			if _game.get_current_turn_player() != "player1":
				return false
			if _role == "host":
				_register_first_legal_move("player1")
				print("[%s] host can_act=%s" % [_role, _game.can_act_locally()])
				_game.submit("end_turn")
			else:
				print("[%s] client can_act (should be false)=%s" % [_role, _game.can_act_locally()])
			_step = 4
		4: # player2 の手番: 参加者が移動を登録し、ターン終了（両方そろうと解決）
			if _game.get_current_turn_player() != "player2" or _game.is_resolving:
				return false
			if _role == "join":
				_register_first_legal_move("player2")
				print("[%s] client can_act=%s" % [_role, _game.can_act_locally()])
				_game.submit("end_turn")
			_step = 5
		5: # 解決が終わるまで待つ（両側とも、ターンが player1 に戻る）
			if _game.is_resolving or _game.get_current_turn_player() != "player1":
				return false
			print("DIGEST[%s] %s" % [_role, _digest()])
			print("[%s] turn=%d cp1=%d cp2=%d units=%d" % [_role, _game.turn_count,
				_game.unit_controll_point["player1"], _game.unit_controll_point["player2"],
				_game.board_manager.count_units("player1") + _game.board_manager.count_units("player2")])
			print("[%s] SMOKE TEST PASSED" % _role)
			_done = true
			_net.close()
	return false

## 指定した陣営の駒で、最初に移動できる（空きマスへ動ける）手を1つ登録する
func _register_first_legal_move(team: String) -> void:
	var board = _game.board_manager
	var units: Array = board.grid_data.values()
	for unit in units:
		if not is_instance_valid(unit) or unit.team != team:
			continue
		var valid: Array[Vector2i] = _game.unit_controller.get_selected_unit_valid_move_positions(unit)
		var status: Dictionary = board.evaluate_move_positions(unit, valid, false)
		for target in status.keys():
			if status[target] == BoardManager.GridStatus.Movable:
				var ok = _game.submit("move", [unit.grid_pos, target])
				print("[%s] %s move %s -> %s ok=%s" % [_role, team, unit.grid_pos, target, ok])
				return
	print("[%s] %s has no legal move" % [_role, team])

## 盤面と資源の要約（両側で一致するかを比べる用）
func _digest() -> String:
	var parts: Array[String] = []
	var keys: Array = _game.board_manager.grid_data.keys()
	keys.sort()
	for key in keys:
		var unit = _game.board_manager.grid_data[key]
		if is_instance_valid(unit):
			parts.append("%s|%s|%s|%d" % [key, unit.team, unit.type, roundi(unit.rotation_degrees.y)])
	parts.append("cp1=%d cp2=%d turn=%d" % [_game.unit_controll_point["player1"], _game.unit_controll_point["player2"], _game.turn_count])
	return str("; ".join(parts).hash())
