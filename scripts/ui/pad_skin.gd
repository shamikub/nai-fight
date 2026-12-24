# 觸控按鍵的外觀。位置、大小和判定都在 pad.gd。
extends RefCounted

const Kit := preload("res://scripts/ui/kit.gd")

static func _disc(c: CanvasItem, at: Vector2, r: float, top: Color, bottom: Color) -> void:
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	for k in 40:
		var v := Vector2.from_angle(k * TAU / 40.0)
		pts.append(at + v * r)
		cols.append(top.lerp(bottom, v.y * 0.5 + 0.5))
	c.draw_polygon(pts, cols)

static func stick(c: CanvasItem, at: Vector2, r: float, dirs: int) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	_disc(c, at, r + 6, Color(0.55, 0.7, 0.9, 0.32), Color(0.08, 0.14, 0.26, 0.42))
	_disc(c, at, r, Color(0.02, 0.05, 0.11, 0.62), Color(0.05, 0.12, 0.22, 0.62))
	c.draw_arc(at, r + 6, 0, TAU, 72, Color(Kit.CYAN, 0.75), 2.5, true)
	for k in 3:
		c.draw_arc(at, r - 12, t * 0.6 + k * TAU / 3, t * 0.6 + k * TAU / 3 + 0.9, 20, Color(Kit.CYAN, 0.4), 2.5, true)
	var dir := Vector2(int(dirs & 2 != 0) - int(dirs & 1 != 0), int(dirs & 8 != 0) - int(dirs & 4 != 0))
	for k in 4:
		var v := Vector2.from_angle(k * PI / 2)
		var lit := dir.dot(v) > 0.0
		var tip := at + v * (r - 14)
		var n := v.orthogonal()
		if lit:
			Kit.glow(c, tip, Vector2(40, 40), Color(Kit.CYAN, 0.8))
		c.draw_colored_polygon(PackedVector2Array([tip, tip - v * 20 + n * 16, tip - v * 20 - n * 16]), Color.WHITE if lit else Color(Kit.CYAN, 0.7))
	Kit.text(c, "格擋", at + Vector2(-40, r - 38), 17, Color.WHITE if dir.y > 0 else Color(Kit.CYAN, 0.85), 80, HORIZONTAL_ALIGNMENT_CENTER, 900, false, 5)
	var knob := at + dir.normalized() * r * 0.42
	c.draw_circle(knob + Vector2(0, 6), 50, Color(0, 0, 0, 0.35))
	Kit.glow(c, knob, Vector2(86, 86), Color(Kit.CYAN, 0.5 if dir != Vector2.ZERO else 0.22))
	_disc(c, knob, 50, Color(0.75, 0.95, 1.0, 0.95), Color(0.06, 0.32, 0.55, 0.95))
	_disc(c, knob, 42, Color(0.1, 0.42, 0.66, 0.95), Color(0.3, 0.8, 0.98, 0.95))
	_disc(c, knob + Vector2(0, -15), 24, Color(1, 1, 1, 0.42), Color(1, 1, 1, 0.02))

# ready_part：0 = 不能用，1 = 可用，中間 = 冷卻進度。stocks >= 0 時畫怒氣格
static func button(c: CanvasItem, at: Vector2, r: float, label: String, icon: String, col: Color, pressed: bool, ready_part: float, stocks := -1) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	var usable := ready_part >= 1.0
	var base := col if usable else col.lerp(Color(0.35, 0.4, 0.5), 0.75)
	if pressed:
		r *= 0.93
		Kit.glow(c, at, Vector2.ONE * r * 2.1, Color(col, 0.85))
	elif stocks > 0:
		Kit.glow(c, at, Vector2.ONE * r * (1.75 + 0.15 * sin(t * 6.0)), Color(col, 0.6))
		for k in 3:
			c.draw_arc(at, r + 11, t * 2.2 + k * TAU / 3, t * 2.2 + k * TAU / 3 + 1.2, 16, Color(1, 0.75, 0.88, 0.9), 3.0, true)
	c.draw_circle(at + Vector2(0, 6), r + 2, Color(0, 0, 0, 0.32))
	# 金屬外圈
	_disc(c, at, r + 3, Color(0.9, 0.95, 1.0, 0.92).lerp(base, 0.3), base.darkened(0.6))
	_disc(c, at, r - 3, Color(0.02, 0.03, 0.08, 0.9), Color(0.05, 0.07, 0.14, 0.9))
	# 透鏡
	var hi := base.lightened(0.35) if pressed else base.darkened(0.12)
	_disc(c, at, r - 7, Color(hi, 0.9), Color(base.darkened(0.72), 0.92))
	_disc(c, at + Vector2(0, -r * 0.36), r * 0.5, Color(1, 1, 1, 0.38 if usable else 0.14), Color(1, 1, 1, 0.0))
	var ink := Color.WHITE if usable else Color(1, 1, 1, 0.5)
	Kit.icon(c, icon, at + Vector2(0, -r * 0.2 + 2), r * 0.35, Color(0, 0, 0.03, 0.55))
	Kit.icon(c, icon, at + Vector2(0, -r * 0.2), r * 0.35, ink)
	Kit.text(c, label, at + Vector2(-r, r * 0.56), int(r * 0.36), ink, r * 2, HORIZONTAL_ALIGNMENT_CENTER, 900, false, 6)
	if ready_part < 1.0 and stocks < 0:  # 冷卻：外圈走一圈就能再用
		c.draw_arc(at, r + 1, -PI / 2, -PI / 2 + TAU * ready_part, 48, col, 6, true)
	if stocks >= 0:
		for k in 3:
			var cell := Rect2(at + Vector2(-30 + k * 21, r * 0.68), Vector2(18, 8))
			c.draw_colored_polygon(Kit.slant(cell, 5), Color.WHITE if k < stocks else Color(1, 1, 1, 0.2))
