# 第三階段四隻（奶霸、奶屎、奶格瑪、奶豆）的招式特效。arena.gd 依招式階段呼叫；只畫圖，不改對戰狀態。
# 範圍一律取自招式資料的 hitbox，數值調整後特效會自己跟上。刻意畫小，不蓋住角色的動作。
# phase：[0 起手｜1 判定｜2 收招, 該段進度 0～1]
extends RefCounted

const Kit := preload("res://scripts/ui/kit.gd")
const FxArt := preload("res://scripts/fx_art.gd")
const FLOOR := 600.0
const GOO := Color(0.93, 0.62, 0.08)
const GOO_DARK := Color(0.62, 0.36, 0.05)
const BEAN := Color(0.98, 0.8, 0.28)
const LEAF := Color(0.36, 0.78, 0.3)
const LASER := Color(0.45, 1.0, 0.5)

class Shot:
	var code: String
	var move: String
	var part: int      # 階段
	var u: float       # 階段進度
	var a: float       # 透明度：判定中 1，收招漸淡
	var d: float       # 面向
	var foot: Vector2
	var foe: Vector2   # 對手腳底
	var box: Rect2     # 判定框，畫面座標
	var mouth: Vector2
	var col: Color
	var t: float       # 時鐘
	var aim: float     # 出招當下對手的位置
	var held: bool     # 對手被定住
	func front(k := 1.0) -> Vector2:  # 判定框由近到遠
		return Vector2(box.position.x + box.size.x * (k if d > 0 else 1.0 - k), box.get_center().y)

static func has(code: String) -> bool:
	return code in ["ba", "shi", "gema", "dou"]

static func shot(arena: Node2D, i: int, phase: Array, mouth: Vector2) -> Shot:
	var f: Dictionary = arena.snap.f[i]
	var o: Dictionary = arena.snap.f[f.foe if arena.melee() else 1 - i]
	var s := Shot.new()
	s.code = arena.snap.chars[i]
	s.move = f.move
	s.part = phase[0]
	s.u = phase[1]
	s.a = 1.0 if s.part == 1 else maxf(0.0, 1.0 - s.u * 2.5)
	s.d = f.face
	s.foot = Vector2(f.x, FLOOR + f.y)
	s.foe = Vector2(o.x, FLOOR + o.y)
	s.aim = f.aim / float(arena.Sim.SUB)
	s.held = o.frozen > 0
	var mv: Dictionary = arena.Sim.character(s.code).moves[f.move]
	var b: Array = arena.Sim.reach_box(mv.hitbox, f.buff)
	var x: float = s.aim if mv.at_foe else s.foot.x + s.d * mv.sweep * maxf(0.0, f.move_t - mv.startup)
	s.box = Rect2(x + (b[0] if s.d > 0 else -b[0] - b[2]), s.foot.y + b[1], b[2], b[3])
	s.mouth = s.foot + mouth * Vector2(s.d, 1)
	s.col = arena.COLORS[s.code]
	s.t = arena._clock
	return s

# 角色本身的透明度：瞬步消失再出現
static func alpha(code: String, move: String, phase: Array) -> float:
	if code == "gema" and move == "sk1":
		if phase[0] == 0:
			return 1.0 - smoothstep(0.6, 0.95, phase[1])
		if phase[0] == 1:
			return smoothstep(0.0, 0.7, phase[1])
	return 1.0

static func ellipse(c: CanvasItem, at: Vector2, r: Vector2, col: Color) -> void:
	c.draw_set_transform(at, 0, Vector2(1.0, r.y / r.x))
	c.draw_circle(Vector2.ZERO, r.x, col)
	c.draw_set_transform(Vector2.ZERO)

static func ground_ring(c: CanvasItem, at: Vector2, r: float, col: Color, width := 4.0) -> void:
	c.draw_set_transform(at, 0, Vector2(1.0, 0.22))
	c.draw_arc(Vector2.ZERO, maxf(r, 1.0), 0, TAU, 48, col, width, true)
	c.draw_set_transform(Vector2.ZERO)

# 固定的假亂數，同一顆粒子每格位置一致
static func noise(k: int) -> float:
	return fposmod(sin(k * 127.1) * 43758.5, 1.0)

# ---- 發光的部分（加色混合）。回傳 false 表示用 arena.gd 的共用拳腳特效 ----

static func glow(c: CanvasItem, arena: Node2D, s: Shot) -> bool:
	var white := s.col.lerp(Color.WHITE, 0.6)
	match s.code + " " + s.move:
		"ba kick":  # 重踏：腳下一圈裂震
			if s.part > 0:
				var at := Vector2(s.front(0.5).x, FLOOR)
				ground_ring(c, at, s.box.size.x * (0.3 + 0.3 * (s.u if s.part == 1 else 1.0)), Color(s.col, 0.8 * s.a))
				for k in 5:
					var x := at.x + (k - 2) * s.box.size.x * 0.17
					c.draw_line(Vector2(x, FLOOR), Vector2(x + (k - 2) * 5, FLOOR - 12 - 14 * noise(k)), Color(white, 0.7 * s.a), 3.0, true)
		"ba shot":  # 霸氣吼：起手嘴邊聚光，聲波圖在 solid()
			if s.part == 0:
				Kit.glow(c, s.mouth, Vector2.ONE * 26 * s.u, Color(s.col, 0.5 * s.u))
		"ba sk1":  # 熊抱：兩道弧往內夾
			if s.part == 1 or s.part == 2 and s.u < 0.4:
				var at := s.front(0.65)
				var r := s.box.size.y * (0.42 - 0.12 * (s.u if s.part == 1 else 1.0))
				for side in [0.0, PI]:
					c.draw_arc(at, r, side - 0.7, side + 0.7, 18, Color(white, 0.6 * s.a), 5.0, true)
		"ba sk2":  # 架式：身邊一層緩慢旋轉的護身光
			var a: float = s.u if s.part == 0 else s.a
			var at := s.foot + Vector2(0, -112)
			c.draw_set_transform(at, 0, Vector2(0.78, 1.0))
			for k in 3:
				c.draw_arc(Vector2.ZERO, 134, s.t * 1.5 + k * TAU / 3, s.t * 1.5 + k * TAU / 3 + 1.5, 20, Color(s.col, 0.65 * a), 4.0, true)
			c.draw_arc(Vector2.ZERO, 126, 0, TAU, 48, Color(white, 0.22 * a), 2.0, true)
			c.draw_set_transform(Vector2.ZERO)
		"ba ult":  # 起跳時地上先出現落點，砸下的圖在 solid()
			if s.part == 0:
				var at := Vector2(s.aim, FLOOR)
				var wide := s.box.size.x * 0.5
				ground_ring(c, at, wide * (1.0 - 0.4 * s.u), Color(s.col, 0.7 * s.u))
				ground_ring(c, at, wide * 0.3, Color(white, 0.6 * s.u), 3.0)
		"gema punch":  # 冷面掌：小而硬的裂紋，表示削格擋
			if s.part > 0:
				var at := s.front(0.8)
				arena._impact_head(c, at, s.d, 9.0, s.col, 0.5 * s.a)
				for k in 5:
					var v := Vector2.from_angle((k - 2) * 0.55 + (0.0 if s.d > 0 else PI))
					c.draw_polyline(PackedVector2Array([at + v * 8, at + v.rotated(0.25) * 19, at + v * 31]), Color(white, 0.8 * s.a), 2.0, true)
		"gema kick":  # 迴旋踢：判定前後半各一道弧
			if s.part > 0:
				var second: bool = s.part == 2 or s.u >= 0.5
				var r := s.box.size.y * 0.7
				arena._slash(c, s.front(1.0) - Vector2(s.d * r, -8 if second else 8), r, s.d, 9.0, s.col, 0.7 * s.a, 0.8)
				if second:
					arena._slash(c, s.front(0.8) - Vector2(s.d * r, 14), r * 0.9, s.d, 6.0, white, 0.45 * s.a, 0.7)
		"gema shot":  # 凝視光束：起手眼睛聚光，判定瞬間一條細線。眼睛比判定框高，所以往下瞄，在對手身上剛好穿過判定框
			var eye := s.mouth + Vector2(-s.d * 16, -26)
			if s.part == 0:
				var k := s.u * s.u
				Kit.glow(c, eye, Vector2(44, 12) * k, Color(LASER, k))
				Kit.glow(c, eye, Vector2(10, 26) * k, Color(LASER, 0.8 * k))
			else:
				Kit.glow(c, eye, Vector2(34, 22), Color(LASER, 0.9 * s.a))
		"gema sk1":  # 瞬步：消失與現身處各留幾條直的殘線
			var show: float = smoothstep(0.55, 0.9, s.u) if s.part == 0 else s.a
			for k in 7:
				var x := (k - 3) * 22.0
				var h := 120.0 + 70.0 * noise(k + 3)
				c.draw_line(s.foot + Vector2(x, -20 - 50 * noise(k)), s.foot + Vector2(x, -h), Color(white, 0.5 * show), 2.5, true)
		"gema sk2":  # 蓄氣：細線往身體上升
			var a: float = s.u if s.part == 0 else s.a
			ground_ring(c, Vector2(s.foot.x, FLOOR), 92 + 6 * sin(s.t * 8), Color(Kit.CYAN, 0.6 * a))
			for k in 10:
				var u := fposmod(s.t * 1.3 + noise(k), 1.0)
				var x := s.foot.x + (noise(k + 20) - 0.5) * 230.0 * (1.0 - 0.5 * u)
				var y := s.foot.y - 210.0 * u
				c.draw_line(Vector2(x, y), Vector2(x, y - 22), Color(Kit.CYAN, sin(u * PI) * 0.8 * a), 3.0, true)
		"gema ult":  # 時間凝結：定住對手時身後一面停住的鐘，追打時加短刀光；沒打中只有掌前的光
			if not s.held:
				if s.part < 2:
					arena._impact_head(c, s.front(0.6), s.d, 14.0, Kit.CYAN, 0.8 * (s.u if s.part == 0 else 1.0))
				return true
			if s.part == 1:
				var hit := fposmod(s.u * 5.0, 1.0)
				arena._slash(c, s.foe + Vector2(-s.d * 46, -70 - 46 * noise(int(s.u * 5.0))), 56, s.d, 12.0, s.col, 1.0 - hit)
		"dou punch":  # 豆拳：三下各一個小光點，高低錯開
			if s.part > 0:
				var n: int = mini(int(s.u * 3.0), 2) if s.part == 1 else 2
				arena._impact_head(c, s.front(0.85) + Vector2(0, [-10, 12, 0][n]), s.d, 8.0, s.col, 0.7 * s.a)
		"dou kick":  # 翻滾踢：繞身體半圈
			if s.part > 0:
				var turn: float = -2.4 * (s.u if s.part == 1 else 1.0)
				var at := s.foot + Vector2(0, -92)
				var from := 0.5 + turn if s.d > 0 else PI - 0.5 - turn
				c.draw_arc(at, 104, from, from + s.d * 1.3, 24, Color(s.col, 0.65 * s.a), 6.0, true)
				c.draw_arc(at, 104, from, from + s.d * 0.8, 18, Color(white, 0.7 * s.a), 2.5, true)
		"dou sk1":  # 彈彈豆：身後的彈跳軌跡
			if s.part > 0:
				for k in 9:
					var x := s.foot.x - s.d * (74 + k * 17)
					var y := FLOOR - 18 - absf(sin(k * 0.62 + s.t * 9.0)) * 74
					c.draw_circle(Vector2(x, y), 6.0 - k * 0.5, Color(s.col, (0.7 - k * 0.07) * s.a))
		"shi ult", "shi shot", "shi sk1", "shi sk2", "shi kick", "dou shot", "dou sk2", "dou ult":
			pass  # 都是實體的東西，畫在 solid()
		_:
			return false
	return true

# ---- 不發光的部分（泥、豆、藤蔓），蓋在角色上 ----

static func solid(c: CanvasItem, s: Shot) -> void:
	match s.code + " " + s.move:
		"shi punch", "shi punch2":  # 甩出去的黏液
			if s.part > 0:
				for k in 6:
					var u: float = (s.u if s.part == 1 else 1.0 + s.u) * 0.5
					var at := s.front(0.7) + Vector2(s.d * (10 + 60 * noise(k)) * u, (noise(k + 9) - 0.6) * 90 * u + 60 * u * u)
					blob(c, at, 4.0 + 4.0 * noise(k + 5), s.a)
		"shi kick":  # 滑過的地上一道黏液
			if s.part > 0:
				for k in 5:
					ellipse(c, Vector2(s.foot.x - s.d * (60 + k * 28), FLOOR - 1), Vector2(24 - k * 3, 5), Color(GOO, (0.75 - k * 0.12) * s.a))
		"shi sk1":  # 臭氣罩：判定框多大霧就多大，緩慢打轉
			var show: float = s.u if s.part == 0 else s.a
			var size := s.box.size * (0.6 + 0.4 * show)
			FxArt.put(c, "shi_fx2", Rect2(s.box.get_center() - size / 2.0, size), 0.85 * show, false, sin(s.t * 2.0) * 0.12)
		"shi sk2":  # 潛行：地上一灘，冒泡
			var size := 1.0
			if s.part == 0:
				size = smoothstep(0.3, 1.0, s.u)
			elif s.part == 2:
				size = 1.0 - smoothstep(0.2, 0.9, s.u)
			if size > 0.02:
				puddle(c, Vector2(s.foot.x, FLOOR), 96 * size, s.t, 1.0)
		"shi ult":  # 大臭浪：前緣就是判定框前緣。整個高度都打得到，浪頭上方用噴起來的泥點表示
			var h := 230.0
			if s.part == 1:
				var x := s.front(1.0).x
				for k in 12:
					var up := h + (s.box.size.y - h) * fposmod(noise(k) + s.t * 0.9, 1.0)
					blob(c, Vector2(x - s.d * s.box.size.x * noise(k + 30), FLOOR - up), 4.0 + 5.0 * noise(k + 5), 0.9)
				wave(c, x, h, s.d, minf(1.0, (1.0 - s.u) * 5.0))
			elif s.part == 0 and s.u > 0.6:
				wave(c, s.front(0.0).x + s.d * h * 0.4, h * (s.u - 0.6) * 1.5, s.d, 1.0)
		"ba shot":
			if s.part > 0:
				var reach := absf(s.front(1.0).x - s.mouth.x) * (minf(1.0, 0.5 + s.u * 2.0) if s.part == 1 else 1.0)
				var x := s.mouth.x if s.d > 0 else s.mouth.x - reach
				FxArt.put(c, "ba_fx1", Rect2(x, s.mouth.y - s.box.size.y * 0.5, reach, s.box.size.y), s.a, s.d < 0)
		"ba ult":
			if s.part > 0:
				var wide := s.box.size.x * (minf(1.0, 0.6 + s.u) if s.part == 1 else 1.0)
				var tall := minf(wide * 0.96, s.box.size.y)
				FxArt.put(c, "ba_fx2", Rect2(s.box.get_center().x - wide / 2.0, FLOOR - tall * 0.9, wide, tall), 0.9 * s.a)
		"gema shot":
			if s.part > 0:
				var eye := s.mouth + Vector2(-s.d * 16, -26)
				var reach := absf(s.front(1.0).x - eye.x)
				var to := (s.foe.x - eye.x) * s.d
				var aim := Vector2(eye.x + s.d * (clampf(to, 60.0, reach) if to > 0.0 else reach), s.box.get_center().y)
				var tip := eye + (aim - eye) * minf(reach / absf(aim.x - eye.x), (FLOOR - eye.y) / maxf(aim.y - eye.y, 1.0))
				var long := eye.distance_to(tip)
				var mid := (eye + tip) / 2.0
				FxArt.put(c, "gema_fx1", Rect2(mid - Vector2(long, 34.0 * s.a) / 2.0, Vector2(long, 34.0 * s.a)), s.a, false, (tip - eye).angle())
		"gema ult":
			if s.held:
				FxArt.around(c, "gema_fx2", s.foe + Vector2(0, -100), 216.0, 0.5)
		"dou sk2":  # 發芽：判定前地面鼓起，判定時藤蔓從出招當下對手的腳下竄出
			var x := s.box.get_center().x
			var at := Vector2(x, FLOOR)
			if s.part == 0:
				ellipse(c, at, Vector2(46 * s.u + 1, 9 * s.u + 1), Color(0.35, 0.24, 0.14, 0.9))
				if s.u > 0.5:
					leaf(c, at + Vector2(0, -6), -PI / 2 - 0.5, 20 * (s.u - 0.5) * 2)
					leaf(c, at + Vector2(0, -6), -PI / 2 + 0.5, 20 * (s.u - 0.5) * 2)
			else:
				var up: float = minf(1.0, 0.4 + s.u * 1.6) if s.part == 1 else 1.0 - smoothstep(0.2, 0.7, s.u)
				var tall := (FLOOR - s.box.position.y) * up
				var wide := (FLOOR - s.box.position.y) * 0.64
				FxArt.put(c, "dou_fx2", Rect2(x - wide / 2.0, FLOOR - tall, wide, tall + 4.0))
		"dou ult":  # 豆豆雨：只落在判定框的寬度內
			if s.part == 1 or s.part == 2 and s.a > 0.0:
				var wide := s.box.size.x / 3.0
				for k in 6:  # 三欄豆雨錯開往下掉到地面，只落在判定框的寬度內
					var u := fposmod(s.t * 1.6 + noise(k), 1.0)
					var y := lerpf(FLOOR - 460, FLOOR - 190, u)
					FxArt.put(c, "dou_fx3", Rect2(s.box.position.x + wide * (k % 3), y, wide, 190), s.a * minf(1.0, sin(u * PI) * 2.0))
			elif s.part == 0 and s.u > 0.5:  # 往上拋
				for k in 5:
					bean(c, s.foot + Vector2((k - 2) * 22 * s.u, -190 - 260 * (s.u - 0.5) * (1 + noise(k))), 9.0, k, 1.0)

# 飛行道具（奶屎的屎彈與陷阱、奶豆的三連豆）。at：判定框
static func projectile(c: CanvasItem, f: Dictionary, mv: Dictionary, at: Rect2, t: float) -> void:
	var mid := at.get_center()
	var r := at.size / 2.0
	var d: float = f.shot_dir
	if f.shot_buff == "range" and f.shot_phase == 0:  # 加長的是前端：彈體畫在打擊框最前面，尾巴拖在後面
		mid.x += d * (r.x - r.y)
	if mv.fan > 0:  # 每顆分開飛，打中的那顆不畫
		for k in 3:
			if f.shot_mask & (1 << k) == 0:
				var spread: float = (k - 1) * mv.fan
				var p := mid + Vector2(0, spread * (mv.life - f.shot_t))
				FxArt.flying(c, "dou_fx1", Rect2(p - r, r * 2.0), d, 1.7)
	elif f.shot_phase == 1:  # 落地後留在地上，剩不多時變淡
		puddle(c, Vector2(mid.x, FLOOR), r.x, t, minf(1.0, f.shot_t / float(mv.trap) * 4.0))
	else:
		FxArt.around(c, "shi_fx1", mid, mv.hitbox[2] * 1.5, 1.0, d < 0, t * 8.0 * d)

# ---- 小零件 ----

static func puddle(c: CanvasItem, at: Vector2, r: float, t: float, a: float) -> void:
	ellipse(c, at + Vector2(0, 1), Vector2(r, r * 0.17), Color(GOO_DARK, a))
	ellipse(c, at + Vector2(0, -2), Vector2(r * 0.93, r * 0.14), Color(GOO, a))
	ellipse(c, at + Vector2(-r * 0.3, -4), Vector2(r * 0.34, r * 0.035), Color(1.0, 0.86, 0.45, 0.7 * a))
	for k in 3:
		var u := fposmod(t * 1.2 + k / 3.0, 1.0)
		c.draw_arc(at + Vector2((k - 1) * r * 0.5, -3 - 9 * u), 2 + 5 * u, 0, TAU, 14, Color(1.0, 0.8, 0.3, (1.0 - u) * a), 2.0, true)

static func blob(c: CanvasItem, at: Vector2, r: float, a: float) -> void:
	c.draw_circle(at, r + 1.5, Color(GOO_DARK, a))
	c.draw_circle(at, r, Color(GOO, a))
	c.draw_circle(at - Vector2(r, r) * 0.32, r * 0.3, Color(1.0, 0.9, 0.6, 0.8 * a))

static func bean(c: CanvasItem, at: Vector2, r: float, turn: float, a: float) -> void:
	c.draw_set_transform(at, turn, Vector2(1.0, 0.74))
	c.draw_circle(Vector2.ZERO, r + 1.5, Color(0.62, 0.42, 0.08, a))
	c.draw_circle(Vector2.ZERO, r, Color(BEAN, a))
	c.draw_circle(Vector2(-r, -r) * 0.32, r * 0.28, Color(1, 1, 0.85, 0.85 * a))
	c.draw_set_transform(Vector2.ZERO)

static func leaf(c: CanvasItem, at: Vector2, angle: float, r: float) -> void:
	if r < 2.0:
		return
	var pts := PackedVector2Array()
	for k in 12:
		var w := k * TAU / 12
		pts.append(at + (Vector2(r * 0.5 + cos(w) * r * 0.5, sin(w) * r * 0.24)).rotated(angle))
	c.draw_colored_polygon(pts, LEAF)
	c.draw_line(at, at + Vector2(r * 0.85, 0).rotated(angle), LEAF.darkened(0.3), 1.5, true)

# 浪：前緣就在 front_x
static func wave(c: CanvasItem, front_x: float, height: float, d: float, a: float) -> void:
	if height < 8.0:
		return
	var wide := height * 0.8
	FxArt.put(c, "shi_fx3", Rect2(front_x - (wide if d > 0 else 0.0), FLOOR - height, wide, height + 4.0), a, d < 0)
