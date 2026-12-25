# 場上道具的畫面：預告光柱、落下的膠囊、撿取範圍和進度圈，以及範圍道具加長的揮擊。只讀 snapshot。
# 身上的特效在 SHAM-96 做：snap.f[i].buff 是帶著的道具（空字串 = 沒有），buff_t 是還剩幾 tick。
extends RefCounted

const Sim := preload("res://scripts/sim.gd")
const Kit := preload("res://scripts/ui/kit.gd")
const Art := preload("res://scripts/ui/item_art.gd")
const FLOOR := 600.0
const HOVER := 58.0   # 膠囊中心離地多高
const BLADE_FADE := 8.0  # 打擊結束後光刃幾 tick 淡掉；有的招只有 1 tick 打得到，不留一下看不見
const FALL := 24.0    # 落地前最後幾 tick 掉下來

# 發光的部分（加色混合），畫在角色後面
static func under(c: CanvasItem, snap: Dictionary, clock: float) -> void:
	var it: Dictionary = snap.item
	if it.phase == 0:
		return
	var col: Color = Art.COLORS[it.kind]
	var x: float = it.x
	if it.phase == 1:
		var a := 0.65 + 0.2 * sin(clock * 10.0)
		if Art.has_image("beam"):
			c.draw_texture_rect(Kit.image(Art.FOLDER % "beam"), Rect2(x - 128, FLOOR - 720, 256, 720), false, Color(col, a))
		else:
			for w in [[78.0, 0.28], [30.0, 0.55]]:
				var clear := Color(col, 0.0)
				var solid := Color(col, a * w[1])
				for s in [-1.0, 1.0]:
					c.draw_polygon(PackedVector2Array([Vector2(x, FLOOR), Vector2(x, FLOOR - 720), Vector2(x + s * w[0], FLOOR - 720), Vector2(x + s * w[0], FLOOR)]),
						PackedColorArray([solid, Color(col, a * w[1] * 0.25), clear, clear]))
	var r := Sim.ITEM_R / float(Sim.SUB)
	c.draw_set_transform(Vector2(x, FLOOR + 6), 0, Vector2(1.0, 0.2))
	c.draw_circle(Vector2.ZERO, r, Color(col, 0.16))
	c.draw_arc(Vector2.ZERO, r, 0, TAU, 56, Color(col, 0.9), 6.0, true)
	c.draw_set_transform(Vector2.ZERO)
	if it.phase == 2:
		Kit.glow(c, Vector2(x, FLOOR - HOVER), Vector2(86, 86), Color(col, 0.55 + 0.15 * sin(clock * 6.0)))

# 膠囊，畫在角色後面（一般混合）
static func pickup(c: CanvasItem, snap: Dictionary, clock: float) -> void:
	var it: Dictionary = snap.item
	if it.phase == 0:
		return
	var y := FLOOR - HOVER
	if it.phase == 1:
		if it.t > FALL:
			return
		y -= 640.0 * pow(it.t / FALL, 1.5)
	else:
		if it.t < 120 and int(clock * 10.0) % 2 == 0:  # 快消失了：閃爍
			return
		y += sin(clock * 3.0) * 6.0
	Art.capsule(c, it.kind, Vector2(it.x, y), 36.0)

# 最上層：預告的種類和倒數、撿取進度圈
static func over(c: CanvasItem, snap: Dictionary, clock: float) -> void:
	var it: Dictionary = snap.item
	if it.phase == 0:
		return
	var col: Color = Art.COLORS[it.kind]
	if it.phase == 1:
		if it.t <= FALL:  # 膠囊正在掉下來
			return
		var at := Vector2(it.x, FLOOR - 296)
		Art.capsule(c, it.kind, at, 24.0)
		Kit.text(c, "%s %d" % [Art.NAMES[it.kind], ceili(float(it.t) / Sim.TICKS)], at + Vector2(-80, 54), 24, col.lerp(Color.WHITE, 0.5), 160, HORIZONTAL_ALIGNMENT_CENTER, 900, false, 7)
		return
	var inside := []
	for f in snap.f:
		if f.y == 0 and f.down == 0 and f.get("out", 0) == 0 and absf(f.x - it.x) <= Sim.ITEM_R / float(Sim.SUB):
			inside.append(f)
	if inside.size() > 1:  # 兩人以上在圈內：誰都撿不到
		Kit.text(c, "搶奪中！", Vector2(it.x - 120, FLOOR - 290 + sin(clock * 14.0) * 3.0), 32, Kit.HOT.lerp(Color.WHITE, 0.4), 240, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 8)
	for f in snap.f:
		if f.pick <= 0:
			continue
		var at := Vector2(f.x, FLOOR + f.y - 300)
		c.draw_circle(at, 34, Color(0, 0.02, 0.06, 0.75))
		c.draw_arc(at, 34, 0, TAU, 40, Color(1, 1, 1, 0.2), 8.0, true)
		c.draw_arc(at, 34, -PI / 2, -PI / 2 + TAU * float(f.pick) / Sim.ITEM_PICK, 40, col, 8.0, true)
		Art.symbol(c, it.kind, at, 16, Color.WHITE)

# 範圍道具：從身體前緣到打擊框前端的一道光刃，前端就是實際打得到的地方（加色混合）
static func blade(c: CanvasItem, box: Rect2, x: float, d: float, a: float) -> void:
	var col: Color = Art.COLORS.range
	var tip := box.end.x if d > 0 else box.position.x
	var from := x + d * 40.0
	if (tip - from) * d <= 0.0:
		return
	var y := box.get_center().y
	var h := clampf(box.size.y * 0.5, 10.0, 34.0)
	var clear := Color(col, 0.0)
	for s in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([Vector2(from, y), Vector2(tip - d * 26.0, y + s * h), Vector2(tip, y)]),
			PackedColorArray([clear, Color(col, 0.55 * a), Color(col.lerp(Color.WHITE, 0.7), a)]))
	c.draw_line(Vector2(from, y), Vector2(tip, y), Color(1, 1, 1, 0.55 * a), 3.0, true)
	c.draw_line(Vector2(tip, y - h), Vector2(tip, y + h), Color(col.lerp(Color.WHITE, 0.5), 0.9 * a), 3.0, true)
