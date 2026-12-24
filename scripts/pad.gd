# 觸控按鍵（支援多指）：左邊八方向（按住下 = 格擋），右邊拳、腳、遠程、技1、技2、必殺。電腦上也可用鍵盤。
extends Control

const Sim := preload("res://scripts/sim.gd")
const STICK := Vector2(180, 540)
const STICK_R := 130.0
const DEAD_ZONE := 32.0
# [位元, 名稱, 中心, 半徑, 顏色]
const BUTTONS := [
	[Sim.PUNCH, "拳", Vector2(1066, 640), 62.0, Color(0.25, 0.9, 1.0)],
	[Sim.KICK, "腳", Vector2(1204, 604), 62.0, Color(0.25, 0.9, 1.0)],
	[Sim.SHOT, "遠程", Vector2(1190, 476), 54.0, Color(0.3, 1.0, 0.6)],
	[Sim.SK1, "技1", Vector2(930, 640), 50.0, Color(1.0, 0.75, 0.2)],
	[Sim.SK2, "技2", Vector2(980, 522), 50.0, Color(1.0, 0.75, 0.2)],
	[Sim.ULT, "必殺", Vector2(1082, 428), 56.0, Color(1.0, 0.3, 0.55)],
]
const KEYS := {KEY_A: Sim.LEFT, KEY_D: Sim.RIGHT, KEY_W: Sim.UP, KEY_S: Sim.DOWN,
	KEY_J: Sim.PUNCH, KEY_K: Sim.KICK, KEY_L: Sim.SHOT,
	KEY_U: Sim.SK1, KEY_I: Sim.SK2, KEY_O: Sim.ULT, KEY_SPACE: Sim.ULT}
# 從正右方起順時針每 45 度一格
const SECTORS := [Sim.RIGHT, Sim.RIGHT | Sim.DOWN, Sim.DOWN, Sim.LEFT | Sim.DOWN,
	Sim.LEFT, Sim.LEFT | Sim.UP, Sim.UP, Sim.RIGHT | Sim.UP]

var stocks := 0      # 可用的怒氣格數
var cooldown := 0.0  # 遠程剩下的冷卻比例（0 = 可用）
var _touches := {}
var _stick_finger := -1  # 控制方向的手指，滑出圓圈仍然算方向

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(1280, 720)

static func stick_bits(offset: Vector2) -> int:
	if offset.length() < DEAD_ZONE:
		return 0
	return SECTORS[posmod(roundi(offset.angle() / (PI / 4)), 8)]

# 一根手指只按最近的那顆鍵，避免一次壓到兩顆
static func button_at(pos: Vector2) -> int:
	var best := 0
	var score := 1.2
	for btn in BUTTONS:
		var s: float = pos.distance_to(btn[2]) / btn[3]
		if s <= score:
			score = s
			best = btn[0]
	return best

func bits() -> int:
	var held := []
	for finger in _touches:
		var pos: Vector2 = _touches[finger]
		held.append(stick_bits(pos - STICK) if finger == _stick_finger else button_at(pos))
	for key in KEYS:
		if Input.is_physical_key_pressed(key):
			held.append(KEYS[key])
	return combine(held)

# 技能鍵和必殺是兩個位元的組合：按到時不混入其他攻擊鍵，才分得出按的是哪一顆
static func combine(held: Array) -> int:
	var all := 0
	for b in held:
		all |= b
	for skill in [Sim.ULT, Sim.SK2, Sim.SK1]:
		if held.has(skill):
			return (all & ~Sim.BUTTON_MASK) | skill
	return all

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and visible:
			var pos: Vector2 = make_input_local(event).position
			_touches[event.index] = pos
			if _stick_finger == -1 and pos.distance_to(STICK) <= STICK_R * 1.5:
				_stick_finger = event.index
		else:
			_touches.erase(event.index)
			if event.index == _stick_finger:
				_stick_finger = -1
		queue_redraw()
	elif event is InputEventScreenDrag and _touches.has(event.index):
		_touches[event.index] = make_input_local(event).position
		queue_redraw()

func clear() -> void:
	_touches.clear()
	_stick_finger = -1

func _draw() -> void:
	var held := bits()
	var cyan := Color(0.25, 0.9, 1.0)
	draw_circle(STICK, STICK_R, Color(0.02, 0.08, 0.15, 0.4))
	draw_arc(STICK, STICK_R, 0, TAU, 64, Color(cyan, 0.55), 3)
	for k in 8:
		var v := Vector2.from_angle(k * PI / 4)
		draw_line(STICK + v * 104, STICK + v * 122, Color(cyan, 0.5), 3)
	var dir := Vector2(int(held & Sim.RIGHT != 0) - int(held & Sim.LEFT != 0),
		int(held & Sim.DOWN != 0) - int(held & Sim.UP != 0))
	draw_circle(STICK + dir.normalized() * STICK_R * 0.55, 46, Color(cyan, 0.45))
	var pressed := {}
	for finger in _touches:
		if finger != _stick_finger:
			pressed[button_at(_touches[finger])] = true
	for btn in BUTTONS:
		var on: bool = pressed.has(btn[0])
		var colour: Color = btn[4]
		var ult: bool = btn[1] == "必殺"
		var shot: bool = btn[0] == Sim.SHOT
		var dim: bool = (ult and stocks == 0) or (shot and cooldown > 0.0)
		draw_circle(btn[2], btn[3], Color(colour, 0.5) if on else Color(0.02, 0.08, 0.15, 0.3))
		draw_arc(btn[2], btn[3], 0, TAU, 48, Color(colour, 0.3 if dim else 0.95), 3 if dim else 4)
		draw_string(ThemeDB.fallback_font, btn[2] + Vector2(-btn[3], 10), btn[1], HORIZONTAL_ALIGNMENT_CENTER, btn[3] * 2, 26, Color(1, 1, 1, 0.45 if dim else 0.95))
		if shot and cooldown > 0.0:  # 冷卻：外圈走一圈就能再丟
			draw_arc(btn[2], btn[3] - 7, -PI / 2, -PI / 2 + TAU * (1.0 - cooldown), 40, colour, 6)
		if ult:  # 鍵下半部的三格：亮幾格就能放幾次
			for k in Sim.MAX_METER / Sim.METER_STOCK:
				var cell := Rect2(btn[2] + Vector2(-32 + k * 23, 22), Vector2(18, 10))
				draw_rect(cell, colour if k < stocks else Color(1, 1, 1, 0.18))
