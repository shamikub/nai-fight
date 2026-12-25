# 觸控按鍵的外觀。位置、大小和判定都在 pad.gd。
# 圓形底由 pad_button.gdshader 逐像素計算；圖示和文字畫在它上面。
extends RefCounted

const Kit := preload("res://scripts/ui/kit.gd")
const SHADER := preload("res://scripts/ui/pad_button.gdshader")
const EXTENT := 1.6

# 每顆鍵一個底，第一次畫到時建立
static func _base(c: CanvasItem, key: String, at: Vector2, r: float, opacity: float, values: Dictionary) -> void:
	var node: ColorRect = c.get_node_or_null(NodePath(key))
	if node == null:
		node = ColorRect.new()
		node.name = key
		node.show_behind_parent = true
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		node.material = ShaderMaterial.new()
		node.material.shader = SHADER
		node.material.set_shader_parameter("extent", EXTENT)
		c.add_child(node)
	node.size = Vector2.ONE * r * EXTENT * 2.0
	node.position = at - node.size / 2.0
	node.material.set_shader_parameter("opacity", opacity)
	for k in values:
		node.material.set_shader_parameter(k, values[k])

# 底是子節點，不畫那顆鍵時要一起藏起來（單挑沒有換人鍵）
static func shown(c: CanvasItem, icon: String, on: bool) -> void:
	var node: ColorRect = c.get_node_or_null(NodePath("key_" + icon))
	if node != null:
		node.visible = on

static func stick(c: CanvasItem, at: Vector2, r: float, dirs: int, opacity := 1.0) -> void:
	var dir := Vector2(int(dirs & 2 != 0) - int(dirs & 1 != 0), int(dirs & 8 != 0) - int(dirs & 4 != 0))
	var z := r / 130.0  # 自訂大小：箭頭和字跟著縮放
	_base(c, "stick_base", at, r + 6 * z, opacity, {"kind": 1, "tint": Kit.CYAN})
	for k in 4:
		var v := Vector2.from_angle(k * PI / 2)
		var lit := dir.dot(v) > 0.5
		var tip := at + v * (r - 27 * z)
		var n := v.orthogonal()
		if lit:
			Kit.glow(c, tip, Vector2(40, 40) * z, Color(Kit.CYAN, 0.8))
		c.draw_polyline(PackedVector2Array([tip - (v * 13 - n * 17) * z, tip, tip - (v * 13 + n * 17) * z]), Color.WHITE if lit else Color(Kit.CYAN, 0.8), 5.0 * z, true)
	Kit.text(c, "格擋", at + Vector2(-60, r - 50 * z), roundi(17 * z), Color.WHITE if dir.y > 0 else Color(Kit.CYAN, 0.9), 120, HORIZONTAL_ALIGNMENT_CENTER, 900, false, 5)
	_base(c, "stick_knob", at + dir.normalized() * r * 0.42, 54 * z, opacity, {"kind": 2, "tint": Kit.CYAN, "pressed": 0.6 if dir != Vector2.ZERO else 0.0})

# 鍵帽：電腦上標出每顆鍵對應的鍵盤按鍵
static func keycap(c: CanvasItem, key: String, at: Vector2, pressed := false) -> void:
	var r := Rect2(at - Vector2(17, 17), Vector2(34, 34))
	if pressed:
		r.position.y += 2
	else:
		c.draw_style_box(_cap(Color(0.05, 0.08, 0.14)), Rect2(r.position + Vector2(0, 4), r.size))
	c.draw_style_box(_cap(Kit.CYAN if pressed else Color(0.9, 0.95, 1.0)), r)
	Kit.text(c, key, r.position + Vector2(0, 25), 22, Color(0.03, 0.07, 0.14), r.size.x, HORIZONTAL_ALIGNMENT_CENTER, 900)

static var _caps := {}

static func _cap(col: Color) -> StyleBoxFlat:
	if not _caps.has(col):
		var box := StyleBoxFlat.new()
		box.bg_color = col
		box.set_corner_radius_all(8)
		_caps[col] = box
	return _caps[col]

# ready_part：0 = 不能用，1 = 可用，中間 = 冷卻進度。stocks >= 0 時畫怒氣格
static func button(c: CanvasItem, at: Vector2, r: float, label: String, icon: String, col: Color, pressed: bool, ready_part: float, stocks := -1, opacity := 1.0) -> void:
	var usable := ready_part >= 1.0
	if pressed:
		r *= 0.94
	_base(c, "key_" + icon, at, r + 3, opacity, {"kind": 0, "tint": col, "usable": float(usable), "pressed": float(pressed),
		"charged": float(stocks > 0), "ready_part": ready_part if stocks < 0 else 1.0})
	var ink := Color.WHITE if usable else Color(1, 1, 1, 0.5)
	Kit.icon(c, icon, at + Vector2(0, -r * 0.22 + 2.5), r * 0.4, Color(0, 0, 0.03, 0.6 * ink.a))
	Kit.icon(c, icon, at + Vector2(0, -r * 0.22), r * 0.4, ink)
	Kit.text(c, label, at + Vector2(-r, r * (0.52 if stocks >= 0 else 0.56)), int(r * 0.29), ink, r * 2, HORIZONTAL_ALIGNMENT_CENTER, 900, false, 6)
	if stocks >= 0:
		for k in 3:  # 怒氣格沿著下緣排
			var mid := PI / 2 + (1 - k) * 0.36
			c.draw_arc(at, r * 0.72, mid - 0.14, mid + 0.14, 10, Color.WHITE if k < stocks else Color(1, 1, 1, 0.4), 4.5, true)
