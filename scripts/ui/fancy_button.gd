# 共用按鈕。style：hero（首頁戰鬥鍵）、solid（主要動作）、ghost（次要動作）、tab（可切換）。
extends Button

const Kit := preload("res://scripts/ui/kit.gd")
const MetalText := preload("res://scripts/ui/metal_text.gd")

var label := "":
	set(v):
		label = v
		if _metal:
			_metal.text = v
		queue_redraw()
var style := "ghost"
var accent := Kit.CYAN
var icon_kind := ""
var font_px := 26
var on := false:   # tab 是否選取
	set(v):
		on = v
		queue_redraw()
var _metal: Control
var _t := 0.0
var _press := 0.0

func _init(text_label := "", look := "ghost", colour := Kit.CYAN, glyph := "", px := 26) -> void:
	label = text_label
	style = look
	accent = colour
	icon_kind = glyph
	font_px = px
	focus_mode = FOCUS_NONE
	for state in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())

func _ready() -> void:
	if style == "hero":
		_metal = MetalText.new(label, font_px, "gold", 14.0)
		add_child(_metal)
	resized.connect(_place)
	_place()

func _place() -> void:
	pivot_offset = size / 2.0
	if _metal:
		_metal.size = size
	queue_redraw()

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_t += delta
	var goal := 1.0 if button_pressed or get_draw_mode() == DRAW_PRESSED else 0.0
	if _press != goal:
		_press = move_toward(_press, goal, delta * 12.0)
		scale = Vector2.ONE * (1.0 - 0.045 * _press)
		queue_redraw()
	if style in ["hero", "solid"] and not disabled:
		queue_redraw()

func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var a := 0.4 if disabled else 1.0
	var col := accent
	match style:
		"hero":
			_draw_hero(r)
			return
		"solid":
			var pulse := 0.5 + 0.5 * sin(_t * 3.2)
			if not disabled:
				Kit.glow(self, size / 2.0, size * Vector2(0.72, 1.15), Color(col, 0.2 + 0.12 * pulse))
			Kit.gradient(self, Kit.cut(r, 14), Color(col.lightened(0.1), a), Color(col.darkened(0.58), a))
			_sweep(r, a)
			var top := Rect2(3, 3, size.x - 6, size.y * 0.42)
			Kit.gradient(self, Kit.cut(top, 12), Color(1, 1, 1, 0.24 * a), Color(1, 1, 1, 0.02 * a))
			Kit.outline(self, Kit.cut(r, 14), Color(col.lightened(0.55), a), 2.5)
			_caption(Color(1, 1, 1, a), 900, 6)
		"tab":
			if on:
				Kit.gradient(self, Kit.cut(r, 12), Color(col, 0.62), Color(col.darkened(0.55), 0.8))
				Kit.outline(self, Kit.cut(r, 12), col.lightened(0.3), 2.5)
				draw_rect(Rect2(14, size.y - 5, size.x - 34, 3), Color.WHITE)
			else:
				Kit.gradient(self, Kit.cut(r, 12), Color(0.09, 0.17, 0.28, 0.85), Color(0.02, 0.05, 0.1, 0.9))
				Kit.outline(self, Kit.cut(r, 12), Color(col, 0.35), 1.5)
			_caption(Color.WHITE if on else Kit.DIM, 900 if on else 700, 4 if on else 0)
		_:
			Kit.gradient(self, Kit.cut(r, 14), Color(0.12, 0.22, 0.36, 0.92 * a).lerp(col, 0.12 + 0.25 * _press), Color(0.02, 0.05, 0.1, 0.94 * a))
			Kit.outline(self, Kit.cut(r, 14), Color(col, 0.75 * a), 2.0)
			draw_polyline(PackedVector2Array([Vector2(0, 40), Vector2(0, 14), Vector2(14, 0), Vector2(46, 0)]), Color(col, a), 4.0, true)
			_caption(Color(Kit.TEXT, a), 700, 0)

func _caption(colour: Color, weight: int, edge: int) -> void:
	var w := Kit.text_width(label, font_px, weight)
	var glyph := font_px * 0.52 if icon_kind != "" else 0.0
	var gap := 14.0 if icon_kind != "" and label != "" else 0.0
	var x := (size.x - w - glyph * 2.0 - gap) / 2.0
	if icon_kind != "":
		Kit.icon(self, icon_kind, Vector2(x + glyph, size.y / 2.0), glyph, colour)
	Kit.text(self, label, Vector2(x + glyph * 2.0 + gap, size.y / 2.0 + font_px * 0.36), font_px, colour, -1, HORIZONTAL_ALIGNMENT_LEFT, weight, false, edge)

# 斜光掃過
# 斜邊按鈕傳 clip，光才不會跑出邊框
func _sweep(r: Rect2, a: float, clip := PackedVector2Array()) -> void:
	var x := fmod(_t * 0.45, 1.6) * (r.size.x + 160.0) - 120.0
	var lo := clampf(x, 14, r.size.x - 14)
	var hi := clampf(x + 60, 14, r.size.x - 14)
	if hi - lo > 6.0:
		var band := PackedVector2Array([Vector2(lo, 2), Vector2(hi, 2), Vector2(maxf(hi - 24, 14), r.size.y - 2), Vector2(maxf(lo - 24, 14) - 0.5, r.size.y - 2)])
		for part in ([band] if clip.is_empty() else Geometry2D.intersect_polygons(band, clip)):
			if not Geometry2D.triangulate_polygon(part).is_empty():
				draw_colored_polygon(part, Color(1, 1, 1, 0.2 * a))

func _draw_hero(r: Rect2) -> void:
	var pulse := 0.5 + 0.5 * sin(_t * 2.6)
	Kit.glow(self, size / 2.0, size * Vector2(0.85, 1.35), Color(Kit.HOT, 0.4 + 0.18 * pulse))
	# 外側兩翼
	for d in [-1.0, 1.0]:
		for k in 3:
			var x: float = size.x / 2.0 + d * (size.x / 2.0 + 22 + k * 24 + 5 * pulse)
			var wing := PackedVector2Array([Vector2(x - 11 * d, r.size.y * 0.2 + k * 9), Vector2(x + 5 * d, r.size.y * 0.2 + k * 9),
				Vector2(x + 24 * d, r.size.y * 0.5), Vector2(x + 5 * d, r.size.y * 0.8 - k * 9), Vector2(x - 11 * d, r.size.y * 0.8 - k * 9), Vector2(x + 8 * d, r.size.y * 0.5)])
			for tri in [[0, 1, 2], [0, 2, 5], [5, 2, 3], [5, 3, 4]]:
				draw_colored_polygon(PackedVector2Array([wing[tri[0]], wing[tri[1]], wing[tri[2]]]), Color(Kit.GOLD, 0.8 - k * 0.24))
	var shape := _plate(r)
	draw_colored_polygon(_plate(Rect2(r.position + Vector2(0, 10), r.size)), Color(0, 0, 0, 0.5))
	Kit.gradient(self, shape, Color(1.0, 0.5, 0.14), Color(0.62, 0.04, 0.16))
	Kit.gradient(self, _plate(Rect2(r.position + Vector2(9, 7), Vector2(r.size.x - 18, r.size.y * 0.42))), Color(1, 0.95, 0.7, 0.5), Color(1, 0.8, 0.4, 0.03))
	_sweep(r, 1.6, _plate(r.grow(-6)))
	Kit.outline(self, shape, Color(0.25, 0.02, 0.05), 9.0)
	Kit.outline(self, shape, Kit.GOLD.lerp(Color.WHITE, 0.35 + 0.35 * pulse), 4.0)
	Kit.outline(self, _plate(r.grow(-11)), Color(1, 0.9, 0.6, 0.45), 1.5)

func _plate(r: Rect2) -> PackedVector2Array:
	var n := r.size.y * 0.36
	return PackedVector2Array([r.position + Vector2(n, 0), Vector2(r.end.x - n, r.position.y), Vector2(r.end.x, r.get_center().y),
		Vector2(r.end.x - n, r.end.y), Vector2(r.position.x + n, r.end.y), Vector2(r.position.x, r.get_center().y)])
