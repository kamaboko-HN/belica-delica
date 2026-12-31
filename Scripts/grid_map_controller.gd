extends GridMap

# マス数は BoardManager が JSON の board_size を読んで generate_grid() に渡す
var grid_width: int = 0   # X方向のマス数
var grid_height: int = 0  # Z方向（奥行き）のマス数

@export_enum("Base Plate:0", "Can Move Plate:1", "Can Shoot Plate:2", "Can Move Can Shoot Plate:3")
var item_id: int = 0      # MeshLibraryに登録したブロックのID

## 盤面の見た目を描くキャンバス。指定すると GridMap は非表示になり、マス管理とクリック判定だけを行う
@export var canvas_board: CanvasBoard

## マスがクリックされた時に発火するシグナル（クリックされた Vector2i 座標を送る）
signal cell_clicked(grid_pos: Vector2i)
## 盤面の外（何もない場所）がクリックされた時に発火するシグナル
signal background_clicked

######################################
## クリック検知						##
######################################

func _unhandled_input(event: InputEvent) -> void:
	# 左クリックイベントの判定
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		
		var clicked_pos = get_clicked_grid_position(event.position)
		print(clicked_pos)
		
		# 盤面内の有効なマスがクリックされていればシグナルを送信
		if clicked_pos != Vector2i(-1, -1):
			print("クリックされたマス座標: ", clicked_pos)
			cell_clicked.emit(clicked_pos)
		else:
			background_clicked.emit()

## マウス位置からクリックされた GridMap マス座標 (Vector2i) を取得する関数
func get_clicked_grid_position(mouse_position: Vector2) -> Vector2i:
	# 現在アクティブ（current == true）なカメラをビューポートから自動取得
	var camera = get_viewport().get_camera_3d()
	print("processed debug")
	if camera == null:
		return Vector2i(-1, -1)

	# 1. カメラからのレイ（光線）を作成
	var ray_length = 1000.0
	var from = camera.project_ray_origin(mouse_position)
	var to = from + camera.project_ray_normal(mouse_position) * ray_length

	# 2. 3D物理空間でレイキャストを実行
	var space_state = get_world_3d().direct_space_state
	var query = PhysicsRayQueryParameters3D.create(from, to)
	var result = space_state.intersect_ray(query)
	print(result)

	# 3. 衝突箇所があれば GridMap 組み込みの local_to_map() でセル座標に変換
	if result and result.has("position"):
		var local_pos = to_local(result.position)
		var cell_3d = local_to_map(local_pos)
		
		# 盤面サイズ内かどうかの判定
		if cell_3d.x >= 0 and cell_3d.x < grid_width and cell_3d.z >= 0 and cell_3d.z < grid_height:
			return Vector2i(cell_3d.x, cell_3d.z)

	return Vector2i(-1, -1)

######################################
## グリッドの操作関数					##
######################################

## 指定したサイズ（width x height）でグリッド状にブロックを敷き詰める関数
func generate_grid(width: int, height: int) -> void:
	clear() # 既存の配置をすべて削除
	grid_width = width
	grid_height = height

	for x in range(grid_width):
		for z in range(grid_height):
			# 0 から始まるループインデックスからオフセットを引く
			var grid_x: int = x
			var grid_z: int = z
			
			var cell_pos = Vector3i(grid_x, 0, grid_z)
			set_cell_item(cell_pos, item_id)

	if is_instance_valid(canvas_board):
		visible = false
		canvas_board.global_transform = global_transform
		canvas_board.build(Vector2i(width, height), cell_size)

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
		if is_instance_valid(canvas_board):
			canvas_board.set_cell(Vector2i(cell_pos.x, cell_pos.z), item_id)
	


	
