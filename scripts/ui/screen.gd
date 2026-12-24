# 每個頁面的底：會動的科技背景、標題列、返回鍵。頁面內容固定在 1280x720，背景會鋪滿更寬的螢幕。
extends Control

const Kit := preload("res://scripts/ui/kit.gd")
const FancyButton := preload("res://scripts/ui/fancy_button.gd")

signal back

var title := ""        # 空字串 = 不畫標題列（首頁）
var accent := Kit.CYAN
var backdrop := "bg_rooftop"
var _t := 0.0
var _back_layer: Control

func _init(name_text := "", scene := "bg_rooftop") -> void:
	title = name_text
	backdrop = scene
	size = Vector2(Kit.W, Kit.H)
	theme = Kit.theme()
	_back_layer = Control.new()
	_back_layer.mouse_filter = MOUSE_FILTER_IGNORE
	_back_layer.draw.connect(_draw_back)
	add_child(_back_layer)

func _ready() -> void:
	if title != "":
		var b := button("", "ghost", Rect2(36, 26, 76, 60), Kit.CYAN, "back", 40)
		b.pressed.connect(func(): back.emit())

func button(text_label: String, look: String, r: Rect2, colour := Kit.CYAN, glyph := "", px := 26, parent: Node = self) -> Button:
	var b := FancyButton.new(text_label, look, colour, glyph, px)
	b.position = r.position
	b.size = r.size
	parent.add_child(b)
	return b

func _process(delta: float) -> void:
	if visible:
		_t += delta
		_back_layer.queue_redraw()

func _draw_back() -> void:
	var c := _back_layer
	var tex := Kit.image("res://assets/stages/%s.jpg" % backdrop)
	var wide := maxf(get_viewport_rect().size.x, Kit.W) + 60.0
	var tall := maxf(wide * tex.get_height() / tex.get_width(), Kit.H + 40.0)
	wide = tall * tex.get_width() / tex.get_height()
	var drift := Vector2(sin(_t * 0.22) * 18.0, cos(_t * 0.17) * 8.0)
	c.draw_texture_rect(tex, Rect2(Vector2(Kit.W / 2 - wide / 2, Kit.H / 2 - tall / 2) + drift, Vector2(wide, tall)), false, Color(0.5, 0.55, 0.72))
	var left := Kit.W / 2 - wide / 2
	var right := Kit.W / 2 + wide / 2
	# 上下壓暗，內容才讀得清楚
	Kit.gradient(c, PackedVector2Array([Vector2(left, 0), Vector2(right, 0), Vector2(right, 260), Vector2(left, 260)]), Color(0.01, 0.02, 0.07, 0.85), Color(0.01, 0.02, 0.07, 0.15))
	Kit.gradient(c, PackedVector2Array([Vector2(left, 260), Vector2(right, 260), Vector2(right, 720), Vector2(left, 720)]), Color(0.01, 0.02, 0.07, 0.15), Color(0.01, 0.02, 0.07, 0.9))
	# 斜向光束與上升光點
	for k in 3:
		var x := fmod(_t * (26.0 + k * 11.0) + k * 620.0, wide + 500.0) + left - 300.0
		c.draw_colored_polygon(PackedVector2Array([Vector2(x + 260, 0), Vector2(x + 330 + k * 20, 0), Vector2(x + 70 + k * 20, 720), Vector2(x, 720)]), Color(accent, 0.035))
	for k in 34:
		var x := left + fmod(k * 197.0 + sin(_t * 0.5 + k) * 30.0 + 900.0, wide)
		var y := 740.0 - fmod(k * 83.0 + _t * (16.0 + k % 7 * 6.0), 760.0)
		var s := 5.0 + k % 4 * 4.0
		Kit.glow(c, Vector2(x, y), Vector2(s, s), Color(accent if k % 3 else Kit.GOLD, 0.55))
	if title != "":
		Kit.gradient(c, PackedVector2Array([Vector2(left, 0), Vector2(right, 0), Vector2(right, 104), Vector2(left, 104)]), Color(0.02, 0.06, 0.13, 0.92), Color(0.02, 0.05, 0.11, 0.55))
		c.draw_line(Vector2(left, 104), Vector2(right, 104), Color(accent, 0.45), 1.5)
		c.draw_line(Vector2(36, 104), Vector2(430, 104), accent, 4)
		Kit.glow(c, Vector2(36 + fmod(_t * 240.0, 1900.0), 104), Vector2(90, 5), Color(1, 1, 1, 0.8))
		Kit.text(c, title, Vector2(134, 72), 42, Kit.TEXT, -1, HORIZONTAL_ALIGNMENT_LEFT, 900, true, 8)
