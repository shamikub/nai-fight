# 全部頁面共用的外觀：配色、字型、面板、按鈕底、圖示、血條。新頁面請用這裡的東西，不要自己畫框。
extends RefCounted

const W := 1280.0
const H := 720.0
const CYAN := Color(0.27, 0.9, 1.0)
const GOLD := Color(1.0, 0.8, 0.32)
const HOT := Color(1.0, 0.36, 0.2)
const PINK := Color(1.0, 0.3, 0.58)
const GREEN := Color(0.3, 1.0, 0.62)
const INK := Color(0.015, 0.035, 0.08)
const TEXT := Color(0.92, 0.97, 1.0)
const DIM := Color(0.6, 0.73, 0.86)

const NAMES := {"xiao": "小奶蛙", "wa": "奶蛙", "dan": "奶蛋", "shu": "奶鼠"}
const COLORS := {"xiao": Color(1.0, 0.6, 0.16), "wa": Color(0.24, 1.0, 0.58),
	"dan": Color(1.0, 0.86, 0.25), "shu": Color(1.0, 0.36, 0.76)}
const TYPES := {"xiao": "均衡型", "wa": "長距離型", "dan": "重擊型", "shu": "速攻型"}
const INTRO := {
	"xiao": "個子最小，拳腳平均、連招好上手。\n跳進來的對手用技2頂回去。",
	"wa": "手腳最長，站遠一點也戳得到人。\n技1的舌頭會把對手拉到面前。",
	"dan": "出手慢，但單下傷害全場最高。\n抓到對手收招的空檔就重擊。",
	"shu": "跑得最快、出手也最快。\n貼身之後靠長連招累積傷害。",
}
# 招式按鍵：[按鍵名稱, 顏色]
const KEY_INFO := {"P": ["拳", CYAN], "K": ["腳", CYAN], "S": ["遠程", GREEN], "SK1": ["技1", GOLD], "SK2": ["技2", GOLD], "ULT": ["必殺", PINK]}

static var _fonts := {}
static var _glow: Texture2D
static var _heads := {}
static var _images := {}  # 要留著參照，否則畫完就被釋放，畫面會變白

# 結束程式前放掉快取，否則引擎會回報資源沒釋放
static func clear_cache() -> void:
	_fonts.clear()
	_heads.clear()
	_images.clear()
	_glow = null

# ---- 字型 ----

# weight：500 內文、700 小標、900 標題。slant 只給標題和數字用
static func font(weight := 500, slant := false) -> Font:
	var key := weight * 2 + int(slant)
	if not _fonts.has(key):
		var f := FontVariation.new()
		f.base_font = load("res://assets/fonts/NotoSansTC-game.ttf")
		f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		if slant:
			f.variation_transform = Transform2D(Vector2(1, 0), Vector2(0.2, 1), Vector2.ZERO)
		var system := SystemFont.new()  # 內建字型沒有的字（少見的暱稱）用手機字型
		system.font_names = PackedStringArray(["Noto Sans CJK TC", "Noto Sans CJK", "sans-serif"])
		f.fallbacks = [system] as Array[Font]
		_fonts[key] = f
	return _fonts[key]

# at 是文字左緣與基線。width > 0 時依 align 對齊
static func text(c: CanvasItem, s: String, at: Vector2, size: int, colour := TEXT, width := -1.0,
		align := HORIZONTAL_ALIGNMENT_LEFT, weight := 500, slant := false, outline := 0) -> void:
	var f := font(weight, slant)
	if outline > 0:
		c.draw_string_outline(f, at + Vector2(0, 2), s, align, width, size, outline, Color(INK, colour.a * 0.9))
	c.draw_string(f, at, s, align, width, size, colour)

static func text_width(s: String, size: int, weight := 500, slant := false) -> float:
	return font(weight, slant).get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x

# ---- 形狀 ----

# 左上、右下切角的外框
static func cut(r: Rect2, n: float) -> PackedVector2Array:
	var a := r.position
	var b := r.end
	return PackedVector2Array([Vector2(a.x + n, a.y), Vector2(b.x, a.y), Vector2(b.x, b.y - n),
		Vector2(b.x - n, b.y), Vector2(a.x, b.y), Vector2(a.x, a.y + n)])

static func slant(r: Rect2, lean: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(r.position.x + lean, r.position.y), Vector2(r.end.x, r.position.y),
		Vector2(r.end.x - lean, r.end.y), Vector2(r.position.x, r.end.y)])

static func hexagon(at: Vector2, r: float, turn := 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in 6:
		pts.append(at + Vector2.from_angle(turn + k * TAU / 6.0) * r)
	return pts

# 上下漸層填色
static func gradient(c: CanvasItem, pts: PackedVector2Array, top: Color, bottom: Color) -> void:
	var lo := INF
	var hi := -INF
	for p in pts:
		lo = minf(lo, p.y)
		hi = maxf(hi, p.y)
	var cols := PackedColorArray()
	for p in pts:
		cols.append(top.lerp(bottom, (p.y - lo) / maxf(hi - lo, 1.0)))
	c.draw_polygon(pts, cols)

static func outline(c: CanvasItem, pts: PackedVector2Array, colour: Color, width := 2.0) -> void:
	var loop := pts.duplicate()
	loop.append(pts[0])
	c.draw_polyline(loop, colour, width, true)

# 柔光圓點，用貼圖比疊很多圓便宜
static func glow(c: CanvasItem, at: Vector2, size: Vector2, colour: Color) -> void:
	if _glow == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.3), Color(1, 1, 1, 0)])
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 128
		t.height = 128
		_glow = t
	c.draw_texture_rect(_glow, Rect2(at - size, size * 2.0), false, colour)

# 玻璃面板：陰影、漸層、上緣亮線、角落裝飾
static func panel(c: CanvasItem, r: Rect2, accent := CYAN, strong := false) -> void:
	var n := 22.0
	c.draw_colored_polygon(cut(Rect2(r.position + Vector2(0, 7), r.size), n), Color(0, 0, 0, 0.38))
	gradient(c, cut(r, n), Color(0.07, 0.14, 0.25, 0.93).lerp(accent, 0.09), Color(0.015, 0.035, 0.08, 0.95))
	var sheen := PackedVector2Array([r.position + Vector2(n, 0), Vector2(r.end.x, r.position.y),
		Vector2(r.end.x, r.position.y + 46), Vector2(r.position.x, r.position.y + 46), r.position + Vector2(0, n)])
	gradient(c, sheen, Color(1, 1, 1, 0.075), Color(1, 1, 1, 0.0))
	outline(c, cut(r, n), Color(accent, 0.85 if strong else 0.36), 2.5 if strong else 1.5)
	# 角落粗線
	var a := r.position
	var b := r.end
	c.draw_polyline(PackedVector2Array([a + Vector2(0, n + 26), a + Vector2(0, n), a + Vector2(n, 0), a + Vector2(n + 44, 0)]), accent, 4.0, true)
	c.draw_polyline(PackedVector2Array([b - Vector2(0, n + 26), b - Vector2(0, n), b - Vector2(n, 0), b - Vector2(n + 44, 0)]), accent, 4.0, true)

# 小標題：左邊一道斜條
static func heading(c: CanvasItem, s: String, at: Vector2, accent := CYAN, size := 24) -> void:
	c.draw_colored_polygon(slant(Rect2(at + Vector2(0, -size * 0.82), Vector2(14, size * 0.95)), 6), accent)
	text(c, s, at + Vector2(24, 0), size, TEXT, -1, HORIZONTAL_ALIGNMENT_LEFT, 900, true)

# 標籤小牌
static func chip(c: CanvasItem, s: String, at: Vector2, accent: Color, size := 17) -> float:
	var w := text_width(s, size, 700) + 24
	var r := Rect2(at, Vector2(w, size + 13))
	gradient(c, slant(r, 7), Color(accent, 0.34), Color(accent, 0.14))
	outline(c, slant(r, 7), Color(accent, 0.8), 1.5)
	text(c, s, at + Vector2(0, size + 3), size, accent.lerp(Color.WHITE, 0.55), w, HORIZONTAL_ALIGNMENT_CENTER, 700)
	return w

# 斜切能力條／血條。flip：從右邊往左長
static func bar(c: CanvasItem, r: Rect2, part: float, colour: Color, flip := false, lean := 10.0) -> void:
	if part <= 0.001:
		return
	var w := maxf(r.size.x * minf(part, 1.0), lean + 1.0)
	var box := Rect2(r.end.x - w if flip else r.position.x, r.position.y, w, r.size.y)
	var body := slant(box, lean)
	var dark := colour.darkened(0.45)
	var cols := PackedColorArray([colour.lightened(0.12), colour.lightened(0.12), dark, dark])
	c.draw_polygon(body, cols)
	var shine := Rect2(box.position + Vector2(lean * 0.6, 2), Vector2(maxf(w - lean * 0.8, 1), r.size.y * 0.32))
	c.draw_colored_polygon(slant(shine, minf(lean * 0.3, shine.size.x * 0.4)), Color(1, 1, 1, 0.2))

# ---- 角色圖 ----

static func image(path: String) -> Texture2D:
	if not _images.has(path):
		_images[path] = load(path)
	return _images[path]

static func portrait(code: String) -> Texture2D:
	return image("res://assets/chars/%s_front.png" % code)

# 頭部裁切範圍（正方形）
static func head(code: String) -> Rect2:
	if not _heads.has(code):
		var used := Rect2(portrait(code).get_image().get_used_rect())
		var side := used.size.x * 0.94
		_heads[code] = Rect2(used.position.x + (used.size.x - side) / 2.0, used.position.y - side * 0.06, side, side)
	return _heads[code]

# 六角頭像
static func avatar(c: CanvasItem, code: String, at: Vector2, r: float, accent: Color, flip := false) -> void:
	var shape := hexagon(at, r, PI / 6)
	glow(c, at, Vector2.ONE * r * 1.7, Color(accent, 0.28))
	gradient(c, shape, accent.darkened(0.35), accent.darkened(0.82))
	var tex := portrait(code)
	var src := head(code)
	var uvs := PackedVector2Array()
	for p in shape:
		var q := (p - at) / (r * 2.0)
		if flip:
			q.x = -q.x
		uvs.append((src.position + src.size * (q * 1.02 + Vector2(0.5, 0.5))) / tex.get_size())
	c.draw_polygon(shape, PackedColorArray([Color.WHITE]), uvs, tex)
	outline(c, shape, INK, 7.0)
	outline(c, shape, accent, 3.0)
	outline(c, hexagon(at, r + 6, PI / 6), Color(accent, 0.35), 1.5)

# 雙人換角的選角格：四個頭像，選到的兩隻標上「先發」「接替」
static func team_cell(c: CanvasItem, code: String, at: Vector2, lead: String, partner: String) -> void:
	var on := code == lead or code == partner
	avatar(c, code, at, 36 if on else 30, COLORS[code] if on else Color(0.32, 0.42, 0.58))
	if on:
		var tag := "先發" if code == lead else "接替"
		var w := text_width(tag, 15, 700) + 24
		draw_tag(c, tag, at + Vector2(-w / 2, 18), GOLD if code == lead else CYAN)
	text(c, NAMES[code], Vector2(at.x - 43, at.y + 64), 17, COLORS[code] if on else DIM, 86, HORIZONTAL_ALIGNMENT_CENTER, 900 if on else 500)

# 壓在圖上的小牌（底色不透明）
static func draw_tag(c: CanvasItem, s: String, at: Vector2, accent: Color, size := 15) -> void:
	var w := text_width(s, size, 700) + 24
	var r := Rect2(at, Vector2(w, size + 9))
	c.draw_colored_polygon(slant(r, 6), Color(accent.darkened(0.62), 0.98))
	outline(c, slant(r, 6), accent, 1.5)
	text(c, s, at + Vector2(0, size + 2), size, Color.WHITE, w, HORIZONTAL_ALIGNMENT_CENTER, 700)

# ---- 圖示：以 at 為中心，s 約為半徑 ----

static func icon(c: CanvasItem, kind: String, at: Vector2, s: float, col := Color.WHITE) -> void:
	var w := maxf(s * 0.15, 2.0)
	match kind:
		"fist":  # 側面拳頭：四指、拇指、護腕
			c.draw_colored_polygon(_round(Rect2(at + Vector2(-0.42, -0.62) * s, Vector2(1.18, 1.06) * s), s * 0.3), col)
			var line := col.darkened(0.6)
			for k in 3:
				c.draw_line(at + Vector2(0.24, -0.36 + k * 0.26) * s, at + Vector2(0.74, -0.36 + k * 0.26) * s, line, maxf(s * 0.07, 1.5))
			c.draw_colored_polygon(_round(Rect2(at + Vector2(-0.24, -0.08) * s, Vector2(0.62, 0.3) * s), s * 0.15), line)
			c.draw_colored_polygon(_round(Rect2(at + Vector2(-0.24, -0.12) * s, Vector2(0.56, 0.24) * s), s * 0.12), col)
			c.draw_colored_polygon(_round(Rect2(at + Vector2(-0.94, -0.46) * s, Vector2(0.4, 0.76) * s), s * 0.1), col)
		"kick":
			c.draw_colored_polygon(PackedVector2Array([at + Vector2(-0.5, -0.85) * s, at + Vector2(0.02, -0.85) * s,
				at + Vector2(0.06, 0.02) * s, at + Vector2(0.72, 0.2) * s, at + Vector2(0.85, 0.52) * s, at + Vector2(-0.5, 0.52) * s]), col)
			c.draw_line(at + Vector2(-0.56, 0.74) * s, at + Vector2(0.88, 0.74) * s, col, w)
		"shot":
			c.draw_circle(at + Vector2(0.34, 0) * s, 0.44 * s, col)
			for k in 3:
				var y := (-0.34 + k * 0.34) * s
				c.draw_line(at + Vector2(-0.88 + absf(k - 1) * 0.24, 0) * s + Vector2(0, y), at + Vector2(-0.2, 0) * s + Vector2(0, y), col, w)
		"sk1":  # 衝刺
			for k in 2:
				var x := (-0.55 + k * 0.62) * s
				c.draw_polyline(PackedVector2Array([at + Vector2(x, -0.6 * s), at + Vector2(x + 0.55 * s, 0), at + Vector2(x, 0.6 * s)]), col, w * 1.6, true)
		"sk2":  # 升龍
			for k in 2:
				var y := (0.6 - k * 0.62) * s
				c.draw_polyline(PackedVector2Array([at + Vector2(-0.6 * s, y), at + Vector2(0, y - 0.55 * s), at + Vector2(0.6 * s, y)]), col, w * 1.6, true)
		"ult":
			c.draw_colored_polygon(PackedVector2Array([at + Vector2(0.2, -1.0) * s, at + Vector2(-0.58, 0.16) * s, at + Vector2(-0.06, 0.16) * s,
				at + Vector2(-0.22, 1.0) * s, at + Vector2(0.6, -0.24) * s, at + Vector2(0.08, -0.24) * s]), col)
		"gear":
			for k in 8:
				var v := Vector2.from_angle(k * TAU / 8.0)
				c.draw_line(at + v * s * 0.55, at + v * s * 0.95, col, s * 0.3)
			c.draw_arc(at, s * 0.55, 0, TAU, 32, col, s * 0.32, true)
		"book":  # 招式示範：播放
			c.draw_arc(at, s * 0.86, 0, TAU, 32, col, w, true)
			c.draw_colored_polygon(PackedVector2Array([at + Vector2(-0.28, -0.45) * s, at + Vector2(0.52, 0) * s, at + Vector2(-0.28, 0.45) * s]), col)
		"back":
			c.draw_polyline(PackedVector2Array([at + Vector2(0.3, -0.7) * s, at + Vector2(-0.4, 0) * s, at + Vector2(0.3, 0.7) * s]), col, w * 1.7, true)
		"swords":
			for d in [-1.0, 1.0]:
				c.draw_line(at + Vector2(0.72 * d, -0.8) * s, at + Vector2(-0.5 * d, 0.5) * s, col, w * 1.5)
				c.draw_line(at + Vector2(-0.72 * d, 0.2) * s, at + Vector2(-0.2 * d, 0.72) * s, col, w * 1.2)
				c.draw_line(at + Vector2(-0.5 * d, 0.5) * s, at + Vector2(-0.8 * d, 0.82) * s, col, w * 1.8)
		"team":
			for d in [-1.0, 1.0]:
				c.draw_circle(at + Vector2(0.42 * d, -0.4) * s, 0.28 * s, col)
				c.draw_colored_polygon(_round(Rect2(at + Vector2(0.42 * d - 0.38, 0.0) * s, Vector2(0.76, 0.72) * s), s * 0.25), col)
		"bolt_ring":
			c.draw_arc(at, s * 0.9, 0, TAU, 32, col, w, true)
			icon(c, "ult", at, s * 0.6, col)
		"lock":
			c.draw_arc(at + Vector2(0, -0.2) * s, 0.4 * s, PI, TAU, 16, col, w * 1.2, true)
			c.draw_colored_polygon(_round(Rect2(at + Vector2(-0.6, -0.2) * s, Vector2(1.2, 0.95) * s), s * 0.14), col)
		"sound":
			c.draw_colored_polygon(PackedVector2Array([at + Vector2(-0.8, -0.28) * s, at + Vector2(-0.4, -0.28) * s, at + Vector2(0.05, -0.7) * s,
				at + Vector2(0.05, 0.7) * s, at + Vector2(-0.4, 0.28) * s, at + Vector2(-0.8, 0.28) * s]), col)
			for k in 2:
				c.draw_arc(at + Vector2(0.1, 0) * s, (0.38 + k * 0.32) * s, -0.8, 0.8, 14, col, w, true)

static func _round(r: Rect2, n: float) -> PackedVector2Array:
	n = minf(n, minf(r.size.x, r.size.y) * 0.49)  # 留一點直線，避免端點重疊導致無法填色
	var pts := PackedVector2Array()
	for k in 4:
		var corner: Vector2 = [Vector2(r.end.x - n, r.end.y - n), Vector2(r.position.x + n, r.end.y - n),
			r.position + Vector2(n, n), Vector2(r.end.x - n, r.position.y + n)][k]
		for j in 5:
			pts.append(corner + Vector2.from_angle((k + j / 4.0) * PI / 2) * n)
	return pts

# ---- 內建控制項（輸入框、滑桿、捲軸）的主題 ----

static func theme() -> Theme:
	var t := Theme.new()
	t.default_font = font(500)
	t.default_font_size = 24
	for state in ["normal", "focus", "read_only"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Color(0.01, 0.03, 0.07, 0.9)
		box.border_color = CYAN if state == "focus" else Color(CYAN, 0.35)
		box.set_border_width_all(2)
		box.set_corner_radius_all(4)
		box.content_margin_left = 18
		box.content_margin_right = 18
		box.shadow_color = Color(CYAN, 0.25 if state == "focus" else 0.0)
		box.shadow_size = 10 if state == "focus" else 0
		t.set_stylebox(state, "LineEdit", box)
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", Color(DIM, 0.6))
	t.set_color("caret_color", "LineEdit", CYAN)
	t.set_font_size("font_size", "LineEdit", 26)
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.01, 0.03, 0.07, 0.95)
	track.border_color = Color(CYAN, 0.35)
	track.set_border_width_all(2)
	track.set_corner_radius_all(9)
	track.content_margin_top = 9
	track.content_margin_bottom = 9
	t.set_stylebox("slider", "HSlider", track)
	for state in ["grabber_area", "grabber_area_highlight"]:
		var fill := StyleBoxFlat.new()
		fill.bg_color = CYAN
		fill.set_corner_radius_all(9)
		fill.shadow_color = Color(CYAN, 0.3)
		fill.shadow_size = 8
		t.set_stylebox(state, "HSlider", fill)
	var knob := _knob()
	for state in ["grabber", "grabber_highlight", "grabber_disabled"]:
		t.set_icon(state, "HSlider", knob)
	for state in ["scroll", "scroll_focus"]:
		t.set_stylebox(state, "VScrollBar", StyleBoxEmpty.new())
	for state in ["grabber", "grabber_highlight", "grabber_pressed"]:
		var g := StyleBoxFlat.new()
		g.bg_color = Color(CYAN, 0.5)
		g.set_corner_radius_all(4)
		g.content_margin_left = 4
		g.content_margin_right = 4
		t.set_stylebox(state, "VScrollBar", g)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	return t

static func _knob() -> Texture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.62, 0.68, 0.9, 1.0])
	g.colors = PackedColorArray([Color.WHITE, Color.WHITE, CYAN, CYAN, Color(CYAN, 0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 38
	t.height = 38
	return t
