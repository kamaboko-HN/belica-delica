extends Node3D

@export_category("Game Settings")
@export var turn_player: Dictionary = {"player1": true, "player2": false}
const INITIAL_CONTROL_POINT := 9 # 開始時の CP（両プレイヤー共通）
const KILL_CP_REWARD := 1 # 敵を撃破するたびに得る CP
const MAX_CONTROL_POINT := 9 # CP の上限
const CP_RECOVERY_PER_TURN := 9 # ターン開始時に回復する CP（上限まで）
var initial_unit_count: Dictionary = {"player1": 0, "player2": 0} # 開始時の各プレイヤーのコマ数（勝利判定の基準）
var unit_controll_point: Dictionary = {"player1": 0, "player2": 0}
var remaining_unit_count: Dictionary = {"player1": 0, "player2": 0} # 盤面上の残存兵数
var is_game_over: bool = false
var match_started: bool = false # ツリー選択が終わり、対局が始まっているか
var selected_trees: Dictionary = {"player1": "", "player2": ""} # 各プレイヤーが使うカードツリーのID
var turn_count: int = 1 # ゲーム開始からの通算ターン数（ターンチェンジごとに +1）

# カメラもプレイヤー名をキーにして辞書で管理するとスッキリします
@onready var player_cameras: Dictionary = {
	"player1": $Player1Camera, # または @export var で指定したカメラ
	"player2": $Player2Camera
}
@onready var board_manager: BoardManager = $BoardManager
@onready var card_manager: CardManager = $CardManager
@onready var unit_controller: Node3D = $Units
@onready var tree_menu: Control = $CanvasLayer/TreeSelectMenu

## 各陣営が選んだカードツリー（両方そろうと対局を始める）
var pending_trees: Dictionary = {"player1": "", "player2": ""}
## 対局の準備（ツリー選択）が始まったことを通知
signal match_begun

## CP が0でもカードを獲得できるため、ターン終了を待っている状態か
var is_waiting_turn_end: bool = false
## ターン終了待ちの状態が変わったことを通知（ターン終了ボタンの表示切り替え用）
signal turn_end_waiting_changed(waiting: bool)

func _ready() -> void:
	add_to_group("game_main")
	_rest_unit_controll_point("player1")
	_rest_unit_controll_point("player2")

	# 陣営を問わず駒が盤面から排除されたら残存兵数をチェック
	board_manager.unit_removed.connect(_on_board_manager_unit_removed)
	update_remaining_unit_count() # 初期配置はBoardManagerの_readyで完了済み
	initial_unit_count = remaining_unit_count.duplicate() # 開始時の数を勝利判定の基準として保存

	# オンライン対戦: 受け取った操作を適用できるよう登録し、起動時の画面（ローカル / ホスト / 参加）を出す
	NetworkSession.bind_game(self)
	NetworkSession.peer_lost.connect(_on_peer_lost)
	if TitleScreen.start_mode == "local":
		# タイトルからローカル対戦を選んだ: 起動時の画面は出さず、すぐツリー選択へ進む
		NetworkSession.close()
		_on_session_ready()
	else:
		var lobby := LobbyMenu.new()
		lobby.allow_local = TitleScreen.start_mode != "multi"
		$CanvasLayer.add_child(lobby)
		lobby.session_ready.connect(_on_session_ready)

func _process(delta: float) -> void:
	if is_game_over:
		return

## 起動時の画面で準備ができた（ローカル、または相手と接続できた）。ツリー選択を始める
func _on_session_ready() -> void:
	tree_menu.begin()

## ツリー選択メニューの対局開始（両方のツリーがそろった）
func start_match(trees: Dictionary) -> void:
	selected_trees = trees.duplicate()
	match_started = true
	card_manager.grant_starting_cards()
	_set_waiting_turn_end(true) # ターン終了はボタンでのみ行う（CP による自動終了は無い）
	card_manager.refresh_available_cards()
	get_tree().paused = false
	_change_player_camera_to_turn_player() # 対局開始時に、自分の陣営のカメラへ切り替える（オンライン）
	match_begun.emit()

## ツリーを選ぶ（陣営ごとに1回。両方そろうと対局を始める）
func select_tree(team: String, tree_id: String) -> bool:
	if match_started or not pending_trees.has(team) or pending_trees[team] != "":
		return false
	pending_trees[team] = tree_id
	if pending_trees["player1"] != "" and pending_trees["player2"] != "":
		start_match(pending_trees)
	return true

###################################
## 操作の適用（ローカル・相手の両方）##
###################################

## このマシンの操作として、行動を適用し、オンラインなら相手にも送る（適用できなければ送らない）
## 戻り値: 適用できたか（apply_command の戻り値）
func submit(cmd: String, args: Array = []) -> Variant:
	var result: Variant = apply_command(cmd, args)
	if result == false:
		return false
	if NetworkSession.is_online:
		NetworkSession.send_command(cmd, args)
	return result

## 操作を盤面に適用する。ローカルの操作も、相手から届いた操作もここで同じように適用する
## 戻り値: 適用できたか
func apply_command(cmd: String, args: Array) -> Variant:
	match cmd:
		"select_tree":
			return select_tree(args[0], args[1])
		"surrender":
			_finish_by_surrender(args[0])
			return true
		"acquire":
			if not card_manager.can_acquire(args[0], args[1]):
				return false
			card_manager.acquire_card(args[0], args[1])
			return true
		"activate":
			if not card_manager.can_activate_card(args[0], args[1]):
				return false
			card_manager.activate_card(args[0], args[1])
			return true
		"end_turn":
			if not is_waiting_turn_end:
				return false
			end_turn(args[0]) # 解決が終わるまで待つ処理なので、ここでは待たずに始めるだけ
			return true
		"move":
			return unit_controller.apply_move(args[0], args[1])
		"rotate":
			return unit_controller.apply_rotate(args[0], args[1])
		"fire":
			return unit_controller.apply_fire(args[0], args[1])
		"cancel":
			return unit_controller.apply_cancel(args[0])
	push_error("未知の操作です: " + cmd)
	return false

## 今このマシンが入力する陣営。オンラインは自分の陣営（手番に関係なく同時に入力する）、オフラインは手番の陣営
func input_team() -> String:
	if NetworkSession.is_online and NetworkSession.local_team != "":
		return NetworkSession.local_team
	return get_current_turn_player()

## 今このマシンの操作として、手番の操作を受け付けられるか（相手の手番・解決中・終了後は false）
func can_act_locally() -> bool:
	if not match_started or is_game_over or is_resolving:
		return false
	if NetworkSession.is_online:
		return not players_ended_turn.has(NetworkSession.local_team)
	return NetworkSession.is_local_team(get_current_turn_player())

## 相手が切断した: 対局を中断し、タイトル（起動時の画面）へ戻すボタンを出す
func _on_peer_lost() -> void:
	if is_game_over:
		return
	get_tree().paused = false
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.add_theme_constant_override("separation", 16)
	layer.add_child(box)
	var message := Label.new()
	message.text = "相手が切断しました"
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.add_theme_font_size_override("font_size", 40)
	box.add_child(message)
	var back := Button.new()
	back.text = "タイトルへ戻る"
	back.custom_minimum_size = Vector2(240, 48)
	back.pressed.connect(_return_to_title)
	box.add_child(back)

## 接続を閉じて、起動時の画面からやり直す
func _return_to_title() -> void:
	NetworkSession.close()
	get_tree().paused = false
	get_tree().reload_current_scene()

## プレイヤーに行動できるCPが残っているか
func has_unit_controll_point(player: String) -> bool:
	return unit_controll_point.get(player, 0) >= 1

## ターン終了ボタンから呼ぶ（ターン終了待ちの間のみ有効）
## 今の round（両プレイヤーの1ターンずつ）でターン終了したプレイヤー
var players_ended_turn: Array[String] = []
## 行動キューの解決中に行動している陣営（撃破の加点先の判定に使う）
var acting_player: String = ""

func end_turn(team: String = "") -> void:
	if not is_waiting_turn_end:
		return
	if team == "":
		team = get_current_turn_player()
	if players_ended_turn.has(team):
		return
	players_ended_turn.append(team)
	# オンラインは両者が同時に入力するので、相手がターン終了するまで待つ（解決も手番の切り替えも、両者そろってから）
	if NetworkSession.is_online and players_ended_turn.size() < 2:
		return
	# 両プレイヤーがターン終了したら、登録された行動を順に解決する（解決が終わるまで待つ）
	if players_ended_turn.size() >= 2:
		players_ended_turn.clear()
		_set_waiting_turn_end(false)
		is_resolving = true
		resolving_actions.emit()
		while is_resolving:
			await get_tree().process_frame
	change_turn_player()

## 行動キューを解決中か（解決中は入力を受け付けず、ターンも切り替えない）
var is_resolving: bool = false

## 両プレイヤーがターン終了し、行動を解決する直前
signal resolving_actions

func _set_waiting_turn_end(waiting: bool) -> void:
	if is_waiting_turn_end == waiting:
		return
	is_waiting_turn_end = waiting
	turn_end_waiting_changed.emit(waiting)

## 現在のターンプレイヤーを取得
func get_current_turn_player() -> String:
	var player_names = turn_player.keys()
	
	for name in player_names:
		if turn_player[name] == true:
			return name  # 見つかったら直接返す
			
	return "None"  # 見つからなかった場合のデフォルト値

## ターンを切り替える関数
signal turn_changed(player: String)

func change_turn_player() -> void:
	if is_game_over:
		return

	_set_waiting_turn_end(false)

	# 現在のプレイヤーを見つけ、反転させる
	var player_names = turn_player.keys() # ["player1", "player2"]
	var current_index = -1
	
	for i in range(player_names.size()):
		if turn_player[player_names[i]] == true:
			current_index = i
			break
			
	if current_index != -1:
		# 現在のプレイヤーを false に
		turn_player[player_names[current_index]] = false
		
		# 次のプレイヤー（最後のプレイヤーなら最初に戻る % 演算子を活用）
		var next_index = (current_index + 1) % player_names.size()
		turn_player[player_names[next_index]] = true
		
	turn_count += 1
	_change_player_camera_to_turn_player()
	if NetworkSession.is_online:
		for player in unit_controll_point.keys():
			_recover_control_point(player) # 同時入力のオンラインは、両陣営が毎ラウンド回復する
	else:
		_recover_control_point(get_current_turn_player()) # 新しいターンプレイヤーの CP を回復（上限まで）
	_set_waiting_turn_end(true) # ターン終了はボタンでのみ行う（CP による自動終了は無い）
	update_remaining_unit_count()
	turn_changed.emit(get_current_turn_player())

## カメラを、このマシンで見る陣営に合わせる関数（オンラインは自分の陣営に固定、オフラインは手番の陣営）
func _change_player_camera_to_turn_player() -> void:
	var viewer := get_viewer_team()
	for player_name in player_cameras.keys():
		player_cameras[player_name].current = player_name == viewer

## このマシンで画面を見る陣営。オンラインでは自分の陣営に固定（手番に関係なく）、オフラインでは手番の陣営
func get_viewer_team() -> String:
	if NetworkSession.is_online and NetworkSession.local_team != "":
		return NetworkSession.local_team
	return get_current_turn_player()

## CP が変わったことを通知（CP 表示の更新用）
signal control_point_changed(player: String, point: int)

## 登録を取り消した行動の CP を返す（上限 MAX_CONTROL_POINT まで）
func refund_unit_controll_point(player: String, amount: int = 1) -> void:
	if player in unit_controll_point.keys():
		unit_controll_point[player] = mini(unit_controll_point[player] + amount, MAX_CONTROL_POINT)
		control_point_changed.emit(player, unit_controll_point[player])

## ターン開始時の CP 回復（上限 MAX_CONTROL_POINT まで）
func _recover_control_point(player: String) -> void:
	if player in unit_controll_point.keys():
		unit_controll_point[player] = mini(unit_controll_point[player] + CP_RECOVERY_PER_TURN, MAX_CONTROL_POINT)
		control_point_changed.emit(player, unit_controll_point[player])

## プレイヤーのユニットコントロールポイントをリセット
func _rest_unit_controll_point(player: String) -> void:
	if player in unit_controll_point.keys():
		unit_controll_point[player] = INITIAL_CONTROL_POINT
		control_point_changed.emit(player, unit_controll_point[player])
	else:
		return

## プレイヤーのユニットコントロールポイントを消費（1未満になると _process でターンチェンジ）
func consume_unit_controll_point(player: String, amount: int = 1) -> void:
	if player in unit_controll_point.keys():
		unit_controll_point[player] -= amount
		control_point_changed.emit(player, unit_controll_point[player])

## 残存兵数の更新を通知
signal remaining_unit_count_changed(remaining_unit_count: Dictionary)

## 現在の盤面から各プレイヤーの残存兵数をチェック
func update_remaining_unit_count() -> void:
	for player in remaining_unit_count.keys():
		remaining_unit_count[player] = board_manager.count_units(player)
	remaining_unit_count_changed.emit(remaining_unit_count)

## 負けるまで、あと何体減ると負けか（0なら負け）。勝利判定と同じ基準（開始時の半数以下で負け）
func units_until_defeat(player: String) -> int:
	var threshold: int = floori(initial_unit_count[player] / 2.0)
	return maxi(0, remaining_unit_count[player] - threshold)

func _on_board_manager_unit_removed(unit: Node) -> void:
	# 敵ユニットの撃破（盤外への押し出しを含む）で、撃破した陣営が CP を得る
	# 解決中は行動した陣営（acting_player）が撃破者。解決中でなければターンプレイヤー
	var attacker: String = acting_player if acting_player != "" else get_current_turn_player()
	if unit.get("team") != attacker and unit_controll_point.has(attacker):
		unit_controll_point[attacker] = mini(unit_controll_point[attacker] + KILL_CP_REWARD, MAX_CONTROL_POINT)
		control_point_changed.emit(attacker, unit_controll_point[attacker])
	update_remaining_unit_count()
	check_victory()

## 勝利を通知
signal game_won(winner: String)

## 勝利条件のチェック（相手の残存兵数が、開始時の半数以下になったら勝利。端数は切り捨て）
func check_victory() -> void:
	if is_game_over:
		return

	for player in remaining_unit_count.keys():
		var opponent := _get_opponent(player)
		var threshold: int = floori(initial_unit_count[opponent] / 2.0)
		if remaining_unit_count[opponent] <= threshold:
			is_game_over = true
			_set_waiting_turn_end(false)
			game_won.emit(player)
			return

## 降参: 自分の側が負け。相手にも伝えて、両方で同じ結果にする
## ローカル（1台）では、今の手番のプレイヤーが負けになる
func surrender() -> void:
	if is_game_over or not match_started:
		return
	var loser := NetworkSession.local_team if NetworkSession.is_online else get_current_turn_player()
	NetworkSession.send_command("surrender", [loser])
	_finish_by_surrender(loser)


func _finish_by_surrender(loser: String) -> void:
	if is_game_over:
		return
	is_game_over = true
	_set_waiting_turn_end(false)
	game_won.emit(_get_opponent(loser))

## 相手プレイヤーを取得
func _get_opponent(player: String) -> String:
	for player_name in turn_player.keys():
		if player_name != player:
			return player_name
	return "None"
