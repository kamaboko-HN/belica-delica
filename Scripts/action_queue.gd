extends RefCounted
class_name ActionQueue

## 行動キュー: 登録された駒の行動（移動・回転）を登録順に保持する
## 1駒につき1行動。登録時に消費した CP は cost に持ち、キャンセル時に返せるようにする

signal changed

enum Type { MOVE, ROTATE, FIRE }

## 各要素: {unit, type, target (MOVE のみ), direction (ROTATE のみ: 1=左, -1=右), cost}
var entries: Array = []

func find_index(unit: Node) -> int:
	for i in range(entries.size()):
		var entry_unit = entries[i]["unit"]
		if is_instance_valid(entry_unit) and entry_unit == unit:
			return i
	return -1

func has_action(unit: Node) -> bool:
	return find_index(unit) != -1

## 指定マスを、同じ陣営の移動先として登録済みか（同じ陣営の重複だけを防ぐ）
## 相手陣営の登録は見えず、衝突は解決時に登録順で処理する
func is_cell_targeted(cell: Vector2i, team: String) -> bool:
	for entry in entries:
		var entry_unit = entry["unit"]
		if not is_instance_valid(entry_unit):
			continue
		if entry["type"] == Type.MOVE and entry["target"] == cell and entry_unit.team == team:
			return true
	return false

## 移動を登録する。駒が既に行動を登録済み、または移動先が登録済みなら false
func add_move(unit: Node3D, target: Vector2i, cost: int) -> bool:
	if has_action(unit) or is_cell_targeted(target, unit.team):
		return false
	# offset は登録時の移動量。解決時は駒の今の位置に足して移動先を求める（押し出された駒は、押された地点から同じ移動量で動く）
	entries.append({"unit": unit, "team": unit.team, "type": Type.MOVE, "target": target, "offset": target - unit.grid_pos, "direction": 0, "cost": cost})
	changed.emit()
	return true

## 回転を登録する。駒が既に行動を登録済みなら false
func add_rotate(unit: Node3D, direction: int, cost: int) -> bool:
	if has_action(unit):
		return false
	entries.append({"unit": unit, "team": unit.team, "type": Type.ROTATE, "target": Vector2i.ZERO, "direction": direction, "cost": cost})
	changed.emit()
	return true

## 射撃を登録する（対象マスは射撃先）。free_fire は連続射撃の0CP射撃か
func add_fire(unit: Node3D, target: Vector2i, cost: int, free_fire: bool) -> bool:
	if has_action(unit):
		return false
	entries.append({"unit": unit, "team": unit.team, "type": Type.FIRE, "target": target, "direction": 0, "cost": cost, "free_fire": free_fire})
	changed.emit()
	return true

## 駒の行動を取り消し、取り消した行動の情報（cost, free_fire など）を返す（登録が無ければ空）
func cancel(unit: Node) -> Dictionary:
	var idx := find_index(unit)
	if idx == -1:
		return {}
	var entry: Dictionary = entries[idx]
	entries.remove_at(idx)
	changed.emit()
	return entry

func clear() -> void:
	entries.clear()
	changed.emit()

## 解決順の並び: 陣営ごとの指示キューから、交互に1件ずつ取り出す（A0, B0, A1, B1, …）
func interleaved_entries() -> Array:
	var order := ["player1", "player2"]
	var per_team: Dictionary = {}
	for team in order:
		per_team[team] = []
	for entry in entries:
		if per_team.has(entry["team"]):
			per_team[entry["team"]].append(entry)

	var longest := 0
	for team in order:
		longest = maxi(longest, per_team[team].size())

	var result: Array = []
	for i in range(longest):
		for team in order:
			if i < per_team[team].size():
				result.append(per_team[team][i])
	return result
