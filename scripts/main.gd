extends Node2D

const Net := preload("res://scripts/net.gd")
const Arena := preload("res://scripts/arena.gd")
const Pad := preload("res://scripts/pad.gd")
const SETTINGS := "user://settings.cfg"

var net: Node
var arena: Node2D
var pad: Control
var menu: VBoxContainer
var address: LineEdit
var button: Button
var message: Label
var playing := false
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
	net.state_received.connect(_on_state)
	net.match_ended.connect(_on_ended)
	net.connection_lost.connect(_show_menu)
	if "--test-client" in args:
		bot = true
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

func _connect() -> void:
	var text := address.text.strip_edges()
	if text.is_empty():
		message.text = "請輸入伺服器位址"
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
	playing = true
	menu.visible = false
	pad.visible = true
	print("test: started side=%d" % s)

func _on_state(snap: Dictionary) -> void:
	arena.snap = snap
	arena.queue_redraw()

func _on_ended(winner: int, reason: String) -> void:
	var text := "平手" if winner == -1 else ("你贏了！" if winner == side else "你輸了")
	if bot:
		var hp: Array = [arena.snap.f[0].hp, arena.snap.f[1].hp] if not arena.snap.is_empty() else []
		print("test: ended winner=%d hp=%s" % [winner, hp])
		get_tree().quit(0)
		return
	net.leave()
	_show_menu(text if reason.is_empty() else "%s（%s）" % [text, reason])

func _show_menu(text: String) -> void:
	if bot:
		printerr("test: " + text)
		get_tree().quit(1)
	playing = false
	pad.visible = false
	pad.clear()
	menu.visible = true
	button.disabled = false
	message.text = text

func _physics_process(_delta: float) -> void:
	if not playing:
		return
	var bits: int = pad.bits()
	if bot:
		bits = _bot_input()
	pad.queue_redraw()
	net.send_input.rpc_id(1, bits)

# 自動化測試：0 號走近後連續踢，1 號站著
func _bot_input() -> int:
	if side != 0 or arena.snap.is_empty():
		return 0
	if absf(arena.snap.f[1].x - arena.snap.f[0].x) > 150.0:
		return Arena.Sim.RIGHT
	return Arena.Sim.KICK if Engine.get_physics_frames() % 40 < 6 else 0
