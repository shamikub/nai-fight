# 房間頁：座位、準備狀態、道具開關、補電腦、選角色。只負責畫面，規則在伺服器（rooms.gd）。
# 返回鍵和「離開房間」一樣：人在房間裡就一直停在這一頁。
extends "res://scripts/ui/screen.gd"

const Sim := preload("res://scripts/sim.gd")

signal character_picked(code: String)
signal ready_picked(on: bool)
signal items_picked(on: bool)
signal cpu_picked(level: String, code: String)  # level 空字串 = 不要電腦；code 空字串 = 隨機
signal start_pressed

const CARD_Y := 128.0
const CARD_H := 316.0

var room := {}         # 伺服器的 me.room
var _notice := ""
var _notice_t := 0.0
var _front: Control
var _go: Button
var _switch: Array[Button] = []  # 道具：[開, 關]
var _levels: Array[Button] = []  # 電腦：[簡單, 困難]
var _add: Button                 # 補電腦
var _remove: Button
var _who: Array[Button] = []     # 選角色給：[我, 電腦]
var _cells: Array[Button] = []   # 八隻角色，最後一格是隨機
var _for_cpu := false

func _init() -> void:
	super("對戰房間", "bg_reactor")

func _ready() -> void:
	super()
	_front = Control.new()
	_front.mouse_filter = MOUSE_FILTER_IGNORE
	_front.draw.connect(_draw_front)
	add_child(_front)
	for k in 9:
		var b := Button.new()
		b.focus_mode = FOCUS_NONE
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		b.position = _cell(k) - Vector2(42, 34)
		b.size = Vector2(84, 88)
		b.pressed.connect(_pick.bind(Sim.CHARS[k] if k < 8 else ""))
		add_child(b)
		_cells.append(b)
	for k in 2:
		var b := button(["我", "電腦"][k], "tab", Rect2(616 + k * 96, 464, 90, 42), Kit.CYAN, "", 20)
		b.pressed.connect(func():
			_for_cpu = k == 1
			_refresh())
		_who.append(b)
	for k in 2:
		var b := button(["開", "關"][k], "tab", Rect2(1006 + k * 118, 464, 112, 48), Kit.GOLD, "", 23)
		b.pressed.connect(func(): items_picked.emit(k == 0))
		_switch.append(b)
	for k in 2:
		var b := button(["簡單", "困難"][k], "tab", Rect2(0, 0, 100, 46), Kit.HOT, "", 21)
		b.pressed.connect(func(): cpu_picked.emit(["easy", "hard"][k], room.cpu.get("char", "")))
		_levels.append(b)
	_remove = button("移除", "ghost", Rect2(0, 0, 100, 46), Kit.CYAN, "", 21)
	_remove.pressed.connect(func(): cpu_picked.emit("", ""))
	_add = button("補電腦", "solid", Rect2(0, 0, 220, 62), Kit.GOLD.darkened(0.35), "team", 26)
	_add.pressed.connect(func(): cpu_picked.emit("easy", ""))
	_go = button("", "solid", Rect2(876, 528, 368, 90), Kit.HOT, "swords", 34)
	_go.pressed.connect(func():
		if _host():
			start_pressed.emit()
		else:
			ready_picked.emit(not _me().get("ready", false)))
	var out := button("離開房間", "ghost", Rect2(876, 630, 368, 58), Kit.CYAN, "", 24)
	out.pressed.connect(func(): back.emit())

func _cell(k: int) -> Vector2:
	return Vector2(92 + k * 90, 566)

func update(info: Dictionary) -> void:
	room = info
	if info.get("cpu", {}).is_empty():
		_for_cpu = false
	_refresh()

func show_notice(text: String) -> void:
	_notice = text
	_notice_t = 4.0

func _me() -> Dictionary:
	for m in room.get("members", []):
		if m.me:
			return m
	return {}

func _host() -> bool:
	return _me().get("host", false)

func _pick(code: String) -> void:
	if room.is_empty() or room.fighting:
		return
	if _for_cpu:
		cpu_picked.emit(room.cpu.level, code)
	elif code != "":
		character_picked.emit(code)

func _card(k: int) -> Rect2:
	var n: int = room.seats
	var w := (1208.0 - (n - 1) * 20.0) / n
	return Rect2(36 + k * (w + 20), CARD_Y, w, CARD_H)

func _refresh() -> void:
	if _go == null or room.is_empty():
		return
	var host := _host()
	var has_cpu: bool = not room.cpu.is_empty()
	var idle: bool = not room.fighting
	for k in 2:
		_switch[k].on = (k == 0) == room.items
		_switch[k].disabled = not host or not idle
		_who[k].visible = host and has_cpu
		_who[k].on = (k == 1) == _for_cpu
		_levels[k].visible = has_cpu and host and idle
		_levels[k].on = room.cpu.get("level", "") == ["easy", "hard"][k]
	_cells[8].visible = _for_cpu
	var seat := _card(room.members.size()) if room.members.size() < room.seats else Rect2()
	_remove.visible = has_cpu and host and idle
	_add.visible = not has_cpu and host and idle and room.mode == "melee" and room.members.size() == 2
	_add.position = seat.position + Vector2((seat.size.x - 220) / 2, 226)
	for k in 2:
		_levels[k].position = seat.position + Vector2(seat.size.x / 2 - 160 + k * 108, 254)
	_remove.position = seat.position + Vector2(seat.size.x / 2 + 60, 254)
	var ready: bool = _me().get("ready", false)
	_go.disabled = room.fighting or host and room.problem != ""
	_go.accent = Kit.HOT if host or not ready else Kit.GOLD.darkened(0.35)
	_go.label = "對戰中" if room.fighting else ("開始" if host else ("取消準備" if ready else "準備"))

func _process(delta: float) -> void:
	super(delta)
	_notice_t = maxf(_notice_t - delta, 0.0)
	if visible:
		_front.queue_redraw()

func _draw_front() -> void:
	if room.is_empty():
		return
	var c := _front
	var melee: bool = room.mode == "melee"
	var x := 344.0
	x += Kit.chip(c, "三人大亂鬥" if melee else "單挑", Vector2(x, 42), Kit.HOT if melee else Kit.CYAN, 20) + 12
	Kit.chip(c, "有道具" if room.items else "無道具", Vector2(x, 42), Kit.GREEN if room.items else Kit.DIM, 20)
	for k in int(room.seats):
		var r := _card(k)
		if k < room.members.size():
			_draw_member(c, r, room.members[k])
		elif k == room.members.size() and not room.cpu.is_empty():
			_draw_cpu(c, r)
		else:
			Kit.panel(c, r, Kit.DIM)
			var mid := Vector2(r.get_center().x, r.position.y + 116)
			for j in 3:
				var p := fmod(_t * 0.4 + j / 3.0, 1.0)
				c.draw_arc(mid, 20 + p * 60, 0, TAU, 48, Color(Kit.CYAN, (1.0 - p) * 0.6), 2.5, true)
			Kit.icon(c, "team", mid, 22, Kit.DIM)
			Kit.text(c, "等人加入…", Vector2(r.position.x, r.position.y + 208), 24, Kit.DIM, r.size.x, HORIZONTAL_ALIGNMENT_CENTER, 700)
	# 選角色
	var mine := _me()
	var chosen: String = room.cpu.get("char", "") if _for_cpu else mine.get("char", "")
	Kit.panel(c, Rect2(36, 456, 820, 232), Kit.COLORS.get(chosen, Kit.CYAN))
	Kit.heading(c, "電腦的角色" if _for_cpu else "出戰角色", Vector2(58, 494), Kit.COLORS.get(chosen, Kit.CYAN), 23)
	if not _for_cpu and not mine.get("host", false):
		Kit.text(c, "換角色要重新準備", Vector2(222, 493), 17, Kit.DIM)
	for k in 9 if _for_cpu else 8:
		var code: String = Sim.CHARS[k] if k < 8 else ""
		var on := code == chosen
		var at := _cell(k)
		if code == "":
			Kit.gradient(c, Kit.hexagon(at, 32, PI / 6), Color(0.2, 0.3, 0.45), Color(0.05, 0.1, 0.2))
			Kit.outline(c, Kit.hexagon(at, 32, PI / 6), Kit.GOLD if on else Kit.DIM, 3.0)
			Kit.text(c, "？", at + Vector2(-32, 12), 34, Color.WHITE, 64, HORIZONTAL_ALIGNMENT_CENTER, 900)
		else:
			Kit.avatar(c, code, at, 36 if on else 30, Kit.COLORS[code] if on else Color(0.32, 0.42, 0.58))
		Kit.text(c, Kit.NAMES.get(code, "隨機"), Vector2(at.x - 45, at.y + 64), 17, Kit.COLORS.get(code, Kit.GOLD) if on else Kit.DIM, 90, HORIZONTAL_ALIGNMENT_CENTER, 900 if on else 500)
	var line: String = _notice if _notice_t > 0.0 else _hint()
	Kit.text(c, line, Vector2(56, 672), 19, Kit.GOLD if _notice_t > 0.0 else Kit.TEXT, 780, HORIZONTAL_ALIGNMENT_LEFT, 700)
	Kit.text(c, "對戰道具", Vector2(884, 497), 23, Kit.TEXT, 120, HORIZONTAL_ALIGNMENT_LEFT, 900)

func _hint() -> String:
	if room.fighting:
		return "這一場還在打，打完再一起開下一場"
	if _host():
		return "大家都準備好了，按「開始」" if room.problem == "" else room.problem
	return "等房主開始" if _me().get("ready", false) else "選好角色就按「準備」"

func _draw_member(c: CanvasItem, r: Rect2, m: Dictionary) -> void:
	var col := Kit.GOLD if m.me else Kit.CYAN
	Kit.panel(c, r, col, m.me)
	var mid := Vector2(r.get_center().x, r.position.y + 108)
	if m.char in Kit.NAMES:
		Kit.avatar(c, m.char, mid, 66, Kit.COLORS[m.char])
		Kit.text(c, Kit.NAMES[m.char], Vector2(r.position.x, mid.y + 94), 20, Kit.COLORS[m.char], r.size.x, HORIZONTAL_ALIGNMENT_CENTER, 700)
	Kit.text(c, m.name + ("（你）" if m.me else ""), Vector2(r.position.x + 10, mid.y + 126), 27, Kit.TEXT, r.size.x - 20, HORIZONTAL_ALIGNMENT_CENTER, 900)
	Kit.text(c, ("大亂鬥 " if room.mode == "melee" else "") + Kit.record_text(m.records), Vector2(r.position.x, mid.y + 150), 17, Kit.DIM, r.size.x, HORIZONTAL_ALIGNMENT_CENTER, 700)
	if m.host:
		Kit.draw_tag(c, "房主", r.position + Vector2(18, 16), Kit.GOLD, 17)
	var label := "房主" if m.host else ("準備好了" if m.ready else "還沒準備")
	if not m.host:
		var tint := Kit.GREEN if m.ready else Kit.DIM
		var w := Kit.text_width(label, 19, 700) + 24
		Kit.chip(c, label, Vector2(r.get_center().x - w / 2, r.end.y - 46), tint, 19)

func _draw_cpu(c: CanvasItem, r: Rect2) -> void:
	Kit.panel(c, r, Kit.HOT)
	var mid := Vector2(r.get_center().x, r.position.y + 100)
	var code: String = room.cpu.char
	if code in Kit.NAMES:
		Kit.avatar(c, code, mid, 60, Kit.COLORS[code])
	else:
		Kit.gradient(c, Kit.hexagon(mid, 60, PI / 6), Color(0.2, 0.3, 0.45), Color(0.05, 0.1, 0.2))
		Kit.outline(c, Kit.hexagon(mid, 60, PI / 6), Kit.HOT, 3.0)
		Kit.text(c, "？", mid + Vector2(-60, 22), 62, Color.WHITE, 120, HORIZONTAL_ALIGNMENT_CENTER, 900)
	Kit.draw_tag(c, "電腦", r.position + Vector2(18, 16), Kit.HOT, 17)
	Kit.text(c, "電腦・" + Kit.NAMES.get(code, "隨機角色"), Vector2(r.position.x, mid.y + 104), 25, Kit.TEXT, r.size.x, HORIZONTAL_ALIGNMENT_CENTER, 900)
	Kit.text(c, "真人進來會讓位，這場不計戰績", Vector2(r.position.x, mid.y + 134), 17, Kit.DIM, r.size.x, HORIZONTAL_ALIGNMENT_CENTER, 700)
	if not _host() or room.fighting:
		var label := "困難" if room.cpu.level == "hard" else "簡單"
		var w := Kit.text_width(label, 19, 700) + 24
		Kit.chip(c, label, Vector2(r.get_center().x - w / 2, r.end.y - 42), Kit.HOT, 19)
