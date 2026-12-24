# 場景與角色繪製。目前是暫代圖形，之後換成寫實逐格圖。
extends Node2D

const Sim := preload("res://scripts/sim.gd")
const FLOOR := 560.0
const COLORS := [Color("f6df6a"), Color("a9dd6b")]

var snap: Dictionary = {}
var side := 0

func _draw() -> void:
	draw_rect(Rect2(0, 0, 1280, 720), Color("23405a"))
	draw_rect(Rect2(0, FLOOR, 1280, 720 - FLOOR), Color("3d5a34"))
	if snap.is_empty():
		return
	var font := ThemeDB.fallback_font
	for i in 2:
		var f: Dictionary = snap.f[i]
		_frog(f, COLORS[i])
		var bar := Rect2(40 if i == 0 else 740, 30, 500, 28)
		draw_rect(bar, Color(0, 0, 0, 0.5))
		var w: float = 500.0 * f.hp / Sim.MAX_HP
		draw_rect(Rect2(bar.position.x if i == 0 else bar.end.x - w, 30, w, 28), COLORS[i])
		if i == side:
			draw_colored_polygon(PackedVector2Array([Vector2(f.x - 16, FLOOR + f.y - 230),
				Vector2(f.x + 16, FLOOR + f.y - 230), Vector2(f.x, FLOOR + f.y - 208)]), Color.WHITE)
	draw_string(font, Vector2(590, 58), str(ceili(float(snap.time) / Sim.TICKS)), HORIZONTAL_ALIGNMENT_CENTER, 100, 36)

func _ellipse(c: Vector2, rx: float, ry: float, color: Color) -> void:
	var pts := PackedVector2Array()
	for k in 24:
		var a := TAU * k / 24.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	draw_colored_polygon(pts, color)

func _frog(f: Dictionary, base: Color) -> void:
	var d: float = f.face
	var p := Vector2(f.x, FLOOR + f.y)
	# 暫代圖形用整體壓扁表示蹲下和倒地
	var squash := 0.7 if f.act in ["crouch", "crouch_block"] else (0.35 if f.act == "knockdown" else 1.0)
	draw_set_transform(Vector2(0, p.y * (1.0 - squash)), 0.0, Vector2(1.0, squash))
	var c := Color("ff8a75") if f.act == "hurt" else base
	var dark := c.darkened(0.25)
	var reach := 0.0
	if Sim.ATTACKS.has(f.act):
		var a: Dictionary = Sim.ATTACKS[f.act]
		reach = clampf(float(f.t) / a.from, 0.0, 1.0) if f.t <= a.to else clampf(float(a.total - f.t) / (a.total - a.to), 0.0, 1.0)
	# 後腿、前腿
	draw_line(p + Vector2(-25 * d, -45), p + Vector2(-55 * d, -5), dark, 22)
	var foot := p + Vector2(40 * d, -5)
	if f.act == "kick":
		foot = foot.lerp(p + Vector2(150 * d, -70), reach)
	draw_line(p + Vector2(20 * d, -45), foot, dark, 22)
	_ellipse(p + Vector2(0, -80), 55, 62, c)
	_ellipse(p + Vector2(12 * d, -68), 34, 42, Color("fff6d5"))
	_ellipse(p + Vector2(8 * d, -145), 52, 38, c)
	for ex in [-14.0, 30.0]:
		_ellipse(p + Vector2(ex * d, -180), 17, 17, c)
		_ellipse(p + Vector2((ex + 4) * d, -181), 7, 8, Color.BLACK)
	draw_line(p + Vector2(12 * d, -133), p + Vector2(54 * d, -136), dark.darkened(0.4), 4)
	var hand := p + Vector2(48 * d, -75)
	if f.act == "punch":
		hand = hand.lerp(p + Vector2(125 * d, -105), reach)
	elif f.act in ["block", "crouch_block"]:
		hand = p + Vector2(70 * d, -140)
	draw_line(p + Vector2(15 * d, -105), hand, dark, 18)
	_ellipse(hand, 15, 15, dark)
	if f.act == "special":  # 舌頭攻擊
		var tip := p + Vector2((50 + 190 * reach) * d, -130)
		draw_line(p + Vector2(40 * d, -133), tip, Color("e8607a"), 14)
		_ellipse(tip, 16, 12, Color("e8607a"))
	draw_set_transform(Vector2.ZERO)
