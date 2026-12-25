# 選角頁：湊到對手後、開打前。看得到對方正在選誰；兩邊都鎖定或時間到就開打。只負責畫面，規則在伺服器（net.gd）。
extends "res://scripts/ui/screen.gd"

const Sim := preload("res://scripts/sim.gd")
const MODE_NAMES := {"solo": "單挑", "duo": "雙人換角"}
const CARD := Vector2(500, 322)
const HURRY := 5  # 最後幾秒倒數變色

signal picked(code: String)
signal locked

var info := {}       # 伺服器的 select_state
var _deadline := 0
var _total := 20.0
var _front: Control
var _lock: Button

func _init() -> void:
	super("選擇角色", "bg_reactor")

func _ready() -> void:
	super()
	_front = Control.new()
	_front.mouse_filter = MOUSE_FILTER_IGNORE
	_front.draw.connect(_draw_front)
	add_child(_front)
	for k in Sim.CHARS.size():
		var code: String = Sim.CHARS[k]
		var b := Button.new()
		b.focus_mode = FOCUS_NONE
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		b.position = _cell(k) - Vector2(52, 48)
		b.size = Vector2(104, 132)
		b.pressed.connect(func():
			if not _mine_locked():
				picked.emit(code))
		add_child(b)
	_lock = button("鎖定", "solid", Rect2(944, 528, 300, 104), Kit.HOT, "lock", 38)
	_lock.pressed.connect(func():
		_lock.disabled = true  # 回覆到之前不重複送
		locked.emit())

func _cell(k: int) -> Vector2:
	return Vector2(98 + k * 106, 560)

func _mine_locked() -> bool:
	return info.is_empty() or info.locked[info.side]

func update(state: Dictionary) -> void:
	if state.serial != info.get("serial"):
		_total = maxf(state.left_ms / 1000.0, 1.0)
	info = state
	_deadline = Time.get_ticks_msec() + int(info.left_ms)
	_lock.disabled = _mine_locked()
	_lock.label = "已鎖定" if _mine_locked() else "鎖定"

# 自己剛點的先顯示，不等伺服器回覆
func choose(lead: String, second: String) -> void:
	info.chars[info.side] = [lead, second]

func _process(delta: float) -> void:
	super(delta)
	if visible:
		_front.queue_redraw()

func _draw_front() -> void:
	if info.is_empty():
		return
	var c := _front
	var duo: bool = info.mode == "duo"
	var x := 344.0
	x += Kit.chip(c, MODE_NAMES[info.mode], Vector2(x, 42), Kit.CYAN, 20) + 12
	Kit.chip(c, "有道具" if info.items else "無道具", Vector2(x, 42), Kit.GREEN if info.items else Kit.DIM, 20)
	_draw_side(c, Rect2(Vector2(36, 124), CARD), info.side, true)
	_draw_side(c, Rect2(Vector2(744, 124), CARD), 1 - info.side, false)
	# 倒數
	var left := maxf(_deadline - Time.get_ticks_msec(), 0) / 1000.0
	var col := Kit.HOT if left <= HURRY else Kit.CYAN
	var mid := Vector2(640, 262)
	c.draw_arc(mid, 62, 0, TAU, 64, Color(1, 1, 1, 0.12), 9, true)
	c.draw_arc(mid, 62, -PI / 2, -PI / 2 + TAU * clampf(left / _total, 0.0, 1.0), 64, col, 9, true)
	Kit.text(c, str(ceili(left)), mid + Vector2(-60, 20), 56, Color.WHITE, 120, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 6)
	Kit.text(c, "VS", Vector2(560, 392), 44, Color(1, 1, 1, 0.75), 160, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 6)
	# 八隻角色
	var team: Array = info.chars[info.side]
	Kit.panel(c, Rect2(36, 462, 868, 226), Kit.COLORS[team[0]])
	for k in Sim.CHARS.size():
		var code: String = Sim.CHARS[k]
		var at := _cell(k)
		if duo:
			Kit.team_cell(c, code, at, team[0], team[1])
		else:
			var on: bool = code == team[0]
			Kit.avatar(c, code, at, 42 if on else 34, Kit.COLORS[code] if on else Color(0.32, 0.42, 0.58))
			Kit.text(c, Kit.NAMES[code], Vector2(at.x - 50, at.y + 66), 18, Kit.COLORS[code] if on else Kit.DIM, 100, HORIZONTAL_ALIGNMENT_CENTER, 900 if on else 500)
	Kit.text(c, _hint(duo), Vector2(56, 668), 20, Kit.TEXT, 828, HORIZONTAL_ALIGNMENT_CENTER, 700)
	Kit.text(c, "時間到會自動鎖定", Vector2(944, 668), 18, Kit.DIM, 300, HORIZONTAL_ALIGNMENT_CENTER)

func _hint(duo: bool) -> String:
	if _mine_locked():
		return "已鎖定，等對手選好就開打"
	if info.locked[1 - info.side]:
		return "對手已經鎖定，選好就按「鎖定」"
	return "點沒選的換掉接替，點「接替」換成先發" if duo else "點角色更換，選好按「鎖定」"

func _draw_side(c: CanvasItem, r: Rect2, side: int, me: bool) -> void:
	var team: Array = info.chars[side]
	var done: bool = info.locked[side]
	var col: Color = Kit.COLORS[team[0]]
	Kit.panel(c, r, Kit.GOLD if done else col, done)
	# 全身圖靠外側，文字靠內側；雙方面對面
	var out := r.position.x + 130 if me else r.end.x - 130
	Kit.glow(c, Vector2(out, r.position.y + 180), Vector2(170, 190), Color(col, 0.35))
	if info.mode == "duo":
		_body(c, team[1], Vector2(out + (118 if me else -118), r.end.y - 18), 260.0, not me, Color(0.62, 0.68, 0.8))
	_body(c, team[0], Vector2(out, r.end.y - 14), 400.0 if info.mode == "duo" else 500.0, not me)
	var x := r.position.x + 236 if me else r.position.x + 16
	var w := 248.0
	Kit.text(c, info.names[side] + ("（你）" if me else ""), Vector2(x, r.position.y + 52), 26, Kit.TEXT, w, HORIZONTAL_ALIGNMENT_CENTER, 900)
	Kit.text(c, Kit.record_text(info.records[side]), Vector2(x, r.position.y + 82), 18, Kit.DIM, w, HORIZONTAL_ALIGNMENT_CENTER, 700)
	Kit.text(c, Kit.NAMES[team[0]], Vector2(x, r.position.y + 132), 36, col, w, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 6)
	if info.mode == "duo":
		Kit.text(c, "接替 " + Kit.NAMES[team[1]], Vector2(x, r.position.y + 160), 19, Kit.COLORS[team[1]], w, HORIZONTAL_ALIGNMENT_CENTER, 700)
	var label := "已鎖定" if done else "選擇中…"
	var width := Kit.text_width(label, 20, 700) + 24
	var y := r.position.y + (14 if info.mode == "duo" else 176)
	Kit.chip(c, label, Vector2(x + (w - width) / 2, y) if info.mode != "duo" else Vector2(r.position.x + 16 if me else r.end.x - width - 16, y), Kit.GOLD if done else Kit.DIM, 20)

# 站在 foot 的全身圖；size 是整張圖的邊長（角色約占一半高，腳底在 720/768）
func _body(c: CanvasItem, code: String, foot: Vector2, size: float, flip: bool, tint := Color.WHITE) -> void:
	c.draw_set_transform(foot, 0, Vector2(-1 if flip else 1, 1))
	c.draw_texture_rect(Kit.portrait(code), Rect2(-size / 2, -size * 720.0 / 768.0, size, size), false, tint)
	c.draw_set_transform(Vector2.ZERO)
