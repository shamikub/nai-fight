# 首頁：中間是出戰角色和「戰鬥」，左邊個人資料與功能，右邊角色介紹。
extends "res://scripts/ui/screen.gd"

const Sim := preload("res://scripts/sim.gd")
const LOGO := "res://assets/app/logo.png"  # 用到才讀：伺服器映像沒有圖片

signal battle
signal open_settings
signal open_dojo
signal open_local(mode: String)
signal picked(code: String)

var chosen := "wa"
var nickname := ""
var avatar_code := "wa"
var online := "offline"   # offline、connecting、online
var status_text := ""
var others := 0           # 線上的其他人數
var _stage: Control
var _side: Control
var _tabs := {}
var _swap := 1.0          # 換角色的進場動畫

func _init() -> void:
	super("", "bg_rooftop")

func _ready() -> void:
	super()
	_stage = _layer(_draw_stage)
	var logo := TextureRect.new()  # 原圖 1024x384，四周是透明邊
	logo.texture = Kit.image(LOGO)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.mouse_filter = MOUSE_FILTER_IGNORE
	logo.position = Vector2(400, -4)
	logo.size = Vector2(420, 157.5)
	add_child(logo)
	_side = _layer(_draw_side)
	var profile := button("", "ghost", Rect2(36, 30, 262, 92))
	profile.self_modulate.a = 0.0
	profile.pressed.connect(func(): open_settings.emit())
	button("電腦對戰", "ghost", Rect2(36, 282, 236, 76), Kit.HOT, "swords", 27).pressed.connect(func(): open_local.emit("easy"))
	button("練習模式", "ghost", Rect2(36, 372, 236, 76), Kit.GOLD, "fist", 27).pressed.connect(func(): open_local.emit("training"))
	button("招式示範", "ghost", Rect2(36, 462, 236, 76), Kit.GREEN, "book", 27).pressed.connect(func(): open_dojo.emit())
	button("設定", "ghost", Rect2(36, 552, 236, 76), Kit.CYAN, "gear", 27).pressed.connect(func(): open_settings.emit())
	button("戰鬥", "hero", Rect2(422, 566, 376, 122), Kit.HOT, "", 66).pressed.connect(func(): battle.emit())
	for k in Sim.CHARS.size():
		var code: String = Sim.CHARS[k]
		var tab := Button.new()
		tab.flat = true
		tab.focus_mode = FOCUS_NONE
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			tab.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		tab.position = Vector2(930 + (k % 4) * 78, 92 + (k / 4) * 68)
		tab.size = Vector2(76, 66)
		tab.pressed.connect(func(): picked.emit(code))
		add_child(tab)
		_tabs[code] = tab

func _layer(painter: Callable) -> Control:
	var c := Control.new()
	c.mouse_filter = MOUSE_FILTER_IGNORE
	c.draw.connect(painter.bind(c))
	add_child(c)
	return c

func select(code: String) -> void:
	if code != chosen:
		chosen = code
		_swap = 0.0
	accent = Kit.COLORS[code]

func _process(delta: float) -> void:
	super(delta)
	if visible:
		_swap = minf(_swap + delta * 3.2, 1.0)
		_stage.queue_redraw()
		_side.queue_redraw()

# 能力值直接從招式資料算，改數值時介紹會跟著變
static func stats(code: String) -> Array:
	var data := Sim.character(code)
	var damage := 0.0
	var reach := 0.0
	var startup := 0.0
	var n := 0
	for id in data.moves:
		var mv: Dictionary = data.moves[id]
		if mv.cost > 0 or mv.stance == "air" or id == "shot":
			continue
		n += 1
		damage += mv.damage
		startup += mv.startup
		reach = maxf(reach, mv.hitbox[0] + mv.hitbox[2])
	damage /= maxf(n, 1)
	startup /= maxf(n, 1)
	return [["力量", clampf(damage / 14.0, 0.15, 1.0)],
		["速度", clampf(data.walk / 7.0 * 0.6 + (12.0 - startup) / 8.0 * 0.5, 0.15, 1.0)],
		["距離", clampf((reach - 80.0) / 200.0, 0.15, 1.0)]]

func _draw_stage(c: Control) -> void:
	var col: Color = Kit.COLORS[chosen]
	var foot := Vector2(610, 534)
	# 背後的大六角光環
	Kit.glow(c, Vector2(610, 350), Vector2(330, 300), Color(col, 0.3))
	for k in 3:
		var turn := _t * (0.12 + k * 0.07) * (1 if k % 2 == 0 else -1)
		Kit.outline(c, Kit.hexagon(Vector2(610, 345), 176 + k * 27, turn), Color(col, 0.42 - k * 0.11), 5.0 - k * 1.5)
	# 其他角色站在後面
	var rest := Sim.CHARS.filter(func(x): return x != chosen)
	for k in rest.size():
		if k < 2:  # 只放兩隻當背景，其餘不擠進來
			var x: float = [384.0, 836.0][k]
			_figure(c, rest[k], Vector2(x, 520), 400, Color(0.32, 0.38, 0.6, 0.92), k)
	# 投影台
	c.draw_set_transform(foot, 0, Vector2(1, 0.2))
	c.draw_circle(Vector2.ZERO, 190, Color(0.01, 0.03, 0.07, 0.85))
	c.draw_arc(Vector2.ZERO, 190, 0, TAU, 64, col, 9)
	c.draw_arc(Vector2.ZERO, 160, _t, _t + 4.2, 48, Color(1, 1, 1, 0.7), 5)
	c.draw_arc(Vector2.ZERO, 214, -_t * 0.7, -_t * 0.7 + 2.4, 48, Color(col, 0.7), 5)
	c.draw_set_transform(Vector2.ZERO)
	var beam := PackedVector2Array([Vector2(420, 540), Vector2(800, 540), Vector2(746, 190), Vector2(474, 190)])
	Kit.gradient(c, beam, Color(col, 0.0), Color(col, 0.26))
	var ease_in := 1.0 - pow(1.0 - _swap, 3.0)
	_figure(c, chosen, foot + Vector2((1.0 - ease_in) * 130.0, 0), 620, Color(1, 1, 1, ease_in), 0)

func _figure(c: Control, code: String, foot: Vector2, tall: float, tint: Color, phase: int) -> void:
	var b := sin(_t * 2.4 + phase * 1.7)
	c.draw_set_transform(foot, 0, Vector2(1.0 - 0.01 * b, 1.0 + 0.014 * b))
	# 素材 768x768，腳底在 (384, 720)
	c.draw_texture_rect(Kit.portrait(code), Rect2(-tall / 2, -tall * 720.0 / 768.0, tall, tall), false, tint)
	c.draw_set_transform(Vector2.ZERO)

func _draw_side(c: Control) -> void:
	# 左上：個人資料
	Kit.panel(c, Rect2(36, 30, 262, 92), Kit.CYAN)
	Kit.avatar(c, avatar_code, Vector2(86, 76), 36, Kit.COLORS[avatar_code])
	var shown := nickname if nickname != "" else "點我取暱稱"
	var size_px := 25
	while size_px > 15 and Kit.text_width(shown, size_px, 900) > 152:
		size_px -= 1
	Kit.text(c, shown, Vector2(136, 70), size_px, Kit.TEXT, 154, HORIZONTAL_ALIGNMENT_LEFT, 900)
	var dot: Color = {"online": Kit.GREEN, "connecting": Kit.GOLD, "offline": Kit.HOT}[online]
	var label: String = {"online": "線上 %d 人" % (others + 1), "connecting": "連線中…", "offline": "未連線"}[online]
	Kit.glow(c, Vector2(145, 95), Vector2(15, 15), Color(dot, 0.7 + 0.3 * sin(_t * 4.0)))
	c.draw_circle(Vector2(145, 95), 5, dot)
	Kit.text(c, label, Vector2(160, 102), 18, dot.lerp(Color.WHITE, 0.4), -1, HORIZONTAL_ALIGNMENT_LEFT, 700)
	# 右邊：角色介紹
	var col: Color = Kit.COLORS[chosen]
	Kit.panel(c, Rect2(910, 30, 334, 658), col)
	Kit.heading(c, "角色介紹", Vector2(934, 76), col, 26)
	for k in Sim.CHARS.size():
		var code: String = Sim.CHARS[k]
		var on := code == chosen
		var at := Vector2(968 + (k % 4) * 78, 124 + (k / 4) * 68)
		Kit.avatar(c, code, at, 29 if on else 23, Kit.COLORS[code] if on else Color(0.35, 0.45, 0.6))
	c.draw_line(Vector2(934, 228), Vector2(1220, 228), Color(col, 0.4), 1.5)
	Kit.text(c, Kit.NAMES[chosen], Vector2(934, 270), 36, col.lerp(Color.WHITE, 0.25), -1, HORIZONTAL_ALIGNMENT_LEFT, 900, true, 6)
	var tag := Kit.text_width(Kit.TYPES[chosen], 17, 700) + 24
	Kit.chip(c, Kit.TYPES[chosen], Vector2(1220 - tag, 244), col)
	var lines: PackedStringArray = Kit.INTRO[chosen].split("\n")
	for k in lines.size():
		Kit.text(c, lines[k], Vector2(934, 304 + k * 27), 18, Kit.TEXT, 290)
	var rows := stats(chosen)
	for k in rows.size():
		var y := 372.0 + k * 32
		Kit.text(c, rows[k][0], Vector2(934, y + 14), 18, Kit.DIM, -1, HORIZONTAL_ALIGNMENT_LEFT, 700)
		var r := Rect2(984, y, 236, 16)
		c.draw_colored_polygon(Kit.slant(r.grow(2), 8), Color(0.0, 0.02, 0.05, 0.9))
		Kit.bar(c, r, rows[k][1] * (1.0 - pow(1.0 - _swap, 3.0)), col, false, 7)
		for j in range(1, 10):
			c.draw_line(Vector2(r.position.x + j * 23.6 + 5, y), Vector2(r.position.x + j * 23.6 - 2, y + 16), Color(0, 0.02, 0.05, 0.75), 2)
	c.draw_line(Vector2(934, 472), Vector2(1220, 472), Color(col, 0.4), 1.5)
	var moves: Dictionary = Sim.character(chosen).moves
	var ids := ["shot", "sk1", "sk2", "ult"]
	var keys := ["S", "SK1", "SK2", "ULT"]
	var glyphs := ["shot", "sk1", "sk2", "ult"]
	for k in 4:
		var key: Array = Kit.KEY_INFO[keys[k]]
		var y := 502.0 + k * 47
		c.draw_circle(Vector2(954, y), 18, Color(key[1], 0.2))
		c.draw_arc(Vector2(954, y), 18, 0, TAU, 32, key[1], 2.0, true)
		Kit.icon(c, glyphs[k], Vector2(954, y), 10, Color.WHITE)
		Kit.text(c, key[0], Vector2(984, y + 7), 19, key[1], -1, HORIZONTAL_ALIGNMENT_LEFT, 900)
		if moves.has(ids[k]):
			Kit.text(c, moves[ids[k]].get("name", ""), Vector2(1044, y + 7), 21, Kit.TEXT, -1, HORIZONTAL_ALIGNMENT_LEFT, 700)
	# 連線失敗等訊息
	if status_text != "":
		var w := Kit.text_width(status_text, 19, 700) + 44
		var r := Rect2(610 - w / 2, 160, w, 36)
		Kit.gradient(c, Kit.slant(r, 10), Color(0.25, 0.05, 0.06, 0.94), Color(0.12, 0.02, 0.04, 0.94))
		Kit.outline(c, Kit.slant(r, 10), Kit.HOT, 1.5)
		Kit.text(c, status_text, Vector2(r.position.x, 185), 19, Color(1, 0.9, 0.86), w, HORIZONTAL_ALIGNMENT_CENTER, 700)
