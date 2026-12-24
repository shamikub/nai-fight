# 邀請彈窗：收到或送出邀請時蓋在目前畫面上（首頁、大廳都一樣）。
# 外觀可以整個換掉，main.gd 只用 show_invite()、answered、cancelled 和 visible。
extends Control

const MODE_NAMES := {"solo": "單挑", "duo": "雙人換角"}

signal answered(serial: int, yes: bool)
signal cancelled(serial: int)

var _prompt := Label.new()
var _yes: Button
var _no: Button
var _invite := {}
var _deadline := 0

func _ready() -> void:
	size = Vector2(1280, 720)
	visible = false
	var shade := ColorRect.new()  # 同時擋住下面畫面的點擊
	shade.color = Color(0.01, 0.04, 0.09, 0.93)
	shade.size = size
	add_child(shade)
	_prompt.position = Vector2(140, 190)
	_prompt.size = Vector2(1000, 200)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.add_theme_font_size_override("font_size", 40)
	add_child(_prompt)
	_yes = _button("接受", 330)
	_no = _button("拒絕", 670)
	_yes.pressed.connect(func(): answered.emit(_invite.serial, true))
	_no.pressed.connect(func():
		if _invite.incoming:
			answered.emit(_invite.serial, false)
		else:
			cancelled.emit(_invite.serial))

func _button(text: String, x: float) -> Button:
	var b := Button.new()
	b.text = text
	b.position = Vector2(x, 450)
	b.size = Vector2(280, 110)
	add_child(b)
	return b

# invite 是 net.gd lobby_changed 的 me.invite；空字典就收起來
func show_invite(invite: Dictionary) -> void:
	_invite = invite
	visible = not invite.is_empty()
	if not visible:
		return
	get_viewport().gui_release_focus()  # 正在打字就收起螢幕鍵盤
	_deadline = Time.get_ticks_msec() + int(invite.left_ms)
	_yes.visible = invite.incoming
	_no.text = "拒絕" if invite.incoming else "取消邀請"
	_no.position.x = 670.0 if invite.incoming else 500.0
	_refresh()

func _refresh() -> void:
	var left_s := ceili(maxi(0, _deadline - Time.get_ticks_msec()) / 1000.0)
	var who := "%s  #%s" % [_invite.name, _invite.tag]
	var mode: String = MODE_NAMES[_invite.mode]
	_prompt.text = ("%s\n邀請你%s（%d 秒）" if _invite.incoming else "已邀請 %s\n%s，等待回覆（%d 秒）") % [who, mode, left_s]

func _process(_delta: float) -> void:
	if visible:
		_refresh()
