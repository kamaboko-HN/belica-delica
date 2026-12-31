extends Node
class_name BoardPaint

## キャンバスに描き足していく絵の具の層。筆のタッチを1つずつ、消えない画面外の画像に重ねていく
## 草原（初期配置と、駒が進んだ所）・移動の跡・砲弾の着弾跡を描く。見た目だけで、ルールには関わらない

const DABS := preload("res://gfx/Paint/brush_dabs.png")
const PIXELS_PER_UNIT := 48.0

## タッチの種類 → brush_dabs.png の中の場所（それぞれ4種類ずつ）
enum Dab { STROKE, BLADE, BLOT, DOT }

const MEADOW_BASE: Array[Color] = [
	Color(0.47, 0.56, 0.24), Color(0.53, 0.61, 0.28), Color(0.41, 0.51, 0.23), Color(0.60, 0.64, 0.31),
]
const MEADOW_BLADES: Array[Color] = [
	Color(0.31, 0.42, 0.17), Color(0.38, 0.50, 0.20), Color(0.63, 0.70, 0.33), Color(0.74, 0.76, 0.42), Color(0.27, 0.36, 0.18),
]
const FLOWERS: Array[Color] = [
	Color(0.97, 0.95, 0.88), Color(0.95, 0.80, 0.25), Color(0.85, 0.36, 0.24), Color(0.66, 0.56, 0.78),
]
const EARTH: Array[Color] = [
	Color(0.66, 0.51, 0.33), Color(0.72, 0.58, 0.39), Color(0.59, 0.44, 0.28), Color(0.77, 0.65, 0.47),
]
const EARTH_DARK := Color(0.36, 0.25, 0.16)
const SOOT: Array[Color] = [
	Color(0.13, 0.11, 0.10), Color(0.20, 0.16, 0.13), Color(0.27, 0.21, 0.17),
]

const SPREAD_OVERHANG := 0.17 # 駒が塗り広げる草原が、マスからはみ出す幅
const TRACK_WIDTH := 0.95     # 移動の跡（踏まれた土）の幅
const TRACK_ALPHA := 0.15     # 踏まれた土の濃さ
const PRINT_ALPHA := 0.30     # 靴跡・ひづめ・わだちの濃さ
const TRACK_DELAY := 0.35     # 草原を塗り終えてから跡を付けるまでの秒数
const TRAIL_STEP := 0.10      # この距離を進むごとに描き足す
const CRATER_RADIUS := 0.62   # 着弾跡のくぼみの半径

## 描き足しを1つ描く。Node2D の描画命令として、画面外の画像に重ねる
class Painter extends Node2D:
	var dabs: Array[Dictionary] = []

	func _draw() -> void:
		for dab in dabs:
			draw_set_transform(dab.position, dab.angle, dab.scale)
			draw_texture_rect_region(DABS, dab.rect, dab.region, dab.color)
		dabs = []

var _viewport: SubViewport
var _painter: Painter
var _margin := 0.0
var _cell := Vector2.ONE
# 着弾跡 {"center", "dabs", "covered"}。駒が塗り広げる草原で隠れたら、上から描き直す
var _craters: Array[Dictionary] = []
var _recording: Array[Dictionary] = [] # 描いている最中の着弾跡のタッチ
var _is_recording := false
var _rng := RandomNumberGenerator.new()

var _history: Array[Dictionary] = []  # これまでに描いたタッチ（画像が失われたときの描き直し用）
var _pending: Array[Dictionary] = []  # 次の描画で重ねるタッチ
var _delayed: Array[Dictionary] = []  # 少し遅れて描くタッチ {"time": 残り秒, "dab": タッチ}
var _trails: Array[Dictionary] = []   # 移動中の駒 {"unit", "type", "last", "walked"}

## size: マスの並ぶ範囲の大きさ, margin: その外側の余白, cell: 1マスの大きさ（どれもワールド単位）
func setup(size: Vector2, margin: float, cell: Vector2) -> void:
	_margin = margin
	_cell = cell
	_rng.seed = 1815
	_viewport = SubViewport.new()
	_viewport.size = Vector2i((size + Vector2.ONE * margin * 2.0) * PIXELS_PER_UNIT)
	_viewport.disable_3d = true
	_viewport.transparent_bg = true
	_viewport.gui_disable_input = true
	_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_viewport)
	_painter = Painter.new()
	_painter.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_viewport.add_child(_painter)

func get_texture() -> ViewportTexture:
	return _viewport.get_texture()

func _notification(what: int) -> void:
	# 最小化などで描画が止まっている間の描き足しや、失われた画像を取り戻す
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and is_instance_valid(_viewport):
		_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
		_pending = _history.duplicate()

func _process(delta: float) -> void:
	_follow_trails()
	_restore_craters()

	var waiting: Array[Dictionary] = []
	for item in _delayed:
		item.time -= delta
		if item.time <= 0.0:
			_add(item.dab)
		else:
			waiting.append(item)
	_delayed = waiting

	if not _pending.is_empty():
		_painter.dabs = _pending
		_pending = []
		_painter.queue_redraw()
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

######################################
## 筆のタッチ						##
######################################

func _add(dab: Dictionary) -> void:
	_pending.append(dab)
	_history.append(dab)

## 筆のタッチを1つ置く。p: 盤面上の位置, size: 大きさ（どちらもワールド単位）, delay: 描き始めるまでの秒数
func _dab(kind: Dab, p: Vector2, size: Vector2, angle: float, color: Color, delay: float = 0.0) -> void:
	var variant := _rng.randi() % 4
	var region: Rect2
	match kind:
		Dab.STROKE: region = Rect2(128 * (variant % 2), 32 * floori(variant / 2.0), 128, 32)
		Dab.BLADE: region = Rect2(64 * variant, 64, 64, 16)
		Dab.BLOT: region = Rect2(64 * variant, 80, 64, 64)
		_: region = Rect2(64 * variant, 144, 32, 32)
	var flip := -1.0 if _rng.randf() < 0.5 else 1.0
	var pixels := size * PIXELS_PER_UNIT
	var dab := {
		"position": (p + Vector2.ONE * _margin) * PIXELS_PER_UNIT,
		"angle": angle,
		"scale": Vector2(1.0, flip),
		"rect": Rect2(-pixels / 2.0, pixels),
		"region": region,
		"color": color,
	}
	if _is_recording:
		_recording.append(dab)
	if delay > 0.0:
		_delayed.append({"time": delay, "dab": dab})
	else:
		_add(dab)

func _pick(colors: Array[Color], alpha: float = 1.0) -> Color:
	var color := colors[_rng.randi() % colors.size()]
	color = color.lightened(_rng.randf() * 0.08) if _rng.randf() < 0.5 else color.darkened(_rng.randf() * 0.10)
	color.a = alpha
	return color

func _jitter(amount: float) -> Vector2:
	return Vector2(_rng.randf_range(-amount, amount), _rng.randf_range(-amount, amount))

## 草の葉を1本。根元が p で、上（-Z）へ伸びる
func _blade(p: Vector2, length: float, color: Color, delay: float = 0.0) -> void:
	var angle := deg_to_rad(-90.0) + _rng.randf_range(-0.5, 0.5)
	_dab(Dab.BLADE, p + Vector2.from_angle(angle) * length * 0.5, Vector2(length, length * 0.24), angle, color, delay)

######################################
## 草原								##
######################################

## 指定した範囲（マスごとの矩形）を草原に塗る。隣り合うマスはつながって見える
func paint_meadow(cells: Array[Rect2]) -> void:
	# 下塗り → 色むら → 草の葉 → 花 の順に、全体を重ねていく
	for cell in cells:
		for i in 16:
			var p := cell.position + cell.size * Vector2((i % 4 + 0.5) / 4.0, (floori(i / 4.0) + 0.5) / 4.0) + _jitter(0.12)
			_dab(Dab.STROKE, p, Vector2(_rng.randf_range(0.9, 1.25), _rng.randf_range(0.74, 0.92)),
					_rng.randf_range(-0.35, 0.35), _pick(MEADOW_BASE, 0.94))
	for cell in cells:
		for i in 7:
			_dab(Dab.STROKE, _inside(cell), Vector2(_rng.randf_range(0.6, 1.1), _rng.randf_range(0.18, 0.34)),
					_rng.randf_range(-0.5, 0.5), _pick(MEADOW_BASE if i < 4 else MEADOW_BLADES, 0.55))
	for cell in cells:
		for i in 46:
			_blade(_inside(cell), _rng.randf_range(0.18, 0.40), _pick(MEADOW_BLADES, 0.85))
	for cell in cells:
		if _rng.randf() < 0.55:
			# 花は小さな群れで咲く
			var center := _inside(cell.grow(-0.3))
			var color := _pick(FLOWERS)
			for i in _rng.randi_range(3, 7):
				_dab(Dab.DOT, center + _jitter(0.34), Vector2.ONE * _rng.randf_range(0.07, 0.12), _rng.randf() * TAU, color)

func _inside(cell: Rect2) -> Vector2:
	return cell.position + cell.size * Vector2(_rng.randf(), _rng.randf())

######################################
## 駒の通り道						##
######################################

## 駒の移動に合わせて、草原を塗り広げ始める。駒が止まる（finish_trail）まで後を追って描く
func begin_trail(unit: Node3D, type: String) -> void:
	finish_trail(unit) # 前の移動が終わる前に動き出した場合
	_trails.append({"unit": unit, "type": type, "last": _flat(unit), "walked": 0.0})

func finish_trail(unit: Node3D) -> void:
	_follow_trails()
	for i in range(_trails.size() - 1, -1, -1):
		if not is_instance_valid(_trails[i].unit):
			_trails.remove_at(i)
		elif _trails[i].unit == unit:
			_fill_footprint(_flat(unit))
			_trails.remove_at(i)

func _flat(unit: Node3D) -> Vector2:
	return Vector2(unit.global_position.x, unit.global_position.z)

func _follow_trails() -> void:
	for i in range(_trails.size() - 1, -1, -1):
		var trail := _trails[i]
		if not is_instance_valid(trail.unit) or trail.unit.is_queued_for_deletion():
			_trails.remove_at(i)
			continue
		var target := _flat(trail.unit)
		# 1フレームで大きく動いても途切れないように、一定の間隔で埋める
		while trail.last.distance_to(target) >= TRAIL_STEP:
			var direction: Vector2 = trail.last.direction_to(target)
			trail.last += direction * TRAIL_STEP
			trail.walked += TRAIL_STEP
			_paint_trail_step(trail.last, direction, trail.type, roundi(trail.walked / TRAIL_STEP))

## 駒が塗る範囲（マスより少し大きい）の、中心からの半分の大きさ
func _reach() -> Vector2:
	return _cell / 2.0 + Vector2.ONE * SPREAD_OVERHANG

## 駒の足元に草原の下塗りを1タッチ置く。offset は塗る範囲の中での位置（各成分 -1〜1）
func _spread_stroke(p: Vector2, offset: Vector2) -> void:
	var size := Vector2(_rng.randf_range(0.85, 1.15), _rng.randf_range(0.62, 0.82))
	# タッチの端が範囲の縁にそろうように、置く位置を内側へ寄せる
	var at := p + offset * (_reach() - size * Vector2(0.42, 0.34))
	for crater in _craters:
		if crater.center.distance_to(at) < CRATER_RADIUS + 1.3:
			crater.covered = true
	_dab(Dab.STROKE, at, size, _rng.randf_range(-0.25, 0.25), _pick(MEADOW_BASE, 0.92))

## 草原で隠れた着弾跡を、上から描き直す
func _restore_craters() -> void:
	for crater in _craters:
		if crater.covered:
			crater.covered = false
			for dab in crater.dabs:
				_add(dab)

## 止まったマスを塗り残しなく塗る
func _fill_footprint(p: Vector2) -> void:
	for i in 16:
		_spread_stroke(p, Vector2(i % 4, floori(i / 4.0)) / 1.5 - Vector2.ONE + _jitter(0.10))
	for i in 34:
		_spread_blade(p + _reach() * _jitter(0.98), _rng.randf_range(0.05, 0.45))
	if _rng.randf() < 0.45:
		var center := p + _jitter(0.7)
		var color := _pick(FLOWERS)
		for i in _rng.randi_range(3, 6):
			_dab(Dab.DOT, center + _jitter(0.30), Vector2.ONE * _rng.randf_range(0.07, 0.11), 0.0, color, _rng.randf_range(0.5, 0.9))

func _spread_blade(p: Vector2, delay: float) -> void:
	for crater in _craters:
		if crater.center.distance_to(p) < CRATER_RADIUS + 0.15:
			return # 着弾跡の上には草を生やさない
	_blade(p, _rng.randf_range(0.18, 0.38), _pick(MEADOW_BLADES, 0.80), delay)

func _paint_trail_step(p: Vector2, direction: Vector2, type: String, step: int) -> void:
	var side := direction.orthogonal()
	var angle := direction.angle()

	# 駒の幅いっぱいに草原を塗り広げる。進む側の半分だけを塗り、後ろに残した跡は消さない
	for k in 4:
		var offset := _jitter(1.0)
		if offset.dot(direction) < 0.0:
			offset = -offset
		_spread_stroke(p, offset)
	for k in 5:
		_spread_blade(p + _reach() * _jitter(1.0), _rng.randf_range(0.05, 0.40))

	# 踏まれた土が、草の間からうっすら見える
	_dab(Dab.STROKE, p + side * _rng.randf_range(-0.36, 0.36) * TRACK_WIDTH,
			Vector2(_rng.randf_range(0.55, 0.85), _rng.randf_range(0.24, 0.40)), angle + _rng.randf_range(-0.16, 0.16),
			_pick(EARTH, TRACK_ALPHA), TRACK_DELAY)

	# 兵種ごとの足跡
	var print_color := Color(EARTH_DARK, PRINT_ALPHA)
	var delay := TRACK_DELAY + 0.10
	match type:
		"Artillery": # 砲車の2本のわだち
			for s in [-1.0, 1.0]:
				_dab(Dab.STROKE, p + side * s * 0.33, Vector2(0.34, 0.085), angle, Color(EARTH_DARK, PRINT_ALPHA * 0.6), delay)
		"Cavalry": # ひづめの跡
			if step % 2 == 0:
				var s := -1.0 if step % 4 == 0 else 1.0
				_dab(Dab.DOT, p + side * s * _rng.randf_range(0.12, 0.34), Vector2(0.17, 0.15), angle, print_color, delay)
		_: # 隊列を組んだ兵の靴跡
			if step % 2 == 0:
				for column in [-0.30, 0.0, 0.30]:
					var s := 0.055 if step % 4 == 0 else -0.055
					_dab(Dab.DOT, p + side * (column + s) + _jitter(0.02), Vector2(0.13, 0.065), angle, print_color, delay)

######################################
## 砲弾の着弾跡						##
######################################

## center に着弾跡を描く。direction は弾の飛んできた向き（土が奥へ多く飛び散る）
func paint_impact(center: Vector2, direction: Vector2) -> void:
	center += _jitter(0.12)
	_recording = []
	_is_recording = true
	var heading := direction.angle()

	# 地面の焦げと、放射状に走る爆発の跡
	for i in 5:
		_dab(Dab.BLOT, center + _jitter(0.16), Vector2.ONE * CRATER_RADIUS * _rng.randf_range(2.5, 3.2), _rng.randf() * TAU, _pick(SOOT, 0.24))
	for i in 34:
		var a := _rng.randf() * TAU
		var ahead := 0.5 + 0.5 * cos(angle_difference(heading, a))
		var length := _rng.randf_range(0.18, 0.55) + _rng.randf() * 0.65 * ahead
		_dab(Dab.STROKE, center + Vector2.from_angle(a) * (CRATER_RADIUS * 0.55 + length * 0.5),
				Vector2(length, _rng.randf_range(0.08, 0.26)), a + _rng.randf_range(-0.12, 0.12), _pick(SOOT if i % 3 else EARTH, 0.70), 0.02)

	# えぐれた土の盛り上がり
	for i in 22:
		var a := TAU * i / 22.0 + _rng.randf_range(-0.1, 0.1)
		var p := center + Vector2.from_angle(a) * CRATER_RADIUS * _rng.randf_range(0.70, 0.86)
		# 光は手前（+Z）から当たるので、奥のふちの内側を明るく、手前を暗くする
		var color := _pick(EARTH, 0.95).darkened(0.12 + 0.28 * (0.5 + 0.5 * sin(a)))
		_dab(Dab.STROKE, p, Vector2(_rng.randf_range(0.28, 0.42), _rng.randf_range(0.13, 0.20)),
				a + PI / 2.0 + _rng.randf_range(-0.3, 0.3), color, 0.07)

	# 黒く焼けた底と、くすぶる火の色
	for i in 4:
		_dab(Dab.BLOT, center + _jitter(0.06), Vector2(1.0, 0.92) * CRATER_RADIUS * _rng.randf_range(1.05, 1.25), _rng.randf() * TAU, _pick(SOOT, 0.80), 0.10)
	for i in 7:
		var a := _rng.randf() * TAU
		_dab(Dab.STROKE, center + Vector2.from_angle(a) * _rng.randf_range(0.10, 0.30), Vector2(_rng.randf_range(0.14, 0.26), 0.06),
				a + PI / 2.0, Color(0.80, 0.36, 0.12, 0.70) if i < 4 else Color(0.93, 0.66, 0.26, 0.75), 0.14)
	_dab(Dab.DOT, center + _jitter(0.05), Vector2.ONE * 0.24, 0.0, Color(0.07, 0.06, 0.06, 0.95), 0.14)

	# 飛び散った土くれ
	for i in 34:
		var a := heading + _rng.randfn(0.0, 1.25)
		var ahead := 0.5 + 0.5 * cos(angle_difference(heading, a))
		var distance := CRATER_RADIUS + _rng.randf_range(0.15, 0.45 + 0.65 * ahead)
		var size := _rng.randf_range(0.035, 0.11)
		_dab(Dab.DOT, center + Vector2.from_angle(a) * distance, Vector2(size * 1.5, size), a,
				Color(EARTH_DARK, 0.9) if i % 2 else _pick(SOOT, 0.9), 0.04 + distance * 0.10)

	_is_recording = false
	_craters.append({"center": center, "dabs": _recording, "covered": false})
