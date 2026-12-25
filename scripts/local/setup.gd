# 單機對戰的選擇頁：模式、自己的角色、對手（或木樁）的角色。
extends "res://scripts/ui/screen.gd"

const Sim := preload("res://scripts/sim.gd")
# [代號, 分頁名稱, 說明]
const MODES := [["training", "練習模式", "木樁不還手，照畫面提示練連招"],
	["easy", "電腦（簡單）", "三戰兩勝，適合剛上手"], ["hard", "電腦（困難）", "三戰兩勝，會格擋、懲罰、接連招"]]

signal start(mode: String, chars: Array)
signal items_picked(on: bool)

var mode := "training"
var me := "wa"
var foe := "dan"
var _tabs := {}
var _switch: Array[Button] = []  # 道具：[開, 關]，練習模式不顯示
var _paint: Control

func _init() -> void:
	super("單機對戰", "bg_hangar")

func _ready() -> void:
	super()
	_paint = Control.new()
	_paint.mouse_filter = MOUSE_FILTER_IGNORE
	_paint.draw.connect(_draw_page)
	add_child(_paint)
	for k in MODES.size():
		var key: String = MODES[k][0]
		var b := button(MODES[k][1], "tab", Rect2(640 - MODES.size() * 120 + k * 240 + 8, 126, 224, 60), Kit.CYAN, "", 25)
		b.pressed.connect(func(): choose(key))
		_tabs[key] = b
	for side in 2:
		for k in Sim.CHARS.size():
			var code: String = Sim.CHARS[k]
			var b := Button.new()
			b.focus_mode = FOCUS_NONE
			for state in ["normal", "hover", "pressed", "hover_pressed"]:
				b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
			b.position = _cell(side, k) - Vector2(68, 56)
			b.size = Vector2(136, 138)
			b.pressed.connect(func():
				if side == 0:
					me = code
				else:
					foe = code)
			add_child(b)
	button("開始", "hero", Rect2(452, 596, 376, 100), Kit.HOT, "", 56).pressed.connect(func(): start.emit(mode, [me, foe]))
	for k in 2:
		var b := button(["開", "關"][k], "tab", Rect2(172 + k * 118, 622, 112, 48), Kit.GOLD, "", 23)
		b.pressed.connect(func(): items_picked.emit(k == 0))
		_switch.append(b)
	set_items(true)
	choose(mode)

func set_items(on: bool) -> void:
	for k in _switch.size():
		_switch[k].on = (k == 0) == on

func choose(key: String) -> void:
	mode = key
	for k in _tabs:
		_tabs[k].on = k == key
	for b in _switch:
		b.visible = key != "training"

func _cell(side: int, k: int) -> Vector2:
	return Vector2((112 if side == 0 else 736) + (k % 4) * 144, 310 + (k / 4) * 150)

func _process(delta: float) -> void:
	super(delta)
	if visible:
		_paint.queue_redraw()

func _draw_page() -> void:
	var c := _paint
	for side in 2:
		var chosen: String = me if side == 0 else foe
		var col: Color = Kit.COLORS[chosen]
		var x := 36.0 if side == 0 else 660.0
		Kit.panel(c, Rect2(x, 204, 584, 376), col)
		var title: String = "你的角色" if side == 0 else ("木樁" if mode == "training" else "電腦")
		Kit.heading(c, "%s　%s" % [title, Kit.NAMES[chosen]], Vector2(x + 28, 244), col, 26)
		for k in Sim.CHARS.size():
			var code: String = Sim.CHARS[k]
			var on := code == chosen
			var at := _cell(side, k)
			Kit.avatar(c, code, at, 48 if on else 40, Kit.COLORS[code] if on else Color(0.32, 0.42, 0.58), side == 1)
			Kit.text(c, Kit.NAMES[code], at + Vector2(-60, 74), 18, Kit.COLORS[code] if on else Kit.DIM, 120, HORIZONTAL_ALIGNMENT_CENTER, 900 if on else 500)
	if mode != "training":
		Kit.text(c, "對戰道具", Vector2(48, 654), 23, Kit.TEXT, 120, HORIZONTAL_ALIGNMENT_LEFT, 900)
	for m in MODES:  # 模式說明放在標題列右邊
		if m[0] == mode:
			Kit.text(c, m[2], Vector2(640, 68), 21, Kit.DIM, 600, HORIZONTAL_ALIGNMENT_RIGHT, 700)
