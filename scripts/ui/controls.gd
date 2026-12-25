# 按鍵與震動：直接拖曳按鍵換位置，調大小、透明度、震動。改了立刻存。
extends "res://scripts/ui/screen.gd"

const Pad := preload("res://scripts/pad.gd")
const Haptics := preload("res://scripts/haptics.gd")
const PANEL := Rect2(410, 124, 460, 456)

signal changed(vibration: int)

var pad: Control          # 對戰用的那一份，直接改它的配置
var picked := Pad.STICK_ID
var vibration := 1
var preview := Pad.new()  # 這一頁畫的按鍵，和 pad 共用配置
var _touch := Control.new()
var _marks := Control.new()
var _panel := Control.new()
var _zoom := HSlider.new()
var _fade := HSlider.new()
var _tabs := []
var _dragging := false
var _grip := Vector2.ZERO  # 手指離按鍵中心多遠，拖曳時保持不變

func _init() -> void:
	super("按鍵與震動", "bg_reactor")

func _ready() -> void:
	super()
	preview.duo = true  # 換人鍵也要能調
	preview.stocks = 3
	preview.set_process_input(false)
	add_child(preview)
	_marks.mouse_filter = MOUSE_FILTER_IGNORE
	_marks.draw.connect(_draw_marks)
	add_child(_marks)
	_touch.position = Vector2(-600, 104)  # 寬螢幕的按鍵會超出 1280，接觸控的範圍要更寬
	_touch.size = Vector2(Kit.W + 1200, Kit.H - 104)
	_touch.gui_input.connect(_on_touch)
	add_child(_touch)
	_panel.position = PANEL.position
	_panel.size = PANEL.size
	_panel.draw.connect(_draw_panel)
	add_child(_panel)
	_slider(_zoom, 104, Pad.MIN_SCALE, Pad.MAX_SCALE)
	_slider(_fade, 206, Pad.MIN_OPACITY, 1.0)
	_zoom.value_changed.connect(func(v):
		pad.place(picked, pad.center(picked), v)
		_sync())
	_fade.value_changed.connect(func(v):
		pad.opacity = v
		_sync())
	for s in [_zoom, _fade]:
		s.drag_ended.connect(func(_moved): _commit())
	for k in Haptics.LEVELS.size():
		var b := button(Haptics.LEVELS[k], "tab", Rect2(130 + k * 100, 270, 92, 50), Kit.CYAN, "", 24, _panel)
		b.pressed.connect(func():
			vibration = k
			Haptics.play(k, "heavy", true)  # 馬上感覺到強弱
			_sync()
			_commit())
		_tabs.append(b)
	button("還原預設", "ghost", Rect2(32, 376, 190, 56), Kit.CYAN, "", 24, _panel).pressed.connect(func():
		pad.reset_layout()
		_sync()
		_commit())
	button("完成", "solid", Rect2(238, 376, 190, 56), Kit.CYAN, "", 24, _panel).pressed.connect(func(): back.emit())

func _slider(s: HSlider, y: float, low: float, high: float) -> void:
	s.min_value = low
	s.max_value = high
	s.step = 0.05
	s.position = Vector2(32, y)
	s.size = Vector2(310, 48)
	_panel.add_child(s)

func open(battle_pad: Control, level: int) -> void:
	pad = battle_pad
	vibration = level
	picked = Pad.STICK_ID
	_dragging = false
	_sync()

func set_margin(value: float) -> void:
	preview.margin = value

func _commit() -> void:
	changed.emit(vibration)

func _sync() -> void:
	preview.spots = pad.spots
	preview.opacity = pad.opacity
	_zoom.set_value_no_signal(pad.scale_of(picked))
	_fade.set_value_no_signal(pad.opacity)
	for k in _tabs.size():
		_tabs[k].on = k == vibration

func _name_of(id: int) -> String:
	for btn in Pad.BUTTONS:
		if btn[0] == id:
			return btn[1]
	return "方向"

func _on_touch(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_grab(event.position + _touch.position)
		elif _dragging:
			_dragging = false
			_commit()
	elif event is InputEventMouseMotion and _dragging:
		pad.place_on_screen(picked, event.position + _touch.position + _grip, pad.scale_of(picked))
		_sync()

func _grab(at: Vector2) -> void:
	var best := 1.15
	for id in Pad.ids():
		var away := at.distance_to(preview.on_screen(id)) / preview.radius(id)
		if away <= best:
			best = away
			picked = id
			_dragging = true
			_grip = preview.on_screen(id) - at
	_sync()

func _process(delta: float) -> void:
	super(delta)
	if visible and pad != null:
		preview.queue_redraw()
		_marks.queue_redraw()
		_panel.queue_redraw()

func _draw_marks() -> void:
	if pad == null:
		return
	for id in preview.overlapping():
		_marks.draw_arc(preview.on_screen(id), preview.radius(id) + 9, 0, TAU, 64, Kit.HOT, 5.0, true)
	var r := preview.radius(picked) + 16
	for k in 4:
		var from := _t * 0.8 + k * TAU / 4.0
		_marks.draw_arc(preview.on_screen(picked), r, from, from + 0.9, 20, Color.WHITE, 4.0, true)

func _draw_panel() -> void:
	if pad == null:
		return
	var c := _panel
	Kit.panel(c, Rect2(Vector2.ZERO, PANEL.size), Kit.CYAN)
	Kit.text(c, "拖曳按鍵可以換位置，點一下選取", Vector2(32, 44), 18, Kit.DIM)
	Kit.heading(c, "%s的大小" % _name_of(picked), Vector2(32, 92))
	_percent(_zoom.value, 138)
	Kit.heading(c, "全部按鍵的濃淡", Vector2(32, 194))
	_percent(_fade.value, 240)
	Kit.heading(c, "震動", Vector2(32, 304))
	var clash: bool = not preview.overlapping().is_empty()
	Kit.text(c, "紅圈的按鍵疊在一起，容易按錯" if clash else "換人鍵只有雙人換角會出現", Vector2(32, 354), 18,
		Color(1.0, 0.62, 0.5) if clash else Kit.DIM)

func _percent(value: float, y: float) -> void:
	Kit.text(_panel, "%d%%" % roundi(value * 100), Vector2(350, y), 26, Kit.TEXT, 78, HORIZONTAL_ALIGNMENT_RIGHT, 900, true)
