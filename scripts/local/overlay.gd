# 本機對戰中蓋在畫面上的東西：暫停鍵與暫停選單、練習模式的開關、連招提示。
extends Control

const Kit := preload("res://scripts/ui/kit.gd")
const Sim := preload("res://scripts/sim.gd")
const Pad := preload("res://scripts/pad.gd")
const ItemArt := preload("res://scripts/ui/item_art.gd")
const FancyButton := preload("res://scripts/ui/fancy_button.gd")

signal pause_pressed
signal resume_pressed
signal restart_pressed
signal setup_pressed
signal home_pressed
signal reset_pressed
signal item_pressed(kind: String)  # 練習模式：放一個道具出來

var session: RefCounted     # session.gd；null = 不顯示
var pad: Control            # 用來在按鍵上圈出下一顆
var _bar: Control           # 上方那排按鈕
var _menu: Control          # 暫停選單
var _back: Button          # 練習模式：直接回選角頁
var _pause: Button
var _reset: Button
var _dummy: Button
var _meter: Button
var _prev: Button
var _next: Button
var _restart: Button
var _items: Array[Button] = []
var _t := 0.0

func _init() -> void:
	size = Vector2(Kit.W, Kit.H)
	theme = Kit.theme()
	mouse_filter = MOUSE_FILTER_IGNORE
	visible = false
	z_index = 5  # 出招中的角色 z_index 是 1（arena.gd），不能蓋到這裡的按鈕和暫停選單

func _ready() -> void:
	_bar = Control.new()
	_bar.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_bar)
	_back = _button(_bar, "返回", "ghost", Kit.GOLD, setup_pressed.emit)
	_back.icon_kind = "back"
	_pause = _button(_bar, "暫停", "ghost", Kit.CYAN, pause_pressed.emit)
	_reset = _button(_bar, "重置位置", "ghost", Kit.CYAN, reset_pressed.emit)
	_dummy = _button(_bar, "", "tab", Kit.GOLD, func():
		session.dummy_guard = not session.dummy_guard
		_labels())
	_meter = _button(_bar, "", "tab", Kit.PINK, func():
		session.meter_full = not session.meter_full
		_labels())
	_prev = _button(_bar, "‹", "ghost", Kit.GREEN, func(): session.choose_combo(session.combo - 1))
	_next = _button(_bar, "›", "ghost", Kit.GREEN, func(): session.choose_combo(session.combo + 1))
	for k in Sim.ITEMS.size():
		var kind: String = Sim.ITEMS[k]
		var b := _button(_bar, "＋" + ItemArt.NAMES[kind], "ghost", ItemArt.COLORS[kind], func(): item_pressed.emit(kind))
		b.position = Vector2(24 + k * 90, 148)
		b.size = Vector2(84, 46)
		_items.append(b)
	_menu = Control.new()
	_menu.size = size
	_menu.mouse_filter = MOUSE_FILTER_STOP
	_menu.visible = false
	_menu.draw.connect(_draw_menu)
	add_child(_menu)
	var rows := [["繼續", "solid", Kit.HOT, resume_pressed], ["重新開始", "ghost", Kit.CYAN, restart_pressed],
		["重選角色", "ghost", Kit.CYAN, setup_pressed], ["回首頁", "ghost", Kit.CYAN, home_pressed]]
	for k in rows.size():
		var sent: Signal = rows[k][3]
		var b := _button(_menu, rows[k][0], rows[k][1], rows[k][2], sent.emit)
		b.position = Vector2(480, 214 + k * 92)
		b.size = Vector2(320, 74)
		if k == 1:
			_restart = b

func _button(parent: Control, label: String, look: String, colour: Color, action: Callable) -> Button:
	var b := FancyButton.new(label, look, colour, "", 30 if label in ["‹", "›"] else 22)
	b.pressed.connect(action)
	parent.add_child(b)
	return b

func open(new_session: RefCounted) -> void:
	session = new_session
	visible = true
	_menu.visible = false
	_bar.visible = true  # 上次是從暫停選單離開的話，menu(true) 把它關掉了
	var training: bool = session.training
	for b in [_back, _reset, _dummy, _meter, _prev, _next] + _items:
		b.visible = training
	var row := [[_back, 100], [_pause, 90], [_reset, 130], [_dummy, 168], [_meter, 150]] if training else [[_pause, 120]]
	var total := -10.0
	for item in row:
		total += item[1] + 10
	var x := 640 - total / 2
	for item in row:
		item[0].position = Vector2(x, 148)
		item[0].size = Vector2(item[1], 46)
		x += item[1] + 10
	_prev.position = Vector2(296, 196)
	_next.position = Vector2(928, 196)
	for b in [_prev, _next]:
		b.size = Vector2(56, 70)
	_labels()
	queue_redraw()

func close() -> void:
	session = null
	visible = false
	_menu.visible = false

func menu(on: bool) -> void:
	_menu.visible = on
	_bar.visible = not on
	if on:
		_restart.visible = true
	_menu.queue_redraw()

# 對戰結束演出時，上面的東西全部收起來
func hide_all() -> void:
	visible = false

func _labels() -> void:
	_dummy.label = "木樁：一直格擋" if session.dummy_guard else "木樁：站著不動"
	_dummy.on = session.dummy_guard
	_meter.label = "怒氣：常滿" if session.meter_full else "怒氣：正常"
	_meter.on = session.meter_full

func _process(delta: float) -> void:
	if visible:
		_t += delta
		queue_redraw()

func _draw() -> void:
	if session == null or not session.training or _menu.visible:
		return
	var r := Rect2(360, 196, 560, 70)
	Kit.gradient(self, Kit.cut(r, 12), Color(0.04, 0.09, 0.17, 0.86), Color(0.01, 0.03, 0.07, 0.9))
	Kit.outline(self, Kit.cut(r, 12), Color(Kit.GOLD if session.done > 0 else Kit.GREEN, 0.7), 1.5)
	var route: PackedStringArray = session.route()
	if route.is_empty():
		Kit.text(self, "連招提示：關（按 ‹ › 選一套）", Vector2(360, 240), 22, Kit.DIM, 560, HORIZONTAL_ALIGNMENT_CENTER, 700)
	else:
		var total: int = Sim.COMBOS[session.chars[0]].size()
		var mark := "✓" if session.completed.has(session.combo) else ""
		Kit.text(self, "連招 %d/%d %s" % [session.combo + 1, total, mark], Vector2(372, 238), 19, Kit.GREEN, 108, HORIZONTAL_ALIGNMENT_LEFT, 900)
		var gap := minf(72.0, 420.0 / route.size())
		for k in route.size():
			var at := Vector2(510 + k * gap, 226)
			_cap(route[k], at, k < session.lit(), k == session.lit() and session.done == 0)
	var note := ""
	var colour := Kit.TEXT
	if session.done > 0:
		note = "連招完成！"
		colour = Kit.GOLD
	elif session.blocked and session.dummy_guard:
		note = "被擋住了（木樁在格擋）"
		colour = Kit.CYAN
	if note != "":
		Kit.text(self, note, Vector2(340, 296), 34 if session.done > 0 else 20, colour, 600, HORIZONTAL_ALIGNMENT_CENTER, 900, false, 7)
	_stats()
	_point()

# 連段數和傷害：放在木樁那一側的血條下面，不擋角色
func _stats() -> void:
	var r := Rect2(1028, 160, 228, 92)
	Kit.gradient(self, Kit.cut(r, 12), Color(0.04, 0.09, 0.17, 0.8), Color(0.01, 0.03, 0.07, 0.86))
	Kit.outline(self, Kit.cut(r, 12), Color(Kit.GOLD, 0.6), 1.5)
	Kit.text(self, "%d 連擊　傷害 %d" % [session.hits, session.damage], Vector2(1028, 198), 25, Color.WHITE, 228, HORIZONTAL_ALIGNMENT_CENTER, 900)
	Kit.text(self, "最高 %d 連擊／傷害 %d" % [session.best_hits, session.best_damage], Vector2(1028, 232), 17, Kit.DIM, 228, HORIZONTAL_ALIGNMENT_CENTER, 700)

# 一顆招式鍵：亮起 = 已經按對，外圈閃爍 = 下一顆
func _cap(id: String, at: Vector2, lit: bool, next: bool) -> void:
	var mv: Dictionary = Sim.character(session.chars[0]).moves[id]
	var key: String = Sim.COMMANDS.find_key(mv.button)
	var col: Color = Kit.KEY_INFO[key][1]
	if lit:
		Kit.glow(self, at, Vector2.ONE * 40, Color(col, 0.9))
	draw_circle(at, 22, Color(col.darkened(0.1) if lit else col.darkened(0.72), 0.96))
	draw_arc(at, 22, 0, TAU, 32, col.lightened(0.4) if lit else col, 2.0, true)
	if next:
		draw_arc(at, 27 + 2.0 * sin(_t * 9.0), 0, TAU, 32, Color.WHITE, 2.5, true)
	Kit.icon(self, {"P": "fist", "K": "kick", "S": "shot", "SK1": "sk1", "SK2": "sk2", "ULT": "ult"}[key], at, 12, Color.WHITE)
	var label: String = ("跳＋" if mv.stance == "air" else "") + Kit.KEY_INFO[key][0]
	if pad.keyboard:
		label += " " + Pad.CAPS[mv.button]
	Kit.text(self, label, at + Vector2(-36, 37), 14, Color.WHITE if lit or next else Kit.DIM, 72, HORIZONTAL_ALIGNMENT_CENTER, 700, false, 5)

# 在操作鍵上圈出下一顆要按的
func _point() -> void:
	var id: String = session.next_move()
	if id == "":
		return
	var mv: Dictionary = Sim.character(session.chars[0]).moves[id]
	var width := 4.0 + sin(_t * 9.0)
	# 位置跟著玩家自己調過的按鍵配置
	var key: int = mv.button
	var at: Vector2 = pad.on_screen(key)
	var radius: float = pad.radius(key) + 9
	if mv.stance == "air" and session.sim.fighters[0].y == 0:  # 要先跳：圈搖桿上緣
		at = pad.on_screen(Pad.STICK_ID) + Vector2(0, -pad.radius(Pad.STICK_ID) * 0.7)
		radius = 34.0
	draw_arc(at, radius, 0, TAU, 48, Kit.GOLD, width, true)

func _draw_menu() -> void:
	var wide := get_viewport_rect().size.x
	_menu.draw_rect(Rect2(Kit.W / 2 - wide / 2, 0, wide, Kit.H), Color(0.0, 0.01, 0.04, 0.72))
	Kit.panel(_menu, Rect2(430, 108, 420, 490), Kit.CYAN, true)
	Kit.text(_menu, "暫停", Vector2(430, 176), 44, Color.WHITE, 420, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 8)
