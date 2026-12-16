extends Node3D

@export_category("Game Settings")
@export var turn_player: Dictionary = {"player1": true, "player2": false}
const INITIAL_CONTROL_POINT := 5 # 開始時の CP（両プレイヤー共通）
const KILL_CP_REWARD := 1 # 敵を撃破するたびに得る CP
const MAX_CONTROL_POINT := 5 # CP の上限
const CP_RECOVERY_PER_TURN := 5 # ターン開始時に回復する CP（上限まで）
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

func _process(delta: float) -> void:
	if is_game_over:
		return


## ツリー選択メニューから呼ぶ。選ばれたツリーで対局を始める（一時停止を解除）
func start_match(trees: Dictionary) -> void:
	selected_trees = trees.duplicate()
	match_started = true
	_set_waiting_turn_end(true) # ターン終了はボタンでのみ行う（CP による自動終了は無い）
	card_manager.refresh_available_cards()
	get_tree().paused = false

## プレイヤーに行動できるCPが残っているか
func has_unit_controll_point(player: String) -> bool:
	return unit_controll_point.get(player, 0) >= 1

## ターン終了ボタンから呼ぶ（ターン終了待ちの間のみ有効）
## 今の round（両プレイヤーの1ターンずつ）でターン終了したプレイヤー
var players_ended_turn: Array[String] = []
## 行動キューの解決中に行動している陣営（撃破の加点先の判定に使う）
var acting_player: String = ""

func end_turn() -> void:
	if not is_waiting_turn_end:
		return
	players_ended_turn.append(get_current_turn_player())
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
	_recover_control_point(get_current_turn_player()) # 新しいターンプレイヤーの CP を回復（上限まで）
	_set_waiting_turn_end(true) # ターン終了はボタンでのみ行う（CP による自動終了は無い）
	update_remaining_unit_count()
	turn_changed.emit(get_current_turn_player())

## カメラを現在のターンプレイヤーに合わせる関数
func _change_player_camera_to_turn_player() -> void:
	for player_name in turn_player:
		# ターン中のプレイヤーのカメラだけを true にし、それ以外を false に設定
		if player_cameras.has(player_name):
			player_cameras[player_name].current = turn_player[player_name]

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

## 相手プレイヤーを取得
func _get_opponent(player: String) -> String:
	for player_name in turn_player.keys():
		if player_name != player:
			return player_name
	return "None"
