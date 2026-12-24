# 特效層（加色混合）。只是畫面效果，不影響對戰判定，可以自由用亂數。
extends Node2D

const Kit := preload("res://scripts/ui/kit.gd")
const TEXT_STEP := 6  # 傷害數字只用固定幾種字級，才能在啟動時先點陣化（ui/warmup.gd）

static func text_size(size: float) -> int:
	return snappedi(int(size * 1.25), TEXT_STEP)

var parts: Array = []  # {kind, pos, vel, life, max, color, size, angle}

func _ready() -> void:
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = m

func add(kind: String, pos: Vector2, color: Color, size: float, life: float, vel := Vector2.ZERO, angle := 0.0) -> void:
	if parts.size() < 260:
		parts.append({"kind": kind, "pos": pos, "vel": vel, "life": life, "max": life, "color": color, "size": size, "angle": angle})

func sparks(pos: Vector2, color: Color, count: int, speed: float) -> void:
	for i in count:
		var dir := Vector2.from_angle(randf() * TAU)
		add("spark", pos, color.lerp(Color.WHITE, randf() * 0.6), 2.0 + randf() * 4.0, 0.18 + randf() * 0.3, dir * speed * (0.3 + randf()))

func impact(pos: Vector2, color: Color, heavy: bool) -> void:
	sparks(pos, color, 34 if heavy else 16, 900.0 if heavy else 560.0)
	add("flash", pos, color, 90.0 if heavy else 52.0, 0.14)
	add("ring", pos, color, 170.0 if heavy else 90.0, 0.3)
	add("star", pos, Color.WHITE, 120.0 if heavy else 70.0, 0.16, Vector2.ZERO, randf() * TAU)

func clear() -> void:
	parts.clear()
	queue_redraw()

func _process(delta: float) -> void:
	if parts.is_empty():
		return
	for p in parts:
		p.life -= delta
		p.pos += p.vel * delta
		p.vel *= 0.9
	parts = parts.filter(func(p): return p.life > 0.0)
	queue_redraw()

func _draw() -> void:
	for p in parts:
		var k: float = p.life / p.max
		var c: Color = p.color
		c.a = k
		match p.kind:
			"spark":
				var tail: Vector2 = p.vel * 0.035
				if tail.length() < 4.0:
					tail = Vector2(4, 0)
				draw_line(p.pos, p.pos - tail, c, p.size * k + 1.0)
			"flash":
				for j in 4:
					var g := c
					g.a = k * 0.22
					draw_circle(p.pos, p.size * (1.0 - j * 0.22), g)
			"ring":
				draw_arc(p.pos, p.size * (1.15 - k), 0, TAU, 40, c, 9.0 * k + 1.0)
			"star":
				for j in 4:
					var dir := Vector2.from_angle(p.angle + j * PI / 4.0)
					draw_line(p.pos - dir * p.size * k, p.pos + dir * p.size * k, c, 3.0 * k + 1.0)
			"dust":
				c.a = k * 0.35
				draw_circle(p.pos, p.size * (1.6 - k), c)
			"text":
				draw_string(Kit.font(900, true), p.pos, str(p.angle as int), HORIZONTAL_ALIGNMENT_CENTER, -1, text_size(p.size), c)
