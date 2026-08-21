extends GridMap

@export_group("Grid Settings")
@export var grid_width: int = 11   # X方向のマス数
@export var grid_height: int = 9  # Z方向（奥行き）のマス数

@export_enum("Base Plate:0", "Can Move Plate:1", "Can Shoot Plate:2", "Can Move Can Shoot Plate:3")
var item_id: int = 0      # MeshLibraryに登録したブロックのID

func _ready() -> void:
	# 最初に全消去してきれいに並べ直す
	generate_grid()

## 指定した範囲にグリッド状にブロックを敷き詰める関数
func generate_grid() -> void:
	clear() # 既存の配置をすべて削除
	
	for x in range(grid_width):
		for z in range(grid_height):
			# 0 から始まるループインデックスからオフセットを引く
			var grid_x: int = x
			var grid_z: int = z
			
			var cell_pos = Vector3i(grid_x, 0, grid_z)
			set_cell_item(cell_pos, item_id)

## 特定の座標のブロックを取り除く関数
func remove_box(cell_pos: Vector3i) -> void:
	# INVALID_CELL_ITEM (-1) を指定すると削除になる
	set_cell_item(cell_pos, INVALID_CELL_ITEM)
	
## 指定グリッドのブロックを指定ブロックに変更
func change_box(cell_pos: Vector3i, item_id: int) -> void:
	if get_cell_item(cell_pos) == -1:
		return
	else:
		set_cell_item(cell_pos, item_id)
	


	
