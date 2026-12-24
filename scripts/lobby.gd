# 線上大廳：玩家名單、邀請單挑、快速配對。只負責畫面，規則都在伺服器（net.gd）。
extends Control

const Sim := preload("res://scripts/sim.gd")
const Arena := preload("res://scripts/arena.gd")

signal character_picked(code: String)
signal invite_requested(peer: int)
signal invite_answered(serial: int, yes: bool)
signal invite_cancelled(serial: int)
signal quick_match(on: bool)
signal left

var _rows := {}           # peer id -> {"box", "name", "state", "button"}
var _list := VBoxContainer.new()
var _empty := Label.new()
var _chars := {}          # 角色代號 -> Button
var _quick: Button
var _notice: Label
var _overlay := ColorRect.new()
var _prompt := Label.new()
var _yes: Button
var _no: Button
var _invite := {}
var _deadline := 0
var _waiting := false

func _ready() -> void:
	size = Vector2(1280, 720)
	var backdrop := TextureRect.new()
	backdrop.texture = load("res://assets/stages/bg_hangar.jpg")
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backdrop.size = size
	backdrop.modulate = Color(0.3, 0.35, 0.5)
	add_child(backdrop)
	var title := _label("線上大廳", 48, Vector2(60, 24), 500)
	title.add_theme_color_override("font_color", Color(0.55, 0.95, 1.0))

	var scroll := ScrollContainer.new()
	scroll.position = Vector2(60, 128)  # 上面留給 ping
	scroll.size = Vector2(760, 512)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 10)
	scroll.add_child(_list)
	_empty.text = "目前沒有其他玩家在線上"
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_list.add_child(_empty)

	_label("出戰角色", 28, Vector2(860, 110), 360)
	for k in Sim.CHARS.size():
		var code: String = Sim.CHARS[k]
		var b := _button(Arena.CHAR_NAMES[code], Vector2(860 + (k % 2) * 185, 155 + (k / 2) * 90), Vector2(175, 80))
		b.toggle_mode = true
		b.pressed.connect(func(): character_picked.emit(code))
		_chars[code] = b
	_quick = _button("快速配對", Vector2(860, 380), Vector2(360, 90))
	_quick.pressed.connect(func(): quick_match.emit(not _waiting))
	_button("離開大廳", Vector2(860, 560), Vector2(360, 80)).pressed.connect(func(): left.emit())
	_notice = _label("", 28, Vector2(60, 660), 1160)
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_overlay.color = Color(0.01, 0.04, 0.09, 0.93)
	_overlay.size = size
	_overlay.visible = false
	add_child(_overlay)
	_prompt.position = Vector2(140, 190)
	_prompt.size = Vector2(1000, 200)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.add_theme_font_size_override("font_size", 40)
	_overlay.add_child(_prompt)
	_yes = _button("接受", Vector2(330, 450), Vector2(280, 110), _overlay)
	_no = _button("拒絕", Vector2(670, 450), Vector2(280, 110), _overlay)
	_yes.pressed.connect(func(): invite_answered.emit(_invite.serial, true))
	_no.pressed.connect(func():
		if _invite.incoming:
			invite_answered.emit(_invite.serial, false)
		else:
			invite_cancelled.emit(_invite.serial))

func _label(text: String, font_size: int, at: Vector2, width: float) -> Label:
	var l := Label.new()
	l.text = text
	l.position = at
	l.size = Vector2(width, 0)
	l.add_theme_font_size_override("font_size", font_size)
	add_child(l)
	return l

func _button(text: String, at: Vector2, box: Vector2, parent: Node = self) -> Button:
	var b := Button.new()
	b.text = text
	b.position = at
	b.size = box
	parent.add_child(b)
	return b

# 重新連線前清掉上一次的畫面
func reset() -> void:
	update([], {"id": 0, "char": "", "waiting": false, "invite": {}})
	_notice.text = ""

func show_notice(text: String) -> void:
	_notice.text = text

# 名單原地更新，不整個重建：別人上下線時，手指正按著的按鈕不會消失
func update(players: Array, me: Dictionary) -> void:
	_waiting = me.waiting
	_invite = me.invite
	var seen := {}
	for p in players:
		var id: int = p[0]
		if id == me.id:
			continue
		seen[id] = true
		if not _rows.has(id):
			_rows[id] = _row(id)
		var row: Dictionary = _rows[id]
		row.name.text = "%s  #%s" % [p[1], p[2]]  # 暱稱可以重複，短碼用來分辨
		row.state.text = "對戰中" if p[3] else "閒置"
		row.state.modulate = Color(1.0, 0.65, 0.3) if p[3] else Color(0.4, 1.0, 0.6)
		row.button.disabled = p[3] or not _invite.is_empty()
	for id in _rows.keys():
		if not seen.has(id):
			_rows[id].box.queue_free()
			_rows.erase(id)
	_empty.visible = seen.is_empty()
	for code in _chars:
		var on: bool = code == me.char
		var b: Button = _chars[code]
		b.set_pressed_no_signal(on)
		b.text = ("▶ " if on else "") + Arena.CHAR_NAMES[code]
		for state in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(state, Arena.COLORS[code] if on else Color(0.8, 0.85, 0.9))
	_quick.text = "配對中…（按此取消）" if _waiting else "快速配對"
	_overlay.visible = not _invite.is_empty()
	if not _invite.is_empty():
		_notice.text = ""
		_deadline = Time.get_ticks_msec() + int(_invite.left_ms)
		_yes.visible = _invite.incoming
		_no.text = "拒絕" if _invite.incoming else "取消邀請"
		_no.position.x = 670.0 if _invite.incoming else 500.0
		_refresh_prompt()

func _row(id: int) -> Dictionary:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 20)
	var name_label := Label.new()
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	var state := Label.new()
	var button := Button.new()
	button.text = "邀請"
	button.custom_minimum_size = Vector2(150, 76)
	button.mouse_filter = Control.MOUSE_FILTER_PASS  # 按在按鈕上也能拖動捲軸
	button.pressed.connect(func(): invite_requested.emit(id))
	for c in [name_label, state, button]:
		box.add_child(c)
	_list.add_child(box)
	return {"box": box, "name": name_label, "state": state, "button": button}

func _refresh_prompt() -> void:
	var left_s := ceili(maxi(0, _deadline - Time.get_ticks_msec()) / 1000.0)
	var who := "%s  #%s" % [_invite.name, _invite.tag]
	_prompt.text = ("%s\n邀請你單挑（%d 秒）" if _invite.incoming else "已邀請 %s\n等待回覆（%d 秒）") % [who, left_s]

func _process(_delta: float) -> void:
	if _overlay.visible:
		_refresh_prompt()
