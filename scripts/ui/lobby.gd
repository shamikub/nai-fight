# 線上大廳：選模式、看誰在線、邀請單挑、快速配對。只負責畫面，規則都在伺服器（net.gd）。
extends "res://scripts/ui/screen.gd"

const Sim := preload("res://scripts/sim.gd")

signal character_picked(code: String)  # 單挑：出戰角色
signal team_picked(code: String)       # 雙人換角：點了哪一隻
signal invite_requested(peer: int, mode: String, items: bool)
signal quick_match(on: bool, mode: String, items: bool)
signal items_picked(on: bool)
signal ring_opened(items: bool)
signal ring_joined(ring: int)
signal room_opened(mode: String, items: bool)
signal room_joined(room: int)

const MODES := [["solo", "單挑", "一對一，三戰兩勝", "swords"], ["duo", "雙人換角", "各帶兩隻，輪流上場", "team"]]

var mode := "solo"
var items := true            # 要不要有道具
var open_modes := ["solo"]  # 還沒做好的模式會鎖住
var _rows := {}             # peer id -> Row
var _list := VBoxContainer.new()
var _quick: Button
var _switch: Array[Button] = []  # 道具：[開, 關]
var _frame: Control
var _players := 0
var _record := []            # 自己的戰績 [勝, 敗, 平]
var _char := "wa"
var _partner := "xiao"
var _waiting := false
var _notice := ""
var _notice_t := 0.0
var ping_ms := -1
var _tab := 0                # 右邊：0 線上玩家、1 擂台、2 房間
var _tabs: Array[Button] = []
var _rings := []             # 伺服器的 me.rings
var _ring_rows := {}         # 擂台編號 -> RingRow
var _ring_list := VBoxContainer.new()
var _rooms := []             # 伺服器的 me.rooms
var _room_rows := {}         # 房間編號 -> RoomRow
var _room_list := VBoxContainer.new()
var _pages: Array[ScrollContainer] = []

class Row extends Control:
	const Kit := preload("res://scripts/ui/kit.gd")
	const FancyButton := preload("res://scripts/ui/fancy_button.gd")
	var who := ""
	var tag := ""
	var busy := false
	var place := ""  # 在擂台或房間裡
	var face := ""
	var record := []
	var button: Button
	func _init() -> void:
		custom_minimum_size = Vector2(0, 88)
		mouse_filter = MOUSE_FILTER_PASS
		button = FancyButton.new("單挑", "solid", Kit.HOT, "swords", 24)
		button.mouse_filter = MOUSE_FILTER_PASS  # 按在按鈕上也能拖動清單
		add_child(button)
		resized.connect(func():
			button.position = Vector2(size.x - 172, 13)
			button.size = Vector2(156, 62))
	func _draw() -> void:
		var col := Kit.GOLD if busy else Kit.GREEN
		var r := Rect2(0, 2, size.x, 84)
		Kit.gradient(self, Kit.cut(r, 16), Color(0.1, 0.18, 0.3, 0.92), Color(0.03, 0.06, 0.12, 0.94))
		Kit.outline(self, Kit.cut(r, 16), Color(col, 0.4), 1.5)
		draw_colored_polygon(PackedVector2Array([Vector2(0, 18), Vector2(6, 12), Vector2(6, 86), Vector2(0, 86)]), col)
		if face != "":
			Kit.avatar(self, face, Vector2(56, 44), 29, Kit.COLORS[face])
		else:  # 伺服器沒給頭貼時用暱稱第一個字
			var shape := Kit.hexagon(Vector2(56, 44), 30, PI / 6)
			Kit.gradient(self, shape, Color(0.2, 0.5, 0.75), Color(0.05, 0.14, 0.28))
			Kit.outline(self, shape, Kit.CYAN, 2.5)
			Kit.text(self, who.left(1), Vector2(26, 55), 30, Color.WHITE, 60, HORIZONTAL_ALIGNMENT_CENTER, 900)
		Kit.text(self, who, Vector2(102, 41), 25, Kit.TEXT, size.x - 300, HORIZONTAL_ALIGNMENT_LEFT, 900)
		draw_circle(Vector2(109, 63), 5, col)
		Kit.text(self, (place if place != "" else "對戰中") if busy else "可以邀請", Vector2(122, 70), 17, col.lerp(Color.WHITE, 0.3), -1, HORIZONTAL_ALIGNMENT_LEFT, 700)
		Kit.text(self, "#" + tag, Vector2(208, 70), 17, Kit.DIM)
		if record.size() == 3:
			Kit.text(self, Kit.record_text(record), Vector2(310, 70), 17, Kit.GOLD, -1, HORIZONTAL_ALIGNMENT_LEFT, 700)

class RingRow extends Control:
	const Kit := preload("res://scripts/ui/kit.gd")
	const FancyButton := preload("res://scripts/ui/fancy_button.gd")
	var ring := {}
	var button: Button
	func _init() -> void:
		custom_minimum_size = Vector2(0, 88)
		mouse_filter = MOUSE_FILTER_PASS
		button = FancyButton.new("加入", "solid", Kit.HOT, "swords", 24)
		button.mouse_filter = MOUSE_FILTER_PASS
		add_child(button)
		resized.connect(func():
			button.position = Vector2(size.x - 172, 13)
			button.size = Vector2(156, 62))
	func _draw() -> void:
		if ring.is_empty():
			return
		var r := Rect2(0, 2, size.x, 84)
		Kit.gradient(self, Kit.cut(r, 16), Color(0.1, 0.18, 0.3, 0.92), Color(0.03, 0.06, 0.12, 0.94))
		Kit.outline(self, Kit.cut(r, 16), Color(Kit.GOLD, 0.4), 1.5)
		Kit.icon(self, "team", Vector2(52, 44), 22, Kit.GOLD)
		Kit.chip(self, "有道具" if ring.items else "無道具", Vector2(size.x - 264, 32), Kit.GREEN if ring.items else Kit.DIM, 17)
		Kit.text(self, "%s 的擂台" % ring.first, Vector2(102, 41), 25, Kit.TEXT, size.x - 380, HORIZONTAL_ALIGNMENT_LEFT, 900)
		var note := "%d 人　%s" % [ring.size, "對戰中" if ring.fighting else "等待中"]
		if ring.streak > 0:
			note += "　擂主 %d 連勝" % ring.streak
		Kit.text(self, note, Vector2(102, 70), 17, Kit.DIM, size.x - 300, HORIZONTAL_ALIGNMENT_LEFT, 700)

class RoomRow extends RingRow:
	func _draw() -> void:
		if ring.is_empty() or size.x < 300.0:  # 還沒排版
			return
		var r := Rect2(0, 2, size.x, 84)
		var col := Kit.HOT if ring.mode == "melee" else Kit.CYAN
		Kit.gradient(self, Kit.cut(r, 16), Color(0.1, 0.18, 0.3, 0.92), Color(0.03, 0.06, 0.12, 0.94))
		Kit.outline(self, Kit.cut(r, 16), Color(col, 0.5), 1.5)
		Kit.icon(self, "team" if ring.mode == "melee" else "swords", Vector2(52, 44), 22, col)
		Kit.chip(self, "有道具" if ring.items else "無道具", Vector2(size.x - 264, 32), Kit.GREEN if ring.items else Kit.DIM, 17)
		Kit.text(self, "%s 的房間" % ring.host, Vector2(102, 41), 25, Kit.TEXT, size.x - 380, HORIZONTAL_ALIGNMENT_LEFT, 900)
		var note := "%s　%d／%d 人%s　%s" % ["三人大亂鬥" if ring.mode == "melee" else "單挑", ring.size, ring.seats,
			"＋電腦" if ring.cpu else "", "對戰中" if ring.fighting else "等待中"]
		Kit.text(self, note, Vector2(102, 70), 17, Kit.DIM, size.x - 380, HORIZONTAL_ALIGNMENT_LEFT, 700)

func _init() -> void:
	super("線上大廳", "bg_hangar")

func _ready() -> void:
	super()
	_frame = Control.new()
	_frame.mouse_filter = MOUSE_FILTER_IGNORE
	_frame.draw.connect(_draw_frame)
	add_child(_frame)
	for k in MODES.size():
		var b := Button.new()
		b.focus_mode = FOCUS_NONE
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		b.position = Vector2(36, 128 + k * 106)
		b.size = Vector2(372, 98)
		b.pressed.connect(_pick_mode.bind(MODES[k][0]))
		add_child(b)
	for k in Sim.CHARS.size():
		var code: String = Sim.CHARS[k]
		var b := Button.new()
		b.focus_mode = FOCUS_NONE
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		b.position = Vector2(50 + (k % 4) * 87, 446 + (k / 4) * 72)
		b.size = Vector2(84, 72)
		b.pressed.connect(func():
			if mode == "duo":
				team_picked.emit(code)
			else:
				character_picked.emit(code))
		add_child(b)
	_quick = button("快速配對", "solid", Rect2(36, 604, 372, 82), Kit.HOT, "ult", 32)
	_quick.pressed.connect(func(): quick_match.emit(not _waiting, mode, items))
	for k in 2:
		var b := button(["開", "關"][k], "tab", Rect2(172 + k * 118, 341, 112, 48), Kit.GOLD, "", 23)
		b.pressed.connect(_pick_items.bind(k == 0))
		_switch.append(b)
	set_items(items)
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(464, 208)
	scroll.size = Vector2(756, 456)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 10)
	scroll.add_child(_list)
	var rings := ScrollContainer.new()
	rings.position = scroll.position
	rings.size = scroll.size
	rings.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(rings)
	_ring_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_ring_list.add_theme_constant_override("separation", 10)
	rings.add_child(_ring_list)
	var open := FancyButton.new("開擂台", "solid", Kit.GOLD.darkened(0.35), "swords", 28)
	open.custom_minimum_size = Vector2(0, 76)
	open.mouse_filter = MOUSE_FILTER_PASS
	open.pressed.connect(func(): ring_opened.emit(items))
	_ring_list.add_child(open)
	var rooms := ScrollContainer.new()
	rooms.position = scroll.position
	rooms.size = scroll.size
	rooms.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(rooms)
	_room_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_room_list.add_theme_constant_override("separation", 10)
	rooms.add_child(_room_list)
	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation", 12)
	_room_list.add_child(pair)
	for kind in [["melee", "開大亂鬥房", Kit.HOT, "team"], ["solo", "開單挑房", Kit.CYAN.darkened(0.35), "swords"]]:
		var b := FancyButton.new(kind[1], "solid", kind[2], kind[3], 26)
		b.custom_minimum_size = Vector2(0, 76)
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.mouse_filter = MOUSE_FILTER_PASS
		b.pressed.connect(func(): room_opened.emit(kind[0], items))
		pair.add_child(b)
	_pages = [scroll, rings, rooms]
	for k in 3:
		var tab := button("", "tab", Rect2(456 + k * 126, 148, 120, 50), Kit.CYAN, "", 21)
		tab.pressed.connect(show_tab.bind(k))
		_tabs.append(tab)
	show_tab(_tab)
	_label_tabs()

func show_tab(which: int) -> void:
	_tab = which
	for k in _tabs.size():
		_tabs[k].on = k == which
		_pages[k].visible = k == which

func _label_tabs() -> void:
	if _tabs.size() == 3:
		_tabs[2].label = "房間 %d" % _rooms.size()
		_tabs[0].label = "玩家 %d" % _players
		_tabs[1].label = "擂台 %d" % _rings.size()

func set_items(on: bool) -> void:
	items = on
	for k in _switch.size():
		_switch[k].on = (k == 0) == on

func _pick_items(on: bool) -> void:
	if on == items:
		return
	if _waiting:  # 改了就取消排隊，免得配到另一種
		quick_match.emit(false, mode, items)
	set_items(on)
	items_picked.emit(on)

func _pick_mode(which: String) -> void:
	if which in open_modes:
		if _waiting and which != mode:  # 換模式就取消排隊，免得配到另一種
			quick_match.emit(false, mode, items)
		mode = which
		_label_rows()
	else:
		show_notice("這個模式還沒開放")

func reset() -> void:
	update([], {"id": 0, "char": _char, "partner": _partner, "waiting": false, "invite": {}})
	show_tab(0)
	_notice = ""

func show_notice(text: String) -> void:
	_notice = text
	_notice_t = 4.0

# 名單原地更新，不整個重建：別人上下線時，手指正按著的按鈕不會消失
func update(players: Array, me: Dictionary) -> void:
	_waiting = me.waiting
	_char = me.char if me.char in Kit.NAMES else _char
	_partner = me.partner if me.get("partner", "") in Kit.NAMES else _partner
	var seen := {}
	for p in players:
		var id: int = p[0]
		if id == me.id:
			_record = p[5] if p.size() > 5 else []
			continue
		seen[id] = true
		if not _rows.has(id):
			var fresh := Row.new()
			fresh.button.pressed.connect(func(): invite_requested.emit(id, mode, items))
			_list.add_child(fresh)
			_rows[id] = fresh
		var row: Row = _rows[id]
		row.who = str(p[1])
		row.tag = str(p[2])  # 暱稱可以重複，短碼用來分辨
		row.place = "擂台中" if p.size() > 6 and p[6] else ("房間中" if p.size() > 7 and p[7] else "")
		row.busy = p[3] or row.place != ""
		row.record = p[5] if p.size() > 5 else []
		row.face = p[4] if p.size() > 4 and p[4] in Kit.NAMES else ""
		row.button.disabled = row.busy or not me.invite.is_empty()
		row.queue_redraw()
	for id in _rows.keys():
		if not seen.has(id):
			_rows[id].queue_free()
			_rows.erase(id)
	_players = seen.size()
	_label_rows()
	_update_rings(me.get("rings", []))
	_update_rooms(me.get("rooms", []))
	_quick.label = "取消配對" if _waiting else "快速配對"
	_quick.accent = Kit.GOLD.darkened(0.35) if _waiting else Kit.HOT

# 和玩家名單一樣原地更新
func _update_rings(rings: Array) -> void:
	_rings = rings
	var seen := {}
	for ring in rings:
		var id: int = ring.id
		seen[id] = true
		if not _ring_rows.has(id):
			var fresh := RingRow.new()
			fresh.button.pressed.connect(func(): ring_joined.emit(id))
			_ring_list.add_child(fresh)
			_ring_rows[id] = fresh
		var row: RingRow = _ring_rows[id]
		row.ring = ring
		row.button.disabled = ring.full
		row.button.label = "滿了" if ring.full else "加入"
		row.queue_redraw()
	for id in _ring_rows.keys():
		if not seen.has(id):
			_ring_rows[id].queue_free()
			_ring_rows.erase(id)
	_label_tabs()

func _update_rooms(rooms: Array) -> void:
	_rooms = rooms
	var seen := {}
	for room in rooms:
		var id: int = room.id
		seen[id] = true
		if not _room_rows.has(id):
			var fresh := RoomRow.new()
			fresh.button.pressed.connect(func(): room_joined.emit(id))
			_room_list.add_child(fresh)
			_room_rows[id] = fresh
		var row: RoomRow = _room_rows[id]
		row.ring = room
		row.button.disabled = room.full or room.fighting
		row.button.label = "對戰中" if room.fighting else ("滿了" if room.full else "加入")
		row.queue_redraw()
	for id in _room_rows.keys():
		if not seen.has(id):
			_room_rows[id].queue_free()
			_room_rows.erase(id)
	_label_tabs()

func _label_rows() -> void:
	for row in _rows.values():
		row.button.label = (row.place if row.place != "" else "對戰中") if row.busy else ("換角戰" if mode == "duo" else "單挑")

func _process(delta: float) -> void:
	super(delta)
	_notice_t = maxf(_notice_t - delta, 0.0)
	if visible:
		_frame.queue_redraw()

func _draw_frame() -> void:
	var c := _frame
	for k in MODES.size():
		var m: Array = MODES[k]
		var on: bool = m[0] == mode
		var locked: bool = not m[0] in open_modes
		var col := Color(0.42, 0.5, 0.62) if locked else (Kit.HOT if on else Kit.CYAN)
		var r := Rect2(36, 128 + k * 106, 372, 98)
		if on:
			Kit.glow(c, r.get_center(), r.size * Vector2(0.68, 0.95), Color(col, 0.24))
		Kit.panel(c, r, col, on)
		c.draw_colored_polygon(Kit.hexagon(r.position + Vector2(64, 49), 38), Color(col, 0.26))
		Kit.outline(c, Kit.hexagon(r.position + Vector2(64, 49), 38), col, 2.5)
		Kit.icon(c, m[3], r.position + Vector2(64, 49), 21, Color.WHITE if not locked else Kit.DIM)
		Kit.text(c, m[1], r.position + Vector2(122, 44), 30, Kit.TEXT if not locked else Kit.DIM, -1, HORIZONTAL_ALIGNMENT_LEFT, 900, true)
		Kit.text(c, "尚未開放" if locked else m[2], r.position + Vector2(122, 76), 18, Kit.DIM)
		if locked:
			Kit.icon(c, "lock", r.position + Vector2(334, 46), 17, Kit.DIM)
	Kit.text(c, "對戰道具", Vector2(48, 373), 23, Kit.TEXT, 120, HORIZONTAL_ALIGNMENT_LEFT, 900)
	Kit.panel(c, Rect2(36, 398, 372, 198), Kit.COLORS[_char])
	var duo := mode == "duo"
	Kit.heading(c, "出戰兩隻" if duo else "出戰角色", Vector2(56, 431), Kit.COLORS[_char], 22)
	if duo:
		Kit.text(c, "點「接替」可換成先發", Vector2(198, 429), 15, Kit.DIM, 192, HORIZONTAL_ALIGNMENT_RIGHT)
	for k in Sim.CHARS.size():
		var code: String = Sim.CHARS[k]
		if duo:
			Kit.team_cell(c, code, Vector2(92 + (k % 4) * 87, 474 + (k / 4) * 72), _char, _partner, true)
			continue
		var on := code == _char
		var at := Vector2(92 + (k % 4) * 87, 474 + (k / 4) * 72)
		Kit.avatar(c, code, at, 28 if on else 24, Kit.COLORS[code] if on else Color(0.32, 0.42, 0.58))
		Kit.text(c, Kit.NAMES[code], Vector2(at.x - 43, at.y + 46), 15, Kit.COLORS[code] if on else Kit.DIM, 86, HORIZONTAL_ALIGNMENT_CENTER, 900 if on else 500)
	Kit.panel(c, Rect2(440, 136, 804, 548), Kit.CYAN)
	if ping_ms >= 0:
		var pc := Kit.GREEN if ping_ms < 80 else (Kit.GOLD if ping_ms < 160 else Kit.HOT)
		Kit.text(c, "延遲 %d ms" % ping_ms, Vector2(1100, 182), 18, pc, 124, HORIZONTAL_ALIGNMENT_RIGHT, 700)
	if _record.size() == 3:
		Kit.text(c, "我的戰績　" + Kit.record_text(_record), Vector2(838, 182), 19, Kit.GOLD, 262, HORIZONTAL_ALIGNMENT_CENTER, 700)
	if _tab == 1:
		if _rings.is_empty():
			Kit.text(c, "目前沒有擂台", Vector2(464, 440), 24, Kit.TEXT, 756, HORIZONTAL_ALIGNMENT_CENTER, 700)
			Kit.text(c, "開一個，贏的留在場上，其他人排隊邊看邊等。", Vector2(464, 476), 18, Kit.DIM, 756, HORIZONTAL_ALIGNMENT_CENTER)
	elif _tab == 2:
		if _rooms.is_empty():
			Kit.text(c, "目前沒有房間", Vector2(464, 440), 24, Kit.TEXT, 756, HORIZONTAL_ALIGNMENT_CENTER, 700)
			Kit.text(c, "開一間等人進來，三人大亂鬥缺一個人時可以補電腦。", Vector2(464, 476), 18, Kit.DIM, 756, HORIZONTAL_ALIGNMENT_CENTER)
	elif _players == 0:
		var mid := Vector2(842, 392)
		for k in 3:  # 雷達波紋
			var p := fmod(_t * 0.4 + k / 3.0, 1.0)
			c.draw_arc(mid, 26 + p * 110, 0, TAU, 48, Color(Kit.CYAN, (1.0 - p) * 0.7), 2.5, true)
		Kit.icon(c, "team", mid, 26, Kit.CYAN)
		Kit.text(c, "目前沒有其他玩家在線上", Vector2(464, 566), 24, Kit.TEXT, 756, HORIZONTAL_ALIGNMENT_CENTER, 700)
		Kit.text(c, "可以先按「快速配對」排隊，有人上線就開打。", Vector2(464, 598), 18, Kit.DIM, 756, HORIZONTAL_ALIGNMENT_CENTER)
	var line := _notice if _notice_t > 0.0 else ("正在找對手（%s・%s）…" % ["雙人換角" if mode == "duo" else "單挑", "有道具" if items else "無道具"] if _waiting else "")
	if line != "":
		var w := Kit.text_width(line, 21, 700) + 56
		var r := Rect2(1244 - w, 36, w, 42)
		Kit.gradient(c, Kit.slant(r, 12), Color(Kit.GOLD.darkened(0.5), 0.96), Color(0.12, 0.07, 0.02, 0.96))
		Kit.outline(c, Kit.slant(r, 12), Kit.GOLD, 2.0)
		Kit.text(c, line, Vector2(r.position.x, 64), 21, Color(1, 0.96, 0.85), w, HORIZONTAL_ALIGNMENT_CENTER, 700)
