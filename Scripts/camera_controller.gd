extends Camera3D

@export_category("Player Side Setting")
@export_enum("player1", "player2")
var player: String = "player1"

@export_category("Camera Settings")
@export_group("Move Settings (WASD移動)")
@export var keyboard_move_speed: float = 10.0   # WASD移動の速度

@export_group("Pan Settings (ホイールドラッグ移動)")
@export var pan_speed: float = 0.015             # ドラッグ移動の感度

@export_group("Zoom Settings (ズーム)")
@export var zoom_speed: float = 1.0             # インプットマップ用のズーム速度
@export var trackpad_zoom_speed: float = 0.5    # トラックパッド用のズーム速度
@export var min_height: float = 3.0             # 最低高度
@export var max_height: float = 20.0            # 最高高度

@export_group("参照")
@export var grid_map: GridMap
@export var game_main_script:Node3D
# ホイールボタン（中クリック）が押されているかどうかのフラグ
var is_panning: bool = false
var is_positioned: bool = false
# 重ね表示（カードツリーなど）の間は true にして、マウスホイール等のカメラ操作を止める
var input_blocked: bool = false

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
	if player == game_main_script.get_current_turn_player():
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

func _unhandled_input(event: InputEvent) -> void:
	if input_blocked:
		return

	# --------------------------------------------------
	# 2. マウスホイール (インプットマップ) によるZoom
	# --------------------------------------------------
	if player == game_main_script.get_current_turn_player():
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
			
		elif event is InputEventMouseMotion and is_panning:
			# カメラの左右（X軸）と前後（Z軸）の向きを取得
			var right_dir = transform.basis.x
			var forward_dir = transform.basis.z
		
			# 高さ（Y成分）の影響を排除して水平なベクトルにする
			right_dir.y = 0.0
			forward_dir.y = 0.0
			right_dir = right_dir.normalized()
			forward_dir = forward_dir.normalized()
		
			# マウスの上下移動（event.relative.y）を「画面の奥・手前（Z方向）」の移動に変換
			var delta_pos = -event.relative.x * right_dir + -event.relative.y * forward_dir
			global_position += delta_pos * pan_speed

	# --------------------------------------------------
	# 4. トラックパッドの2本指スクロールによるZoom
	# --------------------------------------------------
		elif event is InputEventPanGesture:
			zoom(event.delta.y * trackpad_zoom_speed)

## ズーム制限付き実行関数
func zoom(amount: float) -> void:
	var target_y = clamp(position.y + amount, min_height, max_height)
	position.y = target_y
