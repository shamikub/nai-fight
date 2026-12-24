# 觸控按鍵（支援多指），電腦上也可用鍵盤測試。
extends Control

const Sim := preload("res://scripts/sim.gd")
const BUTTONS := [
	[Sim.LEFT, "◀", Vector2(110, 620), 66.0], [Sim.RIGHT, "▶", Vector2(270, 620), 66.0],
	[Sim.JUMP, "跳", Vector2(190, 490), 56.0], [Sim.BLOCK, "防", Vector2(900, 640), 56.0],
	[Sim.PUNCH, "拳", Vector2(1040, 640), 60.0], [Sim.KICK, "腳", Vector2(1180, 590), 60.0],
	[Sim.SPECIAL, "舌", Vector2(1100, 490), 56.0],
]
const KEYS := {KEY_A: Sim.LEFT, KEY_D: Sim.RIGHT, KEY_W: Sim.JUMP, KEY_J: Sim.PUNCH,
	KEY_K: Sim.KICK, KEY_L: Sim.BLOCK, KEY_I: Sim.SPECIAL}

var _touches := {}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(1280, 720)

func bits() -> int:
	var b := 0
	for pos in _touches.values():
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
			_touches[event.index] = make_input_local(event).position
		else:
			_touches.erase(event.index)
		queue_redraw()
	elif event is InputEventScreenDrag and _touches.has(event.index):
		_touches[event.index] = make_input_local(event).position
		queue_redraw()

func clear() -> void:
	_touches.clear()

func _draw() -> void:
	var held := bits()
	for btn in BUTTONS:
		draw_circle(btn[2], btn[3], Color(1, 1, 1, 0.4 if held & btn[0] else 0.18))
		draw_string(ThemeDB.fallback_font, btn[2] + Vector2(-btn[3], 12), btn[1], HORIZONTAL_ALIGNMENT_CENTER, btn[3] * 2, 34)
