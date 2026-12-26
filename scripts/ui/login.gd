# 登入頁和註冊頁：開 App 先到這裡，登入後才進得了首頁。
extends "res://scripts/ui/screen.gd"

const WebInput := preload("res://scripts/ui/web_input.gd")
const Nickname := preload("res://scripts/auth/nickname.gd")
const Identity := preload("res://scripts/auth/identity.gd")
const LOGO := "res://assets/app/logo.png"  # 用到才讀：伺服器映像沒有圖片
const BAD := Color(1.0, 0.62, 0.5)
const REASONS := {
	"need": "請重新登入",
	"wrong": "帳號或密碼不對",
	"server": "伺服器密碼不對，請問架伺服器的人",
	"taken": "這個帳號有人用了，換一個試試",
	"full": "這台伺服器的帳號數已滿",
}

signal submitted(address: String, user: String, password: String, server_password: String)
signal switch_page   # 登入 <-> 註冊
signal cancelled     # 連線中按取消

var registering := false
var address := LineEdit.new()
var user := LineEdit.new()
var password := LineEdit.new()
var server_password := LineEdit.new()
var _remembered := ""  # 這台裝置登入過的帳號：同一個帳號可以不填密碼
var _panel: Control
var _send: Button
var _swap: Button
var _peek: Button
var _note := ""
var _wait_until := 0
var _busy := false

func _init(sign_up := false) -> void:
	registering = sign_up
	super("註冊帳號" if sign_up else "", "bg_hangar")

func _ready() -> void:
	super()
	_panel = Control.new()
	_panel.mouse_filter = MOUSE_FILTER_IGNORE
	_panel.draw.connect(_draw_panel)
	add_child(_panel)
	if not registering:
		var logo := TextureRect.new()
		logo.texture = Kit.image(LOGO)
		logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		logo.mouse_filter = MOUSE_FILTER_IGNORE
		logo.position = Vector2(400, -4)
		logo.size = Vector2(480, 180)
		add_child(logo)
		server_password.visible = false  # 登入頁用不到
		add_child(server_password)
	for row in _rows():
		var f: LineEdit = row[0]
		f.position = Vector2(500, row[2])
		f.size = Vector2(row[4], 60)
		f.placeholder_text = row[3]
		f.text_changed.connect(func(_t): _refresh())
		f.text_submitted.connect(func(_t): _next(f))
		add_child(f)
		WebInput.attach(f, row[1])
	address.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	user.max_length = Nickname.MAX_LENGTH
	for f in [password, server_password]:
		f.secret = true
		f.max_length = Identity.MAX_PASSWORD
		f.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_PASSWORD
	_peek = button("顯示", "ghost", Rect2(880, password.position.y, 124, 60), Kit.CYAN, "", 22)
	_peek.pressed.connect(func():
		password.secret = not password.secret
		server_password.secret = password.secret
		_peek.label = "顯示" if password.secret else "隱藏")
	var y := 572.0 if registering else 520.0
	_swap = button("", "ghost", Rect2(276, y, 300, 80), Kit.GOLD, "", 28)
	_swap.pressed.connect(func(): (cancelled if _busy else switch_page).emit())
	_send = button("", "solid", Rect2(604, y, 400, 80), Kit.CYAN, "", 32)
	_send.pressed.connect(_submit)
	_refresh()

# [欄位, 名稱, y, 提示, 寬]
func _rows() -> Array:
	if registering:
		return [[address, "伺服器", 156, "網域或 IP", 504], [server_password, "伺服器密碼", 236, "問架伺服器的人", 504],
			[user, "帳號", 342, "1～12 個字", 504], [password, "密碼", 422, "至少 %d 個字" % Identity.MIN_PASSWORD, 368]]
	return [[address, "伺服器", 206, "網域或 IP", 504], [user, "帳號", 286, "", 504], [password, "密碼", 366, "", 368]]

func open(where: String, account := "") -> void:
	_busy = false
	_note = ""
	address.text = where
	_remembered = account
	if account != "":
		user.text = account
		password.placeholder_text = "這個裝置登入過，可以不填"
	elif not registering:
		password.placeholder_text = ""
	_refresh()

# why、wait 見 auth/gate.gd 的 login_needed
func fail(why: String, wait: int) -> void:
	_busy = false
	_wait_until = Time.get_ticks_msec() + wait * 1000
	_note = REASONS.get(why, "")
	_refresh()

func fail_text(text: String) -> void:
	_busy = false
	_note = text
	_refresh()

func set_busy() -> void:
	_busy = true
	_note = ""
	_refresh()

# 登入後或離開這一頁：密碼不要留在畫面上
func clear() -> void:
	_busy = false
	password.text = ""
	server_password.text = ""

func _left() -> int:
	return ceili(maxi(0, _wait_until - Time.get_ticks_msec()) / 1000.0)

func _refresh() -> void:
	_send.disabled = _busy or _left() > 0
	_send.label = ("註冊" if registering else "登入") if not _busy else "連線中…"
	_swap.label = "取消" if _busy else ("我有帳號" if registering else "註冊新帳號")
	for row in _rows():
		row[0].editable = not _busy

# 按 Enter：到下一個空的欄位，都填了就送出
func _next(from: LineEdit) -> void:
	for row in _rows():
		if row[0].text.strip_edges().is_empty() and row[0] != from and not (row[0] == password and _remembered != ""):
			if not OS.has_feature("web") or not DisplayServer.is_touchscreen_available():  # 手機瀏覽器的輸入框要用手點
				row[0].grab_focus()
			return
	_submit()

func _problem() -> String:
	if address.text.strip_edges().is_empty():
		return "請填伺服器位址"
	if user.text.strip_edges().is_empty():
		return "請填帳號"
	if password.text.is_empty() and (registering or _remembered == "" or user.text.strip_edges() != _remembered):
		return "請填密碼"
	if registering and Nickname.clean(user.text).is_empty():
		return "帳號要 1～12 個字，只能用文字、數字、空格和 _ - ."
	if registering and password.text.length() < Identity.MIN_PASSWORD:
		return "密碼至少要 %d 個字" % Identity.MIN_PASSWORD
	return "" if registering or Nickname.clean(user.text) != "" else REASONS.wrong

func _submit() -> void:
	_refresh()
	if _send.disabled:
		return
	_note = _problem()
	if _note.is_empty():
		submitted.emit(address.text.strip_edges(), user.text.strip_edges(), password.text, server_password.text.strip_edges())

func _process(delta: float) -> void:
	super(delta)
	if visible:
		_refresh()
		_panel.queue_redraw()

func _draw_panel() -> void:
	var c := _panel
	Kit.panel(c, Rect2(236, 126, 808, 550) if registering else Rect2(236, 176, 808, 450), Kit.CYAN)
	for row in _rows():
		Kit.text(c, row[1], Vector2(276, row[2] + 39), 24, Kit.TEXT, 210, HORIZONTAL_ALIGNMENT_LEFT, 700)
	if registering:
		c.draw_line(Vector2(276, 319), Vector2(1004, 319), Color(Kit.CYAN, 0.3), 1.5)
	var y := 530.0 if registering else 476.0
	var wait := _left()
	if wait > 0:
		Kit.text(c, "輸錯太多次，請等 %d 秒再試" % wait, Vector2(276, y), 21, BAD, 728, HORIZONTAL_ALIGNMENT_LEFT, 700)
	elif _note != "":
		Kit.text(c, _note, Vector2(276, y), 21, BAD, 728, HORIZONTAL_ALIGNMENT_LEFT, 700)
	elif registering:
		Kit.text(c, "帳號和密碼自己取。密碼忘了沒辦法自己重設，請記好。", Vector2(276, y), 20, Kit.DIM, 728)
	else:
		Kit.text(c, "登入一次之後，這個裝置下次會自動登入。", Vector2(276, y), 20, Kit.DIM, 728)
