# 道具的名稱、顏色和圖示。assets/items/ 有圖就用圖，沒有就用程式畫的膠囊。
extends RefCounted

const Kit := preload("res://scripts/ui/kit.gd")
const NAMES := {"range": "範圍", "power": "攻擊", "invincible": "無敵"}
const COLORS := {"range": Color(0.25, 0.9, 1.0), "power": Color(1.0, 0.42, 0.2), "invincible": Color(1.0, 0.82, 0.3)}
const FOLDER := "res://assets/items/%s.png"

static func has_image(name: String) -> bool:
	return ResourceLoader.exists(FOLDER % name)

# 膠囊，r 是半徑
static func capsule(c: CanvasItem, kind: String, at: Vector2, r: float) -> void:
	if has_image(kind):
		# 圖裡的膠囊四周有留白（高約佔 78%），放大一點才和程式畫的一樣大
		c.draw_texture_rect(Kit.image(FOLDER % kind), Rect2(at - Vector2.ONE * r * 1.3, Vector2.ONE * r * 2.6), false)
		return
	var col: Color = COLORS[kind]
	Kit.gradient(c, Kit.hexagon(at, r, PI / 6), Color(0.85, 0.92, 1.0), Color(0.3, 0.38, 0.52))
	Kit.gradient(c, Kit.hexagon(at, r * 0.84, PI / 6), col.darkened(0.35), col.darkened(0.8))
	Kit.outline(c, Kit.hexagon(at, r * 0.84, PI / 6), col, maxf(r * 0.07, 1.5))
	symbol(c, kind, at, r * 0.5, col.lerp(Color.WHITE, 0.75))

static func symbol(c: CanvasItem, kind: String, at: Vector2, s: float, col: Color) -> void:
	match kind:
		"range":  # 往前伸長的刀刃
			c.draw_colored_polygon(PackedVector2Array([at + Vector2(-0.4, -0.3) * s, at + Vector2(0.5, -0.3) * s, at + Vector2(1.05, 0.0) * s,
				at + Vector2(0.5, 0.3) * s, at + Vector2(-0.4, 0.3) * s]), col)
			for k in 2:
				var x := -0.65 - k * 0.3
				c.draw_line(at + Vector2(x, -0.42) * s, at + Vector2(x, 0.42) * s, col, maxf(s * 0.14, 1.5), true)
		"power":
			Kit.icon(c, "fist", at, s * 0.95, col)
		"invincible":  # 盾牌
			c.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -0.95) * s, at + Vector2(0.8, -0.62) * s, at + Vector2(0.72, 0.25) * s,
				at + Vector2(0, 1.0) * s, at + Vector2(-0.72, 0.25) * s, at + Vector2(-0.8, -0.62) * s]), col)
