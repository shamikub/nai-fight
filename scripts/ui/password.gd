# 伺服器密碼：第一次加入有設密碼的伺服器時輸入，註冊後就不會再問。
extends "res://scripts/ui/screen.gd"

const WebInput := preload("res://scripts/ui/web_input.gd")

signal submitted(text: String)

var field := LineEdit.new()
var _panel: Control
var _send: Button
var _peek: Button
var _note := ""
var _wait_until := 0
var _busy := false

func _init() -> void:
	super("伺服器密碼", "bg_hangar")

func _ready() -> void:
	super()
	_panel = Control.new()
	_panel.mouse_filter = MOUSE_FILTER_IGNORE
	_panel.draw.connect(_draw_panel)
	add_child(_panel)
	# 放在上半部，手機橫拿時螢幕鍵盤才不會蓋住
	field.position = Vector2(316, 226)
	field.size = Vector2(496, 64)
	field.secret = true
	field.placeholder_text = "輸入密碼"
	field.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_PASSWORD
	field.text_submitted.connect(func(_t): _submit())
	field.text_changed.connect(func(_t): _refresh())
	add_child(field)
	WebInput.attach(field, "伺服器密碼")
	_peek = button("顯示", "ghost", Rect2(828, 226, 136, 64), Kit.CYAN, "", 24)
	_peek.pressed.connect(func():
		field.secret = not field.secret
		_peek.label = "顯示" if field.secret else "隱藏")
	_send = button("加入", "solid", Rect2(470, 366, 340, 80), Kit.CYAN, "", 32)
	_send.pressed.connect(_submit)
	_refresh()

# why、wait 見 auth/gate.gd 的 password_needed
func open(why: String, wait: int) -> void:
	_busy = false
	_wait_until = Time.get_ticks_msec() + wait * 1000
	_note = "密碼不對，請再試一次" if why == "wrong" else ""
	_refresh()

# 換了伺服器：上一台的密碼不要留在畫面上
func clear() -> void:
	field.text = ""

func set_busy() -> void:
	_busy = true
	_note = ""
	_refresh()

func _left() -> int:
	return ceili(maxi(0, _wait_until - Time.get_ticks_msec()) / 1000.0)

func _refresh() -> void:
	_send.disabled = _busy or _left() > 0 or field.text.strip_edges().is_empty()
	_send.label = "連線中…" if _busy else "加入"

func _submit() -> void:
	_refresh()
	if not _send.disabled:
		submitted.emit(field.text.strip_edges())

func _process(delta: float) -> void:
	super(delta)
	if visible:
		_refresh()
		_panel.queue_redraw()

func _draw_panel() -> void:
	var c := _panel
	Kit.panel(c, Rect2(276, 136, 728, 340), Kit.CYAN)
	Kit.heading(c, "第一次加入，請輸入伺服器密碼", Vector2(316, 196))
	var wait := _left()
	if wait > 0:
		Kit.text(c, "輸錯太多次，請等 %d 秒再試" % wait, Vector2(316, 332), 21, Color(1.0, 0.62, 0.5), 648, HORIZONTAL_ALIGNMENT_LEFT, 700)
	elif _note != "":
		Kit.text(c, _note, Vector2(316, 332), 21, Color(1.0, 0.62, 0.5), 648, HORIZONTAL_ALIGNMENT_LEFT, 700)
	else:
		Kit.text(c, "密碼請問架伺服器的人。加入後，這個裝置不用再輸入。", Vector2(316, 332), 20, Kit.DIM, 648)
