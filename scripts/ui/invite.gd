# 邀請彈窗。蓋在任何頁面上（首頁、大廳、設定、招式示範）。
extends Control

const Kit := preload("res://scripts/ui/kit.gd")
const FancyButton := preload("res://scripts/ui/fancy_button.gd")
const MODE_NAMES := {"solo": "單挑", "duo": "雙人換角"}

signal answered(serial: int, yes: bool)
signal cancelled(serial: int)
signal team_picked(code: String)  # 收到雙人換角邀請時，接受前可以換人選

const Sim := preload("res://scripts/sim.gd")

var my_avatar := "wa"
var my_lead := "wa"
var my_partner := "xiao"
var _cells: Array[Button] = []
var _invite := {}
var _deadline := 0
var _total := 30.0
var _t := 0.0
var _yes: Button
var _no: Button

func _init() -> void:
	size = Vector2(Kit.W, Kit.H)
	theme = Kit.theme()
	visible = false
	mouse_filter = MOUSE_FILTER_STOP

func _ready() -> void:
	for k in Sim.CHARS.size():
		var code: String = Sim.CHARS[k]
		var b := Button.new()
		b.focus_mode = FOCUS_NONE
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		b.position = Vector2(346 + k * 84 - 41, 502)
		b.size = Vector2(82, 108)
		b.pressed.connect(func(): team_picked.emit(code))
		add_child(b)
		_cells.append(b)
	_yes = _button("接受挑戰", "solid", Kit.HOT, "swords")
	_no = _button("拒絕", "ghost", Kit.CYAN, "")
	_yes.pressed.connect(func(): answered.emit(_invite.serial, true))
	_no.pressed.connect(func():
		if _invite.incoming:
			answered.emit(_invite.serial, false)
		else:
			cancelled.emit(_invite.serial))

func _button(label: String, look: String, col: Color, glyph: String) -> Button:
	var b := FancyButton.new(label, look, col, glyph, 30)
	b.size = Vector2(280, 86)
	add_child(b)
	return b

# invite：{} 或 {"serial", "incoming", "name", "tag", "left_ms", 選填 "mode", "items", "avatar"}
func show_invite(invite: Dictionary) -> void:
	if not invite.is_empty() and invite.get("serial") != _invite.get("serial"):
		_t = 0.0
		_total = maxf(invite.left_ms / 1000.0, 1.0)
	_invite = invite
	visible = not invite.is_empty()
	if not visible:
		return
	get_viewport().gui_release_focus()  # 正在打字就收起螢幕鍵盤
	_deadline = Time.get_ticks_msec() + int(invite.left_ms)
	_yes.visible = invite.incoming
	_no.label = "拒絕" if invite.incoming else "取消邀請"
	var pick := _picking()
	for b in _cells:
		b.visible = pick
	var y := 624 if pick else 474
	_yes.position = Vector2(656, y)
	_no.position = Vector2(344 if invite.incoming else 500, y)

func _picking() -> bool:
	return not _invite.is_empty() and _invite.incoming and _invite.get("mode") == "duo"

func _process(delta: float) -> void:
	if visible:
		_t += delta
		queue_redraw()

func _draw() -> void:
	if _invite.is_empty():
		return
	var wide := get_viewport_rect().size.x
	draw_rect(Rect2(Kit.W / 2 - wide / 2, 0, wide, Kit.H), Color(0.0, 0.01, 0.04, 0.76))
	var pop := 1.0 - pow(1.0 - minf(_t * 4.0, 1.0), 3.0)
	var col := Kit.HOT if _invite.incoming else Kit.CYAN
	Kit.glow(self, Vector2(640, 350), Vector2(640, 380), Color(col, 0.3 * pop))
	var r := Rect2(290, 134, 700, 582 if _picking() else 456)
	Kit.panel(self, r, col, true)
	Kit.text(self, "收到挑戰！" if _invite.incoming else "已送出邀請", Vector2(290, 200), 42, Color.WHITE, 700, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 10)
	var mode: String = MODE_NAMES.get(_invite.get("mode", "solo"), "單挑")
	var with_items: bool = _invite.get("items", true)
	var note := "有道具" if with_items else "無道具"
	var w := Kit.text_width(mode, 19, 700) + 24
	var w2 := Kit.text_width(note, 19, 700) + 24
	Kit.chip(self, mode, Vector2(640 - (w + w2 + 14) / 2, 218), Kit.GOLD, 19)
	Kit.chip(self, note, Vector2(640 - (w + w2 + 14) / 2 + w + 14, 218), Kit.GREEN if with_items else Kit.DIM, 19)
	# 雙方對峙，倒數在中間
	var shift := (1.0 - pop) * 160.0
	var foe: String = _invite.get("avatar", "")
	_face(foe, Vector2(440 - shift, 332), str(_invite.name), "#" + str(_invite.tag), Kit.HOT)
	_face(my_avatar, Vector2(840 + shift, 332), "你", "", Kit.CYAN)
	if _picking():
		Kit.text(self, "你的出戰兩隻（點「接替」換成先發）", Vector2(290, 488), 18, Kit.DIM, 700, HORIZONTAL_ALIGNMENT_CENTER)
		for k in Sim.CHARS.size():
			Kit.team_cell(self, Sim.CHARS[k], Vector2(346 + k * 84, 542), my_lead, my_partner)
	var left := maxf(_deadline - Time.get_ticks_msec(), 0) / 1000.0
	draw_arc(Vector2(640, 336), 52, 0, TAU, 64, Color(1, 1, 1, 0.12), 8, true)
	draw_arc(Vector2(640, 336), 52, -PI / 2, -PI / 2 + TAU * clampf(left / _total, 0.0, 1.0), 64, col, 8, true)
	Kit.text(self, str(ceili(left)), Vector2(580, 353), 48, Color.WHITE, 120, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 6)

func _face(code: String, at: Vector2, who: String, tag: String, col: Color) -> void:
	if code in Kit.NAMES:
		Kit.avatar(self, code, at, 60, Kit.COLORS[code])
	else:
		var shape := Kit.hexagon(at, 60, PI / 6)
		Kit.glow(self, at, Vector2(100, 100), Color(col, 0.3))
		Kit.gradient(self, shape, col.darkened(0.3), col.darkened(0.8))
		Kit.outline(self, shape, col, 3.0)
		Kit.text(self, who.left(1), at + Vector2(-60, 22), 60, Color.WHITE, 120, HORIZONTAL_ALIGNMENT_CENTER, 900)
	Kit.text(self, who, at + Vector2(-140, 100), 26, Kit.TEXT, 280, HORIZONTAL_ALIGNMENT_CENTER, 900)
	Kit.text(self, tag, at + Vector2(-140, 126), 18, Kit.DIM, 280, HORIZONTAL_ALIGNMENT_CENTER)
