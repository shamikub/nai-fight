# 連線層：伺服器負責大廳（名單、邀請、配對）、立刻轉發輸入、跑權威模擬；手機端用 rollback.gd 預測與回滾。
# 對戰中的輸入走 unreliable（靠封包內的冗餘輸入補掉包），其餘走 reliable。
# 手機走 ENet（UDP），瀏覽器走 WebSocket；訊息和驗證完全相同，見 docs/protocol.md。
extends Node

const Sim := preload("res://scripts/sim.gd")
const Match := preload("res://scripts/match.gd")
const Gate := preload("res://scripts/auth/gate.gd")
const Records := preload("res://scripts/records.gd")
const Rings := preload("res://scripts/rings.gd")
const Rooms := preload("res://scripts/rooms.gd")
const Bot := preload("res://scripts/local/bot.gd")
const Kit := preload("res://scripts/ui/kit.gd")
const ServerPeer := preload("res://scripts/server_peer.gd")
const SpectateFeed := preload("res://scripts/spectate_feed.gd")
const Emote := preload("res://scripts/ui/emote.gd")
const ServerStats := preload("res://scripts/server_stats.gd")
const DEFAULT_PORT := 7777
const DEFAULT_SERVER := "res://data/default_server.txt"  # 不進 repo
const PROTOCOL := 19
const STAGES := 6
# 斷線重連：對戰中斷線先暫停、保留座位給同一把金鑰，超時才判輸
const SILENCE_PAUSE_MS := 2000  # 對戰中這麼久沒送輸入就暫停
const FIRST_INPUT_MS := 8000    # 開打或接回後的第一個輸入：手機可能正在讀角色圖，寬限久一點
const HOLD_MS := 10000          # 一次最多等這麼久
const MAX_DROPS := 3            # 每人每場可以斷線幾次，再多一次直接判輸
const MAX_AWAY_MS := 20000      # 每人每場斷線時間合計上限
const RESUME_MS := 3000         # 恢復前的倒數
const BOTH_GONE_MS := 1000      # 雙方時限差不到這麼多（同時斷線）就算平手
const MISSED_MS := 60000        # 判決時不在線上的人，這段時間內連回來會被告知結果
const MATCH_SILENCE_MS := 3000.0  # 客戶端對戰中這麼久沒收到任何東西就重連（要比伺服器的保留時間短很多）
const PING_EVERY_MS := 500
const SILENCE_MS := 8000.0      # WebSocket 在選單時：這麼久沒收到 pong 就當作斷線（ENet 自己會判斷）
const EMOTE_GAP_MS := 2500    # 伺服器限頻；比手機端冷卻短一點，容許網路抖動
const INVITE_TIMEOUT_MS := 30000
const POLL_USEC := 500          # 伺服器主迴圈每圈睡多久：有人對戰
const IDLE_POLL_USEC := 6900    # 沒人對戰（引擎的預設值）
const SPECTATE_EVERY := 2       # 每幾個 physics tick 送一次觀戰快照（30 Hz）
const REMATCH_TIMEOUT_MS := 25000  # 含結束後約 8 秒的 K.O. 和勝負演出
const PICK_MS := 20000            # 選角頁：時間到就用目前的角色自動鎖定
const LOBBY_EVERY_MS := 50  # 大廳狀態最多多久廣播一次
const MODES := ["solo", "duo"]   # 單挑、雙人換角
const OPEN_MODES := ["solo", "duo"]
const RING_FEED_EVERY := 3  # 每幾個 physics tick 送一次確定的按鍵給排隊的人
const IN_RING := "請先離開擂台"
const IN_ROOM := "請先離開房間"
const OUT := -3               # ended 的 winner：你被淘汰了，其他人還在打

signal status(text: String)
signal match_started(side: int, chars: Array, stage: int, items: int)  # items：道具順序的種子，0 = 沒有道具
signal inputs_received(seat: int, first: int, inputs: PackedByteArray, has: int, advantage: int)
signal state_corrected(frame: int, state: Dictionary)
signal match_ended(winner: int, reason: String, state: Dictionary)
signal match_suspended(away: int, left_ms: int, chances: Array)
signal match_resumed(info: Dictionary)
signal emote_received(side: int, id: int)
signal connection_lost(text: String)
# 畫面要用的介面（大廳頁、邀請彈窗只需要這些）：
# 上線 join(位址, 埠)（位址是 ws:// 或 wss:// 開頭就走 WebSocket）、下線 leave()；連上並通過驗證就列入名單，不必停在大廳頁。
# 送給伺服器（.rpc_id(1, …)）：invite_player(peer id, 模式, 有沒有道具)、answer_invite(編號, 接受)、
#   cancel_invite(編號)、set_character(代號)、set_partner(代號)、set_avatar(代號)、find_match(開或關, 模式, 有沒有道具)
# players: [[peer id, 暱稱, ID 短碼, 對戰中, 頭貼]]（含自己）
# me: {"id", "char", "partner"（雙人換角的接替角色）, "avatar", "waiting",
#      "invite": {} 或 {"serial", "incoming", "name", "tag", "mode", "items", "avatar", "left_ms"}}
signal lobby_changed(players: Array, me: Dictionary)
signal notice(text: String)
# 打完後的再戰：{"serial", "mine", "theirs", "left_ms", "records": [自己, 對手]} 或 {"closed": 原因}
# 回覆用 rematch.rpc_id(1, serial, 要不要)。players 第 6 欄是戰績 [勝, 敗, 平]。
signal rematch_changed(info: Dictionary)
# 湊到對手後的選角頁：{"serial", "side", "mode", "items", "left_ms", 依 side 排的 "chars": [[先發, 接替], …], "locked", "names", "records"}，
# 或 {"closed": 原因} = 不打了，回大廳。用 select_char、select_lock、select_leave 回覆；都鎖定後照常收到 match_started
signal select_changed(info: Dictionary)
# 擂台：名單在 me.rings（大廳列表）和 me.ring（自己在的那個，沒有是 {}）；排隊中看別人打用下面三個
# 對戰房間：大廳列表在 me.rooms、自己在的那間在 me.room（沒有是 {}），內容見 _room_summary、_room_detail
signal ring_watch_started(info: Dictionary)
signal ring_watch_fed(id: int, first: int, a: PackedByteArray, b: PackedByteArray, hold: Array)
signal ring_watch_ended(id: int, winner: int, reason: String, state: Dictionary)
signal refused(text: String)  # 伺服器不讓這支手機上線（版本、身分）；不要自動重連
# 沒有登入成功（參數見 auth/gate.gd）。連線已關；用 identity.login 或 register 設好帳密再 join 一次
signal login_needed(why: String, wait: int)

var waiting := {}         # 伺服器：等待快速配對的人，[模式, 有沒有道具] -> peer id
var lobby := {}           # 伺服器：在大廳或對戰中的玩家，peer id -> {"char", "partner", "avatar"}
var invites := {}         # 伺服器：邀請編號 -> {"from", "to", "mode", "items", "until"}；每人同時最多牽涉一個
var invite_ms := INVITE_TIMEOUT_MS
var rematches := {}       # 伺服器：剛打完、可以再戰的人，peer id -> {"serial", "peers", "mode", "items", "yes", "until"}
var rematch_ms := REMATCH_TIMEOUT_MS
var selects := {}         # 伺服器：正在選角的人，peer id -> {"serial", "peers", "mode", "items", "locked", "until"}（兩人共用同一個）
var pick_ms := PICK_MS    # 0 = 不選角，湊到就開打（不測選角的測試用）
var records := Records.new()  # 伺服器：戰績
var melee_records := Records.new()  # 大亂鬥分開記
var rings := Rings.new()      # 伺服器：擂台
var rooms := Rooms.new()      # 伺服器：對戰房間
var _lobby_dirty := false
var _lobby_sent := 0
var _serial := 0
var character := "xiao"    # 手機端：選的角色
var _stage := 0
var matches := {}         # 伺服器：在線上的參賽者，peer id -> 那一場（games 的值）
var games := {}           # 伺服器：進行中的場（含暫停中），編號 -> {match, peers（斷線的是 0）, who（玩家 ID）,
                          #   seen, heard, away, until, drops, used, epoch, go_at, emoted, chars, names, stage, mode, items, ring, room,
                          #   cpu（電腦的座位）, gone（各座位：中途淘汰了）}
var hold_ms := HOLD_MS    # 測試時可以縮短
var away_limit_ms := MAX_AWAY_MS
var resume_ms := RESUME_MS
var _missed := {}         # 伺服器：玩家 ID -> {"text", "until"}
var epoch := 0            # 客戶端：第幾次接回；舊的輸入封包用這個分辨
var computers := []       # 客戶端：這一場哪些座位是電腦
var match_live := false   # 客戶端：正在對戰
var _behind := {}         # 伺服器：有新輸入、還沒跑模擬的場，編號 -> 同上
var _unsent := false      # 伺服器：這一圈有 pong 要送
var feed: RefCounted      # 伺服器：觀戰推送（單向）
# 伺服器：滿了就請人稍後再來，不拖慢已經開打的場。預設值的依據見 README「主機規格與人數上限」
var max_matches := _limit("NAIJIA_MAX_MATCHES", 30)
var max_players := _limit("NAIJIA_MAX_PLAYERS", max_matches * 2 + 20)
var stats := ServerStats.new()  # 伺服器：負載統計
var _match_serial := 0
var _ticks := 0
var ping_ms := -1         # 手機端：到伺服器的來回時間
var online := false       # 手機端：已列入線上名單
var _last_ping := 0
var _silent := 0.0        # 客戶端：幾毫秒沒收到 pong
var identity: RefCounted  # 手機端：暱稱與金鑰
var gate: Node = Gate.new()

static func _limit(variable: String, standard: int) -> int:
	var text := OS.get_environment(variable)
	return int(text) if text.is_valid_int() and int(text) > 0 else standard

func _init() -> void:
	gate.name = "Gate"    # 兩端的節點路徑要一致，RPC 才對得上
	add_child(gate)
	gate.login_needed.connect(func(why, wait):
		leave()
		login_needed.emit(why, wait))

# ws_port 是 0 就只收手機。WebSocket 沒有加密，對外要由 HTTPS 代理轉進來（play/）
func start_server(port: int, ws_port := 0, ws_bind := "*") -> Error:
	var peer: MultiplayerPeer
	var enet: ENetMultiplayerPeer
	var err: Error
	if ws_port > 0:
		peer = ServerPeer.new()
		enet = peer.enet
		err = peer.listen(port, ws_port, ws_bind)
	else:
		enet = ENetMultiplayerPeer.new()
		peer = enet
		err = enet.create_server(port, 256)
	if err != OK:
		return err
	multiplayer.server_relay = false  # 玩家之間不需要知道彼此
	if not gate.attach_server(multiplayer):
		peer.close()
		return ERR_CANT_CREATE
	# 戰績放在玩家資料旁邊（Docker 的同一個 volume）
	for book in [[records, "records.json"], [melee_records, "records_melee.json"]]:
		var path: String = gate.store.path().get_base_dir().path_join(book[1])
		if not book[0].open(path):
			printerr("records: 無法讀寫戰績 " + path)
			peer.close()
			return ERR_CANT_CREATE
	multiplayer.multiplayer_peer = peer
	feed = SpectateFeed.new()
	multiplayer.peer_disconnected.connect(_on_peer_left)
	# 斷線要在幾秒內發現，名單和邀請才不會卡著（ENet 預設最久 30 秒）
	multiplayer.peer_connected.connect(func(id):
		if ws_port <= 0 or peer.is_enet(id):
			enet.get_peer(id).set_timeout(32, 3000, 8000))
	Engine.max_fps = 1000000 / POLL_USEC
	_pace()
	print("server listening on udp %d%s" % [port, ", ws %s:%d" % [ws_bind, ws_port] if ws_port > 0 else ""])
	return OK

# 對戰中每圈只睡 0.5 ms，收到封包很快就轉出去，又不會占滿一顆 CPU；沒人對戰時放慢省電
func _pace() -> void:
	OS.low_processor_usage_mode_sleep_usec = IDLE_POLL_USEC if games.is_empty() else POLL_USEC

func join(address: String, port: int) -> Error:
	leave()
	var peer: MultiplayerPeer
	var err: Error
	if address.contains("://"):
		peer = WebSocketMultiplayerPeer.new()
		peer.handshake_timeout = 8.0
		err = peer.create_client(address)
	else:
		peer = ENetMultiplayerPeer.new()
		err = peer.create_client(address, port)
	if err != OK:
		return err
	ping_ms = -1
	_silent = 0.0
	if peer is ENetMultiplayerPeer:
		peer.get_peer(1).set_timeout(32, 3000, 8000)  # 連不上或斷線幾秒內就知道，才能重試
	gate.attach_client(multiplayer, identity, _on_rejected)
	multiplayer.multiplayer_peer = peer
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	return OK

# 登入頁預設的伺服器。網頁版是送出這個網頁的主機；App 是打包時放進去的（見 README「打包 APK」），沒有就空白
static func default_server() -> String:
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("location.host", true))
	return FileAccess.get_file_as_string(DEFAULT_SERVER).strip_edges() if FileAccess.file_exists(DEFAULT_SERVER) else ""

# 玩家填的伺服器位址 -> [位址, 埠]；看不懂就回傳空的。
# 手機填「主機」或「主機:埠」走 UDP；網址（https://…）和網頁版走 WebSocket，路徑是 /ws
static func parse_server(text: String, web := OS.has_feature("web")) -> Array:
	var t := text.strip_edges()
	var scheme := ""
	if t.contains("://"):
		scheme = t.get_slice("://", 0).to_lower()
		t = t.substr(t.find("://") + 3)
	elif web:
		scheme = "https"
		if t == str(JavaScriptBridge.eval("location.host", true)) and str(JavaScriptBridge.eval("location.protocol", true)) == "http:":
			scheme = "http"
	var host := t.get_slice("/", 0)
	if host.is_empty() or host.contains(" ") or not scheme in ["", "http", "https", "ws", "wss"]:
		return []
	if scheme != "":
		var path := t.substr(host.length()).trim_suffix("/")
		return [("wss://" if scheme in ["https", "wss"] else "ws://") + host + ("/ws" if path.is_empty() else path), 0]
	var parts := t.split(":")
	if t.contains("/") or parts.size() > 2 or parts[0].is_empty():
		return []
	if parts.size() == 1:
		return [parts[0], DEFAULT_PORT]
	return [parts[0], int(parts[1])] if parts[1].is_valid_int() and int(parts[1]) in range(1, 65536) else []

func leave() -> void:
	for pair in [[multiplayer.connected_to_server, _on_connected], [multiplayer.connection_failed, _on_failed],
			[multiplayer.server_disconnected, _on_server_gone]]:
		if pair[0].is_connected(pair[1]):
			pair[0].disconnect(pair[1])
	if _linked():
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	online = false
	match_live = false
	ping_ms = -1

# 有真的網路連線（沒連線時是 OfflineMultiplayerPeer）
func _linked() -> bool:
	var peer := multiplayer.multiplayer_peer
	return peer != null and not peer is OfflineMultiplayerPeer

func _on_connected() -> void:
	status.emit("已連上伺服器，進入大廳…")
	enter_lobby.rpc_id(1, PROTOCOL, character)

func _on_failed() -> void:
	leave()
	connection_lost.emit("連不上伺服器，請確認位址和防火牆")

func _on_rejected(reason: String) -> void:
	leave()
	refused.emit(reason)

func _on_server_gone() -> void:
	leave()
	connection_lost.emit("和伺服器的連線中斷")

# ---- 伺服器 ----

@rpc("any_peer", "call_remote", "reliable")
func enter_lobby(version: int, choice: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if version != PROTOCOL:
		refuse.rpc_id(id, Gate.OUTDATED)
		return
	if lobby.has(id) or not gate.players.has(id) or not choice in Sim.CHARS:
		return
	for other in lobby.keys():  # 同一把金鑰重連（例如斷網後）：舊連線移出名單
		if gate.players.has(other) and gate.players[other].id == gate.players[id].id:
			_on_peer_left(other)
			if _reachable(other):
				refuse.rpc_id(other, "這個身分在別的地方上線了")
	var seat := _seat_of(gate.players[id].id)
	# 舊連線移出之後才算，斷線重連的人不會被自己擋住；有對戰座位的人一定讓他回來
	if seat.is_empty() and lobby.size() >= max_players:
		refuse.rpc_id(id, "伺服器已滿（%d 人），請稍後再試" % max_players)
		return
	lobby[id] = {"char": choice, "partner": _other_than(choice), "avatar": choice, "player": gate.players[id].id}
	if not seat.is_empty():
		_rejoin(seat[0], seat[1], id)
	else:
		var missed: Dictionary = _missed.get(gate.players[id].id, {})
		if not missed.is_empty() and Time.get_ticks_msec() < missed.until:
			_say(id, missed.text)
	_missed.erase(gate.players[id].id)
	_push_lobby()

# 這個玩家有沒有保留中的對戰座位。回傳 [場, side] 或 []
func _seat_of(player: String) -> Array:
	for m in games.values():
		var side: int = m.who.find(player)
		if side >= 0 and not m.gone[side]:
			return [m, side]
	return []

# 回傳送出 RPC 的大廳玩家；不在大廳、正在對戰或選角回傳 0
func _idle_sender() -> int:
	if not multiplayer.is_server():
		return 0
	var id := multiplayer.get_remote_sender_id()
	return id if lobby.has(id) and not matches.has(id) and not selects.has(id) else 0

@rpc("any_peer", "call_remote", "reliable")
func set_character(choice: String) -> void:
	var id := _idle_sender()
	if id != 0 and choice in Sim.CHARS and choice != lobby[id].char:
		if choice == lobby[id].partner:  # 兩隻不能重複：原本的先發改當接替
			lobby[id].partner = lobby[id].char
		lobby[id].char = choice
		rooms.set_ready(_player(id), false)  # 換了角色要重新準備
		_push_lobby()

# 雙人換角的第二隻
@rpc("any_peer", "call_remote", "reliable")
func set_partner(choice: String) -> void:
	var id := _idle_sender()
	if id != 0 and choice in Sim.CHARS and choice != lobby[id].char and choice != lobby[id].partner:
		lobby[id].partner = choice
		_push_lobby()

static func _other_than(code: String) -> String:
	return Sim.CHARS[1] if Sim.CHARS[0] == code else Sim.CHARS[0]

# 頭貼用角色代號，別人在名單和邀請裡看得到
@rpc("any_peer", "call_remote", "reliable")
func set_avatar(choice: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if lobby.has(id) and choice in Sim.CHARS and lobby[id].avatar != choice:
		lobby[id].avatar = choice
		_push_lobby()

# 快速配對：和下一個也按快速配對，而且模式、有沒有道具都選一樣的人開打
@rpc("any_peer", "call_remote", "reliable")
func find_match(on: bool, mode := "solo", items := true) -> void:
	var id := _idle_sender()
	if id == 0 or not mode in OPEN_MODES:
		return
	if on and _tied_up(id):
		return
	if on:
		_leave_rematch(id)  # 去排隊 = 不再戰了
	var other: int = waiting.get([mode, items], 0)
	if not on:
		_stop_waiting(id)
	elif other != 0 and other != id:
		_pair([other, id], mode, items)
		return
	elif _invite_of(id) == 0:
		_stop_waiting(id)
		waiting[[mode, items]] = id
	_push_lobby()

func _stop_waiting(id: int) -> void:
	for wanted in waiting.keys():
		if waiting[wanted] == id:
			waiting.erase(wanted)

# 邀請者一律是送出這個 RPC 的連線（已通過金鑰驗證），客戶端無法指定成別人
@rpc("any_peer", "call_remote", "reliable")
func invite_player(target: int, mode: String, items := true) -> void:
	var id := _idle_sender()
	if id == 0 or target == id or not mode in MODES:
		return
	if not mode in OPEN_MODES:
		_say(id, "雙人換角尚未開放")
		return
	if not lobby.has(target):
		_say(id, "對方已離線")
		return
	if _tied_up(id):
		return
	_leave_rematch(id)  # 去邀別人 = 不再戰了
	var mine := _invite_of(id)
	if mine != 0:
		if invites[mine].from == target and invites[mine].mode == mode and invites[mine].items == items:  # 同時互邀、選的都一樣：直接開始
			_pair([target, id], mode, items)
		else:
			_say(id, "請先回覆或取消目前的邀請")
		return
	if matches.has(target) or selects.has(target) or rematches.has(target) or _invite_of(target) != 0 or not _ring_of(target).is_empty() or not rooms.of(_player(target)).is_empty():
		_say(id, "對方忙線中")
		return
	_stop_waiting(id)
	_serial += 1
	invites[_serial] = {"from": id, "to": target, "mode": mode, "items": items, "until": Time.get_ticks_msec() + invite_ms}
	_push_lobby()

# 用編號指定要回覆哪一個邀請，晚到的回覆不會接到後來的別人
@rpc("any_peer", "call_remote", "reliable")
func answer_invite(serial: int, yes: bool) -> void:
	var id := _idle_sender()
	if id == 0:
		return
	if not invites.has(serial) or invites[serial].to != id:
		_say(id, "邀請已失效")
		return
	var from: int = invites[serial].from
	if yes:
		_pair([from, id], invites[serial].mode, invites[serial].items)
		return
	invites.erase(serial)
	_say(from, "%s 拒絕了邀請" % gate.players[id].name)
	_push_lobby()

@rpc("any_peer", "call_remote", "reliable")
func cancel_invite(serial: int) -> void:
	var id := _idle_sender()
	if id == 0 or not invites.has(serial) or invites[serial].from != id:
		return
	_say(invites[serial].to, "%s 取消了邀請" % gate.players[id].name)
	invites.erase(serial)
	_push_lobby()

func _invite_of(id: int) -> int:
	for serial in invites:
		if invites[serial].from == id or invites[serial].to == id:
			return serial
	return 0

# 在擂台或房間裡就不能做別的；順便告訴他
func _tied_up(id: int) -> bool:
	var why := IN_RING if not _ring_of(id).is_empty() else (IN_ROOM if not rooms.of(_player(id)).is_empty() else "")
	if why.is_empty():
		return false
	_say(id, why)
	return true

# peers 依座位順序（邀請者是 0 號位），各用自己選的角色。0 = 電腦，等級和角色看 cpu
func _start(peers: Array, mode := "solo", items := true, ring := 0, room := 0, cpu := {}) -> Dictionary:
	var people := peers.filter(func(id): return id != 0)
	for id in people:
		invites.erase(_invite_of(id))
		_stop_waiting(id)
	if games.size() >= max_matches:
		for id in people:
			_say(id, "目前對戰場次已滿（%d 場），請稍後再試" % max_matches)
		_push_lobby()
		return {}
	var chars := []
	var names := []
	var who := []
	var bots := {}  # 座位 -> Bot
	for id in peers:
		if id == 0:
			chars.append(cpu.char if cpu.char != "" else Sim.CHARS.pick_random())
			names.append("%s（電腦）" % Kit.NAMES[chars[-1]])
			who.append("")
			bots[chars.size() - 1] = Bot.new(cpu.level, randi(), chars.size() - 1)
			continue
		chars.append([lobby[id].char, lobby[id].partner] if mode == "duo" else lobby[id].char)
		who.append(gate.players[id].id if gate.players.has(id) else "")
		names.append(gate.players[id].name if gate.players.has(id) else "")
	var item_seed := randi_range(1, 0x7fffffff) if items else 0
	var sim := Sim.new(chars, item_seed)
	sim.freeze = Sim.INTRO_TICKS
	_stage = (_stage + 1) % STAGES
	var now := Time.get_ticks_msec()
	_match_serial += 1
	var each := func(value): return peers.map(func(_p): return value)  # 每個座位一格
	var m := {"match": Match.new(sim, peers.size(), bots), "peers": peers.duplicate(), "mode": mode, "items": items, "id": _match_serial, "chars": chars,
		"told": {}, "seen": each.call(now), "heard": each.call(false), "stage": _stage,
		"away": each.call(0), "until": each.call(0), "drops": each.call(0), "used": each.call(0), "epoch": 0, "go_at": 0,
		"emoted": each.call(-EMOTE_GAP_MS), "ring": ring, "fed": 0, "watchers": {},
		"room": room, "cpu": bots.keys(), "gone": each.call(false), "who": who, "names": names}
	games[m.id] = m
	gate.announce(peers, names)
	for side in peers.size():
		if peers[side] != 0:
			matches[peers[side]] = m
			started.rpc_id(peers[side], side, chars, _stage, item_seed, m.cpu)
	_pace()
	_push_lobby()
	print("match start %s" % [peers])
	return m

# 對方可能已經斷線、但事件還沒輪到處理；這時送 RPC 會噴錯
func _reachable(id: int) -> bool:
	var peer := multiplayer.multiplayer_peer
	if peer == null or not id in multiplayer.get_peers():
		return false
	if peer is ServerPeer:
		return peer.reachable(id)
	return peer is ENetMultiplayerPeer and peer.get_peer(id).get_state() == ENetPacketPeer.STATE_CONNECTED

func _say(id: int, text: String) -> void:
	if _reachable(id):
		notify_text.rpc_id(id, text)

# 只記下有變動，由 _process 合併送出：有人狂送指令時，也不會放大成對全大廳的廣播
func _push_lobby() -> void:
	_lobby_dirty = true

func _send_lobby() -> void:
	_lobby_dirty = false
	_lobby_sent = Time.get_ticks_msec()
	var list := []
	for id in lobby:
		if gate.players.has(id):
			var p: Dictionary = gate.players[id]
			list.append([id, p.name, p.id.left(6), matches.has(id) or selects.has(id) or rematches.has(id), lobby[id].avatar, records.of(p.id),
				not rings.of(p.id).is_empty(), not rooms.of(p.id).is_empty()])
	var peers := _peers_by_player()
	var open_rings: Array = rings.rings.values().map(_ring_summary.bind(peers))
	var open_rooms: Array = rooms.rooms.values().map(_room_summary.bind(peers))
	for entry in list:
		var id: int = entry[0]
		var info := {}
		var serial := _invite_of(id)
		if serial != 0:
			var v: Dictionary = invites[serial]
			var other_id: int = v.to if v.from == id else v.from
			var other: Dictionary = gate.players[other_id]
			info = {"serial": serial, "incoming": v.to == id, "name": other.name, "tag": other.id.left(6),
				"mode": v.mode, "items": v.items, "avatar": lobby[other_id].avatar,
				"left_ms": maxi(0, v.until - Time.get_ticks_msec())}
		if not _reachable(id):
			continue
		if matches.has(id):  # 對戰中用不到名單：開打時送一次，打完回大廳再送
			if matches[id].told.has(id):
				continue
			matches[id].told[id] = true
		lobby_state.rpc_id(id, list, {"id": id, "char": lobby[id].char, "partner": lobby[id].partner,
			"avatar": lobby[id].avatar, "waiting": id in waiting.values(), "invite": info,
			"rings": open_rings, "ring": _ring_detail(id, peers), "rooms": open_rooms, "room": _room_detail(id, peers)})

func _expire_invites() -> void:
	var now := Time.get_ticks_msec()
	var expired := invites.keys().filter(func(k): return now >= invites[k].until)
	for serial in expired:
		for id in [invites[serial].from, invites[serial].to]:
			_say(id, "邀請逾時")
		invites.erase(serial)
	if not expired.is_empty():
		_push_lobby()

# 收到就轉給其他人，不等伺服器的 tick。acks、advantages 依座位：已收到他幾個 frame、領先他幾個 frame
@rpc("any_peer", "call_remote", "unreliable")
func send_input(at_epoch: int, first: int, bits: PackedByteArray, acks: PackedInt32Array, advantages: PackedInt32Array) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if not matches.has(id):
		return
	var m: Dictionary = matches[id]
	var side: int = m.peers.find(id)
	m.seen[side] = Time.get_ticks_msec()
	if m.away[side] != 0:  # 同一條連線又通了
		_back(m, side)
		return
	if at_epoch != m.epoch:  # 暫停前送出、晚到的封包
		return
	m.heard[side] = true
	if _away_mask(m) != 0:  # 暫停中：只當作「我還在」
		return
	m.match.receive(side, first, bits, acks)
	for other in m.peers.size():
		if other != side and m.peers[other] != 0:
			_relay(m, side, other, advantages[other] if other < advantages.size() else 0)
	_behind[m.id] = m

func _relay(m: Dictionary, from: int, to: int, advantage: int) -> void:
	var out: Array = m.match.packet(from, to)
	relay.rpc_id(m.peers[to], m.epoch, from, out[0], out[1], out[2], advantage)

# 這一圈收到的輸入都轉出去之後，才跑權威模擬
func _simulate() -> void:
	var todo := _behind.values()
	_behind.clear()
	for m in todo:
		if not games.has(m.id):
			continue  # 同一圈裡已經因為斷線結束
		var before: int = m.match.frame
		var start := Time.get_ticks_usec() if stats.on() else 0
		m.match.advance()
		if stats.on():
			stats.simulated(Time.get_ticks_usec() - start, m.match.frame - before)
		for seat in m.cpu:  # 電腦按的鍵也和一般玩家的輸入一樣送給大家
			for to in m.peers.size():
				if m.peers[to] != 0:
					_relay(m, seat, to, 0)
		for side in m.peers.size():
			_correct(m, side)
		if m.match.sim.winner != -2:
			_finish(m, m.match.sim.winner, "")

@rpc("any_peer", "call_remote", "reliable")
func report_checksum(at: int, sum: int) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if matches.has(id):
		var m: Dictionary = matches[id]
		var side: int = m.peers.find(id)
		m.match.report(side, at, sum)
		_correct(m, side)

func _correct(m: Dictionary, side: int) -> void:
	if m.peers[side] == 0 or not games.has(m.id):
		return
	var fix: Array = m.match.correction(side)
	if not fix.is_empty():
		print("resync side=%d frame=%d" % [side, fix[0]])
		corrected.rpc_id(m.peers[side], fix[0], fix[1])

static func emote_allowed(emote: int, last_ms: int, now_ms: int) -> bool:
	return emote >= 0 and emote < Emote.TEXTS.size() and now_ms - last_ms >= EMOTE_GAP_MS

# 嗆聲不進模擬，只限頻後轉給對戰雙方
@rpc("any_peer", "call_remote", "reliable")
func send_emote(emote: int) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if not matches.has(id):
		return
	var m: Dictionary = matches[id]
	var side: int = m.peers.find(id)
	var now := Time.get_ticks_msec()
	if not emote_allowed(emote, m.emoted[side], now):
		return
	m.emoted[side] = now
	for p in m.peers:
		if _reachable(p):
			show_emote.rpc_id(p, side, emote)
	flush()

@rpc("any_peer", "call_remote", "unreliable")
func ping(sent: int) -> void:
	if multiplayer.is_server():
		pong.rpc_id(multiplayer.get_remote_sender_id(), sent)
		_unsent = true

# 立刻送出排隊中的封包，不等下一個 frame
func flush() -> void:
	var peer := multiplayer.multiplayer_peer
	if peer is ServerPeer:
		peer.flush()
	elif peer is ENetMultiplayerPeer and peer.host != null:
		peer.host.flush()

func _process(delta: float) -> void:
	if multiplayer.is_server():
		# 引擎在每圈開頭收完所有封包才呼叫 _process：這裡一次送出這一圈要轉發的，再做比較花時間的事
		if _unsent or not _behind.is_empty():
			_unsent = false
			flush()
			_simulate()
		if not invites.is_empty():
			_expire_invites()
		if not selects.is_empty():
			_expire_selects()
		if not rematches.is_empty():
			_expire_rematches()
		if feed != null:
			feed.poll()
		if stats.on():
			stats.loop(multiplayer.multiplayer_peer, lobby.size(), games.size())
		if _lobby_dirty and Time.get_ticks_msec() - _lobby_sent >= LOBBY_EVERY_MS:
			_send_lobby()
		return
	var peer := multiplayer.multiplayer_peer
	var now := Time.get_ticks_msec()
	# 身分驗證期間不能送，見 auth/gate.gd
	if not _linked() or not gate.admitted or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	_silent += minf(delta, 0.1) * 1000.0  # 分頁在背景時不會跑，回來那一格不能一次算成很久
	# 對戰中要早一點發現（換網路時舊連線不會自己好）；選單時 ENet 自己會判斷
	var limit := MATCH_SILENCE_MS if match_live else (SILENCE_MS if peer is WebSocketMultiplayerPeer else INF)
	if _silent > limit:
		_on_server_gone()
		return
	if now - _last_ping >= PING_EVERY_MS:
		_last_ping = now
		ping.rpc_id(1, now)

func _physics_process(_delta: float) -> void:
	if not multiplayer.is_server():
		return
	if not rings.rings.is_empty():
		_ring_start()
	if games.is_empty():
		return
	var now := Time.get_ticks_msec()
	for m in games.values():
		for side in m.peers.size():
			if games.has(m.id) and _playing(m, side) and m.away[side] == 0 and now - m.seen[side] > (SILENCE_PAUSE_MS if m.heard[side] else FIRST_INPUT_MS):
				_drop(m, side)
		if games.has(m.id):
			_expire(m, now)
	_ticks += 1
	if _ticks % RING_FEED_EVERY == 0:
		for m in games.values():
			if m.ring != 0:
				_ring_feed(m, now)
	if feed != null:
		for m in games.values():
			# 單數、雙數場輪流送，不要全部擠在同一個 tick
			if m.id % SPECTATE_EVERY == _ticks % SPECTATE_EVERY:
				feed.state(m.id, m.names, m.stage, m.match.sim, _hold_of(m, now))

# 觀戰用的暫停狀態：[斷線的人（每個座位一個 bit）, 剩幾毫秒]；沒暫停回傳 []
func _hold_of(m: Dictionary, now: int) -> Array:
	var away := _away_mask(m)
	if away != 0:
		return [away, maxi(0, _deadline(m) - now)]
	return [0, m.go_at - now] if m.go_at > now else []

func _away_mask(m: Dictionary) -> int:
	var mask := 0
	for side in m.away.size():
		mask |= int(m.away[side] != 0) << side
	return mask

# 最早到期的那個時限
func _deadline(m: Dictionary) -> int:
	var at := []
	for side in m.away.size():
		if m.away[side] != 0:
			at.append(m.until[side])
	return at.min()

# 這個座位是真人，而且還沒被淘汰
func _playing(m: Dictionary, side: int) -> bool:
	return not side in m.cpu and not m.gone[side]

# side 斷線或沒聲音了：暫停，保留座位；次數或時間用完就直接判輸
func _drop(m: Dictionary, side: int) -> void:
	if m.away[side] != 0:
		return
	if m.drops[side] >= MAX_DROPS or m.used[side] >= away_limit_ms:
		_forfeit(m, [side], "斷線次數超過上限")
		return
	var now := Time.get_ticks_msec()
	m.away[side] = now
	m.drops[side] += 1
	m.until[side] = now + mini(hold_ms, away_limit_ms - m.used[side])
	m.go_at = 0
	print("match %d pause side=%d drops=%d" % [m.id, side, m.drops[side]])
	_tell_suspend(m)

func _expire(m: Dictionary, now: int) -> void:
	if _away_mask(m) == 0 or now < _deadline(m):
		return
	var first := _deadline(m)
	_forfeit(m, range(m.peers.size()).filter(func(i): return m.away[i] != 0 and m.until[i] - first < BOTH_GONE_MS), "斷線超過時間")

# lost 這些座位不會回來了。單挑直接分勝負；大亂鬥只淘汰他們，剩下的人接著打
func _forfeit(m: Dictionary, lost: Array, reason: String) -> void:
	if m.peers.size() == 2:
		_finish(m, -1 if lost.size() == 2 else 1 - lost[0], reason)
		return
	_behind.erase(m.id)
	m.match.advance()  # 已經收到的輸入先算完
	if m.match.sim.winner != -2:
		_finish(m, m.match.sim.winner, "")
		return
	var left := range(m.peers.size()).filter(func(i): return _playing(m, i) and not i in lost)
	if left.is_empty():  # 沒有真人了，不用替電腦打完
		_finish(m, -1, reason)
		return
	for side in lost:
		m.match.sim.eliminate(side)
	if m.match.sim.winner != -2:  # 只剩一個人
		_finish(m, m.match.sim.winner, reason)
		return
	print("match %d out=%s" % [m.id, lost])
	for side in lost:
		var id: int = m.peers[side]
		m.gone[side] = true
		if m.away[side] != 0 and id != 0:  # 連線還在但沒聲音：他重連後也看得到
			_missed[m.who[side]] = {"text": "你%s，已經被淘汰" % reason, "until": Time.get_ticks_msec() + MISSED_MS}
		m.away[side] = 0
		m.match.silent.append(side)
		m.peers[side] = 0
		_tell_result(m.who[side], id, OUT, "你%s，已經被淘汰" % reason, {})
		if id == 0:
			rooms.leave(m.who[side])
	if _away_mask(m) != 0:
		for side in left:  # 還有別人沒回來：先把少了人的場面給大家，繼續等
			_send_match(m, side, 0)
		_tell_suspend(m)
	else:
		_resume(m)
	_push_lobby()

# 這個人的這一場結束了；id 是 0 代表他不在線上，等他回來再說
func _tell_result(player: String, id: int, winner: int, text: String, final: Dictionary) -> void:
	if id == 0:
		_missed[player] = {"text": text, "until": Time.get_ticks_msec() + MISSED_MS}
		return
	matches.erase(id)
	if _reachable(id):
		ended.rpc_id(id, winner, text, final)

# 同一把金鑰用新連線回來
func _rejoin(m: Dictionary, side: int, id: int) -> void:
	m.peers[side] = id
	matches[id] = m
	m.told.erase(id)
	if _away_mask(m) & ~(1 << side) != 0:  # 還有人沒回來：先把場面交給他，等著
		_send_match(m, side, 0)
	_back(m, side)

func _back(m: Dictionary, side: int) -> void:
	var now := Time.get_ticks_msec()
	m.used[side] += now - m.away[side]
	m.away[side] = 0
	m.seen[side] = now
	m.heard[side] = false
	print("match %d back side=%d away=%dms" % [m.id, side, m.used[side]])
	if _away_mask(m) != 0:
		_tell_suspend(m)
		return
	_resume(m)

# 雙方都在：從伺服器的狀態重新開始，倒數完一起動
func _resume(m: Dictionary) -> void:
	_behind.erase(m.id)
	m.match.advance()  # 已經收到的輸入先算完
	if m.match.sim.winner != -2:
		_finish(m, m.match.sim.winner, "")
		return
	m.match.restart()
	m.epoch += 1
	var now := Time.get_ticks_msec()
	m.go_at = now + resume_ms
	m.seen.fill(now)
	m.heard.fill(false)
	for side in m.peers.size():
		_send_match(m, side, resume_ms)
	m.watchers.clear()  # 輸入重排過：排隊的人重新拿一次狀態

func _send_match(m: Dictionary, side: int, countdown_ms: int) -> void:
	if m.peers[side] != 0 and _reachable(m.peers[side]):
		resume_match.rpc_id(m.peers[side], {"side": side, "chars": m.chars, "stage": m.stage, "names": m.names, "cpu": m.cpu,
			"epoch": m.epoch, "frame": m.match.frame, "state": m.match.sim.save_state(), "countdown_ms": countdown_ms})

func _tell_suspend(m: Dictionary) -> void:
	var left := maxi(0, _deadline(m) - Time.get_ticks_msec())
	var chances: Array = m.drops.map(func(n): return MAX_DROPS - n)
	for id in m.peers:
		if id != 0 and _reachable(id):
			suspend_match.rpc_id(id, _away_mask(m), left, chances)

# reason 空字串 = 正常打完；否則是斷線判決，雙方看到的說法不同
func _finish(m: Dictionary, winner: int, reason: String) -> void:
	var final: Dictionary = m.match.sim.save_state()
	var now := Time.get_ticks_msec()
	games.erase(m.id)
	_behind.erase(m.id)
	for player in _missed.keys():
		if now >= _missed[player].until:
			_missed.erase(player)
	var duel: bool = m.peers.size() == 2
	var shown := ""  # 觀戰看到的
	if not reason.is_empty():
		shown = ("雙方斷線，平手" if duel else "大家都斷線了，平手") if winner == -1 else (
			"%s%s" % [m.names[1 - winner], reason] if duel else "其他人都斷線了")
	for side in m.peers.size():
		if not _playing(m, side):
			continue
		var id: int = m.peers[side]
		var text := ""
		if not reason.is_empty():
			text = shown if winner == -1 else (
				("對手%s，判你勝" % reason if duel else "其他人都斷線了，判你勝") if side == winner else "你%s，這場判負" % reason)
		if m.away[side] != 0 and id != 0:  # 連線還在但沒聲音：兩邊都記，他重連後也看得到
			_missed[m.who[side]] = {"text": text, "until": now + MISSED_MS}
		_tell_result(m.who[side], id, winner, text, final)
	if m.cpu.is_empty():  # 有電腦的場次不計入戰績。斷線判決也算敗場，不然快輸時斷線就沒事
		(records if duel else melee_records).add(m.who, winner)
	if m.room != 0:  # 打完回到同一間房，不問再戰
		var here := _peers_by_player()
		rooms.result(m.room, m.who.filter(func(p): return p != "" and not here.has(p)))
	elif m.ring != 0:
		_ring_finish(m, winner, shown, final)
	# 正常打完、兩邊都還在，才問要不要再戰
	elif reason.is_empty() and m.peers.all(func(id): return lobby.has(id) and _reachable(id)):
		_offer_rematch(m.peers, m.mode, m.items)
	_pace()
	_push_lobby()
	if feed != null:
		feed.end(m.id, m.names, m.stage, m.match.sim, winner, shown)
	print("match end winner=%d frame=%d resyncs=%d %s" % [winner, m.match.frame, m.match.resyncs, shown])

func _on_peer_left(id: int) -> void:
	var player := _player(id)  # gate 可能已經先清掉這個連線，玩家 ID 要從大廳資料拿
	if not lobby.erase(id):
		return
	if not matches.has(id):  # 排隊中離線就讓出位置；對戰中照斷線重連規則
		rings.leave(player)
		rooms.leave(player)
	_stop_waiting(id)
	_close_rematch(id, "對方已離線", id)
	_close_select(id, "對方已離線", id)
	var serial := _invite_of(id)
	if serial != 0:
		var v: Dictionary = invites[serial]
		invites.erase(serial)
		_say(v.to if v.from == id else v.from, "對方已離線，邀請取消")
	if matches.has(id):
		var m: Dictionary = matches[id]
		var side: int = m.peers.find(id)
		matches.erase(id)
		m.peers[side] = 0
		_drop(m, side)
	_push_lobby()

# ---- 選角 ----

# 湊到兩個人了：先選角，都鎖定才開打
func _pair(peers: Array, mode: String, items: bool) -> void:
	for id in peers:
		invites.erase(_invite_of(id))
		_stop_waiting(id)
	_push_lobby()
	if games.size() + selects.size() / 2 >= max_matches:
		for id in peers:
			_say(id, "目前對戰場次已滿（%d 場），請稍後再試" % max_matches)
		_close_rematch(peers[0], "目前對戰場次已滿")
		return
	for id in peers:
		rematches.erase(id)
	if pick_ms <= 0:
		_start(peers, mode, items)
		return
	_serial += 1
	var pick := {"serial": _serial, "peers": peers, "mode": mode, "items": items, "locked": [false, false], "until": Time.get_ticks_msec() + pick_ms}
	for id in peers:
		selects[id] = pick
	_send_select(pick)

func _send_select(pick: Dictionary) -> void:
	var people: Array = pick.peers.map(func(id): return gate.players.get(id, {"name": "", "id": ""}))
	for side in 2:
		if _reachable(pick.peers[side]):
			select_state.rpc_id(pick.peers[side], {"serial": pick.serial, "side": side, "mode": pick.mode, "items": pick.items,
				"left_ms": maxi(0, pick.until - Time.get_ticks_msec()), "locked": pick.locked,
				"chars": pick.peers.map(func(id): return [lobby[id].char, lobby[id].partner]),
				"names": people.map(func(p): return p.name), "records": people.map(func(p): return records.of(p.id))})

# 送出者正在進行的選角；編號不對（晚到的訊息）回傳 {}
func _select_of_sender(serial: int) -> Dictionary:
	if not multiplayer.is_server():
		return {}
	var pick: Dictionary = selects.get(multiplayer.get_remote_sender_id(), {})
	return pick if pick.get("serial") == serial else {}

# 換角色；單挑也帶接替，之後回大廳兩隻都記得
@rpc("any_peer", "call_remote", "reliable")
func select_char(serial: int, lead: String, second: String) -> void:
	var pick := _select_of_sender(serial)
	if pick.is_empty() or not lead in Sim.CHARS or not second in Sim.CHARS or lead == second:
		return
	var id := multiplayer.get_remote_sender_id()
	if pick.locked[pick.peers.find(id)] or lobby[id].char == lead and lobby[id].partner == second:
		return
	lobby[id].char = lead
	lobby[id].partner = second
	_send_select(pick)
	_push_lobby()

# 鎖定後不能反悔
@rpc("any_peer", "call_remote", "reliable")
func select_lock(serial: int) -> void:
	var pick := _select_of_sender(serial)
	if pick.is_empty():
		return
	pick.locked[pick.peers.find(multiplayer.get_remote_sender_id())] = true
	if false in pick.locked:
		_send_select(pick)
	else:
		_begin(pick)

@rpc("any_peer", "call_remote", "reliable")
func select_leave(serial: int) -> void:
	if not _select_of_sender(serial).is_empty():
		var id := multiplayer.get_remote_sender_id()
		_close_select(id, "%s 離開了，這場取消" % gate.players[id].name, id)

func _begin(pick: Dictionary) -> void:
	for id in pick.peers:
		selects.erase(id)
	if _start(pick.peers, pick.mode, pick.items).is_empty():  # 選角時場次被擂台或房間占滿
		for id in pick.peers:
			if _reachable(id):
				select_state.rpc_id(id, {"closed": "目前對戰場次已滿，請稍後再試"})

# 取消 id 正在進行的選角，不算勝負；skip 是不用通知的人
func _close_select(id: int, text: String, skip := 0) -> void:
	if not selects.has(id):
		return
	for other in selects[id].peers:
		selects.erase(other)
		if other != skip and _reachable(other):
			select_state.rpc_id(other, {"closed": text})
	_push_lobby()

func _expire_selects() -> void:
	var now := Time.get_ticks_msec()
	for id in selects.keys():
		if selects.has(id) and now >= selects[id].until:
			_begin(selects[id])

# ---- 再戰 ----

func _offer_rematch(peers: Array, mode: String, items: bool) -> void:
	_serial += 1
	var offer := {"serial": _serial, "peers": peers, "mode": mode, "items": items, "yes": [false, false],
		"until": Time.get_ticks_msec() + rematch_ms}
	for id in peers:
		rematches[id] = offer
	_send_rematch(offer)

func _send_rematch(offer: Dictionary) -> void:
	for side in 2:
		var id: int = offer.peers[side]
		if not _reachable(id):
			continue
		var mine: Array = records.of(gate.players[id].id)
		var foe_id: int = offer.peers[1 - side]
		var foe: Array = records.of(gate.players[foe_id].id) if gate.players.has(foe_id) else []
		rematch_state.rpc_id(id, {"serial": offer.serial, "mine": offer.yes[side], "theirs": offer.yes[1 - side],
			"left_ms": maxi(0, offer.until - Time.get_ticks_msec()), "records": [mine, foe]})

# 兩邊都按了就去選角；座位、模式、道具開關和上一場一樣
@rpc("any_peer", "call_remote", "reliable")
func rematch(serial: int, yes: bool) -> void:
	var id := _idle_sender()
	if id == 0 or not rematches.has(id) or rematches[id].serial != serial:
		return  # 已經結束的邀請，晚到的回覆不理
	if not yes:
		_leave_rematch(id)
		_push_lobby()
		return
	var offer: Dictionary = rematches[id]
	if offer.yes[offer.peers.find(id)]:
		return  # 重複按不再回送
	offer.yes[offer.peers.find(id)] = true
	if offer.yes[0] and offer.yes[1]:
		_pair(offer.peers, offer.mode, offer.items)
	else:
		_send_rematch(offer)

func _leave_rematch(id: int) -> void:
	_close_rematch(id, "對方回大廳了", id)

# 結束 id 所在的再戰邀請；skip 是不用通知的人
func _close_rematch(id: int, text: String, skip := 0) -> void:
	if not rematches.has(id):
		return
	for other in rematches[id].peers:
		rematches.erase(other)
		if other != skip and _reachable(other):
			rematch_state.rpc_id(other, {"closed": text})

func _expire_rematches() -> void:
	var now := Time.get_ticks_msec()
	var expired := rematches.keys().filter(func(k): return now >= rematches[k].until)
	for id in expired:
		_close_rematch(id, "沒有等到再戰")
	if not expired.is_empty():
		_push_lobby()

# ---- 擂台 ----

func _player(id: int) -> String:
	return lobby[id].player if lobby.has(id) else ""

func _ring_of(id: int) -> Dictionary:
	var player := _player(id)
	return {} if player.is_empty() else rings.of(player)

func _peers_by_player() -> Dictionary:
	var out := {}
	for id in lobby:
		if gate.players.has(id):
			out[gate.players[id].id] = id
	return out

# 不在線上的成員只可能是對戰中斷線的那兩位，名字從那一場拿
func _ring_name(ring: Dictionary, player: String, peers: Dictionary) -> String:
	if peers.has(player):
		return gate.players[peers[player]].name
	var m: Dictionary = games.get(ring.match, {})
	var side: int = m.who.find(player) if not m.is_empty() else -1
	return m.names[side] if side >= 0 else "?"

func _ring_summary(ring: Dictionary, peers: Dictionary) -> Dictionary:
	return {"id": ring.id, "size": ring.queue.size(), "full": ring.queue.size() >= Rings.MAX_MEMBERS,
		"first": _ring_name(ring, ring.queue[0], peers), "streak": ring.streak, "fighting": ring.match != 0, "items": ring.items}

func _ring_detail(id: int, peers: Dictionary) -> Dictionary:
	var ring := _ring_of(id)
	if ring.is_empty():
		return {}
	var queue := []
	for player in ring.queue:
		var peer: int = peers.get(player, 0)
		queue.append({"name": _ring_name(ring, player, peers), "tag": player.left(6),
			"avatar": lobby[peer].avatar if peer != 0 else "", "me": peer == id, "champ": player == ring.champ})
	return {"id": ring.id, "queue": queue, "streak": ring.streak, "fighting": ring.match != 0, "items": ring.items,
		"next_ms": maxi(0, ring.next_at - Time.get_ticks_msec()) if ring.match == 0 and queue.size() >= 2 else 0}

# 開擂台或房間、加入前：邀請和快速配對排隊都取消
func _ring_enter(id: int, where := "去打擂台了") -> void:
	_leave_rematch(id)
	_stop_waiting(id)
	var serial := _invite_of(id)
	if serial != 0:
		var v: Dictionary = invites[serial]
		invites.erase(serial)
		_say(v.to if v.from == id else v.from, "%s %s" % [gate.players[id].name, where])

@rpc("any_peer", "call_remote", "reliable")
func ring_open(items := true) -> void:
	var id := _idle_sender()
	if id == 0 or _tied_up(id):
		return
	_ring_enter(id)
	rings.open(_player(id), items)
	_push_lobby()

@rpc("any_peer", "call_remote", "reliable")
func ring_join(ring: int) -> void:
	var id := _idle_sender()
	if id == 0 or _ring_of(id).is_empty() and _tied_up(id):  # 已經在擂台裡由 rings.join 說明
		return
	var problem := rings.join(ring, _player(id), Time.get_ticks_msec())
	if problem.is_empty():
		_ring_enter(id)
	else:
		_say(id, problem)
	_push_lobby()

@rpc("any_peer", "call_remote", "reliable")
func ring_leave() -> void:
	var id := _idle_sender()
	if id == 0 or not rings.leave(_player(id)):
		return
	for m in games.values():  # 之後再加入同一場，要重新拿完整狀態
		m.watchers.erase(id)
	_push_lobby()

# 前兩位開打：擂主（或排最前面的）是 0 號位
func _ring_start() -> void:
	var now := Time.get_ticks_msec()
	var due := rings.ready(now)
	if due.is_empty():
		return
	var peers := _peers_by_player()
	for ring in due:
		var first: int = peers.get(ring.queue[0], 0)
		var second: int = peers.get(ring.queue[1], 0)
		if first == 0 or second == 0 or games.size() >= max_matches:  # 場次滿了：稍後再試，不洗版
			ring.next_at = now + rings.first_ms
			continue
		ring.match = _start([first, second], "solo", ring.items, ring.id).id

func _ring_feed(m: Dictionary, now: int) -> void:
	var ring: Dictionary = rings.rings.get(m.ring, {})
	if ring.is_empty():
		return
	var peers := _peers_by_player()
	var frame: int = m.match.frame
	var a: PackedByteArray = m.match.inputs[0].slice(m.fed, frame)
	var b: PackedByteArray = m.match.inputs[1].slice(m.fed, frame)
	var hold := _hold_of(m, now)
	for i in range(2, ring.queue.size()):
		var id: int = peers.get(ring.queue[i], 0)
		if id == 0 or not _reachable(id):
			continue
		if not m.watchers.has(id):  # 剛加入或剛接回：給完整狀態，之後只送按鍵
			m.watchers[id] = true
			ring_watch.rpc_id(id, {"id": m.id, "chars": m.chars, "stage": m.stage, "names": m.names,
				"frame": frame, "state": m.match.sim.save_state()})
		elif not a.is_empty() or not hold.is_empty():
			ring_watch_feed.rpc_id(id, m.id, m.fed, a, b, hold)
	m.fed = frame

func _ring_finish(m: Dictionary, winner: int, shown: String, final: Dictionary) -> void:
	var peers := _peers_by_player()
	for id in m.watchers:
		if _reachable(id):
			ring_watch_end.rpc_id(id, m.id, winner, shown, final)
	rings.result(m.ring, winner, m.who.filter(func(p): return not peers.has(p)), Time.get_ticks_msec())

@rpc("authority", "call_remote", "reliable")
func ring_watch(info: Dictionary) -> void:
	ring_watch_started.emit(info)

@rpc("authority", "call_remote", "reliable")
func ring_watch_feed(id: int, first: int, a: PackedByteArray, b: PackedByteArray, hold: Array) -> void:
	_silent = 0.0
	ring_watch_fed.emit(id, first, a, b, hold)

@rpc("authority", "call_remote", "reliable")
func ring_watch_end(id: int, winner: int, reason: String, state: Dictionary) -> void:
	ring_watch_ended.emit(id, winner, reason, state)

# ---- 對戰房間 ----

func _name_of(player: String, peers: Dictionary) -> String:
	return gate.players[peers[player]].name if peers.has(player) else _game_name(player)

# 對戰中斷線、還保留座位的人，名字從那一場拿
func _game_name(player: String) -> String:
	for m in games.values():
		var side: int = m.who.find(player)
		if side >= 0:
			return m.names[side]
	return "?"

func _room_summary(room: Dictionary, peers: Dictionary) -> Dictionary:
	var seats: int = Rooms.SEATS[room.mode]
	return {"id": room.id, "host": _name_of(room.members[0], peers), "size": room.members.size(), "seats": seats,
		"cpu": not room.cpu.is_empty(), "mode": room.mode, "items": room.items,
		"full": room.members.size() >= seats, "fighting": room.match != 0}

func _room_detail(id: int, peers: Dictionary) -> Dictionary:
	var room: Dictionary = rooms.of(_player(id))
	if room.is_empty():
		return {}
	var out := _room_summary(room, peers)
	var book: RefCounted = melee_records if room.mode == "melee" else records
	var members := []
	for player in room.members:
		var peer: int = peers.get(player, 0)
		var host: bool = player == room.members[0]
		members.append({"name": _name_of(player, peers), "tag": player.left(6), "me": peer == id, "host": host,
			"char": lobby[peer].char if peer != 0 else "", "avatar": lobby[peer].avatar if peer != 0 else "",
			"ready": host or room.ready.has(player), "records": book.of(player)})
	out.merge({"members": members, "cpu": room.cpu, "problem": rooms.problem(room)}, true)
	return out

@rpc("any_peer", "call_remote", "reliable")
func room_open(mode: String, items: bool) -> void:
	var id := _idle_sender()
	if id == 0 or not Rooms.SEATS.has(mode) or _tied_up(id):
		return
	_ring_enter(id, "進房間了")
	rooms.open(_player(id), mode, items)
	_push_lobby()

@rpc("any_peer", "call_remote", "reliable")
func room_join(room: int) -> void:
	var id := _idle_sender()
	if id == 0 or _tied_up(id):
		return
	var problem := rooms.join(room, _player(id))
	if problem.is_empty():
		_ring_enter(id, "進房間了")
	else:
		_say(id, problem)
	_push_lobby()

@rpc("any_peer", "call_remote", "reliable")
func room_leave() -> void:
	var id := _idle_sender()
	if id != 0 and rooms.leave(_player(id)):
		_push_lobby()

@rpc("any_peer", "call_remote", "reliable")
func room_ready(on: bool) -> void:
	var id := _idle_sender()
	if id != 0 and rooms.set_ready(_player(id), on):
		_push_lobby()

# 房主改道具開關
@rpc("any_peer", "call_remote", "reliable")
func room_items(on: bool) -> void:
	var id := _idle_sender()
	if id != 0 and rooms.set_items(_player(id), on):
		_push_lobby()

# 房主補電腦：level 是 easy、hard，或空字串（不要電腦）；code 空字串 = 隨機角色
@rpc("any_peer", "call_remote", "reliable")
func room_cpu(level: String, code: String) -> void:
	var id := _idle_sender()
	if id != 0 and rooms.set_cpu(_player(id), level, code):
		_push_lobby()

@rpc("any_peer", "call_remote", "reliable")
func room_start() -> void:
	var id := _idle_sender()
	if id == 0:
		return
	var room := rooms.start(_player(id))
	if room.is_empty():
		var mine: Dictionary = rooms.of(_player(id))
		if not mine.is_empty() and mine.members[0] == _player(id):
			_say(id, rooms.problem(mine))
		return
	var peers := _peers_by_player()
	var seats: Array = room.members.map(func(p): return peers.get(p, 0))
	if 0 in seats or seats.any(func(p): return matches.has(p)):
		return
	if not room.cpu.is_empty():
		seats.append(0)
	if room.mode == "melee":
		seats.shuffle()  # 開場位置照座位排，不要每次都是房主站同一邊
	var m := _start(seats, room.mode, room.items, 0, room.id, room.cpu)
	room.match = m.get("id", 0)

# ---- 手機端 ----

@rpc("authority", "call_remote", "reliable")
func rematch_state(info: Dictionary) -> void:
	rematch_changed.emit(info)

@rpc("authority", "call_remote", "reliable")
func started(side: int, chars: Array, stage: int, items: int, cpu: Array) -> void:
	epoch = 0
	_live()
	computers = cpu
	match_started.emit(side, chars, stage, items)

@rpc("authority", "call_remote", "reliable")
func lobby_state(players: Array, me: Dictionary) -> void:
	online = true
	lobby_changed.emit(players, me)

@rpc("authority", "call_remote", "reliable")
func refuse(text: String) -> void:
	leave()
	refused.emit(text)

@rpc("authority", "call_remote", "reliable")
func notify_text(text: String) -> void:
	notice.emit(text)

@rpc("authority", "call_remote", "unreliable")
func relay(at_epoch: int, seat: int, first: int, bits: PackedByteArray, has: int, advantage: int) -> void:
	_silent = 0.0
	if at_epoch == epoch:
		inputs_received.emit(seat, first, bits, has, advantage)

@rpc("authority", "call_remote", "reliable")
func corrected(at: int, state: Dictionary) -> void:
	state_corrected.emit(at, state)

@rpc("authority", "call_remote", "unreliable")
func pong(sent: int) -> void:
	ping_ms = Time.get_ticks_msec() - sent
	_silent = 0.0

@rpc("authority", "call_remote", "reliable")
func ended(winner: int, reason: String, state: Dictionary) -> void:
	match_live = false
	match_ended.emit(winner, reason, state)

# 以下是協定 10 以後加的。RPC 編號照方法名稱排序：新訊息的名字要排在 refuse 後面，
# 舊版 App 的 enter_lobby / refuse 編號才不會變，連上來看得到「請更新」（tests/test_rejoin.gd 檢查）。

# 有人斷線，暫停。away 每個座位一個 bit；chances 是各座位還能斷線幾次
@rpc("authority", "call_remote", "reliable")
func suspend_match(away: int, left_ms: int, chances: Array) -> void:
	match_suspended.emit(away, left_ms, chances)

# 接回對戰：完整狀態，countdown_ms 後雙方一起動（0 = 對手還沒回來）
@rpc("authority", "call_remote", "reliable")
func resume_match(info: Dictionary) -> void:
	epoch = info.epoch
	computers = info.cpu
	_live()
	match_resumed.emit(info)

@rpc("authority", "call_remote", "reliable")
func show_emote(side: int, emote: int) -> void:
	emote_received.emit(side, emote)

@rpc("authority", "call_remote", "reliable")
func select_state(info: Dictionary) -> void:
	select_changed.emit(info)

func _live() -> void:
	match_live = true
	_silent = 0.0

# 送出這個 tick 的輸入（Rollback.outgoing() 的結果）
func send(out: Array) -> void:
	send_input.rpc_id(1, epoch, out[0], out[1], out[2], out[3])
