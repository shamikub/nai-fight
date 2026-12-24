extends Node2D

const Net := preload("res://scripts/net.gd")
const Arena := preload("res://scripts/arena.gd")
const Pad := preload("res://scripts/pad.gd")
const Sim := preload("res://scripts/sim.gd")
const Rollback := preload("res://scripts/rollback.gd")
const Identity := preload("res://scripts/auth/identity.gd")
const AuthPanel := preload("res://scripts/auth/panel.gd")
const NameTags := preload("res://scripts/auth/name_tags.gd")
const SETTINGS := "user://settings.cfg"

var net: Node
var arena: Node2D
var pad: Control
var menu: VBoxContainer
var address: LineEdit
var button: Button
var message: Label
var ping_label: Label
var session: RefCounted  # 對戰中的 Rollback；null 代表不在對戰
var name_tags: Node2D
var side := 0
var bot := false  # 只給自動化連線測試用，不是遊戲模式

func _ready() -> void:
	net = Net.new()
	net.name = "Net"
	add_child(net)
	var args := OS.get_cmdline_user_args()
	if "--server" in args:
		var port := int(_arg(args, "--port", str(Net.DEFAULT_PORT)))
		if net.start_server(port) != OK:
			printerr("cannot listen on port %d" % port)
			get_tree().quit(1)
		return
	_build_ui()
	net.status.connect(func(t): message.text = t)
	net.match_started.connect(_on_started)
	net.inputs_received.connect(_on_inputs)
	net.state_corrected.connect(_on_corrected)
	net.match_ended.connect(_on_ended)
	net.connection_lost.connect(_show_menu)
	net.gate.players_announced.connect(name_tags.show_names)
	if "--test-client" in args:
		bot = true
		# NAIJIA_IDENTITY 指定存放身分的資料夾；沒設就用拋棄式身分
		net.identity = Identity.open(OS.get_environment("NAIJIA_IDENTITY"))
		net.identity.set_nickname(_arg(args, "--name", "測試員"))
		net.gate.players_announced.connect(func(n): print("test: names=%s" % ",".join(PackedStringArray(n))))
		address.text = _arg(args, "--test-client", "127.0.0.1")
		_connect()

func _arg(args: PackedStringArray, flag: String, fallback: String) -> String:
	var i := args.find(flag)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback

func _build_ui() -> void:
	# 讓中文字用手機內建字型
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Noto Sans CJK TC", "Noto Sans CJK", "sans-serif"])
	ThemeDB.fallback_font = font
	arena = Arena.new()
	add_child(arena)
	name_tags = NameTags.new()
	add_child(name_tags)
	pad = Pad.new()
	pad.visible = false
	add_child(pad)
	menu = VBoxContainer.new()
	menu.position = Vector2(390, 150)
	menu.custom_minimum_size = Vector2(500, 0)
	menu.add_theme_constant_override("separation", 20)
	var theme := Theme.new()
	theme.default_font = font
	theme.default_font_size = 32
	menu.theme = theme
	add_child(menu)
	var title := Label.new()
	title.text = "奶家大戰"
	title.add_theme_font_size_override("font_size", 64)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	menu.add_child(title)
	address = LineEdit.new()
	address.placeholder_text = "伺服器 IP 或網域"
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		address.text = cfg.get_value("net", "address", "")
	menu.add_child(address)
	button = Button.new()
	button.text = "線上對戰"
	button.pressed.connect(_connect)
	menu.add_child(button)
	message = Label.new()
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	menu.add_child(message)
	ping_label = Label.new()
	ping_label.position = Vector2(540, 70)
	ping_label.custom_minimum_size = Vector2(200, 0)
	ping_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ping_label.add_theme_font_size_override("font_size", 22)
	add_child(ping_label)
	if not "--test-client" in OS.get_cmdline_user_args():
		net.identity = Identity.open()
		var panel := AuthPanel.new()
		panel.setup(net.identity, [address, button] as Array[Control])
		menu.add_child(panel)
		menu.move_child(panel, 1)  # 放在標題下面，避免被螢幕鍵盤蓋住

func _connect() -> void:
	var text := address.text.strip_edges()
	if text.is_empty():
		message.text = "請輸入伺服器位址"
		return
	if net.identity.nickname.is_empty():  # 沒有身分不能配對
		message.text = "請先輸入暱稱"
		return
	var parts := text.split(":")
	var port := int(parts[1]) if parts.size() == 2 else Net.DEFAULT_PORT
	if not bot:
		var cfg := ConfigFile.new()
		cfg.set_value("net", "address", text)
		cfg.save(SETTINGS)
	button.disabled = true
	message.text = "連線中…"
	if net.join(parts[0], port) != OK:
		_show_menu("位址格式錯誤")

func _on_started(s: int) -> void:
	side = s
	arena.side = s
	session = Rollback.new(Sim.new(), s)
	arena.snap = session.sim.snapshot()
	arena.queue_redraw()
	menu.visible = false
	pad.visible = true
	print("test: started side=%d" % s)

func _on_inputs(first: int, inputs: PackedByteArray, has: int, advantage: int) -> void:
	if session != null:
		session.receive(first, inputs, has, advantage)

func _on_corrected(at: int, state: Dictionary) -> void:
	if session != null:
		session.resync(at, state)

func _on_ended(winner: int, reason: String, state: Dictionary) -> void:
	var text := "平手" if winner == -1 else ("你贏了！" if winner == side else "你輸了")
	if not state.is_empty():  # 最後畫面以伺服器為準
		var last := Sim.new()  # 伺服器送來的是內部單位，換成畫面用的像素
		last.load_state(state)
		arena.snap = last.snapshot()
		arena.queue_redraw()
	if bot:
		var hp: Array = [state.f[0].hp, state.f[1].hp] if not state.is_empty() else []
		print("test: ended winner=%d hp=%s" % [winner, hp])
		if session != null:
			print("test: side=%d ping=%dms frame=%d %s" % [side, net.ping_ms, session.frame, session.stats()])
		get_tree().quit(0)
		return
	net.leave()
	_show_menu(text if reason.is_empty() else "%s（%s）" % [text, reason])

func _show_menu(text: String) -> void:
	if bot:
		printerr("test: " + text)
		get_tree().quit(1)
	session = null
	pad.visible = false
	pad.clear()
	name_tags.clear()
	menu.visible = true
	button.disabled = false
	message.text = text

func _physics_process(_delta: float) -> void:
	if ping_label == null:
		return
	ping_label.text = "ping %d ms" % net.ping_ms if net.ping_ms >= 0 and not (menu.visible and not button.disabled) else ""
	if session == null:
		return
	multiplayer.poll()  # 先收對手的輸入再模擬，少一個 frame 的延遲
	if session == null:  # poll 期間比賽可能結束了
		return
	var bits: int = pad.bits()
	if bot:
		bits = _bot_input()
	pad.queue_redraw()
	session.tick(bits)
	var out: Array = session.outgoing()  # 停下來等對手時也要送，對方才收得到
	net.send_input.rpc_id(1, out[0], out[1], out[2], out[3])
	var report: Array = session.checksum_report()
	if not report.is_empty():
		net.report_checksum.rpc_id(1, report[0], report[1])
	net.flush()
	arena.snap = session.sim.snapshot()
	arena.queue_redraw()

# 自動化測試：0 號走近後連續踢，1 號站著偶爾防禦（讓對方的預測會猜錯）
func _bot_input() -> int:
	if side != 0:
		return Arena.Sim.RIGHT if session.frame % 90 < 12 else 0
	if absf(arena.snap.f[1].x - arena.snap.f[0].x) > 150.0:
		return Arena.Sim.RIGHT
	return Arena.Sim.KICK if session.frame % 40 < 6 else 0
