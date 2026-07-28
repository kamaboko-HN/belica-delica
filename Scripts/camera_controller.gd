extends Camera3D

@export var zoom_speed: float = 1.0
@export var min_height: float = 3.0
@export var max_height: float = 20.0
@export var move_speed: float = 10.0

func _unhandled_input(event: InputEvent) -> void:
	# 1. インプットマップ（物理マウスやキー設定）の判定
	if event.is_action_pressed("CameraZoomIn"):
		zoom(-zoom_speed)
	elif event.is_action_pressed("CameraZoomOut"):
		zoom(zoom_speed)
		
	# 2. トラックパッドの2本指スクロール（PanGesture）の判定
	elif event is InputEventPanGesture:
		# event.delta.y がスクロール方向と量（マイナスが上、プラスが下）
		zoom(event.delta.y * zoom_speed)

func _process(delta: float) -> void:
	# WASD / 矢印キーでのカメラ移動処理
	var input_dir = Vector3.ZERO
	if Input.is_action_pressed("MoveCameraToFront"):
		input_dir.z -= 1.0
	if Input.is_action_pressed("MoveCameraToBack"):
		input_dir.z += 1.0
	if Input.is_action_pressed("MoveCameraToLeft"):
		input_dir.x -= 1.0
	if Input.is_action_pressed("MoveCameraToRight"):
		input_dir.x += 1.0

	# 斜め移動でも速度が変わらないように正規化して移動
	global_translate(input_dir.normalized() * move_speed * delta)

func zoom(amount: float) -> void:
	var target_y = clamp(position.y + amount, min_height, max_height)
	position.y = target_y
