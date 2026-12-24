# 連線層：伺服器負責大廳（名單、邀請、配對）、立刻轉發輸入、跑權威模擬；手機端用 rollback.gd 預測與回滾。
# 對戰中的輸入走 unreliable（靠封包內的冗餘輸入補掉包），其餘走 reliable。
extends Node

const Sim := preload("res://scripts/sim.gd")
const Match := preload("res://scripts/match.gd")
const Gate := preload("res://scripts/auth/gate.gd")
const SpectateFeed := preload("res://scripts/spectate_feed.gd")
const Emote := preload("res://scripts/ui/emote.gd")
const DEFAULT_PORT := 7777
const PROTOCOL := 9
const STAGES := 3
const IDLE_TIMEOUT_MS := 10000  # 對戰中這麼久沒送輸入就判離線
const PING_EVERY_MS := 500
const EMOTE_GAP_MS := 2500    # 伺服器限頻；比手機端冷卻短一點，容許網路抖動
const INVITE_TIMEOUT_MS := 30000
const SPECTATE_EVERY := 2       # 每幾個 physics tick 送一次觀戰快照（30 Hz）
const LOBBY_EVERY_MS := 50  # 大廳狀態最多多久廣播一次
const MODES := ["solo", "duo"]   # 單挑、雙人換角
const OPEN_MODES := ["solo", "duo"]

signal status(text: String)
signal match_started(side: int, chars: Array, stage: int)
signal inputs_received(first: int, inputs: PackedByteArray, has: int, advantage: int)
signal state_corrected(frame: int, state: Dictionary)
signal match_ended(winner: int, reason: String, state: Dictionary)
signal emote_received(side: int, id: int)
signal connection_lost(text: String)
# 畫面要用的介面（大廳頁、邀請彈窗只需要這些）：
# 上線 join(位址, 埠)、下線 leave()；連上並通過驗證就列入名單，不必停在大廳頁。
# 送給伺服器（.rpc_id(1, …)）：invite_player(peer id, 模式)、answer_invite(編號, 接受)、
#   cancel_invite(編號)、set_character(代號)、set_partner(代號)、set_avatar(代號)、find_match(開或關, 模式)
# players: [[peer id, 暱稱, ID 短碼, 對戰中, 頭貼]]（含自己）
# me: {"id", "char", "partner"（雙人換角的接替角色）, "avatar", "waiting",
#      "invite": {} 或 {"serial", "incoming", "name", "tag", "mode", "avatar", "left_ms"}}
signal lobby_changed(players: Array, me: Dictionary)
signal notice(text: String)
signal refused(text: String)  # 伺服器不讓這支手機上線（版本、身分）；不要自動重連

var waiting := {}         # 伺服器：等待快速配對的人，模式 -> peer id
var lobby := {}           # 伺服器：在大廳或對戰中的玩家，peer id -> {"char", "partner", "avatar"}
var invites := {}         # 伺服器：邀請編號 -> {"from", "to", "mode", "until"}；每人同時最多牽涉一個
var invite_ms := INVITE_TIMEOUT_MS
var _lobby_dirty := false
var _lobby_sent := 0
var _serial := 0
var character := "xiao"    # 手機端：選的角色
var _stage := 0
var matches := {}         # 伺服器：peer id -> {match, peers, seen, emoted, id, names, stage}
var feed: RefCounted      # 伺服器：觀戰推送（單向）
var _match_serial := 0
var _ticks := 0
var ping_ms := -1         # 手機端：到伺服器的來回時間
var online := false       # 手機端：已列入線上名單
var _last_ping := 0
var identity: RefCounted  # 手機端：暱稱與金鑰
var gate: Node = Gate.new()

func _init() -> void:
	gate.name = "Gate"    # 兩端的節點路徑要一致，RPC 才對得上
	add_child(gate)

func start_server(port: int) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, 64)
	if err != OK:
		return err
	multiplayer.server_relay = false  # 玩家之間不需要知道彼此
	if not gate.attach_server(multiplayer):
		peer.close()
		return ERR_CANT_CREATE
	multiplayer.multiplayer_peer = peer
	feed = SpectateFeed.new()
	multiplayer.peer_disconnected.connect(_on_peer_left)
	# 斷線要在幾秒內發現，名單和邀請才不會卡著（ENet 預設最久 30 秒）
	multiplayer.peer_connected.connect(func(id): peer.get_peer(id).set_timeout(32, 3000, 8000))
	Engine.max_fps = 1000  # 收到封包後 1ms 內處理，又不會占滿一顆 CPU
	print("server listening on udp %d" % port)
	return OK

func join(address: String, port: int) -> Error:
	leave()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	ping_ms = -1
	peer.get_peer(1).set_timeout(32, 3000, 8000)  # 連不上或斷線幾秒內就知道，才能重試
	gate.attach_client(multiplayer, identity, _on_rejected)
	multiplayer.multiplayer_peer = peer
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	return OK

func leave() -> void:
	for pair in [[multiplayer.connected_to_server, _on_connected], [multiplayer.connection_failed, _on_failed],
			[multiplayer.server_disconnected, _on_server_gone]]:
		if pair[0].is_connected(pair[1]):
			pair[0].disconnect(pair[1])
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	online = false
	ping_ms = -1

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
		refuse.rpc_id(id, "版本不符，請更新 App")
		return
	if lobby.has(id) or not gate.players.has(id) or not choice in Sim.CHARS:
		return
	for other in lobby.keys():  # 同一把金鑰重連（例如斷網後）：舊連線移出名單
		if gate.players.has(other) and gate.players[other].id == gate.players[id].id:
			_on_peer_left(other)
			if _reachable(other):
				refuse.rpc_id(other, "這個身分在別的地方上線了")
	lobby[id] = {"char": choice, "partner": _other_than(choice), "avatar": choice}
	_push_lobby()

# 回傳送出 RPC 的大廳玩家；不在大廳或正在對戰回傳 0
func _idle_sender() -> int:
	if not multiplayer.is_server():
		return 0
	var id := multiplayer.get_remote_sender_id()
	return id if lobby.has(id) and not matches.has(id) else 0

@rpc("any_peer", "call_remote", "reliable")
func set_character(choice: String) -> void:
	var id := _idle_sender()
	if id != 0 and choice in Sim.CHARS and choice != lobby[id].char:
		if choice == lobby[id].partner:  # 兩隻不能重複：原本的先發改當接替
			lobby[id].partner = lobby[id].char
		lobby[id].char = choice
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

# 快速配對：和下一個也按快速配對、而且同一模式的人開打
@rpc("any_peer", "call_remote", "reliable")
func find_match(on: bool, mode := "solo") -> void:
	var id := _idle_sender()
	if id == 0 or not mode in OPEN_MODES:
		return
	var other: int = waiting.get(mode, 0)
	if not on:
		_stop_waiting(id)
	elif other != 0 and other != id:
		_start(other, id, mode)
		return
	elif _invite_of(id) == 0:
		_stop_waiting(id)
		waiting[mode] = id
	_push_lobby()

func _stop_waiting(id: int) -> void:
	for mode in waiting.keys():
		if waiting[mode] == id:
			waiting.erase(mode)

# 邀請者一律是送出這個 RPC 的連線（已通過金鑰驗證），客戶端無法指定成別人
@rpc("any_peer", "call_remote", "reliable")
func invite_player(target: int, mode: String) -> void:
	var id := _idle_sender()
	if id == 0 or target == id or not mode in MODES:
		return
	if not mode in OPEN_MODES:
		_say(id, "雙人換角尚未開放")
		return
	if not lobby.has(target):
		_say(id, "對方已離線")
		return
	var mine := _invite_of(id)
	if mine != 0:
		if invites[mine].from == target and invites[mine].mode == mode:  # 同時互邀同一模式：直接開始
			_start(target, id, mode)
		else:
			_say(id, "請先回覆或取消目前的邀請")
		return
	if matches.has(target) or _invite_of(target) != 0:
		_say(id, "對方忙線中")
		return
	_stop_waiting(id)
	_serial += 1
	invites[_serial] = {"from": id, "to": target, "mode": mode, "until": Time.get_ticks_msec() + invite_ms}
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
		_start(from, id, invites[serial].mode)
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

# first 是 0 號位（邀請者），雙方各用自己在大廳選的角色
func _start(first: int, second: int, mode := "solo") -> void:
	var peers := [first, second]
	for id in peers:
		invites.erase(_invite_of(id))
		_stop_waiting(id)
	var chars := []
	for id in peers:
		chars.append([lobby[id].char, lobby[id].partner] if mode == "duo" else lobby[id].char)
	var sim := Sim.new(chars)
	sim.freeze = Sim.INTRO_TICKS
	_stage = (_stage + 1) % STAGES
	var m := {"match": Match.new(sim), "peers": peers, "mode": mode,
		"seen": [Time.get_ticks_msec(), Time.get_ticks_msec()], "stage": _stage,
		"emoted": [-EMOTE_GAP_MS, -EMOTE_GAP_MS],
		"names": peers.map(func(p): return gate.players[p].name if gate.players.has(p) else "")}
	_match_serial += 1
	m["id"] = _match_serial
	gate.announce(peers)
	for side in 2:
		matches[peers[side]] = m
		started.rpc_id(peers[side], side, chars, _stage)
	_push_lobby()
	print("match start %s" % [peers])

# 對方可能已經斷線、但事件還沒輪到處理；這時送 RPC 會噴錯
func _reachable(id: int) -> bool:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	return peer != null and id in multiplayer.get_peers() \
		and peer.get_peer(id).get_state() == ENetPacketPeer.STATE_CONNECTED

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
			list.append([id, p.name, p.id.left(6), matches.has(id), lobby[id].avatar])
	for entry in list:
		var id: int = entry[0]
		var info := {}
		var serial := _invite_of(id)
		if serial != 0:
			var v: Dictionary = invites[serial]
			var other_id: int = v.to if v.from == id else v.from
			var other: Dictionary = gate.players[other_id]
			info = {"serial": serial, "incoming": v.to == id, "name": other.name, "tag": other.id.left(6),
				"mode": v.mode, "avatar": lobby[other_id].avatar,
				"left_ms": maxi(0, v.until - Time.get_ticks_msec())}
		if not _reachable(id):
			continue
		lobby_state.rpc_id(id, list, {"id": id, "char": lobby[id].char, "partner": lobby[id].partner,
			"avatar": lobby[id].avatar, "waiting": id in waiting.values(), "invite": info})

func _expire_invites() -> void:
	var now := Time.get_ticks_msec()
	var expired := invites.keys().filter(func(k): return now >= invites[k].until)
	for serial in expired:
		for id in [invites[serial].from, invites[serial].to]:
			_say(id, "邀請逾時")
		invites.erase(serial)
	if not expired.is_empty():
		_push_lobby()

# 收到就轉給對手，不等伺服器的 tick
@rpc("any_peer", "call_remote", "unreliable")
func send_input(first: int, bits: PackedByteArray, ack: int, advantage: int) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if not matches.has(id):
		return
	var m: Dictionary = matches[id]
	var side: int = m.peers.find(id)
	m.seen[side] = Time.get_ticks_msec()
	var out: Array = m.match.receive(side, first, bits, ack, advantage)
	relay.rpc_id(m.peers[1 - side], out[0], out[1], out[2], out[3])
	flush()
	for i in 2:
		_correct(m, i)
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
			emoted.rpc_id(p, side, emote)
	flush()

@rpc("any_peer", "call_remote", "unreliable")
func ping(sent: int) -> void:
	if multiplayer.is_server():
		pong.rpc_id(multiplayer.get_remote_sender_id(), sent)
		flush()

# 立刻送出排隊中的封包，不等下一個 frame
func flush() -> void:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer != null and peer.host != null:
		peer.host.flush()

func _process(_delta: float) -> void:
	if multiplayer.is_server():
		_expire_invites()
		if feed != null:
			feed.poll()
		if _lobby_dirty and Time.get_ticks_msec() - _lobby_sent >= LOBBY_EVERY_MS:
			_send_lobby()
		return
	var peer := multiplayer.multiplayer_peer
	var now := Time.get_ticks_msec()
	# 身分驗證期間不能送，見 auth/gate.gd
	if peer is ENetMultiplayerPeer and gate.admitted and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED \
			and now - _last_ping >= PING_EVERY_MS:
		_last_ping = now
		ping.rpc_id(1, now)

func _physics_process(_delta: float) -> void:
	if matches.is_empty() or not multiplayer.is_server():
		return
	var now := Time.get_ticks_msec()
	for m in matches.values():
		for side in 2:
			if matches.has(m.peers[side]) and now - m.seen[side] > IDLE_TIMEOUT_MS:
				_finish(m, 1 - side, "對手離線")
	_ticks += 1
	if _ticks % SPECTATE_EVERY == 0 and feed != null:
		var sent := {}
		for m in matches.values():  # 兩個 peer 指向同一場
			if not sent.has(m.id):
				sent[m.id] = true
				feed.state(m.id, m.names, m.stage, m.match.sim)

func _finish(m: Dictionary, winner: int, reason: String, gone := 0) -> void:
	var final: Dictionary = m.match.sim.save_state()
	for id in m.peers:
		matches.erase(id)
		if id != gone and _reachable(id):
			ended.rpc_id(id, winner, reason, final)
	_push_lobby()
	if feed != null:
		feed.end(m.id, m.names, m.stage, m.match.sim, winner, reason)
	print("match end winner=%d frame=%d resyncs=%d %s" % [winner, m.match.frame, m.match.resyncs, reason])

func _on_peer_left(id: int) -> void:
	if not lobby.erase(id):
		return
	_stop_waiting(id)
	var serial := _invite_of(id)
	if serial != 0:
		var v: Dictionary = invites[serial]
		invites.erase(serial)
		_say(v.to if v.from == id else v.from, "對方已離線，邀請取消")
	if matches.has(id):
		var m: Dictionary = matches[id]
		_finish(m, 1 - m.peers.find(id), "對手離線", id)
	else:
		_push_lobby()

# ---- 手機端 ----

@rpc("authority", "call_remote", "reliable")
func started(side: int, chars: Array, stage: int) -> void:
	match_started.emit(side, chars, stage)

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
func relay(first: int, bits: PackedByteArray, has: int, advantage: int) -> void:
	inputs_received.emit(first, bits, has, advantage)

@rpc("authority", "call_remote", "reliable")
func corrected(at: int, state: Dictionary) -> void:
	state_corrected.emit(at, state)

@rpc("authority", "call_remote", "reliable")
func emoted(side: int, emote: int) -> void:
	emote_received.emit(side, emote)

@rpc("authority", "call_remote", "unreliable")
func pong(sent: int) -> void:
	ping_ms = Time.get_ticks_msec() - sent

@rpc("authority", "call_remote", "reliable")
func ended(winner: int, reason: String, state: Dictionary) -> void:
	match_ended.emit(winner, reason, state)
