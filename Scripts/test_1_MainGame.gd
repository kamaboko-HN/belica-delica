extends Node3D


# main_game.gd など

@export var camera: Camera3D
@export var grid_map: GridMap
@export var board_manager: BoardManager

var selected_unit: Node = null # 現在選択中のコマ

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var mouse_pos = event.position
		var ray_origin = camera.project_ray_origin(mouse_pos)
		var ray_end = ray_origin + camera.project_ray_normal(mouse_pos) * 1000.0
		
		# 3D空間の衝突判定を行う
		var space_state = camera.get_world_3d().direct_space_state
		var query = PhysicsRayQueryParameters3D.create(ray_origin, ray_end)
		var result = space_state.intersect_ray(query)
		
		if result:
			# クリックした位置のマス目座標を取得
			var grid_pos = board_manager.get_grid_pos_from_world(result.position)
			handle_cell_click(grid_pos)

func handle_cell_click(grid_pos: Vector2i) -> void:
	var clicked_unit = board_manager.get_unit_at(grid_pos)
	
	if selected_unit == null:
		# コマの選択
		if clicked_unit and clicked_unit.is_player_owner:
			selected_unit = clicked_unit
			print("コマを選択:", selected_unit.unit_type)
	else:
		# 選択済みの場合 ➔ 移動または攻撃の試行
		if board_manager.can_move(selected_unit, grid_pos):
			board_manager.move_unit(selected_unit, grid_pos)
			selected_unit = null # 選択解除
		else:
			# 選択解除または別の自駒への切り替え
			selected_unit = clicked_unit
