extends Camera3D

@export_category("Player Side Setting")
@export_enum("player1", "player2")
var player: String = "player1"

@export_category("Camera Settings")
@export_group("Move Settings (WASD移動)")
@export var keyboard_move_speed: float = 10.0   # WASD移動の速度

@export_group("Zoom Settings (ズーム)")
@export var zoom_speed: float = 1.0             # インプットマップ用のズーム速度
@export var trackpad_zoom_speed: float = 0.5    # トラックパッド用のズーム速度
@export var min_height: float = 3.0             # 最低高度
@export var max_height: float = 20.0            # 最高高度

@export_group("Move Limit (移動範囲)")
@export var move_margin_cells: float = 1.5     # 盤面の外側へ、カメラがどこまで動けるか（マス数）

@export_group("参照")
@export var grid_map: GridMap
@export var game_main_script:Node3D
# ホイールボタン（中クリック）が押されているかどうかのフラグ
var is_panning: bool = false
var is_positioned: bool = false
# 重ね表示（カードツリーなど）の間は true にして、マウスホイール等のカメラ操作を止める
var input_blocked: bool = false
# ドラッグ開始時に、カーソルの下にあった地面上の点（この点がカーソルの下に留まるように移動する）
var _pan_anchor: Variant = null

func _ready() -> void:
	add_to_group("camera_controllers")

func _process(delta: float) -> void:
	
	# 最初のカメラ位置
	if is_positioned == false:
		if player == "player1":
			global_position.x += float(grid_map.grid_width)/2 * grid_map.cell_size.x
			global_position.z += float(grid_map.grid_height)/2 * grid_map.cell_size.z * 1.5
		elif player == "player2":
			global_position.x += float(grid_map.grid_width)/2 * grid_map.cell_size.x
			global_position.z += float(grid_map.grid_height)/2 * grid_map.cell_size.z * 0.5
		is_positioned = true
	
	# --------------------------------------------------
	# 1. WASD (インプットマップ) による水平移動
	# --------------------------------------------------
	if player == game_main_script.get_viewer_team():
		var input_dir = Vector3.ZERO
	
		if Input.is_action_pressed("MoveCameraToFront"):
			input_dir.z -= 1.0
		if Input.is_action_pressed("MoveCameraToBack"):
			input_dir.z += 1.0
		if Input.is_action_pressed("MoveCameraToLeft"):
			input_dir.x -= 1.0
		if Input.is_action_pressed("MoveCameraToRight"):
			input_dir.x += 1.0

		if input_dir != Vector3.ZERO:
			input_dir = input_dir.normalized()
			var move_vector = (transform.basis.x * input_dir.x + transform.basis.z * input_dir.z)
			move_vector.y = 0.0  # Y方向（高さ）の移動をカット
			global_position += move_vector.normalized() * keyboard_move_speed * delta

	clamp_to_board()

func _unhandled_input(event: InputEvent) -> void:
	if input_blocked:
		return

	# --------------------------------------------------
	# 2. マウスホイール (インプットマップ) によるZoom
	# --------------------------------------------------
	if player == game_main_script.get_viewer_team():
		if event.is_action_pressed("CameraZoomIn"):
			zoom(-zoom_speed)
		elif event.is_action_pressed("CameraZoomOut"):
			zoom(zoom_speed)

	# --------------------------------------------------
	# 3. ホイールボタン (中クリック) によるドラッグ水平移動
	# --------------------------------------------------
		if event is InputEventMouseButton:
			if event.button_index == MOUSE_BUTTON_MIDDLE:
				is_panning = event.pressed
				if is_panning:
					_pan_anchor = _ground_point(event.position)
			
		elif event is InputEventMouseMotion and is_panning:
			# 地面上の同じ点がカーソルの下に留まるように、カメラを水平に動かす（マウスの移動量と地面の移動量が一致する）
			var current: Variant = _ground_point(event.position)
			if current != null and _pan_anchor != null:
				var shift: Vector3 = _pan_anchor - current
				shift.y = 0.0
				global_position += shift
				clamp_to_board()

	# --------------------------------------------------
	# 4. トラックパッドの2本指スクロールによるZoom
	# --------------------------------------------------
		elif event is InputEventPanGesture:
			zoom(event.delta.y * trackpad_zoom_speed)

## 画面上の点（カーソル）が指す地面上の点を返す。地面に届かない（空を向いている）場合は null
func _ground_point(screen_pos: Vector2) -> Variant:
	var origin: Vector3 = project_ray_origin(screen_pos)
	var dir: Vector3 = project_ray_normal(screen_pos)
	var ground_y: float = grid_map.global_position.y if is_instance_valid(grid_map) else 0.0
	return Plane(Vector3.UP, ground_y).intersects_ray(origin, dir)

## 移動範囲の制限: カメラの水平位置を、盤面の外側 move_margin_cells マス分の範囲に収める
func clamp_to_board() -> void:
	if not is_instance_valid(grid_map):
		return
	var limits := get_move_limits()
	global_position.x = clamp(global_position.x, limits.position.x, limits.end.x)
	global_position.z = clamp(global_position.z, limits.position.y, limits.end.y)

## カメラが動ける水平範囲（x, z）。机の大きさの計算にも使う
func get_move_limits() -> Rect2:
	var cell := Vector2(grid_map.cell_size.x, grid_map.cell_size.z)
	var board := Rect2(Vector2.ZERO, Vector2(grid_map.grid_width, grid_map.grid_height) * cell)
	var margin := cell * move_margin_cells
	return board.grow_individual(margin.x, margin.y, margin.x, margin.y)

## ズーム制限付き実行関数
func zoom(amount: float) -> void:
	var target_y = clamp(position.y + amount, min_height, max_height)
	position.y = target_y
