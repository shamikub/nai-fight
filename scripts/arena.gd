# 場地、角色動作、招式特效與 HUD。只根據 snapshot 畫圖，不改對戰狀態。
extends Node2D

const Sim := preload("res://scripts/sim.gd")
const Fx := preload("res://scripts/fx.gd")
const Sfx := preload("res://scripts/sfx.gd")
const FLOOR := 600.0
const CHAR_NAMES := {"xiao": "小奶蛙", "wa": "奶蛙", "dan": "奶蛋", "shu": "奶鼠"}
const COLORS := {"xiao": Color(1.0, 0.55, 0.1), "wa": Color(0.2, 1.0, 0.55),
	"dan": Color(1.0, 0.85, 0.2), "shu": Color(1.0, 0.3, 0.75)}
const STAGE_FILES := ["bg_hangar", "bg_reactor", "bg_rooftop"]
const CYAN := Color(0.25, 0.9, 1.0)

var snap: Dictionary = {}
var side := 0
var stage := 0
var sfx: Node
var sprites := {}     # 代號 -> Texture2D
var fronts := {}
var stages: Array = []

var _prev: Dictionary = {}
var _fighters: Array[Node2D] = []
var _under: Node2D    # 角色後面的特效
var _fx: Node2D       # 角色前面的特效
var _over: Node2D     # 招式光效
var _hud: Node2D
var _shake := 0.0
var _clock := 0.0
var _ghost := [float(Sim.MAX_HP), float(Sim.MAX_HP)]
var _hurt_flash := [0.0, 0.0]
var _banner := ""
var _banner_t := 0.0
var _combo_show := [0, 0]
var _combo_t := [0.0, 0.0]
var _heads := {}      # 頭像裁切範圍
var _zoom := 1.0      # 鏡頭：兩人靠近時拉近
var _cam_x := 640.0
var _end_t := 0.0     # 整場結束後經過的時間（此時對戰狀態已停格）

class Layer extends Node2D:
	var painter: Callable
	func _init(f: Callable, additive := false) -> void:
		painter = f
		if additive:
			var m := CanvasItemMaterial.new()
			m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
			material = m
	func _draw() -> void:
		painter.call(self)

func _ready() -> void:
	for c in Sim.CHARS:
		sprites[c] = load("res://assets/chars/%s_side.png" % c)
		fronts[c] = load("res://assets/chars/%s_front.png" % c)
	for s in STAGE_FILES:
		stages.append(load("res://assets/stages/%s.jpg" % s))
	sfx = Sfx.new()
	add_child(sfx)
	_under = Layer.new(_draw_under, true)
	add_child(_under)
	for i in 2:
		var n := Layer.new(_draw_fighter.bind(i))
		_fighters.append(n)
		add_child(n)
	_over = Layer.new(_draw_over, true)
	add_child(_over)
	_fx = Fx.new()
	add_child(_fx)
	_hud = Layer.new(_draw_hud)
	add_child(_hud)

func reset() -> void:
	snap = {}
	_prev = {}
	_ghost = [float(Sim.MAX_HP), float(Sim.MAX_HP)]
	_combo_t = [0.0, 0.0]
	_banner_t = 0.0
	_shake = 0.0
	position = Vector2.ZERO
	scale = Vector2.ONE
	_zoom = 1.0
	_end_t = 0.0
	_cam_x = 640.0
	_fx.clear()

# ---- 事件：比較前後兩格狀態 ----

func show_state(new_snap: Dictionary) -> void:
	_prev = snap
	snap = new_snap
	if _prev.is_empty() or _prev.get("chars") != snap.chars:
		queue_redraw()
		return
	for i in 2:
		var f: Dictionary = snap.f[i]
		var p: Dictionary = _prev.f[i]
		var at := Vector2(f.x, FLOOR + f.y - 110)
		var foe: String = snap.chars[1 - i]
		if f.hp < p.hp:
			var lost: int = p.hp - f.hp
			if f.act == "block":
				_fx.impact(at + Vector2(f.face * 55, 0), CYAN, false)
				sfx.play("block")
				_shake = maxf(_shake, 3.0)
			else:
				var heavy := lost >= 10
				_fx.impact(at + Vector2(f.face * 25, randf_range(-30, 30)), COLORS[foe], heavy)
				_fx.add("text", at + Vector2(-20, -90), Color.WHITE, 30 + lost, 0.7, Vector2(randf_range(-40, 40), -260), lost)
				sfx.play("heavy" if heavy else "hit")
				_shake = maxf(_shake, lost * 1.1)
				_hurt_flash[i] = 0.16
			if f.combo >= 2:
				_combo_show[1 - i] = f.combo
				_combo_t[1 - i] = 1.4
		if f.act == "broken" and p.act != "broken":  # 破防
			_fx.impact(at + Vector2(f.face * 40, 0), Color.WHITE, true)
			_banner = "破防！"
			_banner_t = 0.8
			sfx.play("heavy")
			_shake = maxf(_shake, 14.0)
		if f.shot_t == 0 and p.shot_t > 0 and f.hp == p.hp:  # 飛行道具消散（打中時另有打擊特效）
			_fx.impact(Vector2(p.shot_x + p.shot_dir * 60, FLOOR - 100), COLORS[snap.chars[i]], false)
		if f.move != "" and (p.move != f.move or f.move_t < p.move_t):
			if f.move == "ult":
				sfx.play("ult")
				_banner = "%s 必殺" % CHAR_NAMES[snap.chars[i]]
				_banner_t = 1.0
				_shake = 10.0
				_fx.add("ring", at, COLORS[snap.chars[i]], 420.0, 0.6)
			elif f.move in ["sk1", "sk2", "shot"]:
				sfx.play("special")
				_fx.add("ring", at, COLORS[snap.chars[i]], 140.0, 0.35)
			else:
				sfx.play("swing")
		if p.y == 0 and f.y < 0:
			sfx.play("jump")
			_dust(f.x)
		elif p.y < 0 and f.y == 0:
			_dust(f.x)
		if Sim.stocks(f.meter) > Sim.stocks(p.meter):  # 又集滿一格
			_fx.add("ring", at, CYAN, 200.0, 0.5)
			sfx.play("go")
	if snap.round == _prev.round and snap.pause > 0 and _prev.pause == 0 or snap.winner != -2 and _prev.winner == -2:
		_banner = "K.O." if mini(snap.f[0].hp, snap.f[1].hp) <= 0 else "TIME UP"
		_banner_t = 2.0
		sfx.play("ko")
		_shake = 22.0
	if snap.freeze == 0 and _prev.freeze > 0:
		_banner = "FIGHT!"
		_banner_t = 0.7
		sfx.play("go")
	if snap.round != _prev.round:
		_ghost = [float(Sim.MAX_HP), float(Sim.MAX_HP)]
		_fx.clear()

func _dust(x: float) -> void:
	for k in 7:
		_fx.add("dust", Vector2(x + randf_range(-45, 45), FLOOR - 4), Color(0.6, 0.8, 1.0), randf_range(8, 18), 0.35, Vector2(randf_range(-90, 90), -30))

func _process(delta: float) -> void:
	_clock += delta
	_end_t = _end_t + delta if not snap.is_empty() and snap.winner != -2 else 0.0
	_banner_t = maxf(_banner_t - delta, 0.0)
	for i in 2:
		_hurt_flash[i] = maxf(_hurt_flash[i] - delta, 0.0)
		_combo_t[i] = maxf(_combo_t[i] - delta, 0.0)
		if not snap.is_empty():
			_ghost[i] = maxf(float(snap.f[i].hp), _ghost[i] - delta * Sim.MAX_HP * 0.35)
	_shake = maxf(_shake - delta * 60.0, 0.0)
	if not snap.is_empty():
		var gap := absf(snap.f[0].x - snap.f[1].x)
		var follow := minf(1.0, delta * 6.0)
		_zoom = lerpf(_zoom, clampf(1.45 - (gap - 200.0) / 900.0, 1.0, 1.45), follow)
		_cam_x = lerpf(_cam_x, (snap.f[0].x + snap.f[1].x) / 2.0, follow)
	var half := 640.0 / _zoom
	var cx := clampf(_cam_x, half, 1280.0 - half)
	scale = Vector2.ONE * _zoom
	# 地面固定在畫面同一高度，往上長高
	position = Vector2(640.0 - cx * _zoom, FLOOR * (1.0 - _zoom)) + Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake * 0.6
	if not _fighters.is_empty():
		queue_redraw()
		for n in [_under, _over, _hud]:
			n.queue_redraw()
		for n in _fighters:
			n.queue_redraw()

# ---- 場地 ----

func _draw() -> void:
	if stages.is_empty():
		return
	var tex: Texture2D = stages[stage % stages.size()]
	var drift := 0.0
	if not snap.is_empty():
		drift = clampf((snap.f[0].x + snap.f[1].x) / 2.0 - 640.0, -500, 500) * -0.06
	draw_texture_rect(tex, Rect2(-50 + drift, -40, 1380, 789), false, Color(0.78, 0.8, 0.9))
	# 科技地板：掃描線和透視格線
	draw_rect(Rect2(-60, FLOOR, 1400, 160), Color(0.02, 0.05, 0.1, 0.55))
	draw_line(Vector2(-60, FLOOR), Vector2(1340, FLOOR), Color(CYAN, 0.9), 3)
	for k in 6:
		var y := FLOOR + pow(k / 6.0, 1.6) * 130.0 + fmod(_clock * 6.0, 4.0)
		draw_line(Vector2(-60, y), Vector2(1340, y), Color(CYAN, 0.16), 1.5)
	for k in range(-8, 9):
		draw_line(Vector2(640 + k * 90 + drift, FLOOR), Vector2(640 + k * 190 + drift, 760), Color(CYAN, 0.16), 1.5)

func _draw_under(c: CanvasItem) -> void:
	# 漂浮光點
	for k in 26:
		var x := fmod(k * 197.0 + _clock * (8.0 + k % 5 * 5.0), 1340.0) - 30.0
		var y := 560.0 - fmod(k * 83.0 + _clock * (14.0 + k % 7 * 4.0), 520.0)
		c.draw_circle(Vector2(x, y), 1.5 + k % 3, Color(CYAN, 0.28))
	if snap.is_empty():
		return
	for i in 2:
		var f: Dictionary = snap.f[i]
		var col: Color = COLORS[snap.chars[i]]
		var foot := Vector2(f.x, FLOOR + 4)
		var fade := clampf(1.0 + f.y / 400.0, 0.3, 1.0)
		c.draw_set_transform(foot, 0, Vector2(1.0, 0.2))
		c.draw_circle(Vector2.ZERO, 80 * fade, Color(col, 0.16))
		c.draw_arc(Vector2.ZERO, 76 * fade, 0, TAU, 48, Color(col, 0.55), 5)
		c.draw_arc(Vector2.ZERO, 92 * fade, _clock * 2.0 + i, _clock * 2.0 + i + 2.2, 24, Color(col, 0.6), 4)
		c.draw_set_transform(Vector2.ZERO)
		if f.meter >= Sim.MAX_METER:  # 氣滿：身上冒能量
			for k in 9:
				var h := fmod(_clock * 160.0 + k * 47.0, 220.0)
				var x: float = f.x + sin(k * 2.4) * 62.0
				c.draw_line(Vector2(x, FLOOR + f.y - h), Vector2(x, FLOOR + f.y - h - 26), Color(col, 0.7 * (1.0 - h / 220.0)), 4)

# ---- 角色：用整張圖做位移、縮放、旋轉 ----

func _phase(f: Dictionary, mv: Dictionary) -> Array:
	var t: float = f.move_t
	if t < mv.startup:
		return [0, t / mv.startup]
	if t < mv.startup + mv.active:
		return [1, (t - mv.startup) / mv.active]
	return [2, (t - mv.startup - mv.active) / maxf(mv.recovery, 1)]

func _pose(i: int) -> Dictionary:
	var f: Dictionary = snap.f[i]
	var d: float = f.face
	var o := {"off": Vector2.ZERO, "scale": Vector2.ONE, "rot": 0.0, "pivot": 0.0}
	match f.act:
		"idle":
			var b := sin(_clock * 5.0 + i * 2.0)
			o.scale = Vector2(1.0 - 0.018 * b, 1.0 + 0.025 * b)
		"walk":
			o.off.y = -absf(sin(_clock * 13.0)) * 12.0
			o.rot = d * (0.05 + 0.07 * sin(_clock * 13.0))
		"jump":
			o.scale = Vector2(0.94, 1.08)
			o.rot = d * 0.1
		"guard", "block":
			o.rot = -d * 0.1
			o.off.x = -d * 8.0
			o.scale = Vector2(1.06, 0.94)
		"broken":
			o.rot = d * 0.16 * sin(_clock * 9.0)
			o.scale = Vector2(1.08, 0.9)
		"hurt":
			var k := clampf(1.0 - f.t / 18.0, 0.0, 1.0)
			o.rot = -d * (0.1 + 0.3 * k)
			o.off.x = sin(f.t * 2.6) * 7.0 * k
			o.scale = Vector2(1.0 + 0.1 * k, 1.0 - 0.1 * k)
		"knockdown":
			var k := clampf(f.t / 12.0, 0.0, 1.0)
			if snap.winner != -2:  # 最後一擊：倒地動作由畫面自己演完
				k = clampf(_end_t * 4.0, 0.0, 1.0)
				o.off.y = -f.y * k
			o.rot = -d * 1.5 * k
			o.off.y += -30.0 * k
			o.pivot = 60.0 * k
		"win":
			o.off.y = -absf(sin(_clock * 7.0)) * 40.0
			o.rot = 0.1 * sin(_clock * 7.0)
	if f.move == "":
		return o
	var mv: Dictionary = Sim.character(snap.chars[i]).moves[f.move]
	var ph := _phase(f, mv)
	var wind: float = ph[1] if ph[0] == 0 else 0.0
	var go: float = 1.0 if ph[0] == 1 else (1.0 - ph[1] if ph[0] == 2 else 0.0)
	var power := 1.6 if f.move in ["punch3", "kick2", "sk1", "sk2", "ult"] else 1.0
	var base := Vector2.ONE
	var kick: bool = mv.command.ends_with("K") and mv.command != "SK1" and mv.command != "SK2"
	o.scale = base * Vector2(1.0 - 0.06 * wind + 0.14 * go, 1.0 + 0.05 * wind - 0.09 * go)
	if kick:  # 出腳：身體後仰、腳往前送
		o.rot = d * (0.12 * wind - 0.38 * power * go)
		o.off = Vector2(d * (-10 * wind + 34 * power * go), -18 * go)
		o.pivot = 70.0
	else:
		o.rot = d * (-0.2 * power * wind + 0.24 * power * go)
		o.off.x = d * (-16 * power * wind + 40 * power * go)
	if f.move == "sk2":
		o.off.y = -90.0 * go
		o.rot = d * go * 0.45
		o.scale = Vector2(0.9, 1.15) if go > 0 else Vector2(1.1, 0.85)
	elif f.move == "ult":
		o.off.y = -50.0 * (wind + go)
		o.scale = Vector2.ONE * (1.0 + 0.22 * maxf(wind, go))
	elif mv.stance == "air":
		o.rot = d * (0.3 if not kick else -0.5) * maxf(go, wind)
	return o

func _draw_fighter(c: CanvasItem, i: int) -> void:
	if snap.is_empty():
		return
	var f: Dictionary = snap.f[i]
	var code: String = snap.chars[i]
	var front: bool = f.act == "win"
	var tex: Texture2D = fronts[code] if front else sprites[code]
	var o := _pose(i)
	var d: float = f.face
	var flip := Vector2(1.0 if front else d, 1.0)
	var pivot: float = o.pivot
	var origin: Vector2 = Vector2(f.x, FLOOR + f.y - pivot) + o.off
	# 素材是 1.5 倍大小，768x768、腳底在 (384, 720)
	var rect := Rect2(Vector2(-256, -480 + pivot), Vector2(512, 512))
	var tint := Color.WHITE
	if _hurt_flash[i] > 0.0:
		tint = Color(2.2, 0.9, 0.9)
	elif f.meter >= Sim.MAX_METER:
		tint = Color(1.12, 1.12, 1.18)
	if f.move in ["sk1", "ult", "sk2"]:  # 殘影
		for k in [2, 1]:
			c.draw_set_transform(origin + Vector2(-d * 30 * k, 0), o.rot, o.scale * flip)
			c.draw_texture_rect(tex, rect, false, Color(COLORS[code], 0.22 / k))
	c.draw_set_transform(origin, o.rot, o.scale * flip)
	c.draw_texture_rect(tex, rect, false, tint)
	c.draw_set_transform(Vector2.ZERO)

# ---- 招式光效：位置直接取自判定框，看到的範圍就是打得到的範圍 ----

func _gauntlet(c: CanvasItem, tip: Vector2, d: float, size: float, col: Color, a: float) -> void:
	# 機械能量拳套
	var pts := PackedVector2Array()
	for v in [Vector2(-1.3, -0.45), Vector2(-0.5, -0.6), Vector2(-0.2, -0.95), Vector2(0.75, -0.8), Vector2(1.05, -0.25),
			Vector2(1.05, 0.35), Vector2(0.65, 0.85), Vector2(-0.35, 0.8), Vector2(-0.55, 0.5), Vector2(-1.3, 0.45)]:
		pts.append(tip + Vector2((v.x - 1.0) * d, v.y) * size)
	c.draw_colored_polygon(pts, Color(col, 0.3 * a))
	pts.append(pts[0])
	c.draw_polyline(pts, Color(col, a), 4)
	for k in 3:
		var y := (-0.45 + k * 0.45) * size
		c.draw_line(tip + Vector2(-0.95 * size * d, y), tip + Vector2(-0.25 * size * d, y), Color(1, 1, 1, 0.8 * a), 3)
	c.draw_circle(tip + Vector2(-1.55 * size * d, 0), size * 0.28, Color(col, 0.6 * a))

func _bolt(c: CanvasItem, from: Vector2, to: Vector2, col: Color, width: float, jitter: float) -> void:
	var pts := PackedVector2Array([from])
	for k in range(1, 9):
		var p := from.lerp(to, k / 9.0)
		pts.append(p + Vector2(randf_range(-jitter, jitter), randf_range(-jitter, jitter)))
	pts.append(to)
	c.draw_polyline(pts, Color(col, 0.55), width * 2.2)
	c.draw_polyline(pts, Color(1, 1, 1, 0.9), width)

func _draw_over(c: CanvasItem) -> void:
	if snap.is_empty():
		return
	for i in 2:
		var f: Dictionary = snap.f[i]
		var col: Color = COLORS[snap.chars[i]]
		var d: float = f.face
		var foot := Vector2(f.x, FLOOR + f.y)
		_draw_shot(c, i, col)
		if f.act in ["guard", "block"]:  # 六角能量盾，越接近破防越紅
			var centre := foot + Vector2(d * 62, -100)
			var shield := Color(1.0, 0.25, 0.2).lerp(CYAN, float(f.guard) / Sim.GUARD_MAX)
			var hex := PackedVector2Array()
			for k in 7:
				hex.append(centre + Vector2.from_angle(k * TAU / 6.0) * Vector2(46, 82))
			c.draw_polyline(hex, Color(shield, 0.9), 5)
			c.draw_colored_polygon(hex.slice(0, 6), Color(shield, 0.16))
		if f.move == "":
			continue
		var mv: Dictionary = Sim.character(snap.chars[i]).moves[f.move]
		var ph := _phase(f, mv)
		if f.move == "shot":
			continue
		var box: Array = mv.hitbox
		var y: float = foot.y + box[1] + box[3] / 2.0
		var near := Vector2(f.x + d * box[0], y)
		var far := Vector2(f.x + d * (box[0] + box[2]), y)
		if ph[0] == 0:
			if f.move in ["sk1", "sk2", "ult"]:  # 蓄力
				var r: float = (90.0 if f.move == "ult" else 50.0) * (1.2 - ph[1])
				c.draw_arc(foot + Vector2(d * 30, -100), r, 0, TAU, 32, Color(col, ph[1]), 5)
				c.draw_circle(foot + Vector2(d * 30, -100), 14 * ph[1], Color(col, 0.8))
			continue
		var a: float = 1.0 if ph[0] == 1 else maxf(0.0, 1.0 - ph[1] * 2.5)
		if a <= 0.0:
			continue
		var reach: float = minf(1.0, 0.45 + ph[1] * 2.0) if ph[0] == 1 else 1.0
		var tip := near.lerp(far, reach)
		match f.move:
			"ult":
				var h: float = box[3] / 2.0
				for layer in [[1.0, 0.22], [0.66, 0.4], [0.3, 0.9]]:
					var w: float = h * layer[0] * (0.9 + 0.1 * sin(_clock * 60.0))
					var colour := Color(col, layer[1] * a) if layer[0] > 0.4 else Color(1, 1, 1, layer[1] * a)
					c.draw_colored_polygon(PackedVector2Array([near + Vector2(0, -w * 0.5), tip + Vector2(0, -w),
						tip + Vector2(0, w), near + Vector2(0, w * 0.5)]), colour)
					c.draw_circle(tip, w, colour)
				for k in 4:
					_bolt(c, near, tip + Vector2(0, randf_range(-h, h)), col, 3, 26)
			"sk1":
				_bolt(c, near, tip, col, 7, 9)
				c.draw_line(near, tip, Color(col, 0.6 * a), box[3] * 0.7)
				_gauntlet(c, tip, d, 34, col, a)
			"sk2":
				var base := Vector2(f.x + d * (box[0] + box[2] / 2.0), FLOOR)
				var top := Vector2(base.x, foot.y + box[1])
				c.draw_line(base, top, Color(col, 0.3 * a), box[2] * 0.9)
				c.draw_line(base, top, Color(col, 0.6 * a), box[2] * 0.45)
				for k in 3:
					_bolt(c, base + Vector2(randf_range(-30, 30), 0), top, col, 3, 20)
				_gauntlet(c, top + Vector2(d * 30, 20), d, 40, col, a)
			_:
				var heavy: bool = f.move in ["punch3", "kick2"]
				var size := 30.0 if heavy else 21.0
				if mv.command.ends_with("K"):  # 腳：刀光弧線
					var centre := Vector2(f.x, y)
					var r := absf(tip.x - f.x)
					var from := -0.75 if d > 0 else PI - 0.75
					c.draw_arc(centre, r, from, from + 1.5, 28, Color(col, a), size * 0.55)
					c.draw_arc(centre, r - 4, from + 0.2, from + 1.3, 28, Color(1, 1, 1, a), 4)
					c.draw_line(near, tip, Color(col, 0.35 * a), 10)
				else:
					c.draw_line(near, tip + Vector2(-d * size, 0), Color(col, 0.45 * a), size * 0.6)
					_gauntlet(c, tip, d, size, col, a)

# 飛行道具：大小和位置就是判定框
func _draw_shot(c: CanvasItem, i: int, col: Color) -> void:
	var f: Dictionary = snap.f[i]
	if f.shot_t <= 0:
		return
	var box: Array = Sim.character(snap.chars[i]).moves[f.shot].hitbox
	var d: float = f.shot_dir
	var centre := Vector2(f.shot_x + d * (box[0] + box[2] / 2.0), FLOOR + box[1] + box[3] / 2.0)
	var r := Vector2(box[2], box[3]) / 2.0
	for k in 3:  # 拖尾
		c.draw_circle(centre - Vector2(d * r.x * (k + 1) * 0.7, 0), r.y * (0.8 - k * 0.2), Color(col, 0.3 - k * 0.08))
	c.draw_set_transform(centre, 0, Vector2(r.x / r.y, 1.0))
	c.draw_circle(Vector2.ZERO, r.y, Color(col, 0.55))
	c.draw_circle(Vector2.ZERO, r.y * 0.55, Color(1, 1, 1, 0.9))
	c.draw_arc(Vector2.ZERO, r.y, _clock * 12.0, _clock * 12.0 + 4.0, 24, Color(col, 1.0), 4)
	c.draw_set_transform(Vector2.ZERO)

# ---- HUD ----

func _slant(c: CanvasItem, x: float, y: float, w: float, h: float, lean: float, colour: Color) -> void:
	c.draw_colored_polygon(PackedVector2Array([Vector2(x + lean, y), Vector2(x + w + lean, y), Vector2(x + w, y + h), Vector2(x, y + h)]), colour)

func _label(c: CanvasItem, text: String, at: Vector2, width: float, size: int, colour: Color, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	var font := ThemeDB.fallback_font
	c.draw_string_outline(font, at, text, align, width, size, 8, Color(0, 0.03, 0.08, colour.a))
	c.draw_string(font, at, text, align, width, size, colour)

func _draw_hud(c: CanvasItem) -> void:
	if snap.is_empty():
		return
	var screen := transform.affine_inverse()  # HUD 不跟著鏡頭和震動
	c.draw_set_transform_matrix(screen)
	if _banner.ends_with("必殺") and _banner_t > 0.0:
		c.draw_rect(Rect2(0, 130, 1280, 14), Color(0, 0, 0, 0.8))
		c.draw_rect(Rect2(0, 250, 1280, 14), Color(0, 0, 0, 0.8))
	for i in 2:
		var f: Dictionary = snap.f[i]
		var code: String = snap.chars[i]
		var col: Color = COLORS[code]
		var left := i == 0
		var x := 122.0 if left else 658.0
		var w := 500.0
		_slant(c, x - 6, 22, w + 12, 40, 12, Color(0.02, 0.05, 0.1, 0.85))
		var ghost: float = w * _ghost[i] / Sim.MAX_HP
		var hp: float = w * f.hp / Sim.MAX_HP
		_slant(c, x if left else x + w - ghost, 26, ghost, 32, 9, Color(1, 0.25, 0.2))
		_slant(c, x if left else x + w - hp, 26, hp, 32, 9, col)
		_slant(c, x if left else x + w - hp, 26, hp, 10, 3, Color(1, 1, 1, 0.3))
		# 頭像
		var px := 16.0 if left else 1168.0
		c.draw_rect(Rect2(px, 14, 96, 96), Color(0.02, 0.05, 0.1, 0.9))
		if not _heads.has(code):
			_heads[code] = fronts[code].get_image().get_used_rect()
		var box: Rect2 = _heads[code]
		var side_len := box.size.x * 0.9
		var head := Rect2(box.position.x + (box.size.x - side_len) / 2.0, box.position.y, side_len, side_len)
		c.draw_texture_rect_region(fronts[code], Rect2(px + 2, 16, 92, 92), head)
		c.draw_rect(Rect2(px, 14, 96, 96), col, false, 3)
		# 怒氣：三格，從靠頭像那側開始填
		var full: bool = f.meter >= Sim.MAX_METER
		var mc := CYAN.lerp(Color.WHITE, 0.5 + 0.5 * sin(_clock * 14.0)) if full else CYAN
		for k in Sim.MAX_METER / Sim.METER_STOCK:
			var cell := 122.0 + k * 104 if left else 1058.0 - k * 104
			_slant(c, cell - 4, 68, 100, 16, 5, Color(0.02, 0.05, 0.1, 0.85))
			var part := clampf(float(f.meter - k * Sim.METER_STOCK) / Sim.METER_STOCK, 0.0, 1.0)
			if part > 0.0:
				var fill := mc if part >= 1.0 else Color(CYAN, 0.55)
				_slant(c, cell if left else cell + 92 * (1.0 - part), 71, 92 * part, 10, 3, fill)
		# 格擋耐久
		var gx := 122.0 if left else 958.0
		c.draw_rect(Rect2(gx, 92, 200, 7), Color(0.02, 0.05, 0.1, 0.85))
		var left_over: float = 200.0 * f.guard / Sim.GUARD_MAX
		c.draw_rect(Rect2(gx if left else gx + 200 - left_over, 92, left_over, 7),
			Color(1.0, 0.25, 0.2) if f.act == "broken" or f.guard < Sim.GUARD_MAX / 3 else Color(0.8, 0.9, 1.0))
		var count := "MAX" if full else "×%d" % Sim.stocks(f.meter)
		_label(c, count, Vector2(434 if left else 786, 83), 60, 18, mc)
		for k in int(snap.need):  # 勝場
			var pip := Vector2(600 - k * 26 if left else 680 + k * 26, 75)
			c.draw_circle(pip, 9, Color(0.02, 0.05, 0.1, 0.9))
			c.draw_circle(pip, 6, col if k < f.wins else Color(1, 1, 1, 0.15))
		if i == side:
			var tip: Vector2 = transform * Vector2(f.x, FLOOR + f.y - 250)
			tip.y = maxf(tip.y, 135.0)
			c.draw_colored_polygon(PackedVector2Array([tip + Vector2(-12, -14), tip + Vector2(12, -14), tip]), Color(CYAN, 0.9))
		if _combo_t[i] > 0.0:
			var a := minf(1.0, _combo_t[i] * 2.0)
			var cx := 40.0 if left else 940.0
			var pop: float = 1.0 + maxf(0.0, _combo_t[i] - 1.25) * 2.5
			_label(c, "%d HIT" % _combo_show[i], Vector2(cx, 230), 300, int(58 * pop), Color(col, a))
			_label(c, "COMBO", Vector2(cx, 262), 300, 24, Color(1, 1, 1, a))
	var hexagon := PackedVector2Array()
	for k in 6:
		hexagon.append(Vector2(640, 40) + Vector2.from_angle(k * TAU / 6.0) * 36.0)
	c.draw_colored_polygon(hexagon, Color(0.02, 0.05, 0.1, 0.92))
	hexagon.append(hexagon[0])
	c.draw_polyline(hexagon, CYAN, 3)
	_label(c, str(ceili(float(snap.time) / Sim.TICKS)), Vector2(590, 53), 100, 34, Color.WHITE)
	if snap.freeze > 0:
		var text := "ROUND %d" % snap.round if snap.freeze > 30 else "READY"
		_label(c, text, Vector2(240, 320), 800, 84, CYAN.lerp(Color.WHITE, 0.4))
	elif _banner_t > 0.0:
		var ult := _banner.ends_with("必殺")
		var size := 60 if ult else int(130 + maxf(0.0, _banner_t - 1.7) * 200)
		_label(c, _banner, Vector2(140, 210 if ult else 340), 1000, size, Color(1.0, 0.9, 0.35, minf(1.0, _banner_t * 2.0)))
	c.draw_set_transform(Vector2.ZERO)
