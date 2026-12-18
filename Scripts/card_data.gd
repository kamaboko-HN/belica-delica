@tool
class_name CardData
extends Resource

# カード1枚分のデータ。インスペクターで編集し、CardView で表示する。効果もここに持つ

enum Usage {
	PASSIVE,    # 永続パッシブ
	ONE_TIME,   # 使い切り
	ACTIVATION, # 発動型（1CPを消費して発動、1ターンに1回）※保存データは番号で記録されるため末尾に追加
}

# 陣形の1マス分の指定 ※保存データは番号で記録されるため、並び順を変えず末尾に追加すること
enum FormationCell {
	NULL,              # 何があってもよい
	EMPTY,             # 空きマス
	ALLIES_ANY_UNIT,   # 味方（兵科問わず）
	ALLIES_INFANTRY,   # 味方歩兵
	ALLIES_CAVALRY,    # 味方騎兵
	ALLIES_ARTILLERY,  # 味方砲兵
	ENEMIES_ANY_UNIT,  # 敵（兵科問わず）
	ENEMIES_INFANTRY,  # 敵歩兵
	ENEMIES_CAVALRY,   # 敵騎兵
	ENEMIES_ARTILLERY, # 敵砲兵
}

# 陣形の駒の向き（陣営から見た前後左右）※保存データは番号で記録されるため、並び順を変えず末尾に追加すること
enum Facing {
	FRONT, # 前
	BACK,  # 後
	LEFT,  # 左
	RIGHT, # 右
}

# 値が変わるたびに emit_changed() し、エディタ上の CardView のプレビューを更新する
@export var card_id: String = "":
	set(value):
		card_id = value
		emit_changed()
@export var title: String = "":
	set(value):
		title = value
		emit_changed()
@export_multiline var description: String = "":
	set(value):
		description = value
		emit_changed()
@export var image: Texture2D:
	set(value):
		image = value
		emit_changed()
@export_range(1, 2) var rank: int = 1:
	set(value):
		rank = value
		emit_changed()
@export var usage: Usage = Usage.PASSIVE:
	set(value):
		usage = value
		emit_changed()
@export_enum("Infantry", "Cavalry", "Artillery", "All") var target_unit: String = "Infantry":
	set(value):
		target_unit = value
		emit_changed()
## 3x3 の陣形（左上から右へ、1行目が前列）。要素数は9。空配列の場合は陣形なし（獲得不可）
@export var formation: Array[FormationCell] = [
	FormationCell.NULL, FormationCell.NULL, FormationCell.NULL,
	FormationCell.NULL, FormationCell.NULL, FormationCell.NULL,
	FormationCell.NULL, FormationCell.NULL, FormationCell.NULL,
]:
	set(value):
		formation = value
		emit_changed()
## カードの効果。1要素は {"type": ..., "target_unit": ..., ...} の辞書
## type: add_move_vectors / add_firing_coordinates / override_firing_coordinates / set_unit_flag
@export var effects: Array[Dictionary] = []:
	set(value):
		effects = value
		emit_changed()

## 陣形の各マスの駒の向き（formation と同じ並び）。向きを使うマス（味方・敵）だけ参照する。未設定は FRONT
@export var starts_acquired: bool = false # 対局開始時から取得済みにする（CP を使わない）

@export var formation_facing: Array[Facing] = []:
	set(value):
		formation_facing = value
		emit_changed()

## 陣形を 3x3 の文字列配列（"AlliesInfantry" など）に変換。陣形なしの場合は空配列
func get_formation_tokens() -> Array:
	var tokens: Array = []
	if formation.is_empty():
		return tokens
	for row in range(3):
		var row_tokens: Array[String] = []
		for col in range(3):
			var index = row * 3 + col
			var cell: FormationCell = formation[index] if index < formation.size() else FormationCell.NULL
			var token := formation_cell_to_token(cell)
			# 味方・敵のマスには向きを付ける（null と empty は向きに関係なし）
			if cell != FormationCell.NULL and cell != FormationCell.EMPTY:
				var facing: Facing = formation_facing[index] if index < formation_facing.size() else Facing.FRONT
				token += ":" + facing_to_token(facing)
			row_tokens.append(token)
		tokens.append(row_tokens)
	return tokens

## 陣形の文字列 → FormationCell（不明な文字列は NULL）
static func token_to_formation_cell(token: String) -> FormationCell:
	for cell in FormationCell.values():
		if formation_cell_to_token(cell) == token:
			return cell
	return FormationCell.NULL

static func facing_to_token(facing: Facing) -> String:
	match facing:
		Facing.BACK: return "Back"
		Facing.LEFT: return "Left"
		Facing.RIGHT: return "Right"
	return "Front"

static func formation_cell_to_token(cell: FormationCell) -> String:
	match cell:
		FormationCell.EMPTY: return "Empty"
		FormationCell.ALLIES_ANY_UNIT: return "AlliesAnyUnit"
		FormationCell.ALLIES_INFANTRY: return "AlliesInfantry"
		FormationCell.ALLIES_CAVALRY: return "AlliesCavalry"
		FormationCell.ALLIES_ARTILLERY: return "AlliesArtillery"
		FormationCell.ENEMIES_ANY_UNIT: return "EnemiesAnyUnit"
		FormationCell.ENEMIES_INFANTRY: return "EnemiesInfantry"
		FormationCell.ENEMIES_CAVALRY: return "EnemiesCavalry"
		FormationCell.ENEMIES_ARTILLERY: return "EnemiesArtillery"
	return "Null"
