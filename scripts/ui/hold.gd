# 對戰暫停的畫面：等對手連回來、自己重新連線、恢復前的倒數。蓋在對戰畫面上，不吃觸控。
extends Control

const Kit := preload("res://scripts/ui/kit.gd")

var names: Array = ["", ""]
var chars: Array = ["", ""]  # 場上角色（頭像用）
var _live: RefCounted
var _span := 1.0    # 目前這段倒數的總長（毫秒），畫圓環用
var _until := 0
var _t := 0.0
var _age := 0.0     # 這一段出現多久，進場動畫用
var _kind := ""     # "" | "wait" | "lost" | "count"

func _init() -> void:
	size = Vector2(Kit.W, Kit.H)
	mouse_filter = MOUSE_FILTER_IGNORE
	visible = false
	z_index = 5  # 場上的箭頭和特效是 2，要蓋過它們

# live 是 client_match.gd；null 或沒停住就收起來
func show_state(live: RefCounted) -> void:
	_live = live
	var kind := ""
	if live != null:
		kind = "lost" if live.lost_at != 0 else ("wait" if live.away != 0 else ("count" if live.go_at != 0 else ""))
	var until := 0
	if kind != "":
		until = live.go_at if kind == "count" else live.hold_until
	if kind != _kind or absi(until - _until) > 250:
		if kind != _kind:
			_age = 0.0
		_span = maxf(until - Time.get_ticks_msec(), 1.0)
		if kind == "lost":
			_span = 10000.0
	_kind = kind
	_until = until
	visible = kind != ""

func kind() -> String:
	return _kind

func reset() -> void:
	show_state(null)

func _process(delta: float) -> void:
	if visible:
		_t += delta
		_age += delta
		queue_redraw()

func _draw() -> void:
	if _kind == "" or _live == null:
		return
	var wide := get_viewport_rect().size.x
	var pop := 1.0 - pow(1.0 - minf(_age * 4.0, 1.0), 3.0)
	var left := maxf(_until - Time.get_ticks_msec(), 0) / 1000.0
	draw_rect(Rect2(Kit.W / 2 - wide / 2, 0, wide, Kit.H), Color(0.0, 0.01, 0.04, (0.5 if _kind == "count" else 0.72) * pop))
	if _kind == "count":
		_draw_count(left, pop)
		return
	var me: int = _live.side
	var mine_only: bool = _kind == "wait" and _live.away == 1 << me
	var col := Kit.CYAN if _kind == "lost" or mine_only else Kit.HOT
	Kit.glow(self, Vector2(640, 340), Vector2(620, 340), Color(col, 0.28 * pop))
	Kit.panel(self, Rect2(340, 126 + (1.0 - pop) * 30.0, 600, 468), col, true)
	var many: bool = chars.size() > 2
	var gone := range(chars.size()).filter(func(i): return _live.away & 1 << i)
	var title := "對手斷線了" if not many else "有人斷線了"
	var note := "座位保留中，回來就接著打"
	if _kind == "lost":
		title = "連線中斷"
		note = "正在重新連線，網路恢復就接著打"
	elif mine_only:
		title = "連線不穩"
		note = "正在和伺服器重新同步"
	elif gone.size() > 1:
		title = "%d 個人斷線了" % gone.size() if many else "雙方斷線"
	Kit.text(self, title, Vector2(340, 196), 44, Color.WHITE, 600, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 10)
	Kit.text(self, note, Vector2(340, 234), 20, Kit.DIM, 600, HORIZONTAL_ALIGNMENT_CENTER, 700)
	# 中間：倒數圓環，外圈有一段轉動的弧表示還在等
	var at := Vector2(640, 358)
	Kit.glow(self, at, Vector2(150, 150), Color(col, 0.22 + 0.08 * sin(_t * 4.0)))
	draw_arc(at, 78, 0, TAU, 72, Color(1, 1, 1, 0.12), 10, true)
	draw_arc(at, 78, -PI / 2, -PI / 2 + TAU * clampf(left * 1000.0 / _span, 0.0, 1.0), 72, col, 10, true)
	draw_arc(at, 94, _t * 2.6, _t * 2.6 + 1.1, 24, Color(col, 0.8), 4, true)
	draw_arc(at, 94, _t * 2.6 + PI, _t * 2.6 + PI + 1.1, 24, Color(col, 0.8), 4, true)
	Kit.text(self, str(ceili(left)) if left > 0.0 else "…", at + Vector2(-80, 24), 68, Color.WHITE, 160, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 8)
	# 下方：誰斷線
	var others := gone.filter(func(i): return i != me)
	var who: int = me if _kind == "lost" or mine_only or others.is_empty() else others[0]
	var label := "你" if who == me else _name(who)
	var w := Kit.text_width(label, 26, 900)
	var x := 640.0 - (w + 76.0) / 2.0
	if str(chars[who]) in Kit.NAMES:
		Kit.avatar(self, chars[who], Vector2(x + 30, 508), 30, Kit.COLORS[chars[who]])
	Kit.text(self, label, Vector2(x + 76, 517), 26, Kit.TEXT, -1, HORIZONTAL_ALIGNMENT_LEFT, 900)
	if _kind == "wait":
		var rest: int = _live.chances[who]
		var tag := "本場還能斷線 %d 次" % rest if rest > 0 else ("再斷線一次就淘汰" if many else "再斷線一次就判輸")
		var tw := Kit.text_width(tag, 17, 700) + 24
		Kit.chip(self, tag, Vector2(640 - tw / 2, 546), Kit.GOLD if rest > 0 else Kit.PINK, 17)

func _draw_count(left: float, pop: float) -> void:
	var at := Vector2(640, 360)
	var n := ceili(left)
	var beat := 1.0 - fposmod(left, 1.0)  # 每一秒從大縮回原本大小
	var size_now := int(150.0 * (1.0 + 0.35 * pow(1.0 - minf(beat * 4.0, 1.0), 2.0)))
	Kit.glow(self, at, Vector2(360, 300), Color(Kit.GOLD, 0.35 * pop))
	draw_arc(at, 118, 0, TAU, 96, Color(1, 1, 1, 0.14), 12, true)
	draw_arc(at, 118, -PI / 2, -PI / 2 + TAU * clampf(left * 1000.0 / _span, 0.0, 1.0), 96, Kit.GOLD, 12, true)
	Kit.text(self, str(maxi(n, 1)), at + Vector2(-150, size_now * 0.36), size_now, Color.WHITE, 300, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 14)
	Kit.text(self, "連回來了！", Vector2(340, 172), 46, Color.WHITE, 600, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 10)
	Kit.text(self, "準備繼續", Vector2(340, 566), 30, Kit.GOLD, 600, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 8)

func _name(i: int) -> String:
	if i < names.size() and str(names[i]) != "":
		return str(names[i])
	return Kit.NAMES.get(chars[i], "對手")
