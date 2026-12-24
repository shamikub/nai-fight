# 金屬質感的大字（標題、戰鬥鍵、對戰橫幅）。外框和字分兩層，字那層套 metal.gdshader。
extends Control

const Kit := preload("res://scripts/ui/kit.gd")
const PALETTES := {
	"ice": [Color(1, 1, 1), Color(0.4, 0.88, 1.0), Color(0.08, 0.36, 0.85)],
	"gold": [Color(1, 1, 0.9), Color(1.0, 0.8, 0.25), Color(0.85, 0.32, 0.05)],
	"pink": [Color(1, 0.95, 1.0), Color(1.0, 0.5, 0.75), Color(0.75, 0.05, 0.4)],
}

var text := "":
	set(v):
		if v != text:
			text = v
			_refresh()
var font_size := 60
var palette := "ice"
var spacing := 0.0   # 每個字之間多空幾像素
var _face: Control

func _init(s := "", size_px := 60, colours := "ice", gap := 0.0) -> void:
	font_size = size_px
	palette = colours
	spacing = gap
	text = s
	mouse_filter = MOUSE_FILTER_IGNORE

func _ready() -> void:
	_face = Control.new()
	_face.mouse_filter = MOUSE_FILTER_IGNORE
	_face.draw.connect(func(): _letters(_face, func(ch, at): _face.draw_string(Kit.font(900, true), at, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)))
	var m := ShaderMaterial.new()
	m.shader = load("res://scripts/ui/metal.gdshader")
	_face.material = m
	add_child(_face)
	_refresh()

func _refresh() -> void:
	if _face == null:
		return
	var m: ShaderMaterial = _face.material
	var p: Array = PALETTES[palette]
	m.set_shader_parameter("top", _base() - font_size * 0.86)
	m.set_shader_parameter("bottom", _base() + font_size * 0.1)
	m.set_shader_parameter("light", p[0])
	m.set_shader_parameter("middle", p[1])
	m.set_shader_parameter("dark", p[2])
	queue_redraw()
	_face.queue_redraw()

func set_palette(name: String) -> void:
	if name != palette:
		palette = name
		_refresh()

func _base() -> float:
	return size.y / 2.0 + font_size * 0.36

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_refresh()

# 逐字排版，水平置中
func _letters(_c: CanvasItem, put: Callable) -> void:
	var f := Kit.font(900, true)
	var total := -spacing
	for ch in text:
		total += f.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + spacing
	var x := (size.x - total) / 2.0
	for ch in text:
		put.call(ch, Vector2(x, _base()))
		x += f.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + spacing

func _draw() -> void:
	var f := Kit.font(900, true)
	var dark: Color = PALETTES[palette][2]
	var edge := int(font_size * 0.2)
	_letters(self, func(ch, at): draw_string_outline(f, at + Vector2(0, font_size * 0.09), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, edge, Color(0, 0, 0.02, 0.75)))
	_letters(self, func(ch, at): draw_string_outline(f, at + Vector2(0, font_size * 0.045), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, edge, dark.darkened(0.55)))
	_letters(self, func(ch, at): draw_string_outline(f, at, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, int(edge * 0.62), Color(0.96, 0.99, 1.0)))
	_letters(self, func(ch, at): draw_string_outline(f, at, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, int(edge * 0.34), dark.darkened(0.7)))
