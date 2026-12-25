# 對戰 HUD：頭像、血條、怒氣、格擋耐久、倒數、勝場、連段、橫幅。只讀 snapshot，不改對戰狀態。
extends Control

const Kit := preload("res://scripts/ui/kit.gd")
const FxArt := preload("res://scripts/fx_art.gd")
const Sim := preload("res://scripts/sim.gd")
const ItemArt := preload("res://scripts/ui/item_art.gd")
const MetalText := preload("res://scripts/ui/metal_text.gd")
const BAR_W := 452.0

var snap := {}
var side := 0
var names := ["", ""]  # 照座位
var ping_ms := -1
var endless := false   # 練習模式沒有時間限制
var _ghost := [1.0, 1.0, 1.0]     # 血條後面慢慢縮的紅色段
var _shown := [1.0, 1.0, 1.0]
var _hit := [0.0, 0.0, 0.0]
var _combo := [0, 0, 0]
var _combo_t := [0.0, 0.0, 0.0]
var _combo_damage := [0, 0, 0]
var _t := 0.0
var _banner_t := 0.0
var _banner_max := 1.0
var _ult := {}               # 必殺演出：{"code", "name", "side", "t"}
var _banner: Control

func _init() -> void:
	size = Vector2(Kit.W, Kit.H)
	mouse_filter = MOUSE_FILTER_IGNORE

func _ready() -> void:
	_banner = MetalText.new("", 128, "gold", 8.0)
	_banner.position = Vector2(90, 220)
	_banner.size = Vector2(1100, 190)
	_banner.pivot_offset = _banner.size / 2.0
	_banner.visible = false
	add_child(_banner)

func reset() -> void:
	snap = {}
	_ghost = [1.0, 1.0, 1.0]
	_shown = [1.0, 1.0, 1.0]
	_combo_t = [0.0, 0.0, 0.0]
	_combo_damage = [0, 0, 0]
	_banner_t = 0.0
	_ult = {}
	names = ["", ""]
	if _banner:
		_banner.visible = false
	queue_redraw()

func banner(text: String, seconds: float, palette := "gold") -> void:
	_banner.text = text
	_banner.set_palette(palette)
	_banner_t = seconds
	_banner_max = seconds

func show_state(new_snap: Dictionary) -> void:
	var prev := snap
	snap = new_snap
	if prev.is_empty() or prev.round != snap.round:
		if snap.freeze > 0:
			banner("ROUND %d" % snap.round, 1.1, "ice")
		_combo_damage = [0, 0, 0]
		return
	for i in snap.f.size():
		var f: Dictionary = snap.f[i]
		var p: Dictionary = prev.f[i]
		var by: int = 1 - i if not _melee() else maxi(f.by, 0)  # 打中 i 的人
		if f.slot != p.slot:  # 換人上場：血條直接換成新角色的
			_shown[i] = float(f.hp) / Sim.MAX_HP
			_ghost[i] = _shown[i]
			_combo_damage[by] = 0
			continue
		if f.down > 0 and p.down == 0:
			banner("K.O.", 0.8, "pink")
		if f.hp < p.hp:
			_hit[i] = 1.0
			if f.combo <= 1:
				_combo_damage[by] = 0
			_combo_damage[by] += p.hp - f.hp
			if f.combo >= 2:
				_combo[by] = f.combo
				_combo_t[by] = 1.5
		if f.out > 0 and p.out == 0:
			banner("你倒下了" if i == side else "%s 倒下" % _name(i), 1.2, "pink")
		if f.act == "broken" and p.act != "broken":
			banner("破防！", 0.9, "ice")
		if f.move == "ult" and (p.move != "ult" or f.move_t < p.move_t):
			var mv: Dictionary = Sim.character(snap.chars[i]).moves.ult
			_ult = {"code": snap.chars[i], "name": mv.get("name", "必殺"), "side": i, "t": 0.0}
	if snap.freeze > 0 and snap.freeze <= 28 and prev.freeze > 28:
		banner("READY", 0.5, "ice")
	if snap.freeze == 0 and prev.freeze > 0:
		banner("FIGHT!", 0.8)
	if snap.pause > 0 and prev.pause == 0 or snap.winner != -2 and prev.winner == -2:
		var out: bool = snap.f.filter(func(f): return f.hp + f.bench_hp > 0).size() <= 1
		banner("K.O." if out else "TIME UP", 2.2, "pink")

func _process(delta: float) -> void:
	if not is_visible_in_tree() or snap.is_empty():
		return
	_t += delta
	for i in snap.f.size():
		var part: float = float(snap.f[i].hp) / Sim.MAX_HP
		_shown[i] = move_toward(_shown[i], part, delta * 2.4)
		_ghost[i] = maxf(part, _ghost[i] - delta * 0.3) if _ghost[i] > part else part
		_hit[i] = maxf(_hit[i] - delta * 5.0, 0.0)
		_combo_t[i] = maxf(_combo_t[i] - delta, 0.0)
	if not _ult.is_empty():
		_ult.t += delta
		if _ult.t > 0.9:
			_ult = {}
	_banner_t = maxf(_banner_t - delta, 0.0)
	_banner.visible = _banner_t > 0.0
	if _banner.visible:
		var age := _banner_max - _banner_t
		_banner.scale = Vector2.ONE * (1.0 + 1.6 * pow(maxf(0.0, 1.0 - age * 7.0), 2.0))
		_banner.modulate.a = minf(1.0, _banner_t * 5.0)
	queue_redraw()

func _draw() -> void:
	if snap.is_empty():
		return
	var wide := maxf(get_viewport_rect().size.x, Kit.W)
	Kit.gradient(self, PackedVector2Array([Vector2(640 - wide / 2, 0), Vector2(640 + wide / 2, 0), Vector2(640 + wide / 2, 170), Vector2(640 - wide / 2, 170)]),
		Color(0.0, 0.01, 0.04, 0.72), Color(0, 0.01, 0.04, 0.0))
	_draw_ult(wide)
	if _melee():  # 自己的大條在左邊，另外兩人的小條疊在右邊
		var me := maxi(side, 0)
		_draw_side(me)
		for k in 2:
			_draw_small((me + 1 + k) % 3, 18.0 + k * 70.0)
	else:
		for i in 2:
			_draw_side(i)
	_draw_clock()
	if _melee() and side >= 0 and snap.f[side].out > 0 and snap.pause == 0 and snap.winner == -2:
		Kit.text(self, "觀看中，下一回合再上場", Vector2(340, 138), 24, Kit.TEXT, 600, HORIZONTAL_ALIGNMENT_CENTER, 900, false, 8)

func _melee() -> bool:
	return snap.get("f", []).size() > 2

# 畫在左邊的是誰：單挑是 0 號，大亂鬥是自己
func _on_left(i: int) -> bool:
	return i == (maxi(side, 0) if _melee() else 0)

func _name(i: int) -> String:
	return str(names[i]) if i < names.size() and str(names[i]) != "" else Kit.NAMES[snap.chars[i]]

# 大亂鬥另外兩人：頭像、名字、血條、怒氣、勝場、道具，排成一列
func _draw_small(i: int, y: float) -> void:
	var f: Dictionary = snap.f[i]
	var code: String = snap.chars[i]
	var col: Color = Kit.SEATS[i]
	var down: bool = f.hp <= 0
	draw_set_transform(Vector2(sin(_t * 90.0), cos(_t * 70.0)) * 4.0 * _hit[i])
	var r := Rect2(796, y + 22, 372, 18)
	draw_colored_polygon(_skew(r.grow(5), 9), Color(0, 0.01, 0.04, 0.85))
	_fill(r, _ghost[i], Color(1.0, 0.16, 0.14), Color(0.65, 0.02, 0.08), 9, false)
	var part := float(f.hp) / Sim.MAX_HP
	var danger := part <= 0.25 and not down
	_fill(r, _shown[i], Color(1.0, 0.5, 0.35) if danger else col.lightened(0.45), Color(0.9, 0.08, 0.1) if danger else col.darkened(0.1), 9, false)
	Kit.outline(self, _skew(r.grow(4), 9), Color(col, 0.9), 2.0)
	var label := _name(i) + ("　已離開" if f.gone else ("　倒下" if down else ""))
	Kit.text(self, label, Vector2(760, y + 14), 19, col.lerp(Color.WHITE, 0.6), 404, HORIZONTAL_ALIGNMENT_RIGHT, 900, false, 6)
	Kit.avatar(self, code, Vector2(1212, y + 28), 27, Color(0.4, 0.45, 0.55) if down else col, true)
	if down:
		draw_colored_polygon(Kit.hexagon(Vector2(1212, y + 28), 27, PI / 6), Color(0, 0, 0.02, 0.6))
	var cells := int(Sim.MAX_METER / Sim.METER_STOCK)
	for k in cells:
		var box := Rect2(1118 - k * 54, y + 47, 48, 7)
		draw_colored_polygon(Kit.slant(box.grow(1.5), 4), Color(0, 0.01, 0.04, 0.85))
		Kit.bar(self, box, clampf(float(f.meter - k * Sim.METER_STOCK) / Sim.METER_STOCK, 0.0, 1.0), Kit.PINK, true, 4)
	for k in int(snap.need):
		_pip(Vector2(812 + k * 24, y + 10), 9, k < f.wins)
	if f.buff != "":
		ItemArt.capsule(self, f.buff, Vector2(980, y + 51), 9)
		Kit.text(self, "%d" % ceili(float(f.buff_t) / Sim.TICKS), Vector2(994, y + 57), 15, Color.WHITE, -1, HORIZONTAL_ALIGNMENT_LEFT, 900, false, 4)
	draw_set_transform(Vector2.ZERO)

func _pip(at: Vector2, r: float, won: bool) -> void:
	draw_colored_polygon(Kit.hexagon(at, r), Color(0, 0.01, 0.04, 0.85))
	if won:
		Kit.glow(self, at, Vector2.ONE * r * 2.0, Color(Kit.GOLD, 0.7))
		Kit.gradient(self, Kit.hexagon(at, r - 3), Color(1, 0.96, 0.7), Color(1.0, 0.55, 0.1))
	Kit.outline(self, Kit.hexagon(at, r), Kit.GOLD if won else Color(0.55, 0.65, 0.8, 0.6), 2.0)

func _draw_side(i: int) -> void:
	var f: Dictionary = snap.f[i]
	var code: String = snap.chars[i]
	var col: Color = Kit.SEATS[i] if _melee() else Kit.COLORS[code]
	var left := _on_left(i)
	var part: float = float(f.hp) / Sim.MAX_HP
	var danger: bool = part <= 0.25 and f.hp > 0
	var shake: Vector2 = Vector2(sin(_t * 90.0), cos(_t * 70.0)) * 5.0 * _hit[i]
	draw_set_transform(shake)
	# 血條：從中間往外扣
	var r := Rect2(118 if left else 1162 - BAR_W, 28, BAR_W, 32)
	var lean := -13.0 if left else 13.0
	draw_colored_polygon(_skew(r.grow_individual(7, 7, 7, 9), lean), Color(0, 0, 0.02, 0.6))
	Kit.gradient(self, _skew(r.grow(5), lean), Color(0.75, 0.84, 0.95), Color(0.2, 0.28, 0.4))
	Kit.gradient(self, _skew(r.grow(2), lean), Color(0.02, 0.03, 0.07), Color(0.08, 0.1, 0.17))
	_fill(r, _ghost[i], Color(1.0, 0.16, 0.14), Color(0.65, 0.02, 0.08), lean, left)
	var top := Color(1.0, 0.95, 0.5)
	var bottom := Color(1.0, 0.55, 0.05)
	if danger:
		var k := 0.5 + 0.5 * sin(_t * 12.0)
		top = Color(1.0, 0.5, 0.35).lerp(Color(1, 0.9, 0.8), k * 0.6)
		bottom = Color(0.9, 0.08, 0.1)
	elif part > 0.55:
		top = Color(0.75, 1.0, 0.72)
		bottom = Color(0.05, 0.75, 0.42)
	_fill(r, _shown[i], top, bottom, lean, left)
	_fill(Rect2(r.position + Vector2(0, 3), Vector2(r.size.x, 9)), _shown[i], Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.12), lean * 0.28, left)
	for k in range(1, 10):  # 刻度
		var x := r.position.x + r.size.x * k / 10.0
		draw_line(Vector2(x + lean * 0.5, r.position.y), Vector2(x - lean * 0.5, r.end.y), Color(0, 0, 0.03, 0.4), 1.5)
	if _hit[i] > 0.0:
		_fill(r, _shown[i], Color(1, 1, 1, _hit[i] * 0.8), Color(1, 1, 1, _hit[i] * 0.8), lean, left)
	# 血條前緣的亮點
	var edge: float = r.position.x + r.size.x * _shown[i] if left else r.end.x - r.size.x * _shown[i]
	if part > 0.0:
		Kit.glow(self, Vector2(edge, r.get_center().y), Vector2(16, 30), Color(bottom.lightened(0.4), 0.9))
	# 格擋耐久：血條下緣細線，用掉才顯示
	if f.has("guard"):
		var g := float(f.guard) / Sim.GUARD_MAX
		if g < 0.995:
			var gr := Rect2(r.position.x + (0 if left else 14), 69, r.size.x - 14, 5)
			var gc := Kit.CYAN if g > 0.35 else Kit.HOT.lerp(Color.WHITE, 0.5 + 0.5 * sin(_t * 16.0))
			draw_rect(gr, Color(0, 0, 0.03, 0.7))
			var gw := gr.size.x * g
			draw_rect(Rect2(gr.position.x if left else gr.end.x - gw, gr.position.y, gw, 5), gc)
	# 名字
	var who := _name(i)
	var at := Vector2(126 if left else 754, 100)
	Kit.text(self, who, at, 23, Color.WHITE, 400, HORIZONTAL_ALIGNMENT_LEFT if left else HORIZONTAL_ALIGNMENT_RIGHT, 900, false, 7)
	if i == side:
		var w := Kit.text_width(who, 23, 900)
		_you(Vector2(at.x + w + 12 if left else at.x + 400 - w - 54, 81))
	# 勝場
	for k in int(snap.need):
		var pip := Vector2(556 - k * 32 if left else 724 + k * 32, 92)
		_pip(pip, 13, k < f.wins)
	# 頭像
	Kit.avatar(self, code, Vector2(64 if left else 1216, 66), 52, Kit.HOT if danger else col, not left)
	draw_set_transform(Vector2.ZERO)
	_draw_meter(i, f, left)
	if f.buff != "":
		_draw_item(f, left)
	if not snap.teams.is_empty():
		_draw_bench(i, f, left)
	# 連段
	if _combo_t[i] > 0.0:
		var age: float = 1.5 - _combo_t[i]
		var pop := 1.0 + 0.7 * pow(maxf(0.0, 1.0 - age * 8.0), 2.0)
		var a := minf(1.0, _combo_t[i] * 3.0)
		var cx := 60.0 if left else 1220.0
		draw_set_transform(Vector2(cx, 236), -0.06 if left else 0.06, Vector2.ONE * pop)
		var align := HORIZONTAL_ALIGNMENT_LEFT if left else HORIZONTAL_ALIGNMENT_RIGHT
		var ox := 0.0 if left else -320.0
		Kit.glow(self, Vector2(90 if left else -90, -10), Vector2(170, 70), Color(Kit.HOT, 0.35 * a))
		var digits := str(_combo[i])
		var dw := Kit.text_width(digits, 84, 900, true)
		Kit.text(self, digits, Vector2(ox if left else -dw - 100, 18), 84, Color(Kit.GOLD, a), -1, HORIZONTAL_ALIGNMENT_LEFT, 900, true, 14)
		Kit.text(self, "連擊", Vector2(dw + 12 if left else -92, 14), 40, Color(1, 1, 1, a), -1, HORIZONTAL_ALIGNMENT_LEFT, 900, true, 10)
		Kit.text(self, "傷害 %d" % _combo_damage[i], Vector2(ox, 50), 23, Color(1.0, 0.85, 0.7, a), 320, align, 700, false, 7)
		draw_set_transform(Vector2.ZERO)

# 雙人換角：場下隊友的頭像、剩下的血和換人冷卻
func _draw_bench(i: int, f: Dictionary, left: bool) -> void:
	var code: String = snap.teams[i][1 - f.slot]
	var gone: bool = f.bench_hp <= 0
	var col: Color = Color(0.4, 0.45, 0.55) if gone else Kit.COLORS[code]
	var at := Vector2(62 if left else 1218, 164)
	Kit.avatar(self, code, at, 27, col, not left)
	if gone:
		draw_colored_polygon(Kit.hexagon(at, 27, PI / 6), Color(0, 0, 0.02, 0.62))
		for s in [-1.0, 1.0]:
			draw_line(at + Vector2(-13, -13 * s), at + Vector2(13, 13 * s), Kit.HOT, 4.0, true)
	elif f.swap_cd > 0:
		draw_arc(at, 37, -PI / 2, -PI / 2 + TAU * (1.0 - float(f.swap_cd) / Sim.SWAP_CD), 40, Color.WHITE, 3.0, true)
	var r := Rect2(108 if left else 1022, 166, 150, 10)
	draw_colored_polygon(Kit.slant(r.grow(3), 6), Color(0, 0.01, 0.04, 0.85))
	Kit.bar(self, r, float(f.bench_hp) / Sim.MAX_HP, Color(0.1, 0.85, 0.5), not left, 6)
	var label: String = Kit.NAMES[code] + ("　倒下" if gone else "")
	Kit.text(self, label, Vector2(r.position.x, 158), 16, col.lerp(Color.WHITE, 0.55), r.size.x,
		HORIZONTAL_ALIGNMENT_LEFT if left else HORIZONTAL_ALIGNMENT_RIGHT, 700, false, 5)

# 帶著的道具：圖示、剩下幾秒，外圈是剩餘時間
func _draw_item(f: Dictionary, left: bool) -> void:
	var at := Vector2(500 if left else 780, 128)
	var col: Color = ItemArt.COLORS[f.buff]
	var part: float = float(f.buff_t) / Sim.ITEM_TICKS[f.buff]
	Kit.glow(self, at, Vector2(44, 44), Color(col, 0.5 + (0.3 * sin(_t * 16.0) if f.buff_t < 90 else 0.0)))
	draw_circle(at, 20, Color(0, 0.01, 0.04, 0.85))
	ItemArt.capsule(self, f.buff, at, 16)
	draw_arc(at, 20, -PI / 2, -PI / 2 + TAU * part, 40, col, 3.5, true)
	Kit.text(self, "%.1f" % (float(f.buff_t) / Sim.TICKS), at + Vector2(26 if left else -76, 7), 19, Color.WHITE, 50,
		HORIZONTAL_ALIGNMENT_LEFT if left else HORIZONTAL_ALIGNMENT_RIGHT, 900, false, 5)

func _you(at: Vector2) -> void:
	var r := Rect2(at, Vector2(42, 22))
	draw_colored_polygon(Kit.slant(r, 6), Kit.CYAN)
	Kit.text(self, "你", at + Vector2(0, 17), 16, Kit.INK, 42, HORIZONTAL_ALIGNMENT_CENTER, 900)

# 怒氣：三格能量電池
func _draw_meter(i: int, f: Dictionary, left: bool) -> void:
	var cells := int(Sim.MAX_METER / Sim.METER_STOCK)
	var full: bool = f.meter >= Sim.MAX_METER
	for k in cells:
		var part := clampf(float(f.meter - k * Sim.METER_STOCK) / Sim.METER_STOCK, 0.0, 1.0)
		var r := Rect2(126 + k * 92 if left else 1070 - k * 92, 112, 84, 15)
		draw_colored_polygon(Kit.slant(r.grow(3), 9), Color(0, 0.01, 0.04, 0.85))
		if part > 0.0:
			var col := Kit.PINK if part >= 1.0 else Color(0.5, 0.35, 0.85)
			if part >= 1.0:
				Kit.glow(self, r.get_center(), Vector2(66, 26), Color(Kit.PINK, 0.35 + (0.25 * sin(_t * 8.0 + k) if full else 0.0)))
			Kit.bar(self, r, part, col, not left, 8)
		Kit.outline(self, Kit.slant(r.grow(2), 9), Color(1.0, 0.7, 0.85, 0.9) if part >= 1.0 else Color(0.5, 0.6, 0.78, 0.55), 1.5)
	Kit.icon(self, "ult", Vector2(104 if left else 1176, 120), 11, Kit.PINK if f.meter >= Sim.METER_STOCK else Color(0.5, 0.6, 0.78))
	if full:
		Kit.text(self, "MAX", Vector2(408 if left else 812, 127), 20, Kit.PINK.lerp(Color.WHITE, 0.5 + 0.5 * sin(_t * 9.0)), 60, HORIZONTAL_ALIGNMENT_LEFT if left else HORIZONTAL_ALIGNMENT_RIGHT, 900, true, 6)

func _draw_clock() -> void:
	var at := Vector2(640, 54)
	var left_s := ceili(float(snap.time) / Sim.TICKS)
	var hurry := left_s <= 10
	var col := Kit.HOT if hurry else Kit.CYAN
	Kit.glow(self, at, Vector2(90, 80), Color(col, 0.28))
	Kit.gradient(self, Kit.hexagon(at, 58), Color(0.75, 0.84, 0.95), Color(0.2, 0.28, 0.4))
	Kit.gradient(self, Kit.hexagon(at, 53), Color(0.07, 0.13, 0.24), Color(0.01, 0.02, 0.06))
	var full: int = Sim.ROUND_TICKS if snap.teams.is_empty() else Sim.DUO_TICKS
	draw_arc(at, 41, -PI / 2, -PI / 2 + TAU * float(snap.time) / full, 48, col, 4.0, true)
	var pop := 1.0 + (0.16 * (1.0 - fmod(float(snap.time) / Sim.TICKS, 1.0)) if hurry else 0.0)
	Kit.text(self, "∞" if endless else str(left_s), at + Vector2(-60, 17), int(44 * pop), Color(1, 0.75, 0.6) if hurry else Color.WHITE, 120, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 8)
	if ping_ms >= 0:
		var pc := Kit.GREEN if ping_ms < 80 else (Kit.GOLD if ping_ms < 160 else Kit.HOT)
		Kit.text(self, "%d ms" % ping_ms, Vector2(580, 132), 15, pc, 120, HORIZONTAL_ALIGNMENT_CENTER, 700, false, 5)

# 必殺：斜向橫幅、角色特寫、招式名
const CUTIN_W := 720.0  # 必殺插圖在橫幅裡的寬度，原圖是 32:9

func _draw_ult(wide: float) -> void:
	if _ult.is_empty():
		return
	var k: float = _ult.t / 0.9
	var open := minf(1.0, k * 7.0) * minf(1.0, (1.0 - k) * 6.0)
	var col: Color = Kit.COLORS[_ult.code]
	var d := 1.0 if _on_left(_ult.side) else -1.0
	var x0 := 640 - wide / 2
	var x1 := 640 + wide / 2
	var mid := 218.0
	var h := 96.0 * open
	draw_colored_polygon(PackedVector2Array([Vector2(x0, mid - h + 18 * d), Vector2(x1, mid - h - 18 * d), Vector2(x1, mid + h - 18 * d), Vector2(x0, mid + h + 18 * d)]), Color(0.01, 0.01, 0.05, 0.86))
	for s in [-1.0, 1.0]:
		draw_line(Vector2(x0, mid + s * h + 18 * d), Vector2(x1, mid + s * h - 18 * d), col, 5)
	for j in 16:  # 速度線
		var y := mid - h + fmod(j * 37.0, maxf(h * 2.0, 1.0))
		var x := fmod(j * 211.0 + _t * 2600.0, wide + 400.0) - 200.0
		x = x0 + x if d > 0 else x1 - x
		draw_line(Vector2(x, y), Vector2(x - 190 * d, y + 5), Color(col, 0.5 * open), 2)
	if open <= 0.1:
		return
	var slide := pow(1.0 - minf(1.0, k * 5.0), 2.0) * 420.0
	# 插圖貼著出招方的畫面邊、照原比例鋪進橫幅（跟著斜邊），靠中間那一側淡出；出招方在右就左右翻
	var tex := FxArt.cutin(_ult.code)
	var outer := (x0 if d > 0 else x1) - slide * d
	var cuts := [0.0, 0.82, 1.0]
	for j in 2:
		var pts := PackedVector2Array()
		var uvs := PackedVector2Array()
		var cols := PackedColorArray()
		for c in [[cuts[j], -1.0], [cuts[j + 1], -1.0], [cuts[j + 1], 1.0], [cuts[j], 1.0]]:
			var u: float = c[0]
			var x := outer + u * CUTIN_W * d
			pts.append(Vector2(x, mid + c[1] * h + 18.0 * d * (1.0 - 2.0 * (x - x0) / wide)))
			uvs.append(Vector2(u, 0.5 + c[1] * minf(0.5, h / (CUTIN_W * 0.28125))))
			cols.append(Color(1, 1, 1, 0.0 if u >= 1.0 else open))
		draw_polygon(pts, cols, uvs, tex)
	Kit.text(self, _ult.name, Vector2((720 if d > 0 else 0) + slide * 0.7 * d, mid + 23), 64, Color(col.lerp(Color.WHITE, 0.7), open), 560,
		HORIZONTAL_ALIGNMENT_LEFT if d > 0 else HORIZONTAL_ALIGNMENT_RIGHT, 900, true, 16)

func _skew(r: Rect2, lean: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(r.position.x + lean / 2, r.position.y), Vector2(r.end.x + lean / 2, r.position.y),
		Vector2(r.end.x - lean / 2, r.end.y), Vector2(r.position.x - lean / 2, r.end.y)])

func _fill(r: Rect2, part: float, top: Color, bottom: Color, lean: float, left: bool) -> void:
	if part <= 0.002:
		return
	var w := r.size.x * minf(part, 1.0)
	# 靠頭像那側固定，扣血從中間那側開始
	Kit.gradient(self, _skew(Rect2(r.position.x if left else r.end.x - w, r.position.y, w, r.size.y), lean), top, bottom)
