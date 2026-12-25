# 場地、角色動作、招式特效。HUD 在 ui/hud.gd。只根據 snapshot 畫圖，不改對戰狀態。
extends Node2D

const Sim := preload("res://scripts/sim.gd")
const Kit := preload("res://scripts/ui/kit.gd")
const Fx := preload("res://scripts/fx.gd")
const Sfx := preload("res://scripts/sfx.gd")
const SpriteAtlas := preload("res://scripts/sprite_atlas.gd")
const MoveFx := preload("res://scripts/move_fx.gd")
const ItemFx := preload("res://scripts/item_fx.gd")
const ItemArt := preload("res://scripts/ui/item_art.gd")
const FLOOR := 600.0
const CHAR_NAMES := Kit.NAMES
const COLORS := Kit.COLORS
const STAGE_FILES := ["bg_hangar", "bg_reactor", "bg_rooftop"]
const CYAN := Color(0.25, 0.9, 1.0)
const LAND_TIME := 0.1
const TURN_TIME := 0.12
# 揮拳那格拳頭前緣的位置（相對腳底，面向右）；沒寫的角色用判定框前端
const FIST := {"wa": Vector2(118, -153), "xiao": Vector2(106, -68), "shu": Vector2(106, -76), "dan": Vector2(116, -96)}

signal struck(target: int, kind: String)  # 震動用。kind：hit、heavy、block、broken、ko

var snap: Dictionary = {}
var side := 0
var stage := 0
var show_marker := true
var names: Array = []  # 大亂鬥每個人頭上都標名字，順序和座位相同
var sfx: Node
var stages: Array = []

var _prev: Dictionary = {}
var _fighters: Array[Node2D] = []
var _under: Node2D    # 角色後面的特效
var _fx: Node2D       # 角色前面的特效
var _over: Node2D     # 招式光效
var _marker: Node2D
var _item: Node2D     # 地上的道具，在角色後面
var _item_top: Node2D # 道具的預告和撿取進度，在最上面
var _tongue: Node2D   # 奶蛙的舌頭、泥漿和藤蔓：不發光、要蓋在兩隻角色上面
var _shake := 0.0
var _clock := 0.0
var _hurt_flash := [0.0, 0.0, 0.0]  # 照座位，最多三人
var _land := [0.0, 0.0, 0.0]   # 剛落地：蹲一下
var _turn := [0.0, 0.0, 0.0]   # 剛轉向：播轉身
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
	for s in STAGE_FILES:
		stages.append(load("res://assets/stages/%s.jpg" % s))
	sfx = Sfx.new()
	add_child(sfx)
	_under = Layer.new(_draw_under, true)
	add_child(_under)
	_item = Layer.new(func(c):
		if not snap.is_empty():
			ItemFx.pickup(c, snap, _clock))
	add_child(_item)
	for i in 3:
		var n := Layer.new(_draw_fighter.bind(i))
		_fighters.append(n)
		add_child(n)
	_tongue = Layer.new(_draw_tongues)
	add_child(_tongue)
	_over = Layer.new(_draw_over, true)
	add_child(_over)
	_fx = Fx.new()
	add_child(_fx)
	_marker = Layer.new(_draw_marker)
	add_child(_marker)
	_item_top = Layer.new(func(c):
		if not snap.is_empty():
			ItemFx.over(c, snap, _clock))
	add_child(_item_top)
	for n in [_tongue, _over, _fx, _marker, _item_top]:
		n.z_index = 2

func reset() -> void:
	snap = {}
	_prev = {}
	_shake = 0.0
	position = Vector2.ZERO
	scale = Vector2.ONE
	_zoom = 1.0
	_end_t = 0.0
	_cam_x = 640.0
	_land = [0.0, 0.0, 0.0]
	_turn = [0.0, 0.0, 0.0]
	_fx.clear()
	for n in _fighters + [_tongue]:  # 丟掉舊的繪圖指令，裡面的角色貼圖可能已經釋放
		n.queue_redraw()

# ---- 事件：比較前後兩格狀態 ----

func show_state(new_snap: Dictionary) -> void:
	_prev = snap
	snap = new_snap
	var busy: int = snap.f.filter(func(f): return f.move != "").size()
	if busy > 0 and busy < snap.f.size():  # 出招的人畫在前面，拳腳才不會被對手擋住
		for i in snap.f.size():
			_fighters[i].z_index = int(snap.f[i].move != "")
	if _prev.is_empty():
		var cast: Array = snap.chars if snap.teams.is_empty() else snap.teams[0] + snap.teams[1]
		SpriteAtlas.keep(cast)
		for code in cast:  # 開打前的倒數期間先載好，換人時才不會頓
			SpriteAtlas.of(code)
		queue_redraw()
		return
	if snap.item.phase == 1 and _prev.item.phase != 1:  # 道具預告
		sfx.play("item")
	for i in snap.f.size():
		var f: Dictionary = snap.f[i]
		var p: Dictionary = _prev.f[i]
		if f.buff_t > p.buff_t:  # 撿到道具
			sfx.play("pickup")
			for r in [120.0, 220.0]:
				_fx.add("ring", Vector2(f.x, FLOOR + f.y - 110), ItemArt.COLORS[f.buff], r, 0.45)
		var at := Vector2(f.x, FLOOR + f.y - 110)
		var foe := foe_code(i)
		if f.slot != p.slot:  # 換人上場：血量和招式是另一隻的，不和上一格比
			sfx.play("jump")
			_fx.add("ring", Vector2(f.x, FLOOR - 110), COLORS[snap.chars[i]], 220.0, 0.45)
			_turn[i] = 0.0
			continue
		if f.face != p.face:
			_turn[i] = TURN_TIME
		_sounds(i, f, p)
		if f.hp < p.hp:
			var lost: int = p.hp - f.hp
			if f.act == "block":
				_fx.impact(at + Vector2(f.face * 55, 0), CYAN, false)
				struck.emit(i, "block")
				_shake = maxf(_shake, 3.0)
			else:
				var heavy := lost >= 10
				_fx.impact(at + Vector2(f.face * 48, randf_range(-14, 14)), COLORS[foe], heavy)
				_fx.add("text", at + Vector2(-20, -90), Color.WHITE, 30 + lost, 0.7, Vector2(randf_range(-40, 40), -260), lost)
				struck.emit(i, "heavy" if heavy else "hit")
				_shake = maxf(_shake, minf(lost * 0.5, 9.0))
				_hurt_flash[i] = 0.16
		if f.out > 0 and p.out == 0:  # 大亂鬥有人倒下，其他人還在打
			sfx.play("ko")
			_shake = maxf(_shake, 10.0)
		if f.act == "broken" and p.act != "broken":  # 破防
			_fx.impact(at + Vector2(f.face * 40, 0), Color.WHITE, true)
			sfx.voice(foe_code(i), "hit_h")
			struck.emit(i, "broken")
			_shake = maxf(_shake, 8.0)
		if f.shot_t == 0 and p.shot_t > 0 and f.hp == p.hp:  # 飛行道具消散（打中時另有打擊特效）
			_fx.impact(Vector2(p.shot_x + p.shot_dir * 60, FLOOR - 100), COLORS[snap.chars[i]], false)
		if f.move != "" and (p.move != f.move or f.move_t < p.move_t):
			if f.move == "ult":
				sfx.play("charge")
				_shake = 4.0
				_fx.add("ring", at, COLORS[snap.chars[i]], 170.0, 0.4)
			elif f.move in ["sk1", "sk2", "shot"]:
				_fx.add("ring", at, COLORS[snap.chars[i]], 80.0, 0.25)
		if p.y == 0 and f.y < 0:
			sfx.play("jump")
			_dust(f.x)
		elif p.y < 0 and f.y == 0:
			_dust(f.x)
			_land[i] = LAND_TIME
		if Sim.stocks(f.meter) > Sim.stocks(p.meter):  # 又集滿一格
			_fx.add("ring", at, CYAN, 200.0, 0.5)
			sfx.play("go")
	if snap.round == _prev.round and snap.pause > 0 and _prev.pause == 0 or snap.winner != -2 and _prev.winner == -2:
		sfx.play("ko")
		struck.emit(side, "ko")
		_shake = 12.0
	if snap.freeze == 0 and _prev.freeze > 0:
		sfx.play("go")
	if snap.round != _prev.round:
		_fx.clear()

# 打在格擋以外的那一下
static func heavy_hit(mv: Dictionary, move_t: int) -> bool:
	if mv.hits > 1:  # 多段招：只有最後一下是重的
		return move_t >= mv.startup + (mv.hits - 1) * mv.every
	return mv.damage >= 9 or mv.knockdown

func melee() -> bool:
	return snap.f.size() > 2

# 打中 i 的人
func _attacker(i: int) -> int:
	if not melee():
		return 1 - i
	return snap.f[i].by if snap.f[i].by >= 0 else snap.f[i].foe

func foe_code(i: int) -> String:
	return snap.chars[_attacker(i)]

# 大亂鬥用座位的顏色，單挑用角色的顏色
func seat_color(i: int) -> Color:
	return Kit.SEATS[i] if melee() else COLORS[snap.chars[i]]

# 出招聲在第一個命中格（move_t 到達 startup）播；命中和受擊聲在扣血的那一格播
func _sounds(i: int, f: Dictionary, p: Dictionary) -> void:
	var code: String = snap.chars[i]
	if f.move != "":
		var mv: Dictionary = Sim.character(code).moves[f.move]
		if f.move_t >= mv.startup and (p.move != f.move or p.move_t < mv.startup):
			if f.move == "ult":
				sfx.voice(code, "ult")
			elif f.move in ["sk1", "sk2", "shot"]:
				sfx.voice(code, "cast")
			else:
				sfx.voice(code, "swing_h" if heavy_hit(mv, mv.startup) else "swing_l")
	if f.act == "block" and (p.act != "block" or f.stun > p.stun):
		sfx.play("block")
	elif f.hp < p.hp and f.act != "block":
		_hit_sound(i)
		sfx.voice(code, "hurt")

# 命中聲是打人那隻的：飛行道具算丟的人（換人後仍是原本那隻）
func _hit_sound(i: int) -> void:
	var a: Dictionary = snap.f[_attacker(i)]
	var pa: Dictionary = _prev.f[_attacker(i)]
	var code := foe_code(i)
	var id: String = a.move if a.move != "" else pa.move
	var move_t: int = a.move_t if a.move != "" else pa.move_t
	if pa.shot_t > 0 and (a.shot_t == 0 or a.shot_mask != pa.shot_mask):
		code = pa.shot_by
		id = pa.shot
		move_t = 0
	var mv: Dictionary = Sim.character(code).moves.get(id, {})
	sfx.voice(code, "hit_h" if not mv.is_empty() and heavy_hit(mv, move_t) else "hit_l")

func _dust(x: float) -> void:
	for k in 7:
		_fx.add("dust", Vector2(x + randf_range(-45, 45), FLOOR - 4), Color(0.6, 0.8, 1.0), randf_range(8, 18), 0.35, Vector2(randf_range(-90, 90), -30))

func _process(delta: float) -> void:
	_clock += delta
	_end_t = _end_t + delta if not snap.is_empty() and snap.winner != -2 else 0.0
	for i in 3:
		_hurt_flash[i] = maxf(_hurt_flash[i] - delta, 0.0)
		_land[i] = maxf(_land[i] - delta, 0.0)
		_turn[i] = maxf(_turn[i] - delta, 0.0)
	_shake = maxf(_shake - delta * 60.0, 0.0)
	if not snap.is_empty():
		var ends := _ends()
		var gap := ends.y - ends.x
		var follow := minf(1.0, delta * 6.0)
		_zoom = lerpf(_zoom, clampf(1.45 - (gap - 200.0) / 900.0, 1.0, 1.45), follow)
		_cam_x = lerpf(_cam_x, (ends.x + ends.y) / 2.0, follow)
	var half := 640.0 / _zoom
	var cx := clampf(_cam_x, half, 1280.0 - half)
	scale = Vector2.ONE * _zoom
	# 地面固定在畫面同一高度，往上長高
	position = Vector2(640.0 - cx * _zoom, FLOOR * (1.0 - _zoom)) + Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake * 0.6
	if not _fighters.is_empty():
		queue_redraw()
		for n in [_under, _item, _tongue, _over, _marker, _item_top]:
			n.queue_redraw()
		for n in _fighters:
			n.queue_redraw()

# 還在場上的人最左和最右的位置
func _ends() -> Vector2:
	var out := Vector2(INF, -INF)
	for f in snap.f:
		if f.out == 0:
			out = Vector2(minf(out.x, f.x), maxf(out.y, f.x))
	return out if out.x < INF else Vector2(640, 640)

# ---- 場地 ----

func _draw() -> void:
	if stages.is_empty():
		return
	var tex: Texture2D = stages[stage % stages.size()]
	var drift := 0.0
	if not snap.is_empty():
		var ends := _ends()
		drift = clampf((ends.x + ends.y) / 2.0 - 640.0, -500, 500) * -0.06
	draw_texture_rect(tex, Rect2(-190 + drift, -120, 1660, 949), false, Color(0.78, 0.8, 0.9))
	# 科技地板：掃描線和透視格線
	draw_rect(Rect2(-260, FLOOR, 1800, 160), Color(0.02, 0.05, 0.1, 0.55))
	draw_line(Vector2(-260, FLOOR), Vector2(1540, FLOOR), Color(CYAN, 0.9), 3)
	for k in 6:
		var y := FLOOR + pow(k / 6.0, 1.6) * 130.0 + fmod(_clock * 6.0, 4.0)
		draw_line(Vector2(-260, y), Vector2(1540, y), Color(CYAN, 0.16), 1.5)
	for k in range(-12, 13):
		draw_line(Vector2(640 + k * 90 + drift, FLOOR), Vector2(640 + k * 190 + drift, 760), Color(CYAN, 0.16), 1.5)

func _draw_under(c: CanvasItem) -> void:
	# 漂浮光點
	for k in 26:
		var x := fmod(k * 197.0 + _clock * (8.0 + k % 5 * 5.0), 1340.0) - 30.0
		var y := 560.0 - fmod(k * 83.0 + _clock * (14.0 + k % 7 * 4.0), 520.0)
		c.draw_circle(Vector2(x, y), 1.5 + k % 3, Color(CYAN, 0.28))
	if snap.is_empty():
		return
	ItemFx.under(c, snap, _clock)
	for i in snap.f.size():
		var f: Dictionary = snap.f[i]
		if f.act == "out":
			continue
		var col := seat_color(i)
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

# ---- 角色：每個動作播自己的圖，格子來自 assets/chars 的圖集 ----

func _phase(f: Dictionary, mv: Dictionary) -> Array:
	var t: float = f.move_t
	if t < mv.startup:
		return [0, t / mv.startup]
	if t < mv.startup + mv.active:
		return [1, (t - mv.startup) / mv.active]
	return [2, (t - mv.startup - mv.active) / maxf(mv.recovery, 1)]

# 這一刻該播哪一格
func _frame(i: int, atlas: RefCounted) -> String:
	var f: Dictionary = snap.f[i]
	if f.move != "":
		var mv: Dictionary = Sim.character(snap.chars[i]).moves[f.move]
		var ph := _phase(f, mv)
		# 招式的圖分三段：起手 <招式>_s、打擊 <招式>_a、收招 <招式>_r
		if ph[0] == 2 and f.move.contains("punch") or ph[0] == 2 and f.move.contains("kick"):
			# 打擊只有三、四格（約 0.05 秒），收招前段多停一下打擊的圖，才看得清楚拳腳
			ph = [1, 0.99] if ph[1] < 0.4 else [2, (ph[1] - 0.4) / 0.6]
		var act: String = f.move + ["_s", "_a", "_r"][ph[0]]
		if atlas.has(act):
			return atlas.at(act, ph[1])
		return "jump_2" if mv.stance == "air" else "idle_0"
	match f.act:
		"walk":
			return atlas.loop("walk", _clock * 13.0 * signf(f.vx * f.face if f.vx != 0 else 1.0))
		"jump":
			if f.vx != 0 and absf(f.vy) < 1100:  # 往前後跳：在最高點附近空翻
				var u: float = (f.vy + 1100.0) / 2200.0
				return atlas.at("flip", u if f.vx * f.face > 0 else 1.0 - u)
			if f.vy < -1500:
				return "jump_0"
			return "jump_1" if f.vy < -500 else ("jump_2" if f.vy < 500 else "fall_0")
		"guard", "block":
			return f.act + "_0"
		"broken":
			return atlas.loop("broken", f.t / 7.0)
		"hurt":
			return "hurt_0" if f.stun > 7 else "hurt_1"
		"knockdown":
			if snap.winner != -2:  # 最後一擊：倒地動作由畫面自己演完
				return "knockdown_0" if _end_t < 0.1 else ("knockdown_1" if _end_t < 0.25 else "lie_0")
			if f.y < 0 or f.t < 5:
				return "knockdown_0"
			if f.t < 11:
				return "knockdown_1"
			return "rise_0" if f.hp > 0 and f.stun < 9 else "lie_0"
		"swap", "enter":  # 從上方落下，落地蹲一下
			var u: float = f.t / (Sim.SWAP_TICKS * 0.6)
			return "fall_0" if u < 1.0 else ("crouch_0" if u < 1.45 else "idle_0")
		"win":
			return "win_%d" % [0, 1, 2, 2, 2, 1][int(_hop(i) * 6.0)]
	if _turn[i] > 0.0:
		return "turn_1" if _turn[i] > TURN_TIME / 2.0 else "turn_0"
	if _land[i] > 0.0:
		return "crouch_0"
	return atlas.loop("idle", _clock * 5.0 + i * 2)

func _hop(i: int) -> float:
	return fposmod(_clock * 1.7 + i * 0.3, 1.0)

# 圖以外的位移：落下、勝利跳、受擊抖動。招式還沒有自己的圖時，才用整張圖傾斜代替。
func _pose(i: int, drawn: bool) -> Dictionary:
	var f: Dictionary = snap.f[i]
	var d: float = f.face
	var o := {"off": Vector2.ZERO, "scale": Vector2.ONE, "rot": 0.0, "pivot": 0.0}
	match f.act:
		"hurt":
			o.off.x = sin(f.t * 2.6) * 7.0 * clampf(1.0 - f.t / 18.0, 0.0, 1.0)
		"knockdown":
			if snap.winner != -2:
				o.off.y = -f.y * clampf(_end_t * 4.0, 0.0, 1.0)
		"swap", "enter":
			var k := clampf(f.t / (Sim.SWAP_TICKS * 0.6), 0.0, 1.0)
			o.off.y = -300.0 * (1.0 - k * k)
		"win":
			o.off.y = -sin(clampf((_hop(i) - 0.16) / 0.68, 0.0, 1.0) * PI) * 46.0
	if SpriteAtlas.of(snap.chars[i]).still:
		match f.act:
			"walk":
				o.off.y = -absf(sin(_clock * 13.0)) * 10.0
			"knockdown":
				var k := clampf((_end_t * 4.0) if snap.winner != -2 else f.t / 12.0, 0.0, 1.0)
				o.rot = -d * 1.45 * k
				o.pivot = 60.0 * k
				o.off.y -= 30.0 * k
			"guard", "block":
				o.scale = Vector2(1.06, 0.93)
			"hurt", "broken":
				o.rot = -d * 0.18
	if f.move == "" or drawn:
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
	if snap.is_empty() or i >= snap.f.size():
		return
	var f: Dictionary = snap.f[i]
	var code: String = snap.chars[i]
	var atlas := SpriteAtlas.of(code)
	if not atlas.loaded():  # 背景讀圖中（開場倒數期間），下一格再畫
		return
	var name := _frame(i, atlas)
	var part: Array = atlas.frames[name]
	var o := _pose(i, f.move != "" and name.begins_with(f.move + "_"))
	var d: float = f.face
	var flip := Vector2(1.0 if f.act == "win" else d, 1.0)
	var pivot: float = o.pivot
	var origin: Vector2 = Vector2(f.x, FLOOR + f.y - pivot) + o.off
	var rect: Rect2 = part[1]
	rect.position.y += pivot
	var tint := Color.WHITE
	if _hurt_flash[i] > 0.0:
		tint = Color(2.2, 0.9, 0.9)
	elif f.meter >= Sim.MAX_METER:
		tint = Color(1.12, 1.12, 1.18)
	if f.get("slow", 0) > 0:
		tint *= Color(0.62, 0.9, 0.55)
	if f.get("frozen", 0) > 0:
		tint *= Color(0.55, 0.7, 1.5)
	if f.act == "enter":  # 自動進場中打不到：閃爍提示
		tint.a = 0.55 + 0.45 * float(int(_clock * 14.0) % 2)
	if f.move != "":
		tint.a *= MoveFx.alpha(code, f.move, _phase(f, Sim.character(code).moves[f.move]))
	if f.move in ["sk1", "ult", "sk2"]:  # 殘影
		for k in [2, 1]:
			c.draw_set_transform(origin + Vector2(-d * 30 * k, 0), o.rot, o.scale * flip)
			c.draw_texture_rect_region(atlas.texture, rect, part[0], Color(COLORS[code], 0.1 * tint.a / k))
	if f.get("safe", 0) > 0 and f.act != "knockdown":  # 起身保護中打不到：閃爍提示
		tint.a *= 0.6 + 0.4 * float(int(_clock * 14.0) % 2)
	if f.act == "out":  # 倒下的人縮小、變暗，站在畫面邊看；鏡頭拉近時也留在畫面裡
		origin = _bench(f)
		o.scale = Vector2.ONE * 0.6 / _zoom
		tint = Color(0.5, 0.55, 0.7, 0.85)
	c.draw_set_transform(origin, o.rot, o.scale * flip)
	c.draw_texture_rect_region(atlas.texture, rect, part[0], tint)
	c.draw_set_transform(Vector2.ZERO)

# 倒下的人站的位置：畫面左右兩邊，操作鍵的上方
func _bench(f: Dictionary) -> Vector2:
	return (Vector2(70.0 if f.x < 640 else 1210.0, 400.0) - position) / _zoom

# 奶蛙的舌頭：從嘴巴伸到判定框前端
func _draw_tongues(c: CanvasItem) -> void:
	if snap.is_empty():
		return
	for i in snap.f.size():
		var f: Dictionary = snap.f[i]
		if snap.chars[i] == "wa" and f.move in ["sk1", "ult"]:
			var atlas := SpriteAtlas.of("wa")
			var mouth: Vector2 = atlas.frames[_frame(i, atlas)][2]
			_draw_tongue(c, f, Vector2(f.x, FLOOR + f.y) + mouth * Vector2(f.face, 1.0))
		elif f.move != "" and MoveFx.has(snap.chars[i]):
			MoveFx.solid(c, _shot_info(i))
		if f.shot_t > 0 and MoveFx.has(f.shot_by):
			var shot: Dictionary = Sim.character(f.shot_by).moves[f.shot]
			MoveFx.projectile(c, f, shot, _shot_place(f), _clock)

func _shot_info(i: int) -> RefCounted:
	var f: Dictionary = snap.f[i]
	var atlas := SpriteAtlas.of(snap.chars[i])
	return MoveFx.shot(self, i, _phase(f, Sim.character(snap.chars[i]).moves[f.move]), atlas.frames[_frame(i, atlas)][2])

# 飛行道具的判定框（畫面座標）；拋物線的落地後換成爆開的範圍
func _shot_place(f: Dictionary) -> Rect2:
	var mv: Dictionary = Sim.character(f.shot_by).moves[f.shot]
	var box := Sim.reach_box(mv.burst if f.shot_phase == 1 and not mv.arc.is_empty() else mv.hitbox, f.shot_buff)
	return Rect2(f.shot_x + (box[0] if f.shot_dir > 0 else -box[0] - box[2]), FLOOR + f.shot_y + box[1], box[2], box[3])

func _draw_tongue(c: CanvasItem, f: Dictionary, mouth: Vector2) -> void:
	var mv: Dictionary = Sim.character("wa").moves[f.move]
	var ph := _phase(f, mv)
	var out: float = minf(1.0, 0.5 + ph[1] * 2.0) if ph[0] == 1 else (1.0 - ph[1] * 3.0 if ph[0] == 2 else 0.0)
	if out <= 0.0:
		return
	var box := Sim.reach_box(mv.hitbox, f.buff)
	var tip := Vector2(f.x + f.face * (box[0] + box[2]), FLOOR + f.y + box[1] + box[3] / 2.0)
	var bend := Vector2(0, -40)
	if f.move == "ult":  # 橫掃：由上往下甩
		tip.y += lerpf(-box[3], box[3], ph[1] if ph[0] == 1 else 1.0) * 0.5
		bend.y = -90.0
	tip = mouth.lerp(tip, out)
	var top := PackedVector2Array()
	var low := PackedVector2Array()
	var mid := PackedVector2Array()
	for k in 17:
		var u := k / 16.0
		var p := mouth.lerp(tip, u) + bend * out * sin(u * PI) * (1.0 - u)
		var half := lerpf(8.0, 5.5, u) + 7.0 * smoothstep(0.82, 0.97, u)
		if k == 16:
			half = 6.0
		mid.append(p)
		top.append(p - Vector2(0, half))
		low.insert(0, p + Vector2(0, half))
	c.draw_colored_polygon(top + low, Color(0.9, 0.42, 0.48))
	c.draw_circle(tip, 9.0, Color(0.9, 0.42, 0.48))
	c.draw_polyline(mid, Color(1.0, 0.68, 0.7, 0.8), 3.0, true)

# ---- 招式光效：位置直接取自判定框，看到的範圍就是打得到的範圍 ----

func _draw_over(c: CanvasItem) -> void:
	if snap.is_empty():
		return
	for i in snap.f.size():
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
		var after: float = f.move_t - mv.startup - mv.active
		if f.buff == "range" and ph[0] > 0 and after < ItemFx.BLADE_FADE and mv.speed == 0 and mv.damage > 0 and not mv.at_foe:
			var swing := _box(f, Sim.reach_box(mv.hitbox, f.buff))
			swing.position.x += d * mv.sweep * minf(f.move_t - mv.startup, mv.active - 1)
			ItemFx.blade(c, swing, f.x, d, 1.0 - maxf(after, 0.0) / ItemFx.BLADE_FADE)
		if MoveFx.has(snap.chars[i]):
			if MoveFx.glow(c, self, _shot_info(i)):
				continue
		elif f.move == "shot":
			continue
		elif mv.low:
			_draw_quake(c, f, mv, ph, col)
		var box := Sim.reach_box(mv.hitbox, f.buff)
		var y: float = foot.y + box[1] + box[3] / 2.0
		var near := Vector2(f.x + d * box[0], y)
		var far := Vector2(f.x + d * (box[0] + box[2]), y)
		if ph[0] == 0:
			if f.move in ["sk1", "sk2", "ult"]:  # 蓄力
				var r: float = (46.0 if f.move == "ult" else 28.0) * (1.2 - ph[1])
				c.draw_arc(foot + Vector2(d * 30, -100), r, 0, TAU, 32, Color(col, ph[1] * 0.6), 3)
				Kit.glow(c, foot + Vector2(d * 30, -100), Vector2.ONE * 34 * ph[1], Color(col, 0.6))
			continue
		var a: float = 1.0 if ph[0] == 1 else maxf(0.0, 1.0 - ph[1] * 2.5)
		if a <= 0.0:
			continue
		var reach: float = minf(1.0, 0.45 + ph[1] * 2.0) if ph[0] == 1 else 1.0
		var tip := near.lerp(far, reach)
		match f.move:
			"ult" when snap.chars[i] == "wa":
				_impact_head(c, tip, d, 26, col, a * 0.7)
			"ult" when mv.low:
				_draw_shockwave(c, _box(f, box), foot.x, minf(1.0, reach + 0.25), col, a)
			"ult":
				_draw_blast(c, _box(f, box), foot + Vector2(0, -100), minf(1.0, reach + 0.25), col, a)
			"sk1":
				var h: float = box[3] / 2.0
				if snap.chars[i] == "wa":  # 舌頭畫在角色上，這裡只留前端的光
					_impact_head(c, tip, d, 15, col, a * 0.7)
					continue
				# 整個人衝出去：線拖在身體後面
				_speed_lines(c, Vector2(f.x - d * 190, y), Vector2(f.x - d * 66, y), h * 0.8, col, 0.8 * a)
			"sk2":
				var base := Vector2(f.x + d * (box[0] + box[2] / 2.0), FLOOR)
				var top := Vector2(base.x, foot.y + box[1])
				var w: float = box[2] * 0.5
				_beam(c, base, top, w * 0.5, w * 0.16, col, 0.3 * a)
				c.draw_set_transform(base, 0, Vector2(1, 0.24))
				c.draw_arc(Vector2.ZERO, w * 0.95, 0, TAU, 40, Color(col, 0.6 * a), 4, true)
				c.draw_set_transform(Vector2.ZERO)
				for k in 3:  # 螺旋上升的光弧
					var u := fmod(_clock * 2.6 + k / 3.0, 1.0)
					c.draw_set_transform(base.lerp(top, u), 0, Vector2(1, 0.3))
					c.draw_arc(Vector2.ZERO, w * (0.85 - 0.4 * u), _clock * 14.0 + k, _clock * 14.0 + k + 2.4, 24, Color(col.lerp(Color.WHITE, 0.5), (1.0 - u) * 0.6 * a), 3, true)
					c.draw_set_transform(Vector2.ZERO)
			_:
				var heavy: bool = f.move in ["punch3", "kick2"]
				var size := 15.0 if heavy else 10.0
				if mv.command.ends_with("K"):  # 腳：腳尖帶一小段弧光
					_slash(c, Vector2(lerpf(f.x, tip.x, 0.66) - d * size * 5.0, y), size * 5.0, d, size, col, a * 0.6, 0.5)
				else:  # 拳：拳頭前面一小點光，不畫在身上
					var fist: Vector2 = FIST.get(snap.chars[i], Vector2(tip.x - f.x, y - foot.y) * Vector2(d, 1))
					_impact_head(c, foot + fist * Vector2(d, 1), d, size, col, a * 0.65)

# 動作後面的速度線：細、短，不蓋住角色
func _speed_lines(c: CanvasItem, from: Vector2, to: Vector2, spread: float, col: Color, a: float) -> void:
	for k in 3:
		var y := (k - 1) * spread
		var back := from.lerp(to, 0.35 + 0.12 * absf(k - 1))
		c.draw_line(back + Vector2(0, y), to + Vector2(0, y * 0.6), Color(col.lerp(Color.WHITE, 0.5), a * (0.8 if k == 1 else 0.45)), 2.0, true)

# 柔邊光束：中間最亮，往兩側淡掉；w0、w1 是兩端的半寬
func _beam(c: CanvasItem, from: Vector2, to: Vector2, w0: float, w1: float, col: Color, a: float) -> void:
	if from.distance_squared_to(to) < 4.0:
		return
	var n := (to - from).normalized().orthogonal()
	var clear := Color(col, 0.0)
	for s in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([from, to, to + n * w1 * s, from + n * w0 * s]),
			PackedColorArray([Color(col, a * 0.7), Color(col, a), clear, clear]))

# 拳的前端：弧形衝擊波
func _impact_head(c: CanvasItem, tip: Vector2, d: float, size: float, col: Color, a: float) -> void:
	Kit.glow(c, tip - Vector2(d * size * 0.4, 0), Vector2(size * 1.7, size * 1.5), Color(col, a))
	Kit.glow(c, tip - Vector2(d * size * 0.3, 0), Vector2(size * 0.8, size * 0.8), Color(1, 1, 1, a))
	_slash(c, tip - Vector2(d * size * 1.1, 0), size * 1.3, d, size * 0.45, col, a, 1.15)

# 月牙刀光：兩端尖、中間厚
func _slash(c: CanvasItem, centre: Vector2, r: float, d: float, thick: float, col: Color, a: float, half := 0.95) -> void:
	var turn := 0.0 if d > 0 else PI
	for layer in [[1.0, col, 0.8], [0.4, Color.WHITE, 1.0]]:
		var prev_out := Vector2.ZERO
		var prev_in := Vector2.ZERO
		for k in 17:
			var u := k / 16.0
			var v := Vector2.from_angle(turn + lerpf(-half, half, u))
			var out := centre + v * r
			var inner := centre + v * (r - maxf(thick * layer[0] * sin(u * PI), 0.4))
			if k > 0:
				var bright := Color(layer[1], a * layer[2])
				var fade := Color(layer[1], 0.0)
				c.draw_primitive(PackedVector2Array([prev_out, out, inner, prev_in]), PackedColorArray([bright, bright, fade, fade]), PackedVector2Array())
			prev_out = out
			prev_in = inner

# 貼地的招：地面震波，寬度就是判定框
func _draw_quake(c: CanvasItem, f: Dictionary, mv: Dictionary, ph: Array, col: Color) -> void:
	if ph[0] != 1 or f.move == "ult":
		return
	var box := Sim.reach_box(mv.hitbox, f.buff)
	var half: float = box[2] / 2.0
	c.draw_set_transform(Vector2(f.x + f.face * (box[0] + half), FLOOR), 0, Vector2(1, 0.2))
	for k in 3:
		var u := fmod(_clock * 3.0 + k / 3.0, 1.0)
		c.draw_arc(Vector2.ZERO, half * u, 0, TAU, 48, Color(col, 1.0 - u), 14, true)
	c.draw_set_transform(Vector2.ZERO)

# 招式的判定框，畫面座標
func _box(f: Dictionary, box: Array) -> Rect2:
	return Rect2(f.x + (box[0] if f.face > 0 else -box[0] - box[2]), FLOOR + f.y + box[1], box[2], box[3])

# 小奶蛙震波：氣浪貼地往左右兩側推，推到底就是判定框的邊，一路噴起的氣柱不高過判定框
func _draw_shockwave(c: CanvasItem, area: Rect2, x: float, reach: float, col: Color, a: float) -> void:
	var white := col.lerp(Color.WHITE, 0.6)
	var floor_y := area.end.y
	c.draw_set_transform(Vector2(x, floor_y), 0, Vector2(1, 0.13))
	for k in 3:
		c.draw_arc(Vector2.ZERO, area.size.x * 0.5 * reach * (1.0 - k * 0.24), 0, TAU, 64, Color(white if k == 0 else col, (0.7 - k * 0.2) * a), 12.0 - k * 3.0, true)
	c.draw_set_transform(Vector2.ZERO)
	for side in [-1.0, 1.0]:
		var edge: float = area.end.x if side > 0 else area.position.x
		var front := lerpf(x, edge, reach)
		# 地面的光帶
		var y := floor_y - 7.0
		_beam(c, Vector2(x, y), Vector2(front, y), 5.0, 13.0, col, 0.7 * a)
		for k in 8:  # 氣柱：越外側越高，浪頭剛到時最亮
			var u := (k + 1) / 8.0 * 0.95
			if u > reach:
				break
			var fresh := clampf(1.0 - (reach - u) * 1.3, 0.35, 1.0)
			var h := area.size.y * (0.4 + 0.55 * u) * (0.82 + 0.18 * sin(_clock * 34.0 + k * 2.1))
			var base := Vector2(lerpf(x, edge, u) - side * 10.0, floor_y)
			var top := base + Vector2(side * 10.0, -h)
			_beam(c, base, top, 20.0, 3.0, col, 0.85 * a * fresh)
			_beam(c, base, base.lerp(top, 0.75), 8.0, 1.0, white, 0.8 * a * fresh)
		Kit.glow(c, Vector2(front - side * 14.0, floor_y - 22), Vector2(34, 44), Color(white, 0.7 * a))
		for k in 6:  # 震起來的碎屑
			var u := 0.25 + 0.7 * MoveFx.noise(k + 11)
			if u < reach:
				var up := area.size.y * (0.35 + 0.55 * MoveFx.noise(k + 3))
				c.draw_circle(Vector2(lerpf(x, edge, u), floor_y - up), 1.8 + 2.0 * MoveFx.noise(k), Color(white, 0.8 * a))

# 奶蛋大爆發：從身體往外炸開，外緣貼著判定框（四角磨圓）
func _draw_blast(c: CanvasItem, area: Rect2, heart: Vector2, reach: float, col: Color, a: float) -> void:
	const FIRE := Color(1.0, 0.45, 0.12)
	var white := col.lerp(Color.WHITE, 0.7)
	var mid := area.get_center()
	var half := area.size * 0.5
	var rim := PackedVector2Array()
	var seen := PackedFloat32Array()  # 判定框的後緣在身體裡面：貼著身體的那段不畫，免得像一層膜罩在角色上
	for k in 73:
		var v := Vector2.from_angle(k * TAU / 72.0)
		var wave := 0.97 + 0.03 * sin(k * TAU / 72.0 * 9.0 + _clock * 20.0)
		rim.append(heart.lerp(mid + half * wave * Vector2(signf(v.x) * pow(absf(v.x), 0.72), signf(v.y) * pow(absf(v.y), 0.72)), reach))
		seen.append(smoothstep(0.95, 1.35, ((rim[k] - heart) / Vector2(92, 104)).length()))
	# 火球：一圈圈由內往外 [離中心的比例, 顏色]，靠身體的地方透明，角色才看得清楚
	var bands := [[0.35, Color(FIRE, 0.0)], [0.7, Color(FIRE, 0.6 * a)], [0.9, Color(col, 0.8 * a)], [0.96, Color(white, 0.8 * a)], [1.0, Color(col, 0.0)]]
	for b in bands.size() - 1:
		var i0: Array = bands[b]
		var i1: Array = bands[b + 1]
		for k in 72:
			var s0 := Color(1, 1, 1, seen[k])
			var s1 := Color(1, 1, 1, seen[k + 1])
			c.draw_polygon(PackedVector2Array([heart.lerp(rim[k], i0[0]), heart.lerp(rim[k + 1], i0[0]), heart.lerp(rim[k + 1], i1[0]), heart.lerp(rim[k], i1[0])]),
				PackedColorArray([i0[1] * s0, i0[1] * s1, i1[1] * s1, i1[1] * s0]))
	for k in 20:  # 放射的光芒：細、長短不一
		var n := int(k * 3.6 + 2.0 * MoveFx.noise(k)) % 72
		var to := rim[n]
		_beam(c, heart.lerp(to, 0.3), heart.lerp(to, 0.7 + 0.24 * MoveFx.noise(k + 7)), 0.5, 4.0 + 5.0 * MoveFx.noise(k + 15), white, 0.55 * a * seen[n])
	for k in 12:  # 外緣翻滾的火團
		var to := rim[(k * 6 + 3) % 72]
		var size := 20.0 + 16.0 * MoveFx.noise(k + 40)
		Kit.glow(c, heart.lerp(to, 0.82), Vector2.ONE * size * (0.6 + 0.4 * reach), Color(FIRE.lerp(col, MoveFx.noise(k + 2)), 0.75 * a * seen[(k * 6 + 3) % 72]))
	if reach < 0.8:  # 炸開的那一瞬間
		Kit.glow(c, heart, half * 1.1, Color(white, 0.8 * (1.0 - reach)))

# 飛行道具：大小和位置就是判定框
func _draw_shot(c: CanvasItem, i: int, col: Color) -> void:
	var f: Dictionary = snap.f[i]
	if f.shot_t <= 0:
		return
	if MoveFx.has(f.shot_by):  # 實體的，畫在 _draw_tongues
		return
	var d: float = f.shot_dir
	var place := _shot_place(f)
	var centre := place.get_center()
	var r := place.size / 2.0
	Kit.glow(c, centre, r * 2.4, Color(col, 0.8))
	for k in 3:  # 拖尾
		c.draw_circle(centre - Vector2(d * r.x * (k + 1) * 0.7, 0), r.y * (0.8 - k * 0.2), Color(col, 0.3 - k * 0.08))
	c.draw_set_transform(centre, 0, Vector2(r.x / r.y, 1.0))
	c.draw_circle(Vector2.ZERO, r.y, Color(col, 0.55))
	c.draw_circle(Vector2.ZERO, r.y * 0.55, Color(1, 1, 1, 0.9))
	c.draw_arc(Vector2.ZERO, r.y, _clock * 12.0, _clock * 12.0 + 4.0, 24, Color(col, 1.0), 4)
	c.draw_set_transform(Vector2.ZERO)

# ---- 自己頭上的標記 ----

func _draw_marker(c: CanvasItem) -> void:
	if snap.is_empty():
		return
	if melee():
		_draw_names(c)
	if not show_marker or snap.f[side].out > 0:
		return
	var f: Dictionary = snap.f[side]
	var tip := Vector2(f.x, FLOOR + f.y - 262 + sin(_clock * 5.0) * 5.0)
	if melee():
		tip = _tag_at[side] + Vector2(0, -34 + sin(_clock * 5.0) * 4.0)
	Kit.glow(c, tip + Vector2(0, -10), Vector2(34, 34), Color(CYAN, 0.7))
	c.draw_colored_polygon(PackedVector2Array([tip + Vector2(-15, -20), tip + Vector2(15, -20), tip]), Color(0, 0.02, 0.06, 0.9))
	c.draw_colored_polygon(PackedVector2Array([tip + Vector2(-10, -17), tip + Vector2(10, -17), tip + Vector2(0, -4)]), CYAN)

# 大亂鬥：每個人頭上標名字，底色是座位的顏色。站得近時錯開高度，才不會疊在一起
var _tag_at := [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]

func _draw_names(c: CanvasItem) -> void:
	var order := range(snap.f.size())
	order.sort_custom(func(a, b): return snap.f[a].x < snap.f[b].x or snap.f[a].x == snap.f[b].x and a < b)
	var placed := []
	for i in order:
		var f: Dictionary = snap.f[i]
		var code: String = snap.chars[i]
		var label: String = str(names[i]) if i < names.size() and str(names[i]) != "" else CHAR_NAMES[code]
		var w := Kit.text_width(label, 19, 900) + 26.0
		var top: float = SpriteAtlas.of(code).frames.idle_0[1].position.y  # 每隻高度不同
		var at := Vector2(f.x, maxf(FLOOR + f.y + top - 36, (150 - position.y) / _zoom))  # 跳起來也不蓋到血條
		if f.act == "out":
			at = _bench(f) + Vector2(0, -150) / _zoom
			at.x = clampf(at.x, (w / 2 + 8 - position.x) / _zoom, (1272 - w / 2 - position.x) / _zoom)
		var r := Rect2(at.x - w / 2, at.y, w, 28)
		while placed.any(func(other): return other.intersects(r)):
			r.position.y -= 32
		placed.append(r)
		_tag_at[i] = Vector2(at.x, r.position.y + 30)
		var col: Color = Kit.SEATS[i]
		var a := 0.55 if f.act == "out" else 1.0
		c.draw_colored_polygon(Kit.slant(r, 7), Color(col.darkened(0.72), 0.86 * a))
		Kit.outline(c, Kit.slant(r, 7), Color(col, a), 2.0)
		Kit.text(c, label, r.position + Vector2(0, 21), 19, Color(col.lerp(Color.WHITE, 0.65), a), w, HORIZONTAL_ALIGNMENT_CENTER, 900)
