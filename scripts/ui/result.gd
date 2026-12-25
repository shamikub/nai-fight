# 勝負演出：自己的角色在左邊大大地慶祝或大哭，對手在右後方。只是畫面，不影響對戰。
extends Control

signal finished

const Kit := preload("res://scripts/ui/kit.gd")
const MetalText := preload("res://scripts/ui/metal_text.gd")
const Data := preload("res://scripts/ui/result_data.gd")
const FancyButton := preload("res://scripts/ui/fancy_button.gd")
const REPLAY_SECONDS := 12.0  # 有精彩重播可看時，結算畫面停久一點
const STAGE_FILES := ["bg_hangar", "bg_reactor", "bg_rooftop", "bg_datacenter", "bg_orbital", "bg_milkplant"]
const PAPER := [Color(1, 0.83, 0.25), Color(1, 0.36, 0.62), Color(0.3, 0.9, 1), Color(0.55, 1, 0.5), Color(1, 1, 1)]
const TEAR := Color(0.45, 0.82, 1.0)
const FLOOR := 628.0
const BIG := Vector2(372, FLOOR)
const SMALL := Vector2(968, FLOOR - 26)
const SKIP_AFTER := 0.9

static var _pending := {}  # 背景讀圖中、還沒取回的路徑

var outcome := "win"      # win、lose、draw
var _me := {}             # {"code", "name", "kind"}
var _foe := {}
var _score := ""
var ranks: Array = []     # 大亂鬥的名次：[{"place", "name", "wins", "color", "me"}]，照名次排好；單挑是空的
var _stage := 0
var _t := 0.0
var _length := 6.0
var _sheets := {}         # 演出中才留在記憶體
var _title: Control
var _light: Node2D        # 加色：光束、光點
var _front: Node2D        # 眼淚、彩帶、雨
var _paper: Array = []
var _replay: Button
var _done := false        # 已經發過 finished

class Layer extends Node2D:
	var painter: Callable
	func _init(f: Callable, additive := false) -> void:
		painter = f
		if additive:
			var m := CanvasItemMaterial.new()
			m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
			material = m
	func _draw() -> void:
		painter.call(self)

func _init() -> void:
	size = Vector2(Kit.W, Kit.H)
	visible = false

func _ready() -> void:
	var back := Layer.new(_draw_back)
	add_child(back)
	_light = Layer.new(_draw_light, true)
	add_child(_light)
	add_child(Layer.new(_draw_cast))
	_front = Layer.new(_draw_front)
	add_child(_front)
	_title = MetalText.new("", 150, "gold", 10.0)
	_title.size = Vector2(640, 210)
	_title.position = Vector2(650, 66)
	_title.pivot_offset = _title.size / 2.0
	add_child(_title)

static func _path(code: String, kind: String) -> String:
	return "res://assets/result/%s_%s.webp" % [code, kind]

# 一分出勝負就先在背景讀圖，演出開始時才不會卡。
# 每個要求都要取回一次（重複要求也算），否則拼圖會一直留在記憶體。
static func warm(code: String, kind: String) -> void:
	var path := _path(code, kind)
	if Data.SHEETS.has("%s_%s" % [code, kind]) and not _pending.has(path):
		_pending[path] = true
		ResourceLoader.load_threaded_request(path)

static func _take(path: String) -> Texture2D:
	_pending.erase(path)
	return ResourceLoader.load_threaded_get(path)

func play(result: String, me: Dictionary, foe: Dictionary, score: String, stage: int, seconds: float) -> void:
	outcome = result
	drop_replay()
	_me = me
	_foe = foe
	_score = score
	_stage = stage
	_length = seconds
	_t = 0.0
	_done = false
	_me.kind = "win" if result == "win" else "lose"
	_foe.kind = "win" if result == "lose" else "lose"
	for who in [_me, _foe]:
		var key := "%s_%s" % [who.code, who.kind]
		if Data.SHEETS.has(key) and not _sheets.has(key):
			warm(who.code, who.kind)
			_sheets[key] = _take(_path(who.code, who.kind))
	_title.text = {"win": "你贏了", "lose": "你輸了", "draw": "平手"}[result]
	_title.set_palette("gold" if result == "win" else "ice")
	_paper.clear()
	if result == "win":
		for i in 130:
			var left := i % 2 == 0
			_paper.append({"at": Vector2(-140 if left else 1420, 560), "v": Vector2(randf_range(250, 1250) * (1 if left else -1), randf_range(-1350, -620)),
				"c": PAPER[i % PAPER.size()], "s": randf_range(7, 13), "r": randf() * TAU, "w": randf_range(3, 9), "wait": 0.12 + randf() * 0.25 + (1.4 if i % 5 == 4 else 0.0)})
	visible = true
	_refresh()

# 顯示「精彩重播」按鈕（play() 之後呼叫）
func offer_replay(pressed: Callable, linger: bool) -> void:
	drop_replay()
	_replay = FancyButton.new("精彩重播", "solid", Kit.CYAN, "", 28)
	_replay.position = Vector2(1060, 624)
	_replay.size = Vector2(200, 68)
	_replay.pressed.connect(pressed)
	_replay.disabled = true  # 右下角是攻擊鍵的位置，剛打完還在連按時不要誤開
	add_child(_replay)
	if linger:
		_length = maxf(_length, REPLAY_SECONDS)

func skip() -> void:
	_finish()

func drop_replay() -> void:
	if _replay != null:
		_replay.queue_free()
		_replay = null

func close() -> void:
	drop_replay()
	visible = false
	ranks = []
	_sheets.clear()
	_paper.clear()
	for path in _pending.keys():  # 讀了但沒演到（中途離開）
		_take(path)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and _t > SKIP_AFTER:
		accept_event()
		_finish()

func _finish() -> void:
	if visible and not _done:
		_done = true  # 只通知一次；時間不動，之後重畫還是同一格
		finished.emit()

func _process(delta: float) -> void:
	if not visible or _done:
		return
	_t += delta
	if _replay != null:
		_replay.disabled = _t < SKIP_AFTER
	for p in _paper:
		if _t < p.wait:
			continue
		p.v.y += 900.0 * delta
		p.v *= pow(0.16, delta)  # 空氣阻力：衝上去之後慢慢飄
		p.at += p.v * delta + Vector2(sin(_t * 2.0 + p.r) * 40.0 * delta, 0)
		if p.at.y > 760.0 and _t < _length - 1.0:  # 落到底的從上面再飄下來
			p.at = Vector2(randf_range(-120, 1400), -20)
			p.v = Vector2.ZERO
	_refresh()
	if _t >= _length:
		_finish()

func _refresh() -> void:
	var k := clampf((_t - 0.22) / 0.4, 0.0, 1.0)
	_title.visible = k > 0.0
	_title.modulate.a = minf(1.0, k * 3.0)
	if outcome == "win":
		_title.scale = Vector2.ONE * (1.0 + 1.3 * pow(1.0 - k, 3.0) + 0.025 * sin(_t * 6.0) * k)
		_title.rotation = -0.05
		_title.position.y = 66
	else:  # 從上面掉下來，歪一邊晃一晃
		_title.scale = Vector2.ONE
		_title.position.y = 66 - 260.0 * pow(1.0 - k, 2.0)
		_title.rotation = (0.05 if outcome == "lose" else 0.0) + 0.13 * sin(maxf(_t - 0.55, 0.0) * 9.0) * exp(-maxf(_t - 0.55, 0.0) * 2.6)
	for n in get_children():
		if n is Layer:
			n.queue_redraw()

func _span() -> Vector2:  # 畫面左右邊界（手機比 16:9 寬）
	var extra := maxf(get_viewport_rect().size.x - Kit.W, 0.0) / 2.0 + 4.0
	return Vector2(-extra, Kit.W + extra)

# ---- 背景 ----

func _draw_back(c: CanvasItem) -> void:
	var s := _span()
	var a := clampf(_t / 0.22, 0.0, 1.0)
	var wide := s.y - s.x
	var h := maxf(wide * 512.0 / 896.0, 720.0)
	var tint := Color(0.42, 0.34, 0.5, a) if outcome == "win" else Color(0.16, 0.22, 0.36, a)
	c.draw_texture_rect(Kit.image("res://assets/stages/%s.jpg" % STAGE_FILES[_stage % STAGE_FILES.size()]), Rect2(s.x, 360 - h * 0.56 - _t * 3.0, wide, h * 1.08), false, tint)
	var full := PackedVector2Array([Vector2(s.x, 0), Vector2(s.y, 0), Vector2(s.y, 720), Vector2(s.x, 720)])
	if outcome == "win":
		Kit.gradient(c, full, Color(0.2, 0.05, 0.32, 0.72 * a), Color(0.55, 0.16, 0.1, 0.45 * a))
	else:
		Kit.gradient(c, full, Color(0.0, 0.02, 0.08, 0.86 * a), Color(0.02, 0.1, 0.24, 0.6 * a))
	# 地板
	Kit.gradient(c, PackedVector2Array([Vector2(s.x, 560), Vector2(s.y, 560), Vector2(s.y, 720), Vector2(s.x, 720)]), Color(0, 0, 0.03, 0.0), Color(0, 0, 0.03, 0.85 * a))

func _burst(c: CanvasItem, at: Vector2, count: int, reach: float, half: float, turn: float, col: Color) -> void:
	var clear := Color(col, 0.0)
	for k in count:
		var dir := turn + k * TAU / count
		c.draw_polygon(PackedVector2Array([at, at + Vector2.from_angle(dir - half) * reach, at + Vector2.from_angle(dir + half) * reach]), PackedColorArray([col, clear, clear]))

func _pad_ring(c: CanvasItem, at: Vector2, r: float, col: Color, a: float) -> void:
	c.draw_set_transform(at, 0, Vector2(1, 0.2))
	c.draw_circle(Vector2.ZERO, r, Color(col, 0.16 * a))
	c.draw_arc(Vector2.ZERO, r, 0, TAU, 72, Color(col, 0.8 * a), 7, true)
	c.draw_arc(Vector2.ZERO, r * 1.17, _t * 1.4, _t * 1.4 + 2.0, 40, Color(col, 0.7 * a), 5, true)
	c.draw_arc(Vector2.ZERO, r * 1.17, _t * 1.4 + PI, _t * 1.4 + PI + 2.0, 40, Color(col, 0.7 * a), 5, true)
	c.draw_set_transform(Vector2.ZERO)

func _draw_light(c: CanvasItem) -> void:
	var a := clampf((_t - 0.1) / 0.35, 0.0, 1.0)
	var mine: Color = Kit.COLORS.get(_me.get("code", "xiao"), Kit.CYAN)
	if outcome == "win":
		var mid := BIG - Vector2(0, 230)
		_burst(c, mid, 14, 1500, 0.11, _t * 0.22, Color(1.0, 0.72, 0.25, 0.34 * a))
		_burst(c, mid, 9, 1200, 0.07, -_t * 0.15, Color(mine, 0.22 * a))
		Kit.glow(c, mid, Vector2(520, 460) * (1.0 + 0.04 * sin(_t * 6.0)), Color(1.0, 0.8, 0.4, 0.55 * a))
		_pad_ring(c, BIG, 215, Kit.GOLD, a)
		_pad_ring(c, SMALL, 105, TEAR, a * 0.6)
		for k in 34:  # 往上飄的光點
			var u := fmod(_t * (0.16 + k % 5 * 0.04) + k * 0.137, 1.0)
			var x := BIG.x + sin(k * 12.9) * 420.0 + sin(_t + k) * 14.0
			Kit.glow(c, Vector2(x, FLOOR + 20 - u * 560.0), Vector2.ONE * (7.0 + k % 4 * 4.0), Color(1, 0.85, 0.5, (1.0 - u) * a))
		var ring := clampf((_t - 0.2) / 0.6, 0.0, 1.0)
		if ring > 0.0 and ring < 1.0:
			c.draw_arc(mid, 90 + 700 * ring, 0, TAU, 72, Color(1, 0.9, 0.6, 1.0 - ring), 26 * (1.0 - ring) + 1, true)
	else:
		_cone(c, BIG, 250, Color(0.5, 0.75, 1.0, 0.36 * a))
		_pad_ring(c, BIG, 205, Color(0.35, 0.65, 1.0), a * 0.75)
		if outcome == "lose":
			_burst(c, SMALL - Vector2(0, 110), 12, 430, 0.11, _t * 0.3, Color(1.0, 0.72, 0.25, 0.4 * a))
			_pad_ring(c, SMALL, 110, Kit.GOLD, a)
		else:
			_cone(c, SMALL, 140, Color(0.5, 0.75, 1.0, 0.3 * a))
			_pad_ring(c, SMALL, 105, Color(0.35, 0.65, 1.0), a * 0.75)

func _cone(c: CanvasItem, foot: Vector2, half: float, col: Color) -> void:
	var top := Vector2(foot.x, -60)
	for w in [1.0, 0.62]:
		c.draw_polygon(PackedVector2Array([top + Vector2(-34, 0) * w, top + Vector2(34, 0) * w, foot + Vector2(half * w, 6), foot + Vector2(-half * w, 6)]),
			PackedColorArray([col, col, Color(col, 0.05), Color(col, 0.05)]))
	c.draw_set_transform(foot, 0, Vector2(1, 0.2))
	Kit.glow(c, Vector2.ZERO, Vector2.ONE * half * 1.25, Color(col, 0.9 * col.a / 0.36))
	c.draw_set_transform(Vector2.ZERO)

# ---- 角色 ----

func _frame(d: Dictionary) -> int:
	var i := int(_t * d.fps)
	return i % int(d.n) if d.loop else mini(i, int(d.n) - 1)

# 回傳：腳底位置和「拼圖像素 -> 畫面」的比例
func _place(who: Dictionary, big: bool) -> Array:
	var wait := 0.08 if big else 0.3
	var k := clampf((_t - wait) / 0.42, 0.0, 1.0)
	var e := 1.0 - pow(1.0 - k, 3.0) * cos(k * 5.0)  # 衝過頭再彈回來
	var goal := BIG if big else SMALL
	var at := goal + Vector2((-760.0 if big else 620.0) * (1.0 - e), 0)
	return [at, (1.42 if big else 0.62), k]

func _draw_one(c: CanvasItem, who: Dictionary, big: bool) -> void:
	if who.is_empty():
		return
	var pl := _place(who, big)
	var at: Vector2 = pl[0]
	if pl[2] <= 0.0:
		return
	var key := "%s_%s" % [who.code, who.kind]
	c.draw_set_transform(at, 0, Vector2(1, 0.17))
	Kit.glow(c, Vector2.ZERO, Vector2.ONE * (210 if big else 105), Color(0, 0, 0.02, 0.9))
	c.draw_set_transform(Vector2.ZERO)
	var tint := Color.WHITE if who.kind == "win" else Color(0.86, 0.92, 1.0)
	if not _sheets.has(key):  # 還沒有專屬動畫的角色：用正面圖跳或垂頭
		var tex := Kit.portrait(who.code)
		var beat := absf(sin(_t * 7.0))
		var lift := beat * 46.0 if who.kind == "win" else 0.0
		var rot := 0.09 * sin(_t * 7.0) if who.kind == "win" else 0.16 + 0.05 * sin(_t * 5.0)
		var sq := Vector2(1.06 - 0.08 * beat, 0.94 + 0.08 * beat) if who.kind == "win" else Vector2(1.05, 0.9)
		c.draw_set_transform(at - Vector2(0, lift * pl[1]), rot, sq * pl[1])
		c.draw_texture_rect(tex, Rect2(-384, -720, 768, 768), false, tint)
		c.draw_set_transform(Vector2.ZERO)
		return
	var d: Dictionary = Data.SHEETS[key]
	var i := _frame(d)
	if who.kind == "win":  # 圖只有兩張，用小跳補出節奏
		at.y -= absf(sin(_t * PI * d.fps)) * 34.0 * pl[1]
	var src := Rect2(Vector2(i % int(d.cols), i / int(d.cols)) * d.cell, d.cell)
	var s: float = pl[1] / d.unit
	# 地板倒影
	c.draw_set_transform(at + Vector2(0, 4), 0, Vector2(s, -s * 0.55))
	c.draw_texture_rect_region(_sheets[key], Rect2(-d.foot, d.cell), src, Color(tint, 0.16))
	c.draw_set_transform(at, 0, Vector2(s, s))
	c.draw_texture_rect_region(_sheets[key], Rect2(-d.foot, d.cell), src, tint)
	c.draw_set_transform(Vector2.ZERO)

func _draw_cast(c: CanvasItem) -> void:
	_draw_one(c, _foe, false)
	_draw_one(c, _me, true)

# ---- 前景 ----

func _draw_tears(c: CanvasItem, who: Dictionary, big: bool) -> void:
	if who.is_empty() or who.kind != "lose" or _t < 0.6:
		return
	var key := "%s_%s" % [who.code, who.kind]
	if not _sheets.has(key):
		return
	var d: Dictionary = Data.SHEETS[key]
	var pl := _place(who, big)
	var eyes: Array = d.eyes[_frame(d)]
	var s: float = pl[1] / d.unit
	var u: float = pl[1]
	var mid: Vector2 = (eyes[0] + eyes[1]) / 2.0
	var grow := clampf((_t - 0.6) / 0.35, 0.0, 1.0)
	# 腳邊的水窪越積越大
	c.draw_set_transform(pl[0] + Vector2(0, 10 * u), 0, Vector2(1, 0.17))
	var pool := (70.0 + 75.0 * clampf((_t - 0.8) / 3.0, 0.0, 1.0)) * u
	c.draw_circle(Vector2.ZERO, pool, Color(TEAR, 0.34))
	c.draw_arc(Vector2.ZERO, pool * (0.3 + 0.7 * fmod(_t * 1.3, 1.0)), 0, TAU, 48, Color(1, 1, 1, 0.55 * (1.0 - fmod(_t * 1.3, 1.0))), 4, true)
	c.draw_set_transform(Vector2.ZERO)
	for e in eyes:
		var from: Vector2 = pl[0] + (e - d.foot) * s
		var way := signf(e.x - mid.x) if absf(e.x - mid.x) > 4.0 else 1.0
		var drop: float = pl[0].y - from.y
		var pulse := 1.0 + 0.12 * sin(_t * 17.0 + way)
		var v := Vector2(way * 105.0, -150.0) * u * pulse
		var g := 2.0 * (drop - v.y)
		# 噴泉式的水柱：根部細、往下漸寬，一路流到地板
		var steps := 26
		var a0 := Vector2.ZERO
		var b0 := Vector2.ZERO
		for k in steps + 1:
			var q := k / float(steps) * grow
			var p := from + v * q + Vector2(0, 0.5 * g * q * q)
			var n := (v + Vector2(0, g * q)).normalized().orthogonal()
			var w := (2.5 + 8.5 * smoothstep(0.0, 0.55, q)) * u * (1.0 + 0.14 * sin(q * 22.0 - _t * 30.0))
			var a1 := p + n * w
			var b1 := p - n * w
			if k > 0:
				var alpha := 0.92 - 0.35 * q
				for part in [[0.0, 1.0, Color(0.2, 0.56, 0.96)], [0.12, 0.88, TEAR], [0.24, 0.5, Color(0.93, 0.99, 1)]]:
					var tone := Color(part[2], alpha)
					c.draw_primitive(PackedVector2Array([a0.lerp(b0, part[0]), a1.lerp(b1, part[0]), a1.lerp(b1, part[1]), a0.lerp(b0, part[1])]), PackedColorArray([tone, tone, tone, tone]), PackedVector2Array())
			a0 = a1
			b0 = b1
		for k in 9:
			var q := fmod(_t * 1.5 + k * 0.117, 1.0)
			if q > grow:
				continue
			var spread := Vector2(sin(k * 7.3) * 60.0, cos(k * 4.1) * 46.0) * u
			var p := from + (v + spread) * q + Vector2(0, 0.5 * g * q * q)
			c.draw_circle(p, (2.4 + k % 3 * 1.3) * u, Color(0.72, 0.93, 1, 0.95))
		for k in 4:  # 落地水花
			var q := fmod(_t * 2.4 + k * 0.25, 1.0)
			var land := Vector2(from.x + v.x, pl[0].y + 4 * u)
			c.draw_circle(land + Vector2((k - 1.5) * 26.0 * q, -70.0 * q * (1.0 - q)) * u, 3.4 * u * (1.0 - q), Color(0.8, 0.95, 1, 0.9 * grow))

func _draw_front(c: CanvasItem) -> void:
	var s := _span()
	if outcome != "win":
		for k in 70:  # 雨
			var speed := 900.0 + k % 6 * 130.0
			var x := s.x + fmod(k * 173.3 + _t * -90.0 + 90000.0, s.y - s.x)
			var y := fmod(k * 97.7 + _t * speed, 800.0) - 60.0
			c.draw_line(Vector2(x, y), Vector2(x - 4, y + 34 + k % 3 * 12), Color(0.6, 0.8, 1.0, 0.1 + 0.07 * (k % 3)), 1.6, true)
	_draw_tears(c, _foe, false)
	_draw_tears(c, _me, true)
	for p in _paper:
		if _t < p.wait:
			continue
		var turn: float = p.r + _t * p.w
		c.draw_set_transform(p.at, p.r + _t * p.w * 0.35, Vector2(1.0, cos(turn)))
		c.draw_rect(Rect2(-p.s, -p.s * 0.55, p.s * 2, p.s * 1.1), p.c.darkened(0.25 if cos(turn) < 0 else 0.0))
	c.draw_set_transform(Vector2.ZERO)
	# 比數和名字
	var a := clampf((_t - 0.6) / 0.3, 0.0, 1.0)
	if a > 0.0 and not ranks.is_empty():
		for k in ranks.size():
			var row: Dictionary = ranks[k]
			var box := Rect2(750, 262 + k * 44, 440, 38)
			c.draw_colored_polygon(Kit.slant(box, 12), Color(row.color.darkened(0.75), 0.88 * a))
			Kit.outline(c, Kit.slant(box, 12), Color(row.color, a), 3.0 if row.me else 1.5)
			Kit.text(c, "第 %d 名" % row.place, Vector2(772, 289 + k * 44), 22, Color(Kit.GOLD if row.place == 1 else Kit.DIM, a), 80, HORIZONTAL_ALIGNMENT_LEFT, 900)
			Kit.text(c, row.name + ("（你）" if row.me else ""), Vector2(862, 289 + k * 44), 22, Color(1, 1, 1, a), 240, HORIZONTAL_ALIGNMENT_LEFT, 900)
			Kit.text(c, "%d 勝" % row.wins, Vector2(1100, 289 + k * 44), 20, Color(Kit.TEXT, a), 74, HORIZONTAL_ALIGNMENT_RIGHT, 700)
	elif a > 0.0:
		var line := "%s　%s　%s" % [_me.get("name", ""), _score, _foe.get("name", "")]
		var w := Kit.text_width(line, 26, 900)
		var r := Rect2(970 - w / 2 - 30, 272, w + 60, 46)
		c.draw_colored_polygon(Kit.slant(r, 14), Color(0, 0.01, 0.05, 0.72 * a))
		Kit.outline(c, Kit.slant(r, 14), Color(Kit.GOLD if outcome == "win" else Kit.CYAN, 0.75 * a), 2.0)
		Kit.text(c, line, Vector2(r.position.x, r.position.y + 32), 26, Color(1, 1, 1, a), r.size.x, HORIZONTAL_ALIGNMENT_CENTER, 900)
	if _t > SKIP_AFTER + 0.6:
		Kit.text(c, "點一下繼續", Vector2(640, 700), 20, Color(1, 1, 1, 0.45 + 0.25 * sin(_t * 4.0)), 660, HORIZONTAL_ALIGNMENT_CENTER, 700, false, 6)
	if _t < 0.3:  # 開場閃光
		c.draw_rect(Rect2(s.x, 0, s.y - s.x, 720), Color(1, 1, 1, 0.75 * (1.0 - _t / 0.3)))
