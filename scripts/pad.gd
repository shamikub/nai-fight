# 觸控按鍵（支援多指）：左邊八方向，右邊輕重拳腳。電腦上也可用鍵盤測試。
extends Control

const Sim := preload("res://scripts/sim.gd")
const STICK := Vector2(190, 540)
const STICK_R := 130.0
const DEAD_ZONE := 32.0
const BUTTONS := [
	[Sim.LP, "輕拳", Vector2(1040, 520), 60.0], [Sim.HP, "重拳", Vector2(1180, 495), 60.0],
	[Sim.LK, "輕腳", Vector2(1040, 650), 60.0], [Sim.HK, "重腳", Vector2(1180, 625), 60.0],
]
const KEYS := {KEY_A: Sim.LEFT, KEY_D: Sim.RIGHT, KEY_W: Sim.UP, KEY_S: Sim.DOWN,
	KEY_U: Sim.LP, KEY_I: Sim.HP, KEY_J: Sim.LK, KEY_K: Sim.HK}
# 從正右方起順時針每 45 度一格
const SECTORS := [Sim.RIGHT, Sim.RIGHT | Sim.DOWN, Sim.DOWN, Sim.LEFT | Sim.DOWN,
	Sim.LEFT, Sim.LEFT | Sim.UP, Sim.UP, Sim.RIGHT | Sim.UP]

var _touches := {}
var _stick_finger := -1  # 控制方向的手指，滑出圓圈仍然算方向

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(1280, 720)

static func stick_bits(offset: Vector2) -> int:
	if offset.length() < DEAD_ZONE:
		return 0
	return SECTORS[posmod(roundi(offset.angle() / (PI / 4)), 8)]

func bits() -> int:
	var b := 0
	for finger in _touches:
		var pos: Vector2 = _touches[finger]
		if finger == _stick_finger:
			b |= stick_bits(pos - STICK)
			continue
		for btn in BUTTONS:
			if pos.distance_to(btn[2]) <= btn[3] * 1.2:
				b |= btn[0]
	for key in KEYS:
		if Input.is_physical_key_pressed(key):
			b |= KEYS[key]
	return b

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
	draw_circle(STICK, STICK_R, Color(1, 1, 1, 0.12))
	var dir := Vector2(int(held & Sim.RIGHT != 0) - int(held & Sim.LEFT != 0),
		int(held & Sim.DOWN != 0) - int(held & Sim.UP != 0))
	draw_circle(STICK + dir.normalized() * STICK_R * 0.6, 48, Color(1, 1, 1, 0.4))
	for btn in BUTTONS:
		draw_circle(btn[2], btn[3], Color(1, 1, 1, 0.4 if held & btn[0] else 0.18))
		draw_string(ThemeDB.fallback_font, btn[2] + Vector2(-btn[3], 10), btn[1], HORIZONTAL_ALIGNMENT_CENTER, btn[3] * 2, 28)
