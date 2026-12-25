# 嗆聲：對戰畫面下方的「嗆」鍵、台詞選單和角色頭上的氣泡。只管畫面，不影響對戰模擬。
extends Control

const Kit := preload("res://scripts/ui/kit.gd")
const TEXTS := ["來啊！", "就這？", "好痛喔～", "厲害喔！"]  # 連線只傳編號；改句數時伺服器跟著看這個表
const COOLDOWN_MS := 3000        # 嗆一次後多久才能再嗆
const BUBBLE_MS := 2000
const TOGGLE := Vector2(640, 674)
const TOGGLE_R := 36.0
const FLOOR := 600.0

signal picked(id: int)

var arena: Node2D
var open := false
var _ready_at := 0               # 冷卻結束時間（ms）
var _bubbles := {}               # side -> [台詞編號, 消失時間]

func _init() -> void:
	size = Vector2(Kit.W, Kit.H)
	mouse_filter = MOUSE_FILTER_IGNORE
	z_index = 3  # 蓋過場上的箭頭（2），但在暫停畫面（5）下面

static func option_rect(i: int) -> Rect2:
	return Rect2(396 + i * 124, 564, 116, 62)  # 夾在搖桿和技1 之間

func reset() -> void:
	visible = false
	open = false
	_ready_at = 0
	_bubbles.clear()

func show_bubble(side: int, id: int) -> void:
	if id >= 0 and id < TEXTS.size() and side >= 0 and side < 3:
		_bubbles[side] = [id, Time.get_ticks_msec() + BUBBLE_MS]

func _cooling() -> bool:
	return Time.get_ticks_msec() < _ready_at

func _choose(id: int) -> void:
	open = false
	if _cooling():
		return
	_ready_at = Time.get_ticks_msec() + COOLDOWN_MS
	picked.emit(id)

func press(pos: Vector2) -> void:
	if pos.distance_to(TOGGLE) <= TOGGLE_R * 1.2:
		open = not open and not _cooling()
	elif open:
		for i in TEXTS.size():
			if option_rect(i).has_point(pos):
				_choose(i)

func _input(event: InputEvent) -> void:
	if not visible:
		return
	# 直接讀觸控事件（不用 Button）：按著方向鍵時，第二根手指也要能嗆
	if event is InputEventScreenTouch and event.pressed:
		press(make_input_local(event).position)
	elif event is InputEventKey and event.pressed and not event.echo:  # 電腦：數字鍵 1~4
		var i: int = event.physical_keycode - KEY_1
		if i >= 0 and i < TEXTS.size():
			_choose(i)

func _process(_delta: float) -> void:
	if visible:
		queue_redraw()

func _draw() -> void:
	var now := Time.get_ticks_msec()
	var wait := clampf(float(_ready_at - now) / COOLDOWN_MS, 0.0, 1.0)
	var ring := Kit.hexagon(TOGGLE, TOGGLE_R)
	Kit.gradient(self, ring, Color(0.07, 0.14, 0.25, 0.9).lerp(Kit.CYAN, 0.45 if open else 0.08), Color(Kit.INK, 0.9))
	Kit.outline(self, ring, Color(Kit.CYAN, 0.3 if wait > 0.0 else 0.95), 2.5)
	if wait > 0.0:  # 冷卻：外圈慢慢補滿
		draw_arc(TOGGLE, TOGGLE_R + 5, -PI / 2, -PI / 2 + TAU * (1.0 - wait), 48, Kit.CYAN, 4.0, true)
	Kit.text(self, "嗆", TOGGLE + Vector2(-TOGGLE_R, 10), 28, Color(Kit.TEXT, 0.45 if wait > 0.0 else 1.0), TOGGLE_R * 2, HORIZONTAL_ALIGNMENT_CENTER, 900)
	if open:
		for i in TEXTS.size():
			var r := option_rect(i)
			Kit.gradient(self, Kit.cut(r, 12), Color(0.09, 0.17, 0.28, 0.96), Color(0.02, 0.05, 0.1, 0.96))
			Kit.outline(self, Kit.cut(r, 12), Kit.CYAN, 2.0)
			Kit.text(self, TEXTS[i], r.position + Vector2(0, 40), 23, Kit.TEXT, r.size.x, HORIZONTAL_ALIGNMENT_CENTER, 900)
	if arena == null or arena.snap.is_empty():
		return
	for side in _bubbles.keys():
		if now >= _bubbles[side][1]:
			_bubbles.erase(side)
			continue
		if side >= arena.snap.f.size():
			continue
		var f: Dictionary = arena.snap.f[side]
		var head: Vector2 = arena.transform * Vector2(f.x, FLOOR + f.y - 250)  # 跟著鏡頭走
		var text: String = TEXTS[_bubbles[side][0]]
		var width := Kit.text_width(text, 30, 900) + 48
		var tip := Vector2(clampf(head.x, width / 2 + 10, Kit.W - 10 - width / 2), maxf(head.y - 24, 236.0))  # 不蓋住血條
		var box := Rect2(tip + Vector2(-width / 2, -76), Vector2(width, 60))
		var col: Color = arena.seat_color(side)
		draw_colored_polygon(Kit.cut(box, 14), Color(0.96, 0.99, 1.0, 0.97))
		Kit.outline(self, Kit.cut(box, 14), col, 4.0)
		draw_colored_polygon(PackedVector2Array([tip + Vector2(-13, -16), tip + Vector2(13, -16), tip]), col)
		Kit.text(self, text, box.position + Vector2(0, 41), 30, Kit.INK, width, HORIZONTAL_ALIGNMENT_CENTER, 900)
