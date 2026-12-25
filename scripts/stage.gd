# 對戰場地，分四層：遠景、地板、中景、前景，鏡頭左右移動時速度不同。只管畫面。
# 每個場景的圖：<名>.jpg 合成圖（選單和結算用）、<名>_far.jpg 沒有中景物件的底、
# <名>_mid.webp 中景、<名>_fg.webp 前景。後兩張透明底，只存左右兩條（左半貼左邊、右半貼右邊）。
extends Node2D

const FILES := ["bg_hangar", "bg_reactor", "bg_rooftop"]
# 圖鋪在哪裡（遊戲像素）。比畫面寬，寬螢幕和鏡頭平移時不會露邊
const RECT := Rect2(-220, -153, 1720, 992)
const FULL := Vector2(2560, 1464)  # 遠景圖大小；中景和前景照同樣比例縮放，才不會錯位
const HORIZON := 0.66    # 圖上地板開始的高度（比例）
const FEATHER := 0.05    # 地板上緣和遠景交接的漸層
const SHADE := Color(0.78, 0.8, 0.9)  # 壓暗一點，角色才跳得出來
const FG_SHADE := Color(0.62, 0.64, 0.75)
# 鏡頭離中央 1 px 時各層跟著移多少：越遠跟得越多（看起來動得慢），前景反向
const FAR_FOLLOW := 0.3
const MID_FOLLOW := 0.14
const FG_FOLLOW := -0.25

var current := -1
var _far: Node2D
var _floor: Node2D
var _mid: Node2D
var _fg: Node2D
var _tex := {}

class Layer extends Node2D:
	var painter: Callable
	func _init(f: Callable) -> void:
		painter = f
	func _draw() -> void:
		painter.call(self)

func _init() -> void:
	z_index = -10
	_far = Layer.new(_draw_far)
	_floor = Layer.new(_draw_floor)
	_mid = Layer.new(_draw_sides.bind("mid", SHADE))
	_fg = Layer.new(_draw_sides.bind("fg", FG_SHADE))
	for n in [_far, _floor, _mid, _fg]:
		add_child(n)
	_fg.z_as_relative = false
	_fg.z_index = 3  # 蓋在角色和特效前面；圖只佔畫面邊角

static func path(index: int, layer: String) -> String:
	var ext: String = {"": ".jpg", "far": "_far.jpg", "mid": "_mid.webp", "fg": "_fg.webp"}[layer]
	return "res://assets/stages/" + FILES[index % FILES.size()] + ext

# 只讀現在這個場景的圖，換場或離開對戰就放掉
func show_stage(index: int) -> void:
	if index == current:
		return
	clear()
	current = index
	for layer in ["far", "mid", "fg"]:
		if ResourceLoader.exists(path(index, layer)):
			_tex[layer] = load(path(index, layer))
	if not _tex.has("far"):
		_tex["far"] = load(path(index, ""))
	_redraw()

func clear() -> void:
	current = -1
	_tex.clear()
	_redraw()

# 鏡頭中心離場地中央多遠
func follow(dx: float) -> void:
	_far.position.x = dx * FAR_FOLLOW
	_mid.position.x = dx * MID_FOLLOW
	_fg.position.x = dx * FG_FOLLOW

func _redraw() -> void:
	for n in [_far, _floor, _mid, _fg]:
		n.queue_redraw()

func _draw_far(c: CanvasItem) -> void:
	if _tex.has("far"):
		c.draw_texture_rect(_tex["far"], RECT, false, SHADE)

func _draw_sides(c: CanvasItem, layer: String, shade: Color) -> void:
	if not _tex.has(layer):
		return
	var tex: Texture2D = _tex[layer]
	var half := Vector2(tex.get_width() / 2.0, tex.get_height())
	var size := half * RECT.size / FULL
	c.draw_texture_rect_region(tex, Rect2(RECT.position, size), Rect2(Vector2.ZERO, half), shade)
	c.draw_texture_rect_region(tex, Rect2(Vector2(RECT.end.x - size.x, RECT.position.y), size), Rect2(Vector2(half.x, 0), half), shade)

# 地板取遠景圖的下半部，跟角色同速（腳才不會滑），上緣淡入
func _draw_floor(c: CanvasItem) -> void:
	if not _tex.has("far"):
		return
	var rows := [[HORIZON - FEATHER, 0.0], [HORIZON, 1.0], [1.0, 1.0]]
	for k in 2:
		var a: Array = rows[k]
		var b: Array = rows[k + 1]
		var y0: float = RECT.position.y + RECT.size.y * a[0]
		var y1: float = RECT.position.y + RECT.size.y * b[0]
		c.draw_polygon(
			PackedVector2Array([Vector2(RECT.position.x, y0), Vector2(RECT.end.x, y0), Vector2(RECT.end.x, y1), Vector2(RECT.position.x, y1)]),
			PackedColorArray([Color(SHADE, a[1]), Color(SHADE, a[1]), Color(SHADE, b[1]), Color(SHADE, b[1])]),
			PackedVector2Array([Vector2(0, a[0]), Vector2(1, a[0]), Vector2(1, b[0]), Vector2(0, b[0])]),
			_tex["far"])
