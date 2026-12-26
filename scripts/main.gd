# 流程：首頁、設定、招式示範、大廳、對戰之間的切換，以及和伺服器的連線。畫面都在 scripts/ui/。
extends Node2D

const Net := preload("res://scripts/net.gd")
const Arena := preload("res://scripts/arena.gd")
const Pad := preload("res://scripts/pad.gd")
const Sim := preload("res://scripts/sim.gd")
const ClientMatch := preload("res://scripts/client_match.gd")
const Identity := preload("res://scripts/auth/identity.gd")
const Kit := preload("res://scripts/ui/kit.gd")
const Home := preload("res://scripts/ui/home.gd")
const Settings := preload("res://scripts/ui/settings.gd")
const Controls := preload("res://scripts/ui/controls.gd")
const Haptics := preload("res://scripts/haptics.gd")
const Dojo := preload("res://scripts/ui/dojo.gd")
const Lobby := preload("res://scripts/ui/lobby.gd")
const Login := preload("res://scripts/ui/login.gd")
const Invite := preload("res://scripts/ui/invite.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const Warmup := preload("res://scripts/ui/warmup.gd")
const Result := preload("res://scripts/ui/result.gd")
const Hold := preload("res://scripts/ui/hold.gd")
const PerfMeter := preload("res://scripts/ui/perf_meter.gd")
const SpriteAtlas := preload("res://scripts/sprite_atlas.gd")
const Audio := preload("res://scripts/audio.gd")
const Music := preload("res://scripts/music.gd")
const Recorder := preload("res://scripts/replay/recorder.gd")
const ReplayScreen := preload("res://scripts/replay/replay_screen.gd")
const LocalPlay := preload("res://scripts/local/local_play.gd")
const Emote := preload("res://scripts/ui/emote.gd")
const Rematch := preload("res://scripts/ui/rematch.gd")
const RingPage := preload("res://scripts/ui/ring.gd")
const RoomPage := preload("res://scripts/ui/room.gd")
const PickPage := preload("res://scripts/ui/pick.gd")
const Bot := preload("res://scripts/local/bot.gd")
const RingBar := preload("res://scripts/ui/ring_bar.gd")
const RingWatch := preload("res://scripts/ring_watch.gd")
const WATCH_END_MS := 2500  # 看完 K.O. 再回名單
const SETTINGS := "user://settings.cfg"
const RETRY_MS := 5000

var net: Node
var arena: Node2D
var hud: Control
var pad: Control
var emote: Control
var pages := {}       # login、register、home、settings、controls、dojo、lobby
var popup: Control
var result: Control   # 勝負演出
var hold: Control     # 斷線暫停畫面
var meter: Control    # 流暢度顯示
var replay: Control   # 精彩重播畫面
var recorder: RefCounted   # 這一場的重播紀錄；開下一場就換掉
var _after_replay := ""    # 看完重播要顯示的訊息
var _panel: Array = []     # 再戰面板的 [winner, side, chars, names]，看完重播要開回來
var local: Node       # 單機對戰（練習、電腦對手），見 local/local_play.gd
var show_fps := false
var items_on := true     # 對戰要不要有道具（大廳和電腦對戰共用）
var rematch_panel: Control  # 再戰一場
var _rematch := {}    # 這場打完後伺服器給的再戰狀態
var ring_bar: Control
var _ring := {}       # 自己在的擂台（me.ring）；{} 代表不在
var _room := {}       # 自己在的房間（me.room）；{} 代表不在
var _watch: RefCounted  # 正在看的那一場（RingWatch）
var _watch_left := 0  # 打完後還停留到什麼時候
var screen := ""      # pages 的其中一頁，或 match、result、replay
var live: RefCounted     # 對戰中的 ClientMatch；null 代表不在對戰
var side := 0
var character := "wa"
var partner := "xiao"    # 雙人換角的第二隻，不會和 character 相同
var _team_sent := []     # 上次補送給伺服器的 [連線, 先發, 接替]
var avatar := "wa"
var music_volume := 0.8
var sfx_volume := 0.8
var music: Node
var vibration := 1       # 震動強度，見 haptics.gd
var _saved_pad: ConfigFile  # 讀設定時 pad 還沒建立，先留著
var _round := 0           # 第幾場：結算畫面的計時器用來確認自己沒過期
var _want_lobby := false  # 按了「戰鬥」，連上後進大廳
var _server := ""         # 已儲存的伺服器位址
var _linked := ""         # 目前這條連線用的「位址＋暱稱」；空字串 = 沒有連線
var signed_in := false    # 這次開啟後登入成功過；沒有就只能停在登入頁
var _refused := false     # 被伺服器拒絕：按「戰鬥」或改設定前不再自動連
var _retry_at := 0
var bot := false          # 只給自動化連線測試用，不是遊戲模式
var _bot_invite := ""     # --invite <暱稱>：看到他閒置就邀請
var _bot_accept := false  # --accept：收到邀請就接受
var _bot_mode := "solo"   # --mode duo：邀請雙人換角
var _bot_items := true    # --no-items：不要道具
var _bot_item_seen := false
var _bot_asked := false
var _bot_played := false
var _bot_swaps := 0       # 雙人換角測試：看到幾次換人上場
var _bot_rematches := 0   # --rematch N：打完按 N 次再戰
var _bot_voted := 0
var _bot_ring := ""       # --ring open|join：開擂台或加入第一個，看到兩場打完就離開
var _bot_ring_seen := 0
var _bot_room := ""       # --room open|join：開大亂鬥房或加入第一間，湊到 --people 人就打，共打 --rounds 場
var _bot_people := 3
var _bot_host := ""       # --host 名字：只加入這個人開的房
var _bot_cpu := ""        # --cpu easy|hard：房主補電腦
var _bot_games := 1
var _bot_brain: RefCounted

func _ready() -> void:
	net = Net.new()
	net.name = "Net"
	add_child(net)
	var args := OS.get_cmdline_user_args()
	if "--server" in args:
		var port := int(_arg(args, "--port", str(Net.DEFAULT_PORT)))
		# --ws-port：另外收瀏覽器（沒有加密，前面要有 HTTPS 代理，見 play/）
		var ws_port := int(_arg(args, "--ws-port", "0"))
		if net.start_server(port, ws_port, _arg(args, "--ws-bind", "*")) != OK:
			printerr("cannot listen on port %d" % port)
			get_tree().quit(1)
		return
	bot = "--test-client" in args
	# NAIJIA_IDENTITY 指定測試用的身分資料夾；沒設就用拋棄式身分
	net.identity = Identity.open(OS.get_environment("NAIJIA_IDENTITY")) if bot else Identity.open()
	if not bot:
		_load_settings()
	_build_ui()
	net.match_started.connect(_on_started)
	net.inputs_received.connect(_on_inputs)
	net.state_corrected.connect(_on_corrected)
	net.match_ended.connect(_on_ended)
	net.match_suspended.connect(_on_suspended)
	net.match_resumed.connect(_on_resumed)
	net.emote_received.connect(_on_emote)
	net.connection_lost.connect(_on_lost)
	net.refused.connect(_on_refused)
	net.login_needed.connect(_on_login_needed)
	net.gate.accepted.connect(_on_accepted)
	net.lobby_changed.connect(_on_lobby)
	net.notice.connect(pages.lobby.show_notice)
	net.rematch_changed.connect(_on_rematch)
	net.select_changed.connect(_on_select)
	net.ring_watch_started.connect(_on_watch)
	net.ring_watch_fed.connect(func(id, first, a, b, paused):
		if _watch != null and _watch.id == id:
			_watch.feed(first, a, b, paused))
	net.ring_watch_ended.connect(func(id, winner, reason, state):
		if _watch != null and _watch.id == id:
			_watch.finish(winner, reason, state))
	net.gate.players_announced.connect(func(names):
		hud.names = names
		arena.names = names)
	if not bot:
		_open_login()
	if bot:
		_sign_in_bot(args)
		net.gate.players_announced.connect(func(n): print("test: names=%s" % ",".join(PackedStringArray(n))))
		_server = _arg(args, "--test-client", "127.0.0.1")
		character = _arg(args, "--char", "xiao")
		_keep_apart()
		_bot_invite = _arg(args, "--invite", "")
		_bot_accept = "--accept" in args
		_bot_mode = _arg(args, "--mode", "solo")
		_bot_items = not "--no-items" in args
		_bot_rematches = int(_arg(args, "--rematch", "0"))
		_bot_ring = _arg(args, "--ring", "")
		_bot_room = _arg(args, "--room", "")
		_bot_host = _arg(args, "--host", "")
		_bot_people = int(_arg(args, "--people", "3"))
		_bot_cpu = _arg(args, "--cpu", "")
		_bot_games = int(_arg(args, "--rounds", "1"))
		if "--home" in args:  # 停在首頁，只上線等邀請
			_join()
		else:
			_battle()

func _arg(args: PackedStringArray, flag: String, fallback: String) -> String:
	var i := args.find(flag)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback

func _exit_tree() -> void:
	ThemeDB.fallback_font = null
	Kit.clear_cache()

# ---- 設定 ----

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	_server = str(cfg.get_value("net", "address", ""))
	character = _known(cfg.get_value("net", "character", ""))
	partner = _known(cfg.get_value("net", "partner", "xiao"))
	if OS.has_feature("web"):  # 網頁版預設連回送出這個網頁的主機
		_server = ""  # 換過網址的話不要連到舊的
	if _server.is_empty():
		_server = Net.default_server()
	_keep_apart()
	avatar = _known(cfg.get_value("ui", "avatar", character))
	var old := float(cfg.get_value("ui", "volume", 0.8))  # 舊版只有一個總音量：兩個都沿用
	music_volume = clampf(float(cfg.get_value("ui", "music", old)), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value("ui", "sfx", old)), 0.0, 1.0)
	show_fps = bool(cfg.get_value("ui", "fps", false))
	items_on = cfg.get_value("ui", "items", true) != false
	var buzz: Variant = cfg.get_value("ui", "vibration", 1)
	vibration = clampi(buzz, 0, 2) if buzz is int else 1
	_saved_pad = cfg

# 舊版存的角色可能已經換掉
func _known(code: Variant) -> String:
	return code if code is String and code in Sim.CHARS else "wa"

func _store() -> void:
	if bot:
		return
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("net", "address", _server)
	cfg.set_value("net", "character", character)
	cfg.set_value("net", "partner", partner)
	cfg.set_value("ui", "avatar", avatar)
	cfg.set_value("ui", "music", music_volume)
	cfg.set_value("ui", "sfx", sfx_volume)
	cfg.set_value("ui", "fps", show_fps)
	cfg.set_value("ui", "items", items_on)
	cfg.set_value("ui", "vibration", vibration)
	if pad != null:
		pad.save_layout(cfg)
	cfg.save(SETTINGS)

func _set_volume(bus: String, value: float) -> void:
	if bus == Audio.MUSIC:
		music_volume = value
	else:
		sfx_volume = value
	Audio.set_volume(bus, value)

func _open_settings(hint := "") -> void:
	pages.settings.open(net.identity.nickname, avatar, net.identity.user, _server, music_volume, sfx_volume, hint)
	_open("settings")

func _save_settings(nickname: String, face: String) -> void:
	var page: Control = pages.settings
	if not net.identity.set_nickname(nickname):
		page.note("暱稱要 1～12 個字，只能用文字、數字、空格和 _ - .", false)
		return
	avatar = face
	_refused = false
	_store()
	if net.online and _linked == _link_key():
		net.set_avatar.rpc_id(1, avatar)
	_retry_at = 0
	if screen == "settings":
		_open("home")

# ---- 頁面 ----

func _build_ui() -> void:
	ThemeDB.fallback_font = Kit.font(500)
	add_child(Warmup.new())
	music = Music.new()
	add_child(music)
	arena = Arena.new()
	add_child(arena)
	hud = Hud.new()
	add_child(hud)
	pad = Pad.new()
	if _saved_pad != null:
		pad.load_layout(_saved_pad)
	add_child(pad)
	emote = Emote.new()
	emote.arena = arena
	emote.picked.connect(func(id):
		if live != null and live.lost_at == 0:  # 自己斷線中送不出去
			net.send_emote.rpc_id(1, id))
	add_child(emote)
	hold = Hold.new()
	add_child(hold)
	local = LocalPlay.new(self)
	add_child(local)
	add_child(local.overlay)
	pages = {"home": Home.new(), "settings": Settings.new(), "controls": Controls.new(), "dojo": Dojo.new(), "lobby": Lobby.new(), "login": Login.new(), "register": Login.new(true), "local_setup": local.page}
	for key in pages:
		pages[key].visible = false
		add_child(pages[key])
		pages[key].back.connect(_open.bind(_parent(key)))
	result = Result.new()
	add_child(result)
	replay = ReplayScreen.new(arena, hud)
	replay.z_index = 3  # 角色和特效的圖層是 1、2，按鈕要在它們上面
	add_child(replay)
	replay.leave.connect(_leave_replay)
	rematch_panel = Rematch.new()
	add_child(rematch_panel)
	rematch_panel.again.connect(func(serial): net.rematch.rpc_id(1, serial, true))
	rematch_panel.leave.connect(_leave_result)
	ring_bar = RingBar.new()
	add_child(ring_bar)
	ring_bar.leave.connect(_leave_ring)
	pages.ring = RingPage.new()
	pages.ring.visible = false
	add_child(pages.ring)
	move_child(pages.ring, ring_bar.get_index())
	pages.ring.back.connect(_leave_ring)
	pages.room = RoomPage.new()
	pages.room.visible = false
	add_child(pages.room)
	move_child(pages.room, ring_bar.get_index())
	pages.room.back.connect(_leave_room)
	pages.room.character_picked.connect(_pick)
	pages.room.ready_picked.connect(func(on): net.room_ready.rpc_id(1, on))
	pages.room.items_picked.connect(func(on): net.room_items.rpc_id(1, on))
	pages.room.cpu_picked.connect(func(level, code): net.room_cpu.rpc_id(1, level, code))
	pages.room.start_pressed.connect(func(): net.room_start.rpc_id(1))
	net.notice.connect(pages.room.show_notice)
	pages.pick = PickPage.new()
	pages.pick.visible = false
	add_child(pages.pick)
	move_child(pages.pick, ring_bar.get_index())
	pages.pick.back.connect(_leave_pick)
	pages.pick.picked.connect(func(code):
		if pages.pick.info.mode == "duo":
			_pick_team(code)
		else:
			_pick(code))
	pages.pick.locked.connect(func():
		arena.sfx.play("go")
		net.select_lock.rpc_id(1, pages.pick.info.serial))
	rematch_panel.watch.connect(func(): _open_replay(recorder.clips(), ""))
	popup = Invite.new()
	popup.z_index = 10  # 蓋過對戰畫面和單機對戰的按鈕
	add_child(popup)
	meter = PerfMeter.new()
	meter.z_index = 4
	meter.visible = show_fps
	add_child(meter)
	var home: Control = pages.home
	home.battle.connect(_battle)
	home.open_settings.connect(_open_settings)
	home.open_dojo.connect(func():
		pages.dojo.show_character(character)
		_open("dojo"))
	home.picked.connect(_pick)
	home.open_local.connect(local.open)
	pages.settings.saved.connect(_save_settings)
	pages.settings.volume_changed.connect(func(bus, v):
		_set_volume(bus, v)
		if bus == Audio.SFX:
			arena.sfx.play("select")
		_store())
	pages.settings.show_fps = show_fps
	pages.settings.fps_toggled.connect(func(on):
		show_fps = on
		meter.visible = on
		_store())
	pages.settings.open_controls.connect(func():
		pages.controls.open(pad, vibration)
		_open("controls"))
	pages.controls.changed.connect(func(level):
		vibration = level
		_store())
	arena.struck.connect(func(target, kind):
		if screen != "watch":
			Haptics.play(vibration, kind, target == side))
	for key in ["login", "register"]:
		pages[key].submitted.connect(_sign_in.bind(key))
		pages[key].cancelled.connect(_cancel_sign_in)
	pages.login.switch_page.connect(_open_register)
	pages.register.switch_page.connect(_open_login)
	pages.settings.logout.connect(_logout)
	var lobby: Control = pages.lobby
	lobby.open_modes = Net.OPEN_MODES
	lobby.character_picked.connect(_pick)
	lobby.invite_requested.connect(func(id, mode, items): net.invite_player.rpc_id(1, id, mode, items))
	lobby.quick_match.connect(func(on, mode, items): net.find_match.rpc_id(1, on, mode, items))
	lobby.set_items(items_on)
	lobby.items_picked.connect(set_items)
	lobby.team_picked.connect(_pick_team)
	lobby.ring_opened.connect(func(items): net.ring_open.rpc_id(1, items))
	lobby.ring_joined.connect(func(id): net.ring_join.rpc_id(1, id))
	lobby.room_opened.connect(func(mode, items): net.room_open.rpc_id(1, mode, items))
	lobby.room_joined.connect(func(id): net.room_join.rpc_id(1, id))
	popup.answered.connect(func(serial, yes): net.answer_invite.rpc_id(1, serial, yes))
	popup.cancelled.connect(func(serial): net.cancel_invite.rpc_id(1, serial))
	_set_volume(Audio.MUSIC, music_volume)
	_set_volume(Audio.SFX, sfx_volume)
	pages.home.select(character)
	# 要延後：訊號是引擎更新到一半時發的，當場改比例會被它接著寫回舊值，畫面就拉長或擠扁
	get_tree().root.size_changed.connect(_fit, CONNECT_DEFERRED)
	get_tree().quit_on_go_back = false
	_fit()

# 比 16:9 寬的螢幕：內容置中、背景鋪滿、按鍵靠兩側；比較方的螢幕（平板）上下留邊
func _fit() -> void:
	var window := get_tree().root
	var wide := float(window.size.x) / maxf(window.size.y, 1.0) >= 16.0 / 9.0 - 0.01
	var aspect := Window.CONTENT_SCALE_ASPECT_EXPAND if wide else Window.CONTENT_SCALE_ASPECT_KEEP
	if window.content_scale_aspect != aspect:
		window.content_scale_aspect = aspect
	var extra := maxf(get_viewport_rect().size.x - Kit.W, 0.0) / 2.0
	position.x = extra
	pad.margin = minf(extra * 0.75, 170.0)
	pages.controls.set_margin(pad.margin)

# 返回鍵回到哪一頁
func _parent(page: String) -> String:
	return {"controls": "settings", "register": "login"}.get(page, "home")

func _open(page: String) -> void:
	if not signed_in and not bot and not page in ["login", "register"]:
		page = "login"
		pages.login.open(_server, net.identity.user)
	for key in ["login", "register"]:
		if key != page:
			pages[key].clear()
	if screen == "lobby" and page != "lobby" and net.online:
		net.find_match.rpc_id(1, false, "solo")  # 離開大廳就取消排隊，但保持上線
	if page != "local":
		local.stop()
	screen = page
	live = null
	net.match_live = false
	hold.reset()
	if page != "match" and page != "local":  # 對戰的曲子等知道場景再放（_on_started）
		music.play("lobby" if page in ["lobby", "ring", "room", "pick"] else "home")
	if page != "lobby":
		_want_lobby = false
	for key in pages:
		pages[key].visible = key == page
	rematch_panel.visible = false
	arena.visible = false
	arena.reset()
	if page != "dojo":  # 離開對戰或招式示範就釋放角色圖集
		SpriteAtlas.keep([])
	hud.visible = false
	hud.reset()
	result.close()
	replay.close()
	pad.visible = false
	pad.clear()
	emote.reset()
	ring_bar.visible = false
	arena.show_marker = true
	_refresh_home()

func _refresh_home(problem := "") -> void:
	var home: Control = pages.home
	home.nickname = net.identity.nickname
	home.avatar_code = avatar
	home.online = "online" if net.online else ("connecting" if _linked != "" else "offline")
	home.status_text = problem
	popup.my_avatar = avatar

func _notification(what: int) -> void:
	# 切到背景時聲音停住，回來接著播
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		Audio.set_background(get_tree(), true)
	elif what in [NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN]:
		Audio.set_background(get_tree(), false)
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:  # Android 返回鍵
		if popup != null and popup.visible or screen in ["match", "watch"]:
			return
		if screen == "result":
			if rematch_panel.visible:
				_leave_result()
			return
		if screen == "ring":
			_leave_ring()
		elif screen == "room":
			_leave_room()
		elif screen == "pick":
			_leave_pick()
		elif screen == "replay":
			_leave_replay()
		elif screen == "local":
			local.back()
		elif screen in ["home", "login"]:
			get_tree().quit()
		else:
			_open(_parent(screen))

func set_items(on: bool) -> void:
	items_on = on
	pages.lobby.set_items(on)
	arena.sfx.play("select")
	_store()

func _pick(code: String) -> void:
	if code == partner:  # 兩隻不能重複：原本的先發改當接替
		partner = character
	character = code
	_keep_apart()
	_send_team()

# 雙人換角選角：點接替 = 兩隻對調，點沒選的 = 換掉接替
func _pick_team(code: String) -> void:
	if code == character:
		return
	if code == partner:
		_pick(code)
		return
	partner = code
	_send_team()

func _keep_apart() -> void:
	if partner == character:
		partner = Sim.CHARS[1] if Sim.CHARS[0] == character else Sim.CHARS[0]

func _send_team() -> void:
	pages.home.select(character)
	arena.sfx.play("select")
	net.character = character
	if screen == "pick":
		pages.pick.choose(character, partner)
		net.select_char.rpc_id(1, pages.pick.info.serial, character, partner)
	elif net.online:
		net.set_character.rpc_id(1, character)
		net.set_partner.rpc_id(1, partner)
	_store()

# ---- 連線 ----

# 按「戰鬥」：已上線就直接進大廳，否則先連線
func _battle() -> void:
	arena.sfx.play("go")
	if not signed_in and not bot:
		_open("login")
		return
	_refused = false
	if net.online and _linked == _link_key():
		_open("lobby")
		return
	_want_lobby = true
	_join()

func _link_key() -> String:
	return "%s|%s" % [_server, net.identity.nickname]

func _join() -> void:
	_linked = _link_key()
	var to := Net.parse_server(_server)
	pages.lobby.reset()
	popup.show_invite({})
	net.character = character
	if to.is_empty() or net.join(to[0], to[1]) != OK:
		net.leave()
		if live == null:  # 重連中（例如剛好沒有網路）稍後再試就好
			_on_refused("伺服器位址格式錯誤")
		return
	_refresh_home()

# 開著 App 就保持上線，別人才看得到、邀得到；改了位址或暱稱就用新的重連
func _stay_online() -> void:
	if bot or _refused or live != null or not signed_in:
		return
	if _linked != _link_key():
		_join()

func _on_lobby(players: Array, me: Dictionary) -> void:
	if live != null and live.lost_at != 0:  # 連回來了但沒有座位：那一場已經結束
		_open("lobby")
		if pages.lobby._notice.is_empty():  # 伺服器沒有說原因（例如重開過）
			pages.lobby.show_notice("這場對戰已經結束")
	pages.lobby.update(players, me)
	pages.home.others = maxi(players.size() - 1, 0)
	popup.show_invite(me.invite)
	var team := [me.id, character, partner]
	if (me.char != character or me.partner != partner) and team != _team_sent:  # 連線途中換過角色；同一組只補送一次
		_team_sent = team
		net.set_character.rpc_id(1, character)
		net.set_partner.rpc_id(1, partner)
	if me.avatar != avatar:
		net.set_avatar.rpc_id(1, avatar)
	if screen == "home" and _want_lobby:
		_open("lobby")
	elif screen in ["login", "register"]:
		_open("home")
	_refresh_home()
	_apply_ring(me.get("ring", {}))
	_apply_room(me.get("room", {}))
	if bot and not _bot_room.is_empty():
		_bot_in_room(me)
		return
	if bot and not _bot_ring.is_empty():
		_bot_queue(me)
		return
	if bot and not _bot_played:
		if screen == "home" and popup.visible:
			print("test: invite on home")
		_bot_lobby(players, me)

func _on_lost(text: String) -> void:
	_linked = ""
	popup.show_invite({})
	_drop_ring()
	if live != null and screen == "match":  # 對戰中：停在原地重連，不回首頁
		live.lose(Time.get_ticks_msec())
		pad.clear()
		hold.show_state(live)
		if bot:
			print("test: lost link")
		return
	_retry_at = Time.get_ticks_msec() + RETRY_MS
	_offline(text + ("，稍後自動重連" if signed_in else ""))

func _on_refused(text: String) -> void:
	_refused = true
	_linked = ""
	_drop_ring()
	popup.show_invite({})
	_offline(text)

# ---- 登入 ----

# 登入過的裝置自動登入，失敗就留在登入頁
func _open_login() -> void:
	_open("login")
	pages.login.open(_server, net.identity.user)
	if net.identity.user != "" and not _server.is_empty() and not _refused:
		pages.login.set_busy()
		_join()

func _open_register() -> void:
	var from: Control = pages.login
	var where: String = from.address.text
	_open("register")
	pages.register.open(where)

func _sign_in(address: String, user: String, password: String, server_password: String, page: String) -> void:
	if Net.parse_server(address).is_empty():
		pages[page].fail_text("伺服器位址格式錯誤")
		return
	_server = address
	_refused = false
	pages[page].set_busy()
	await get_tree().process_frame
	await get_tree().process_frame  # 讓字先畫出來，產生金鑰和算密碼會卡一下
	if screen != page or not pages[page]._busy:  # 這時按了取消
		return
	net.identity.key()  # 先產生好，不要佔到連線驗證的時限
	if page == "register":
		net.identity.register(user, password, server_password)
	elif not password.is_empty():
		net.identity.login(user, password)
	_join()

func _cancel_sign_in() -> void:
	net.leave()
	net.identity.forget_attempt()
	_refused = true
	_linked = ""
	pages[screen].fail_text("")

func _on_accepted(_user: String, _nickname: String) -> void:
	signed_in = true
	_linked = _link_key()  # 暱稱以伺服器的為準
	_store()

func _on_login_needed(why: String, wait: int) -> void:
	net.identity.forget_attempt()  # 不對的密碼不要留著，下次連線才不會自動再送、多算一次輸錯
	if bot:
		_offline("沒有登入成功（%s）" % why)
		return
	signed_in = false
	_refused = true
	_linked = ""
	popup.show_invite({})
	if local.session != null:  # 單機打到一半不打斷，離開時會回到登入頁
		return
	if not screen in ["login", "register"]:
		_open("login")
		pages.login.open(_server, net.identity.user)
	pages[screen].fail(why, wait)

func _logout() -> void:
	net.leave()
	net.identity.logout()
	signed_in = false
	_linked = ""
	_drop_ring()
	popup.show_invite({})
	pages.login.user.text = ""
	_open_login()

# 自動化測試：第一次用暱稱當帳號註冊；拋棄式身分用亂數帳號
func _sign_in_bot(args: PackedStringArray) -> void:
	var nickname := _arg(args, "--name", "測試員")
	if net.identity.user.is_empty():
		if OS.get_environment("NAIJIA_IDENTITY").is_empty():
			net.identity = Identity.guest(nickname, _arg(args, "--password", ""))
		else:
			net.identity.register(nickname, "test-password", _arg(args, "--password", ""))
	net.identity.set_nickname(nickname)
	_open("home")

# 設定、按鍵、招式示範和單機對戰離線也能用，不用趕人；其他頁面回首頁
func _offline(text: String) -> void:
	if bot:
		printerr("test: " + text)
		get_tree().quit(1)
	if screen in ["login", "register"]:
		net.identity.forget_attempt()
		pages[screen].fail_text(text)
		return
	if local.session == null and not screen in ["settings", "controls", "dojo", "local_setup"]:  # 單機對戰（含它的重播）不受斷線影響
		_open("home")
	_refresh_home(text)

# ---- 擂台 ----

# 在擂台裡就停在擂台頁或觀看畫面；離開了回大廳。自己上場時照一般對戰流程
func _apply_ring(info: Dictionary) -> void:
	_ring = info
	pages.ring.update(info)
	ring_bar.ring = info
	if live != null or screen in ["match", "result", "replay"]:  # 看重播時不要被名單更新打斷
		return
	if info.is_empty():
		_watch = null
		if screen in ["ring", "watch"]:
			_open("lobby")
	elif not screen in ["ring", "watch"]:
		_open("ring")

func _drop_ring() -> void:
	_ring = {}
	_room = {}
	_watch = null

func _leave_ring() -> void:
	if net.online:
		net.ring_leave.rpc_id(1)
	else:
		_drop_ring()
		_open("home")

func _on_watch(info: Dictionary) -> void:
	_watch = RingWatch.new(info)
	_watch_left = 0
	if screen == "watch":  # 上一場剛看完或中途重拿狀態
		_enter_watch()
	if bot:
		print("test: watching frame=%d" % info.frame)

func _enter_watch() -> void:
	_open("watch")
	var chars: Array = _watch.chars
	Kit.keep_portraits(chars)
	arena.side = 0
	arena.show_marker = false
	arena.stage = _watch.stage
	arena.visible = true
	music.play(Music.STAGES[_watch.stage % Music.STAGES.size()])
	hud.side = -1
	hud.names = _watch.names
	hud.ping_ms = net.ping_ms
	hud.visible = true
	ring_bar.visible = true
	_show(_watch.sim.snapshot())

func _step_watch() -> void:
	if _watch == null:
		if screen == "watch":
			_open("ring")
		return
	if screen == "ring" and _watch.winner == -2:
		_enter_watch()
	var moved: bool = _watch.tick()
	ring_bar.hold = _watch.hold
	if moved and screen == "watch":
		_show(_watch.sim.snapshot())
	if _watch.winner == -2:
		return
	if _watch_left == 0:  # 剛播到結尾
		_watch_left = Time.get_ticks_msec() + (WATCH_END_MS if screen == "watch" else 0)
		if not _watch.reason.is_empty():
			pages.lobby.show_notice(_watch.reason)
		if bot:
			var f: Array = _watch.sim.fighters
			print("test: watch ended winner=%d hp=%s" % [_watch.winner, [f[0].hp, f[1].hp]])
			_bot_saw_end()
	elif Time.get_ticks_msec() >= _watch_left:
		_watch = null

# ---- 對戰房間 ----

# 在房間裡就停在房間頁；開打、看結算時不打斷，打完會回來
func _apply_room(info: Dictionary) -> void:
	_room = info
	pages.room.update(info)
	if live != null or screen in ["match", "result", "replay"]:
		return
	if info.is_empty():
		if screen == "room":
			_open("lobby")
	elif screen != "room":
		_open("room")

func _leave_room() -> void:
	if net.online:
		net.room_leave.rpc_id(1)
	else:
		_drop_ring()
		_open("home")

# ---- 選角 ----

# 快速配對、邀請、再戰湊到人之後，開打前的那一頁
func _on_select(info: Dictionary) -> void:
	if info.has("closed"):
		if bot:
			print("test: pick closed")
		if screen == "pick":
			_open("lobby")
			pages.lobby.show_notice(info.closed)
		return
	var fresh: bool = screen != "pick" or pages.pick.info.get("serial") != info.serial
	if fresh:
		_rematch = {}
		popup.show_invite({})
		character = info.chars[info.side][0]
		partner = info.chars[info.side][1]
		_open("pick")
		arena.sfx.play("go")
	pages.pick.update(info)
	if bot and fresh:
		print("test: pick side=%d mode=%s" % [info.side, info.mode])
		net.select_lock.rpc_id(1, info.serial)

func _leave_pick() -> void:
	if net.online:
		net.select_leave.rpc_id(1, pages.pick.info.serial)
	_open("lobby" if net.online else "home")

# ---- 對戰 ----

func _on_started(s: int, chars: Array, stage: int, items: int) -> void:
	_watch = null  # 換自己上場了
	_enter_match(s, chars, stage, hud.names, items)
	_show(live.session.sim.snapshot())
	print("test: started side=%d" % s)

func _enter_match(s: int, chars: Array, stage: int, names: Array, items := 0) -> void:
	_open("match")
	Kit.keep_portraits(chars[0] + chars[1] if chars[0] is Array else chars)
	_round += 1
	_bot_played = true
	popup.show_invite({})
	side = s
	arena.side = s
	arena.stage = stage
	arena.visible = true
	music.play(Music.STAGES[stage % Music.STAGES.size()])
	live = ClientMatch.new(s, chars, items, net.computers)
	recorder = Recorder.new(live.session.sim.save_state())
	pad.duo = live.session.sim.duo()
	pad.swap_ready = 1.0
	hud.side = s
	hud.names = names
	arena.names = names
	hud.visible = true
	pad.visible = true
	emote.visible = true

func _on_suspended(away: int, left_ms: int, chances: Array) -> void:
	if live == null:
		return
	live.suspend(away, left_ms, chances, Time.get_ticks_msec())
	pad.clear()
	hold.show_state(live)
	if bot:
		print("test: suspended away=%d" % away)

# 接回對戰。畫面還在就原地繼續；App 重開過（人在首頁）就整個重建
func _on_resumed(info: Dictionary) -> void:
	if live == null or screen != "match":
		_enter_match(info.side, info.chars, info.stage, info.names)
	hud.names = info.names
	arena.names = info.names
	live.resume(info, Time.get_ticks_msec())
	recorder.restart(info.frame, info.state)
	pad.clear()
	_show(live.session.sim.snapshot())
	hold.names = info.names
	hold.chars = arena.snap.chars
	hold.show_state(live)
	if bot:
		print("test: resumed frame=%d countdown=%d sum=%d" % [info.frame, info.countdown_ms, live.session.sim.checksum()])

func _show(shot: Dictionary) -> void:
	_bot_item_seen = _bot_item_seen or shot.item.phase > 0
	if bot and arena.snap.has("f"):
		for i in shot.f.size():
			if shot.f[i].act == "swap" and arena.snap.f[i].act != "swap":
				_bot_swaps += 1
	arena.show_state(shot)
	hud.show_state(shot)

func _on_inputs(seat: int, first: int, inputs: PackedByteArray, has: int, advantage: int) -> void:
	if live != null:
		live.session.receive(seat, first, inputs, has, advantage)

func _on_corrected(at: int, state: Dictionary) -> void:
	if live != null:
		recorder.follow(live.session)  # 修正會把一段輸入填 0，先記下確定的部分
		if at >= 0 and at <= live.session.local.size():  # 和 resync() 接受的範圍一樣
			recorder.corrected(at, state)
		live.session.resync(at, state)

func _on_ended(winner: int, reason: String, state: Dictionary) -> void:
	if not state.is_empty() and screen == "match":  # 最後畫面以伺服器為準
		var last := Sim.new()  # 伺服器送來的是內部單位，換成畫面用的像素
		last.load_state(state)
		_show(last.snapshot())
	if winner == Net.OUT:  # 斷線太久被淘汰，其他人還在打：回房間等
		_room_note(reason)
		return
	if bot:
		var hp: Array = state.f.map(func(f): return f.hp) if not state.is_empty() else []
		print("test: ended winner=%d hp=%s" % [winner, hp])
		print("test: items %s" % ("seen" if _bot_item_seen else "none"))
		if pad.duo and not state.is_empty():  # 輸家兩隻都倒過 = 中間換上過一次
			var loser: Dictionary = state.f[1 - winner] if winner >= 0 else state.f[0]
			print("test: duo swaps=%d ko=%d" % [_bot_swaps, int(loser.hp == 0 and loser.bench_hp == 0)])
		if live != null:
			print("test: side=%d ping=%dms frame=%d %s" % [side, net.ping_ms, live.session.frame, live.session.stats()])
		if not _bot_ring.is_empty():
			_bot_saw_end()
		elif not _bot_room.is_empty():
			_bot_games -= 1
		elif _bot_invite.is_empty() and not _bot_accept:
			_quit()
			return
	if screen != "match":
		return
	recorder.finish(live.session, state, reason.is_empty())
	screen = "result"
	live = null
	hold.reset()
	music.play("")  # 讓勝負的聲音聽得清楚
	_rematch = {}
	pad.visible = false
	pad.clear()
	emote.reset()
	var ended_round := _round
	var last_shot: Dictionary = hud.snap
	var outcome := "draw" if winner == -1 else ("win" if winner == side else "lose")
	var show_it := not last_shot.is_empty()
	var rival := _rival(winner, last_shot)
	if show_it and not bot:
		for i in [side, rival]:
			Result.warm(last_shot.chars[i], "win" if i == winner else "lose")
	await get_tree().create_timer(1.7 if reason.is_empty() else 0.1).timeout  # 先看完 K.O.
	if screen != "result" or _round != ended_round:
		return
	if show_it:
		var who := func(i: int) -> Dictionary:
			var code: String = last_shot.chars[i]
			return {"code": code, "name": hud.names[i] if str(hud.names[i]) != "" else Kit.NAMES[code]}
		result.ranks = _ranks(last_shot, winner) if last_shot.f.size() > 2 else []
		result.play(outcome, who.call(side), who.call(rival), "%d : %d" % [last_shot.f[side].wins, last_shot.f[rival].wins], arena.stage, 2.2 if bot else 6.5)
		arena.sfx.voice(last_shot.chars[side], "win" if outcome == "win" else "lose")
		var clips: Array = recorder.clips()
		_panel = [winner, side, last_shot.chars, hud.names.duplicate()]
		rematch_panel.replay_button.visible = not clips.is_empty()
		if not clips.is_empty():
			# 之後有再戰面板（上面也有重播鈕）就不拖長演出，免得吃掉再戰的時限
			result.offer_replay(_open_replay.bind(clips, reason), _rematch.is_empty())
			if bot and "--test-replay" in OS.get_cmdline_user_args():
				_open_replay.call_deferred(clips, reason)
		get_tree().create_timer(0.4).timeout.connect(func():  # 已經被演出蓋住，不用再畫
			if screen == "result" and _round == ended_round:
				arena.visible = false
				hud.visible = false
				SpriteAtlas.keep([]))
		await result.finished
	if screen != "result" or _round != ended_round:
		return
	if not _rematch.is_empty():  # 可以再戰：演出停在最後一格，上面疊再戰面板
		result.drop_replay()  # 面板上自己有一顆
		rematch_panel.open(winner, side, last_shot.chars, hud.names, _rematch)
		_after_rematch_change()
		return
	if screen != "result" or _round != ended_round:
		return
	_leave_result(reason)

# 結算畫面右邊站誰：單挑是對手；大亂鬥是贏家，自己贏（或平手）就是名次最前面的另一人
func _rival(winner: int, shot: Dictionary) -> int:
	if shot.is_empty() or shot.f.size() == 2:
		return 1 - side
	if winner >= 0 and winner != side:
		return winner
	var places := Sim.ranking(shot.f, winner)
	var others := range(shot.f.size()).filter(func(i): return i != side)
	return others[0] if places[others[0]] <= places[others[1]] else others[1]

func _ranks(shot: Dictionary, winner: int) -> Array:
	var places := Sim.ranking(shot.f, winner)
	var rows := range(shot.f.size()).map(func(i): return {"place": places[i], "wins": shot.f[i].wins, "color": Kit.SEATS[i], "me": i == side,
		"name": hud.names[i] if i < hud.names.size() and str(hud.names[i]) != "" else Kit.NAMES[shot.chars[i]]})
	rows.sort_custom(func(a, b): return a.place < b.place)
	if bot:
		print("test: ranks %s" % [rows.map(func(r): return r.place)])
	return rows

func _room_note(text: String) -> void:
	_open("room" if not _room.is_empty() else "lobby")
	pages.lobby.show_notice(text)
	pages.room.show_notice(text)
	if bot:
		print("test: out %s" % text)

func _on_rematch(info: Dictionary) -> void:
	if not screen in ["result", "replay"]:
		return
	if info.has("closed"):
		_rematch.closed = info.closed
	else:
		_rematch = info
		_rematch.got = Time.get_ticks_msec()
	if rematch_panel.visible:
		rematch_panel.update(info)
		_after_rematch_change()

# 對方不打了：讓人看一下原因，再回大廳
func _after_rematch_change() -> void:
	if bot:
		_bot_result()
		return
	if not _rematch.has("closed"):
		return
	var ended_round := _round
	await get_tree().create_timer(2.5).timeout
	if screen == "result" and _round == ended_round:
		_leave_result(_rematch.closed)

func _leave_result(note := "") -> void:
	if not _rematch.is_empty() and not _rematch.has("closed") and net.online:
		net.rematch.rpc_id(1, _rematch.serial, false)
		net.flush()
	_rematch = {}
	_open(("room" if not _room.is_empty() else ("lobby" if _ring.is_empty() else "ring")) if net.online else "home")
	if not note.is_empty():
		pages.lobby.show_notice(note)
		pages.room.show_notice(note)
	if bot and not _bot_room.is_empty():
		print("test: back in room")
		if _bot_games <= 0:
			_quit()
		else:  # 大廳狀態在結算時就送來了，不會再送一次
			_bot_in_room({"room": _room})
	elif bot and _bot_ring.is_empty():  # 擂台的測試客戶端打完還要排隊
		print("test: back in lobby")
		_quit()

func _on_emote(from: int, id: int) -> void:
	if live == null:
		return
	emote.show_bubble(from, id)
	arena.sfx.play("select")
	if bot:
		print("test: emote from=%d id=%d" % [from, id])

func _physics_process(_delta: float) -> void:
	if hud == null:
		return
	if Time.get_ticks_msec() >= _retry_at:
		_retry_at = Time.get_ticks_msec() + 500
		_stay_online()
	hud.ping_ms = -1 if local.session != null else net.ping_ms
	pages.lobby.ping_ms = net.ping_ms
	if live == null:
		if screen != "match":
			_step_watch()
		return
	multiplayer.poll()  # 先收對手的輸入再模擬，少一個 frame 的延遲
	if live == null:  # poll 期間比賽可能結束了
		return
	var now := Time.get_ticks_msec()
	hold.chars = arena.snap.chars
	hold.names = hud.names
	if live.lost_at != 0:
		_reconnect(now)
		return
	var bits: int = pad.take()
	if bot:
		bits = _bot_input()
		if live.session.frame >= 60 and live.session.frame < 90:  # 故意狂按，伺服器只該放行一次
			net.send_emote.rpc_id(1, side)
	var was_paused: bool = live.paused()
	live.tick(bits, now)
	if was_paused and not live.paused():
		arena.sfx.play("go")
	hold.show_state(live)
	var session: RefCounted = live.session
	net.send(session.outgoing())  # 停下來等對手或暫停時也要送，伺服器才知道人還在
	var report: Array = session.checksum_report()
	if not report.is_empty():
		net.report_checksum.rpc_id(1, report[0], report[1])
	net.flush()
	recorder.follow(session)
	var shot: Dictionary = session.sim.snapshot()
	_show(shot)
	pad.stocks = Sim.stocks(shot.f[side].meter)
	pad.show_cooldowns(shot.chars[side], shot.f[side])
	if pad.duo:
		pad.swap_ready = 0.0 if shot.f[side].bench_hp <= 0 else 1.0 - float(shot.f[side].swap_cd) / Sim.SWAP_CD
	pad.refresh()

func _reconnect(now: int) -> void:
	hold.show_state(live)
	if live.gave_up(now):
		live = null
		net.leave()
		_linked = ""
		_offline("連線中斷，這場沒能接回")
	elif live.should_try(now):
		net.leave()
		_join()

# ---- 精彩重播 ----

# 從結算畫面或再戰面板按「精彩重播」
func _open_replay(clips: Array, reason: String) -> void:
	if screen != "result":
		return
	screen = "replay"
	_after_replay = reason
	rematch_panel.visible = false
	result.skip()  # 讓結算流程自己結束
	result.visible = false  # 停在最後一格，看完重播還要墊在再戰面板下面
	arena.visible = true
	hud.visible = true
	music.play(Music.STAGES[arena.stage % Music.STAGES.size()])
	replay.open(recorder, clips, _panel[3])
	if bot:
		var titles := PackedStringArray()
		for c in clips:
			titles.append(c.title)
		print("test: replay clips=%d %s bytes=%d" % [clips.size(), ",".join(titles), recorder.memory_bytes()])
		while replay.playing():
			await get_tree().process_frame
		print("test: replay done")
		_leave_replay()

# 還能再戰就回到再戰面板，否則回大廳
func _leave_replay() -> void:
	if local.session != null:  # 電腦對戰的重播看完回選角頁
		_open("local_setup")
		return
	if _rematch.is_empty() or _rematch.has("closed"):
		_leave_result(_rematch.get("closed", _after_replay))
		return
	screen = "result"
	replay.close()
	arena.visible = false
	hud.visible = false
	SpriteAtlas.keep([])
	music.play("")
	result.visible = true
	var info := _rematch.duplicate()
	info.left_ms = maxi(info.left_ms - (Time.get_ticks_msec() - info.got), 0)
	result.drop_replay()  # 面板上自己有一顆
	rematch_panel.open(_panel[0], _panel[1], _panel[2], _panel[3], info)
	_after_rematch_change()

# ---- 自動化測試 ----

# 結算面板：還有次數就按再戰，否則回大廳
func _bot_result() -> void:
	if _rematch.has("closed"):
		_leave_result()
	elif _rematch.mine or _bot_voted == _rematch.serial:  # 按過了，等對手
		return
	elif _bot_rematches <= 0:
		_leave_result()
	else:
		_bot_rematches -= 1
		_bot_voted = _rematch.serial
		print("test: rematch records=%s" % [_rematch.records])
		net.rematch.rpc_id(1, _rematch.serial, true)

# 先停掉聲音、讓音訊執行緒放手再結束，引擎才不會回報資源沒釋放
func _quit() -> void:
	Audio.background = true
	get_tree().call_group(Audio.GROUP, "stop")
	await get_tree().create_timer(0.2).timeout
	get_tree().quit(0)

# 擂台：沒在裡面就開一個或加入；排隊和對戰都交給伺服器
func _bot_queue(me: Dictionary) -> void:
	if not me.ring.is_empty():
		print("test: ring pos=%d size=%d streak=%d" % [RingPage.position_of(me.ring), me.ring.queue.size(), me.ring.streak])
	elif _bot_ring_seen >= 2:
		print("test: left ring")
		_quit()
	elif _bot_ring == "open" and me.rings.is_empty():
		net.ring_open.rpc_id(1, _bot_items)
	elif _bot_ring == "join" and not me.rings.is_empty() and not _bot_asked:
		_bot_asked = true
		net.ring_join.rpc_id(1, me.rings[0].id)

# 房間：房主等人到齊、補好電腦、大家準備好就開始；其他人進房按準備
func _bot_in_room(me: Dictionary) -> void:
	if me.room.is_empty():
		if _bot_room == "open":
			net.room_open.rpc_id(1, "melee", _bot_items)
		else:
			var open_rooms: Array = me.rooms.filter(func(r): return not r.full and not r.fighting and _bot_host in ["", r.host])
			if not open_rooms.is_empty():
				net.room_join.rpc_id(1, open_rooms[0].id)
		return
	if screen != "room" or me.room.fighting or _bot_games <= 0:
		return
	if _bot_room != "open":
		if not me.room.members.filter(func(m): return m.me)[0].ready:
			net.room_ready.rpc_id(1, true)
	elif me.room.members.size() == _bot_people:
		if not _bot_cpu.is_empty() and me.room.cpu.is_empty():
			net.room_cpu.rpc_id(1, _bot_cpu, "")
		elif me.room.problem == "":
			net.room_start.rpc_id(1)

# 打完或看完一場；第二場之後離開
func _bot_saw_end() -> void:
	_bot_ring_seen += 1
	if _bot_ring_seen == 2:
		await get_tree().create_timer(1.0).timeout
		net.ring_leave.rpc_id(1)

# 依參數邀請、接受，或走快速配對
func _bot_lobby(players: Array, me: Dictionary) -> void:
	if _bot_accept:
		if not me.invite.is_empty() and me.invite.incoming:
			net.answer_invite.rpc_id(1, me.invite.serial, true)
	elif _bot_invite.is_empty():
		if not _bot_asked:
			_bot_asked = true
			net.find_match.rpc_id(1, true, _bot_mode, _bot_items)
	elif me.invite.is_empty():
		for p in players:
			if p[1] == _bot_invite and not p[3]:
				net.invite_player.rpc_id(1, p[0], _bot_mode, _bot_items)

# 0 號走近後連續出招（會用到大招），1 號站著偶爾防禦；雙人模式雙方偶爾換人
func _bot_input() -> int:
	if live.session.sim.melee():
		if _bot_brain == null or _bot_brain.side != side:
			_bot_brain = Bot.new("hard", side + 1, side)
		return _bot_brain.bits(live.session.sim)
	if pad.duo and live.session.frame % 400 >= 300 and live.session.frame % 400 < 303:
		return Sim.SWAP
	if side != 0:
		return Sim.RIGHT if live.session.frame % 90 < 12 else 0
	if absf(arena.snap.f[1].x - arena.snap.f[0].x) > 150.0:
		return Sim.RIGHT
	if arena.snap.f[0].meter >= Sim.METER_STOCK and live.session.frame % 20 < 3:
		return Sim.ULT
	return Sim.KICK if live.session.frame % 40 < 6 else 0
