# 招式示範：右邊用分頁選招式或連招，中間用真正的對戰規則演出來。
extends "res://scripts/ui/screen.gd"

const Sim := preload("res://scripts/sim.gd")
const Arena := preload("res://scripts/arena.gd")
const VIEW := Rect2(48, 132, 808, 454.5)
const MOVE_ORDER := ["punch", "kick", "shot", "sk1", "sk2", "ult", "j_punch", "j_kick"]
const COMMAND_ICON := {"P": "fist", "K": "kick", "S": "shot", "SK1": "sk1", "SK2": "sk2", "ULT": "ult"}

var chosen := "wa"
var tab := "combo"
var arena: Node2D
var route := PackedStringArray()
var _step := 0            # 正在演第幾招
var _wait := 0            # 已經等了幾 tick
var _phase := "lead"      # lead、press、confirm、rest
var _sim: RefCounted
var _index := 0
var _hits := 0
var _damage := 0
var _view: SubViewport
var _frame: Control
var _items := VBoxContainer.new()
var _tabs := {}

func _init() -> void:
	super("招式示範", "bg_reactor")

func _ready() -> void:
	super()
	_frame = _layer(_draw_frame)
	_view = SubViewport.new()
	_view.size = Vector2i(1280, 720)
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_view)
	arena = Arena.new()
	arena.show_marker = false
	_view.add_child(arena)
	var picture := TextureRect.new()
	picture.texture = _view.get_texture()
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.position = VIEW.position
	picture.size = VIEW.size
	picture.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(picture)
	_layer(_draw_overlay)
	for k in Sim.CHARS.size():
		var code: String = Sim.CHARS[k]
		var b := Button.new()
		b.focus_mode = FOCUS_NONE
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		b.position = Vector2(398 + k * 106, 4)
		b.size = Vector2(104, 104)
		b.pressed.connect(func(): show_character(code))
		add_child(b)
	for k in 2:
		var key: String = ["combo", "move"][k]
		var b := button(["連招", "招式"][k], "tab", Rect2(902 + k * 166, 136, 156, 58), Kit.CYAN, "", 25)
		b.pressed.connect(func(): _show_tab(key))
		_tabs[key] = b
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(902, 208)
	scroll.size = Vector2(324, 460)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_items.size_flags_horizontal = SIZE_EXPAND_FILL
	_items.add_theme_constant_override("separation", 8)
	scroll.add_child(_items)
	visibility_changed.connect(_on_visible)
	show_character(chosen)
	_on_visible()

func _layer(painter: Callable) -> Control:
	var c := Control.new()
	c.mouse_filter = MOUSE_FILTER_IGNORE
	c.draw.connect(painter.bind(c))
	add_child(c)
	return c

func _on_visible() -> void:
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if is_visible_in_tree() else SubViewport.UPDATE_DISABLED
	if is_visible_in_tree():
		_restart()

func show_character(code: String) -> void:
	chosen = code
	accent = Kit.COLORS[code]
	_show_tab(tab)

func _show_tab(key: String) -> void:
	tab = key
	for k in _tabs:
		_tabs[k].on = k == key
		_tabs[k].accent = accent
	for old in _items.get_children():
		_items.remove_child(old)
		old.queue_free()
	var list := _entries()
	for k in list.size():
		var row := Button.new()
		row.custom_minimum_size = Vector2(0, 70)
		row.focus_mode = FOCUS_NONE
		row.mouse_filter = MOUSE_FILTER_PASS
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			row.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		row.draw.connect(_draw_row.bind(row, k))
		row.pressed.connect(func(): play(k))
		_items.add_child(row)
	play(0)

func _entries() -> Array:
	if tab == "combo":
		return Sim.COMBOS[chosen]
	var moves: Dictionary = Sim.character(chosen).moves
	return MOVE_ORDER.filter(func(id): return moves.has(id))

func play(index: int) -> void:
	_index = index
	route = String(_entries()[index]).split(" ")
	for row in _items.get_children():
		row.queue_redraw()
	_restart()

# ---- 演出：和真人一樣按鍵，由對戰規則決定打不打得中 ----

func _restart() -> void:
	if arena == null or route.is_empty() or not is_visible_in_tree():  # 看不到就不讀角色圖
		return
	var foe := "dan" if chosen != "dan" else "wa"
	_sim = Sim.new([chosen, foe])
	var first: Dictionary = _sim.move(0, route[0])
	var gap := 130
	if first.stance == "air":
		gap = 150
	elif route.size() == 1:
		# 遠距招和位移招拉開一點才看得出效果
		if route[0] == "shot" or first.at_foe or first.drop or first.behind:
			gap = 300
		elif first.dash != 0:
			gap = 210
		else:
			gap = clampi(first.hitbox[0] + first.hitbox[2] - 10, 130, 170)
	_sim.fighters[0].x = (640 - gap / 2) * Sim.SUB
	_sim.fighters[1].x = (640 + gap / 2) * Sim.SUB
	_sim.fighters[0].meter = Sim.METER_STOCK
	if route.size() == 1 and first.grab:
		_sim.fighters[1].x = (640 - gap / 2 + 120) * Sim.SUB
	arena.reset()
	arena.stage = 1
	_step = 0
	_wait = 0
	_hits = 0
	_damage = 0
	_phase = "lead"
	arena.show_state(_sim.snapshot())

func _physics_process(_delta: float) -> void:
	if _sim == null or not is_visible_in_tree():
		return
	var press := _next_input()
	var before: int = _sim.fighters[1].hp
	_sim.step([press, 0])
	_damage += maxi(before - _sim.fighters[1].hp, 0)
	_hits = maxi(_hits, _sim.fighters[1].combo)
	arena.show_state(_sim.snapshot())

func _next_input() -> int:
	_wait += 1
	var me: Dictionary = _sim.fighters[0]
	match _phase:
		"lead":  # 開場停一下；跳攻擊先起跳
			var air: bool = _sim.move(0, route[0]).stance == "air"
			if air and _wait == 30:
				return Sim.UP
			if _wait >= (56 if air else 36):
				_go("press")
				return _sim.move(0, route[0]).button
		"press":
			if me.act == route[_step]:
				_go("confirm")
			elif _wait > Sim.BUFFER + 2:
				_go("rest")
		"confirm":
			if _step + 1 >= route.size():
				_go("rest")
				return 0
			var now: Dictionary = _sim.move(0, route[_step])
			var linked: bool = me.act != now.id if now.stance == "air" else me.hit
			if now.stance == "air" and me.y < 0:
				linked = false
			if linked:
				_step += 1
				_go("press")
				return _sim.move(0, route[_step]).button
			if _wait > 90:
				_go("rest")
		"rest":
			if _wait > 110:
				_restart()
	return 0

func _go(phase: String) -> void:
	_phase = phase
	_wait = 0

# ---- 畫面 ----

func _process(delta: float) -> void:
	super(delta)
	if visible:
		for c in get_children():
			if c is Control and not c is Button:
				c.queue_redraw()

func _command(id: String) -> String:
	var button_bits: int = Sim.character(chosen).moves[id].button
	for key in Sim.COMMANDS:
		if Sim.COMMANDS[key] == button_bits:
			return key
	return "P"

func _key_cap(c: CanvasItem, id: String, at: Vector2, r: float, lit := false) -> void:
	var key := _command(id)
	var col: Color = Kit.KEY_INFO[key][1]
	if lit:
		Kit.glow(c, at, Vector2.ONE * r * 2.3, Color(col, 0.9))
	c.draw_circle(at, r, Color(col.darkened(0.1) if lit else col.darkened(0.7), 0.95))
	c.draw_arc(at, r, 0, TAU, 32, col.lightened(0.4) if lit else col, 2.0, true)
	Kit.icon(c, COMMAND_ICON[key], at, r * 0.55, Color.WHITE)
	if id.begins_with("j_"):  # 空中：左上角加一個向上箭頭
		var n := at + Vector2(-r * 0.75, -r * 0.75)
		c.draw_circle(n, r * 0.42, Color.WHITE)
		c.draw_colored_polygon(PackedVector2Array([n + Vector2(0, -r * 0.28), n + Vector2(r * 0.26, r * 0.18), n + Vector2(-r * 0.26, r * 0.18)]), Kit.INK)

func _draw_row(row: Button, k: int) -> void:
	var on := k == _index
	var r := Rect2(Vector2.ZERO, row.size - Vector2(8, 0))
	var col := accent
	Kit.gradient(row, Kit.cut(r, 13), Color(col, 0.5) if on else Color(0.1, 0.18, 0.3, 0.9), Color(col.darkened(0.7), 0.95) if on else Color(0.03, 0.06, 0.12, 0.95))
	Kit.outline(row, Kit.cut(r, 13), col.lightened(0.3) if on else Color(col, 0.3), 2.5 if on else 1.5)
	var id: String = _entries()[k]
	if tab == "combo":
		var ids := id.split(" ")
		Kit.text(row, str(k + 1), Vector2(10, 46), 28, Color.WHITE if on else Kit.DIM, 28, HORIZONTAL_ALIGNMENT_CENTER, 900, true)
		var gap := minf(44.0, (r.size.x - 74) / maxf(ids.size() - 1, 1))
		for j in ids.size():
			var at := Vector2(66 + j * gap, 36)
			if j > 0:
				row.draw_line(at - Vector2(gap - 17, 0), at - Vector2(17, 0), Color(1, 1, 1, 0.5), 2)
			_key_cap(row, ids[j], at, 17)
	else:
		var mv: Dictionary = Sim.character(chosen).moves[id]
		_key_cap(row, id, Vector2(40, 36), 21)
		Kit.text(row, mv.get("name", ""), Vector2(76, 32), 23, Kit.TEXT, -1, HORIZONTAL_ALIGNMENT_LEFT, 900)
		var notes := ["傷害 %d" % mv.damage]
		if id.begins_with("j_"):
			notes.append("跳起後按")
		if mv.knockdown:
			notes.append("打倒")
		if mv.cost > 0:
			notes.append("耗 1 格怒氣")
		Kit.text(row, "・".join(PackedStringArray(notes)), Vector2(76, 57), 17, Kit.DIM)

func _draw_frame(c: Control) -> void:
	for k in Sim.CHARS.size():
		var code: String = Sim.CHARS[k]
		var on := code == chosen
		var at := Vector2(450 + k * 106, 44)
		Kit.avatar(c, code, at, 32 if on else 27, Kit.COLORS[code] if on else Color(0.32, 0.42, 0.58))
		Kit.text(c, Kit.NAMES[code], at + Vector2(-44, 51), 15, Kit.COLORS[code] if on else Kit.DIM, 88, HORIZONTAL_ALIGNMENT_CENTER, 700)
	Kit.panel(c, Rect2(36, 120, 832, 568), accent)
	Kit.panel(c, Rect2(886, 120, 358, 568), accent)

func _draw_overlay(c: Control) -> void:
	# 影片框內的上下壓暗與標題
	Kit.outline(c, PackedVector2Array([VIEW.position, Vector2(VIEW.end.x, VIEW.position.y), VIEW.end, Vector2(VIEW.position.x, VIEW.end.y)]), Color(accent, 0.7), 2.0)
	if route.is_empty():
		return
	var moves: Dictionary = Sim.character(chosen).moves
	var current: String = route[_step]
	var pressed := _phase in ["press", "confirm"] or _phase == "rest" and _step == route.size() - 1 and _wait < 30
	Kit.text(c, moves[current].get("name", ""), Vector2(70, 186), 40, Color.WHITE, -1, HORIZONTAL_ALIGNMENT_LEFT, 900, true, 12)
	if _damage > 0:
		Kit.text(c, "%d 連擊" % _hits, Vector2(560, 178), 34, Kit.GOLD, 280, HORIZONTAL_ALIGNMENT_RIGHT, 900, true, 10)
		Kit.text(c, "傷害 %d" % _damage, Vector2(560, 208), 21, Kit.TEXT, 280, HORIZONTAL_ALIGNMENT_RIGHT, 700, false, 7)
	# 按鍵順序，演到哪亮到哪
	var gap := minf(118.0, 760.0 / route.size())
	var x := 452.0 - gap * (route.size() - 1) / 2.0
	for k in route.size():
		var at := Vector2(x + k * gap, 624)
		if k > 0:
			var done := k <= _step and _phase != "lead"
			c.draw_line(at - Vector2(gap - 30, 0), at - Vector2(30, 0), accent if done else Color(1, 1, 1, 0.25), 4)
		_key_cap(c, route[k], at, 26, pressed and k == _step)
		var key: String = Kit.KEY_INFO[_command(route[k])][0]
		Kit.text(c, ("跳＋" if route[k].begins_with("j_") else "") + key, at + Vector2(-50, 52), 18, Kit.TEXT, 100, HORIZONTAL_ALIGNMENT_CENTER, 700)
