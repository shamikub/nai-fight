# 第三階段四隻（奶霸、奶屎、奶格瑪、奶豆）的招式特效。arena.gd 依招式階段呼叫；只畫圖，不改對戰狀態。
# 範圍一律取自招式資料的 hitbox，數值調整後特效會自己跟上。刻意畫小，不蓋住角色的動作。
# phase：[0 起手｜1 判定｜2 收招, 該段進度 0～1]
extends RefCounted

const Kit := preload("res://scripts/ui/kit.gd")
const FLOOR := 600.0
const GOO := Color(0.93, 0.62, 0.08)
const GOO_DARK := Color(0.62, 0.36, 0.05)
const STINK := Color(0.62, 0.78, 0.2)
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
		"ba shot":  # 霸氣吼：錐形聲波，一圈圈往前擴
			if s.part == 0:
				Kit.glow(c, s.mouth, Vector2.ONE * 26 * s.u, Color(s.col, 0.5 * s.u))
			else:
				var reach := absf(s.front(1.0).x - s.mouth.x)
				for k in 4:
					var u := fposmod(s.t * 3.2 + k / 4.0, 1.0)
					var r := reach * (0.2 + 0.8 * u)
					var half := atan2(s.box.size.y * 0.5, reach)
					var mid := 0.0 if s.d > 0 else PI
					c.draw_arc(s.mouth, r, mid - half, mid + half, 20, Color(white, (1.0 - u) * 0.75 * s.a), 5.0 - 3.0 * u, true)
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
		"ba ult":  # 起跳時地上先出現落點，砸下後往兩側擴散
			var at := Vector2(s.aim if s.part == 0 else s.box.get_center().x, FLOOR)
			var wide := s.box.size.x * 0.5
			if s.part == 0:
				ground_ring(c, at, wide * (1.0 - 0.4 * s.u), Color(s.col, 0.7 * s.u))
				ground_ring(c, at, wide * 0.3, Color(white, 0.6 * s.u), 3.0)
			else:
				var u: float = s.u if s.part == 1 else 1.0
				for k in 3:
					ground_ring(c, at, wide * clampf(u * 1.3 - k * 0.18, 0.05, 1.0), Color(white if k == 0 else s.col, 0.8 * s.a), 6.0 - k * 1.5)
				for k in 10:
					var x := lerpf(-1, 1, k / 9.0)
					var h := (26.0 + 40.0 * noise(k)) * sin(minf(u * 1.4, 1.0) * PI * 0.8)
					c.draw_line(at + Vector2(x * wide * u, 0), at + Vector2(x * wide * (u + 0.06), -h), Color(white, 0.6 * s.a), 3.0, true)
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
				var reach := absf(s.front(1.0).x - eye.x)
				var to := (s.foe.x - eye.x) * s.d
				var aim := Vector2(eye.x + s.d * (clampf(to, 60.0, reach) if to > 0.0 else reach), s.box.get_center().y)
				var tip := eye + (aim - eye) * minf(reach / absf(aim.x - eye.x), (FLOOR - eye.y) / maxf(aim.y - eye.y, 1.0))
				arena._beam(c, eye, tip, 8.0 * s.a, 11.0 * s.a, LASER, 0.9 * s.a)
				arena._beam(c, eye, tip, 2.5, 3.0, Color.WHITE, s.a)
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
			var show := 1.0
			var at := s.foe + Vector2(0, -100)
			c.draw_arc(at, 104, 0, TAU, 56, Color(Kit.CYAN, 0.7 * show), 3.0, true)
			for k in 12:
				var v := Vector2.from_angle(k * TAU / 12)
				c.draw_line(at + v * (88 if k % 3 == 0 else 95), at + v * 101, Color(1, 1, 1, 0.8 * show), 3.0, true)
			for v in [Vector2(0, -74), Vector2(44, 26)]:
				c.draw_line(at, at + v * minf(1.0, show * 1.2), Color(white, 0.55 * show), 4.0, true)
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
		"shi sk1":  # 臭氣罩：判定框內緩慢打轉的霧，框多大霧就多大
			var show: float = s.u if s.part == 0 else s.a
			var at := s.box.get_center()
			var r := s.box.size * 0.5
			for k in 16:
				var w := k * TAU / 16 + s.t * 1.4
				var ring := 0.72 + 0.2 * sin(k * 2.3 + s.t * 3.0)
				var p := at + Vector2(cos(w) * r.x, sin(w) * r.y) * ring
				c.draw_circle(p, (15 + 11 * noise(k)) * (0.5 + 0.5 * show), Color(STINK, 0.2 * show))
			for k in 3:  # 往上飄的三條臭味線
				var line := PackedVector2Array()
				for j in 12:
					line.append(at + Vector2((k - 1) * r.x * 0.6 + sin(j * 0.8 + s.t * 7 + k) * 7, -r.y * 0.35 - j * 8))
				c.draw_polyline(line, Color(STINK.lightened(0.25), 0.7 * show), 4.0, true)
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
				wave(c, Vector2(x - s.d * h * 0.38, FLOOR), h, s.d, s.t, minf(1.0, (1.0 - s.u) * 5.0))
			elif s.part == 0 and s.u > 0.6:
				wave(c, Vector2(s.front(0.0).x, FLOOR), h * (s.u - 0.6) * 1.5, s.d, s.t, 1.0)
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
				vine(c, at, (FLOOR - s.box.position.y) * up, s.t)
		"dou ult":  # 豆豆雨：只落在判定框的寬度內
			if s.part == 1 or s.part == 2 and s.a > 0.0:
				for k in 18:
					var u := fposmod(s.t * 1.5 + noise(k), 1.0)
					var at := Vector2(s.front(noise(k + 40)).x - s.d * (1.0 - u) * 50, lerpf(FLOOR - 420, FLOOR - 8, u * u))
					if u < 0.9:
						c.draw_line(at - Vector2(s.d * 4, 26), at, Color(BEAN, 0.35 * s.a), 4.0, true)
						bean(c, at, 9.0, k + s.t * 6, s.a)
					else:
						ellipse(c, Vector2(at.x, FLOOR - 2), Vector2(18 * (u - 0.9) * 10 + 2, 5), Color(BEAN, (1.0 - u) * 7 * s.a))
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
				c.draw_line(p - Vector2(d * mv.speed, spread) * 5.0, p, Color(BEAN, 0.35), r.y * 0.7, true)
				bean(c, p, r.y * 0.75, t * 14.0 * d + k, 1.0)
	elif f.shot_phase == 1:  # 落地後留在地上，剩不多時變淡
		puddle(c, Vector2(mid.x, FLOOR), r.x, t, minf(1.0, f.shot_t / float(mv.trap) * 4.0))
	else:
		for k in 3:
			blob(c, mid - Vector2(d * (k + 1) * r.x * 0.75, -3 * k), r.y * (0.42 - k * 0.1), 0.8)
		blob(c, mid, r.y * (0.85 + 0.05 * sin(t * 20)), 1.0)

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

static func vine(c: CanvasItem, at: Vector2, height: float, t: float) -> void:
	if height < 6.0:
		return
	var mid := PackedVector2Array()
	for k in 15:
		var u := k / 14.0
		mid.append(at + Vector2(sin(u * 7.0 + t * 2.0) * 15.0 * u, -height * u))
	c.draw_polyline(mid, LEAF.darkened(0.45), 13.0, true)
	c.draw_polyline(mid, LEAF, 8.0, true)
	for k in [3, 6, 9, 12]:
		leaf(c, mid[k], -0.5 if k % 2 else PI + 0.5, 30)
	leaf(c, mid[14], -PI / 2 - 0.4, 24)
	leaf(c, mid[14], -PI / 2 + 0.6, 24)
	ellipse(c, at, Vector2(42, 8), Color(0.35, 0.24, 0.14, 0.9))

# 浪：前緣往前捲，後面拖成斜坡
static func wave(c: CanvasItem, at: Vector2, height: float, d: float, t: float, a: float) -> void:
	if height < 8.0 or a <= 0.0:
		return
	for layer in [[1.0, GOO_DARK], [0.93, GOO]]:
		var h: float = height * layer[0]
		var pts := PackedVector2Array([at + Vector2(-d * h * 1.0, 0)])
		for k in 13:  # 背坡
			var u := k / 12.0
			pts.append(at + Vector2(d * h * lerpf(-0.95, 0.12, u), -h * u * u * (0.94 + 0.06 * sin(t * 9 + k))))
		for k in 9:  # 捲下來的浪頭
			var w := lerpf(-PI / 2, PI * 0.45, k / 8.0)
			pts.append(at + Vector2(d * h * (0.12 + cos(w) * 0.26), -h * (0.76 - sin(w) * 0.24)))
		for k in 7:  # 凹進去的浪面
			var u := (k + 1) / 7.0
			pts.append(at + Vector2(d * h * (0.24 - 0.2 * sin(u * PI) + 0.16 * u), -h * 0.52 * (1.0 - u)))
		c.draw_colored_polygon(pts, Color(layer[1], a))
	for k in 5:
		blob(c, at + Vector2(d * height * (0.2 + 0.3 * noise(k)), -height * (0.75 + 0.35 * noise(k + 4)) - 6 * sin(t * 11 + k)), 4 + 4 * noise(k + 7), a)
