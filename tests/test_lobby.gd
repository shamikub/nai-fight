# 大廳：名單、邀請、接受、拒絕、逾時、取消、忙線、互邀、斷線、冒用。
# 在同一個行程開一台伺服器和多個客戶端，實際走 UDP。
# 加 -- --mixed：伺服器同時收 WebSocket，客戶端輪流用兩種傳輸（手機和瀏覽器在同一個大廳）。
extends SceneTree

const Net := preload("res://scripts/net.gd")
const Identity := preload("res://scripts/auth/identity.gd")

var failures := 0
var port := 20000 + randi() % 20000
var server: Node
var count := 0
var mixed := "--mixed" in OS.get_cmdline_user_args()

class Client:
	var net: Node
	var players := []
	var me := {}
	var notices := []
	var starts := []
	var names := []
	var ends := []
	var refusals := []
	var rematch := {}
	var items := -1  # 開打時收到的道具種子，0 = 沒有道具

	func id() -> int:
		return me.get("id", 0)

	func invite() -> Dictionary:
		return me.get("invite", {})

	func sees(who: String) -> Array:
		for p in players:
			if p[1] == who:
				return p
		return []

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1

func _initialize() -> void:
	run.call_deferred()

# 每一端有自己的 MultiplayerAPI，節點相對路徑一樣（Net），RPC 才對得上
func node(label: String) -> Node:
	var holder := Node.new()
	holder.name = label
	root.add_child(holder)
	set_multiplayer(SceneMultiplayer.new(), holder.get_path())
	var net := Net.new()
	net.name = "Net"
	holder.add_child(net)
	return net

func connect_client(nickname: String, character := "xiao", identity: RefCounted = null) -> Client:
	var c := Client.new()
	count += 1
	c.net = node("c%d" % count)
	if identity == null:
		identity = Identity.open("")
		identity.set_nickname(nickname)
	c.net.identity = identity
	c.net.character = character
	c.net.lobby_changed.connect(func(p, m):
		c.players = p
		c.me = m)
	c.net.notice.connect(func(t): c.notices.append(t))
	c.net.match_started.connect(func(side, chars, _stage, items):
		c.starts.append([side, chars])
		c.items = items)
	c.net.gate.players_announced.connect(func(n): c.names = n)
	c.net.match_ended.connect(func(w, reason, _s): c.ends.append([w, reason]))
	c.net.refused.connect(func(t): c.refusals.append(t))
	c.net.rematch_changed.connect(func(i): c.rematch = i)
	if mixed and count % 2 == 0:
		c.net.join("ws://127.0.0.1:%d" % (port + 1), 0)
	else:
		c.net.join("127.0.0.1", port)
	check(await until(func(): return c.id() != 0), "%s 進入大廳" % nickname)
	return c

# 等到條件成立；回傳是否在時限內成立
func until(done: Callable, ms := 5000) -> bool:
	var deadline := Time.get_ticks_msec() + ms
	while not done.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await process_frame
	return true

# 讓該送的封包都送到（用來確認「沒有發生」的事）
func settle() -> void:
	await create_timer(0.3).timeout

# 讓伺服器上進行中的比賽結束，雙方回到閒置
func finish_matches() -> void:
	for m in server.matches.values():
		if server.matches.has(m.peers[0]):
			server._finish(m, 0, "")
	for id in server.rematches.keys():
		server._close_rematch(id, "")
	server._push_lobby()
	await settle()

func run() -> void:
	OS.set_environment("NAIJIA_DATA", "user://test_lobby_players.json")
	DirAccess.remove_absolute("user://test_lobby_players.json")
	DirAccess.remove_absolute("user://records.json")
	server = node("srv")
	check(server.start_server(port, port + 1 if mixed else 0, "127.0.0.1") == OK, "伺服器啟動")
	server.pick_ms = 0  # 湊到就開打；選角在 test_pick.gd
	check(server.invite_ms == 30000, "邀請逾時是 30 秒")

	var a := await connect_client("甲", "xiao")
	var b := await connect_client("乙", "wa")
	var c := await connect_client("丙", "dan")
	check(await until(func(): return a.players.size() == 3 and b.players.size() == 3 and c.players.size() == 3), "三人都看到完整名單")
	check(a.sees("乙")[3] == false and a.sees("乙")[2].length() == 6, "名單有暱稱、短碼、閒置狀態")

	# 邀請 / 拒絕
	a.net.invite_player.rpc_id(1, b.id(), "solo")
	check(await until(func(): return not b.invite().is_empty() and not a.invite().is_empty()), "邀請送達，雙方看得到")
	check(b.invite().incoming and b.invite().name == "甲" and b.invite().tag == b.sees("甲")[2], "邀請者的暱稱和短碼由伺服器決定")
	check(not a.invite().incoming and a.invite().left_ms > 29000, "邀請方看到倒數")

	check(b.invite().mode == "solo" and a.invite().mode == "solo", "邀請帶模式")
	b.net.set_avatar.rpc_id(1, "dan")
	check(await until(func(): return a.invite().get("avatar") == "dan"), "邀請和名單看得到對方頭貼")
	b.net.set_avatar.rpc_id(1, "../x")
	await settle()
	check(a.invite().avatar == "dan", "不認得的頭貼不理")
	# 忙線
	c.net.invite_player.rpc_id(1, b.id(), "solo")
	check(await until(func(): return c.notices.has("對方忙線中")), "邀請正在被邀請的人：忙線")
	c.net.invite_player.rpc_id(1, a.id(), "solo")
	check(await until(func(): return c.notices.count("對方忙線中") == 2), "邀請正在邀請別人的人：忙線")
	# 第三人不能替別人回覆或取消
	var serial: int = b.invite().serial
	c.net.answer_invite.rpc_id(1, serial, true)
	c.net.cancel_invite.rpc_id(1, serial)
	a.net.answer_invite.rpc_id(1, serial, true)  # 邀請者自己不能替對方接受
	await settle()
	check(a.starts.is_empty() and server.invites.size() == 1, "別人不能接受或取消這個邀請")

	b.net.answer_invite.rpc_id(1, serial, false)
	check(await until(func(): return a.invite().is_empty() and b.invite().is_empty()), "拒絕後雙方清掉邀請")
	check(await until(func(): return a.notices.has("乙 拒絕了邀請")) and a.starts.is_empty(), "邀請者收到拒絕通知")

	# 取消，以及晚到的接受
	a.net.invite_player.rpc_id(1, b.id(), "solo")
	await until(func(): return not b.invite().is_empty())
	var old: int = b.invite().serial
	a.net.cancel_invite.rpc_id(1, old)
	check(await until(func(): return b.invite().is_empty() and b.notices.has("甲 取消了邀請")), "取消後對方收到通知")
	c.net.invite_player.rpc_id(1, b.id(), "solo")
	await until(func(): return not b.invite().is_empty())
	b.net.answer_invite.rpc_id(1, old, true)
	check(await until(func(): return b.notices.has("邀請已失效")) and b.starts.is_empty(), "晚到的接受不會接到別人的新邀請")
	c.net.cancel_invite.rpc_id(1, b.invite().serial)
	await until(func(): return b.invite().is_empty())

	# 逾時
	server.invite_ms = 500
	a.notices.clear()
	b.notices.clear()
	a.net.invite_player.rpc_id(1, b.id(), "solo")
	await until(func(): return not b.invite().is_empty())
	var stale: int = b.invite().serial
	check(await until(func(): return a.invite().is_empty() and b.invite().is_empty(), 3000), "逾時後邀請消失")
	check(await until(func(): return a.notices.has("邀請逾時") and b.notices.has("邀請逾時")), "雙方收到逾時通知")
	b.net.answer_invite.rpc_id(1, stale, true)
	await settle()
	check(b.starts.is_empty(), "逾時後不能再接受")
	server.invite_ms = 30000

	# 接受 → 各帶自己的角色開打 → 打完回大廳
	b.net.set_character.rpc_id(1, "shu")
	await until(func(): return b.me.char == "shu")
	a.net.invite_player.rpc_id(1, b.id(), "solo")
	await until(func(): return not b.invite().is_empty())
	b.net.answer_invite.rpc_id(1, b.invite().serial, true)
	check(await until(func(): return a.starts.size() == 1 and b.starts.size() == 1), "接受後開打")
	check(a.starts[0] == [0, ["xiao", "shu"]] and b.starts[0] == [1, ["xiao", "shu"]], "雙方各用自己選的角色")
	check(a.names == ["甲", "乙"] and b.names == ["甲", "乙"], "對戰中顯示雙方暱稱")
	check(await until(func(): return not c.sees("甲").is_empty() and c.sees("甲")[3] and c.sees("乙")[3]), "名單顯示對戰中")
	check(c.starts.is_empty(), "第三人不受影響")
	c.notices.clear()
	c.net.invite_player.rpc_id(1, a.id(), "solo")
	check(await until(func(): return c.notices.has("對方忙線中")), "邀請對戰中的人：忙線")
	a.net.invite_player.rpc_id(1, c.id(), "solo")
	a.net.find_match.rpc_id(1, true)
	await settle()
	check(c.invite().is_empty() and server.waiting.is_empty(), "對戰中不能邀請或配對")
	await finish_matches()
	check(a.ends.size() == 1 and b.ends.size() == 1 and not c.sees("甲")[3], "打完回到閒置")

	# 同時互邀：兩個封包在同一輪送出
	a.net.invite_player.rpc_id(1, b.id(), "solo")
	b.net.invite_player.rpc_id(1, a.id(), "solo")
	check(await until(func(): return a.starts.size() == 2 and b.starts.size() == 2), "同時互邀直接開打")
	await settle()
	check(server.invites.is_empty() and server.matches.size() == 2 and a.starts.size() == 2, "互邀只開一場，沒有殘留邀請")
	await finish_matches()

	# 快速配對
	a.net.find_match.rpc_id(1, true)
	check(await until(func(): return a.me.waiting), "快速配對等待中")
	a.net.find_match.rpc_id(1, false)
	check(await until(func(): return not a.me.waiting), "快速配對可取消")
	a.net.find_match.rpc_id(1, true)
	await until(func(): return a.me.waiting)
	c.net.invite_player.rpc_id(1, b.id(), "solo")
	await until(func(): return not b.invite().is_empty())
	b.net.find_match.rpc_id(1, true)
	check(await until(func(): return a.starts.size() == 3 and b.starts.size() == 3), "快速配對開打")
	check(await until(func(): return c.invite().is_empty()) and server.invites.is_empty(), "配到後手上的邀請取消")
	await finish_matches()

	# 邀請途中斷線：邀請方離開
	a.net.invite_player.rpc_id(1, b.id(), "solo")
	await until(func(): return not b.invite().is_empty())
	b.notices.clear()
	a.net.leave()
	check(await until(func(): return b.invite().is_empty() and b.sees("甲").is_empty()), "邀請者離線：邀請取消、名單移除")
	check(await until(func(): return b.notices.has("對方已離線，邀請取消")), "收到離線通知")

	# 被邀請方沒打招呼就消失（不再收送封包），靠伺服器逾時發現
	var d := await connect_client("丁")
	b.net.invite_player.rpc_id(1, d.id(), "solo")
	await until(func(): return not d.invite().is_empty())
	var dead: MultiplayerAPI = d.net.multiplayer
	set_multiplayer(SceneMultiplayer.new(), d.net.get_parent().get_path())
	var from := Time.get_ticks_msec()
	check(await until(func(): return b.invite().is_empty() and b.sees("丁").is_empty(), 15000), "失聯的人會從名單移除")
	print("  失聯偵測 %.1f 秒" % ((Time.get_ticks_msec() - from) / 1000.0))

	# 同一把金鑰重連：舊的那筆移除，不會出現分身
	var key := Identity.open("")
	key.set_nickname("戊")
	var e1 := await connect_client("戊", "xiao", key)
	var e2 := await connect_client("戊", "xiao", key)
	await settle()
	check(b.players.filter(func(p): return p[1] == "戊").size() == 1, "同一身分只列一次")
	check(b.sees("戊")[0] == e2.id() and e1.id() != e2.id(), "留下的是新連線")

	check(e1.refusals == ["這個身分在別的地方上線了"] and not e1.net.online, "舊連線收到原因並下線")
	c.notices.clear()
	c.net.invite_player.rpc_id(1, b.id(), "亂填")
	await settle()
	check(b.invite().is_empty() and server.invites.is_empty(), "不認得的模式不理")

	# 雙人換角：選兩隻不能重複、邀請帶模式、開打拿到兩隊
	check(c.me.char == "dan" and c.me.partner == "xiao", "預設接替角色和先發不同")
	c.net.set_partner.rpc_id(1, "dan")
	c.net.set_partner.rpc_id(1, "../x")
	await settle()
	check(c.me.partner == "xiao", "接替不能和先發重複，亂填不理")
	c.net.set_partner.rpc_id(1, "shu")
	await until(func(): return c.me.partner == "shu")
	c.net.set_character.rpc_id(1, "shu")
	check(await until(func(): return c.me.char == "shu" and c.me.partner == "dan"), "先發選到接替那隻時兩隻對調")
	b.starts.clear()
	c.starts.clear()
	c.net.invite_player.rpc_id(1, b.id(), "duo")
	check(await until(func(): return not b.invite().is_empty()) and b.invite().mode == "duo", "收到雙人換角邀請")
	b.net.set_partner.rpc_id(1, "dan")  # 接受前還能換人選
	await until(func(): return b.me.partner == "dan")
	b.net.answer_invite.rpc_id(1, b.invite().serial, true)
	check(await until(func(): return c.starts.size() == 1 and b.starts.size() == 1), "雙人換角開打")
	var teams := [["shu", "dan"], [b.me.char, "dan"]]
	check(c.starts == [[0, teams]] and b.starts == [[1, teams]], "雙方拿到同樣的兩隊")
	check(server.matches.values()[0].match.sim.teams == teams, "伺服器用雙人規則")
	await finish_matches()

	# 快速配對只配同一模式
	c.starts.clear()
	b.starts.clear()
	c.net.find_match.rpc_id(1, true, "duo")
	await until(func(): return c.me.waiting)
	b.net.find_match.rpc_id(1, true, "solo")
	await until(func(): return b.me.waiting)
	await settle()
	check(c.starts.is_empty() and b.starts.is_empty() and c.me.waiting, "不同模式的快速配對不會配在一起")
	b.net.find_match.rpc_id(1, true, "duo")
	check(await until(func(): return c.starts.size() == 1 and b.starts.size() == 1), "同模式快速配對開打")
	check(c.starts[0][1][0] is Array and server.waiting.is_empty(), "配到雙人換角，排隊清空")
	await finish_matches()

	# 快速配對只配同樣選有道具或沒道具的
	c.starts.clear()
	b.starts.clear()
	c.net.find_match.rpc_id(1, true, "solo", true)
	await until(func(): return c.me.waiting)
	b.net.find_match.rpc_id(1, true, "solo", false)
	await until(func(): return b.me.waiting)
	await settle()
	check(c.starts.is_empty() and b.starts.is_empty() and server.waiting.size() == 2, "道具選擇不同的快速配對不會配在一起")
	b.net.find_match.rpc_id(1, true, "solo", true)
	check(await until(func(): return c.starts.size() == 1 and b.starts.size() == 1), "道具選擇相同就配到")
	check(c.items > 0 and c.items == b.items and server.matches[c.id()].match.sim.item.seed == c.items and server.waiting.is_empty(), "雙方和伺服器拿到同一個道具種子")
	await finish_matches()
	for m in 2:
		[c, b][m].net.find_match.rpc_id(1, true, "solo", false)
		await until(func(): return c.me.waiting or c.starts.size() == 2)
	check(await until(func(): return c.starts.size() == 2 and b.starts.size() == 2) and c.items == 0 and b.items == 0
		and server.matches[c.id()].match.sim.item.seed == 0, "雙方都選沒道具：這一場沒有道具")
	await finish_matches()

	# 邀請用邀請人的設定，對方看得到
	for on in [true, false]:
		b.starts.clear()
		c.starts.clear()
		c.net.invite_player.rpc_id(1, b.id(), "solo", on)
		check(await until(func(): return not b.invite().is_empty()) and b.invite().items == on and c.invite().items == on, "邀請帶著邀請人的道具設定（%s）" % on)
		b.net.answer_invite.rpc_id(1, b.invite().serial, true)
		check(await until(func(): return b.starts.size() == 1 and c.starts.size() == 1) and (b.items > 0) == on and b.items == c.items, "照邀請人的設定開打")
		await finish_matches()

	# 同名不同人分得出來
	var fake := await connect_client("丙")
	await until(func(): return b.players.filter(func(p): return p[1] == "丙").size() == 2)
	var twins: Array = b.players.filter(func(p): return p[1] == "丙")
	check(twins.size() == 2 and twins[0][2] != twins[1][2], "同名玩家短碼不同")

	# 對戰中斷線
	b.ends.clear()
	b.net.invite_player.rpc_id(1, c.id(), "solo")
	await until(func(): return not c.invite().is_empty())
	c.net.answer_invite.rpc_id(1, c.invite().serial, true)
	await until(func(): return server.matches.size() == 2)
	server.hold_ms = 500  # 斷線重連本身在 test_rejoin.gd
	c.net.leave()
	check(await until(func(): return b.ends.size() == 1) and b.ends[0] == [0, "對手斷線超過時間，判你勝"], "對戰中對手沒回來判勝")
	server.hold_ms = 10000
	check(await until(func(): return server.matches.is_empty() and b.sees("丙")[0] == fake.id()), "比賽清掉，名單只剩在線的人")

	# 狂送指令不會放大成廣播
	await settle()
	var pushes := []
	b.net.lobby_changed.connect(func(_p, _m): pushes.append(1))
	for k in 20:
		fake.net.set_character.rpc_id(1, fake.me.char)
	await settle()
	check(pushes.is_empty(), "角色沒變就不廣播")
	for k in 300:
		fake.net.set_character.rpc_id(1, "wa" if k % 2 else "dan")
	check(await until(func(): return fake.me.char == "wa" and b.sees("丙") != []), "狂換角色後狀態正確")
	await settle()
	check(pushes.size() >= 1 and pushes.size() <= 20, "300 次換角合併成少數幾次廣播（%d 次）" % pushes.size())

	await rematch_tests()
	await test_limits(b, fake)

	if mixed:
		await test_transports(b, fake)

	print("failures=%d" % failures)
	quit(1 if failures else 0)

func start_match(x: Client, y: Client) -> void:
	x.net.invite_player.rpc_id(1, y.id(), "solo")
	await until(func(): return not y.invite().is_empty())
	y.net.answer_invite.rpc_id(1, y.invite().serial, true)

# 人數、場數上限：滿了就拒絕新的，已經開打的不受影響
func test_limits(x: Client, y: Client) -> void:
	var g := await connect_client("庚")
	var key := Identity.open("")
	key.set_nickname("辛")
	var h := await connect_client("辛", "wa", key)
	server.max_matches = 1
	x.starts.clear()
	y.starts.clear()
	x.ends.clear()
	await start_match(x, y)
	check(await until(func(): return x.starts.size() == 1 and y.starts.size() == 1), "場數上限內可以開打")
	await settle()
	var pushes := []
	x.net.lobby_changed.connect(func(_p, _m): pushes.append(1))
	await start_match(g, h)
	var full := "目前對戰場次已滿（1 場），請稍後再試"
	check(await until(func(): return g.notices.has(full) and h.notices.has(full)), "場次滿了：雙方收到說明")
	check(await until(func(): return g.invite().is_empty() and h.invite().is_empty()) and g.starts.is_empty(), "場次滿了：不開打、邀請清掉")
	g.net.find_match.rpc_id(1, true)
	await until(func(): return g.me.waiting)
	h.net.find_match.rpc_id(1, true)
	check(await until(func(): return h.notices.count(full) == 2 and not g.me.waiting) and h.starts.is_empty(), "場次滿了：快速配對也擋")
	await settle()
	check(x.ends.is_empty() and server.matches.size() == 2, "已經開打的那場不受影響")
	check(pushes.is_empty(), "對戰中不送大廳名單")
	await finish_matches()
	check(await until(func(): return not pushes.is_empty() and not x.sees("庚").is_empty()), "打完回大廳就收到最新名單")
	await start_match(g, h)
	check(await until(func(): return g.starts.size() == 1 and h.starts.size() == 1), "有空位後可以開打")
	await finish_matches()

	server.max_players = server.lobby.size()
	var late := node("late")
	late.identity = Identity.open("")
	late.identity.set_nickname("晚到")
	var told := []
	late.refused.connect(func(t): told.append(t))
	late.join("127.0.0.1", port)
	check(await until(func(): return not told.is_empty()) and told[0] == "伺服器已滿（%d 人），請稍後再試" % server.max_players, "人數滿了：收到說明")
	check(not late.online and server.lobby.size() == server.max_players, "人數滿了：不列入名單")
	var again := await connect_client("辛", "wa", key)
	check(server.lobby.size() == server.max_players and again.net.online, "人數滿了，同一個身分重連仍然可以")
	server.max_players = 80
	server.max_matches = 30
	g.net.leave()
	again.net.leave()
	await until(func(): return server.lobby.size() == 2)

# 兩種傳輸共用 peer id：不能用另一種傳輸冒用線上的人，也不能擠爆
func test_transports(phone: Client, other: Client) -> void:
	var web := phone if phone.net.multiplayer.multiplayer_peer is WebSocketMultiplayerPeer else other
	check(web.net.multiplayer.multiplayer_peer is WebSocketMultiplayerPeer, "其中一人走 WebSocket")
	var peer: MultiplayerPeer = server.multiplayer.multiplayer_peer
	var before: Dictionary = server.gate.players[web.id()].duplicate()

	# ENet 的 peer id 由客戶端在連線時自己填，這裡直接填成瀏覽器玩家的 id
	var raw := ENetConnection.new()
	raw.create_host(1, 3)
	var link := raw.connect_to_host("127.0.0.1", port, 3, web.id())
	var seen := {"up": false, "down": false, "data": 0}
	check(await until(func():
		var event: Array = raw.service()
		match event[0]:
			ENetConnection.EVENT_CONNECT:
				seen.up = true
				link.send(0, "junk".to_utf8_buffer(), ENetPacketPeer.FLAG_RELIABLE)
			ENetConnection.EVENT_RECEIVE:
				seen.data += 1
			ENetConnection.EVENT_DISCONNECT:
				seen.down = true
		return seen.down), "用 ENet 冒用瀏覽器玩家的 id：被切斷")
	check(seen.up and seen.data == 0, "冒用者收不到任何訊息")
	await settle()
	check(server.gate.players.get(web.id()) == before and web.net.online, "原本的人不受影響")
	web.net.set_avatar.rpc_id(1, "shu")
	check(await until(func(): return web.me.avatar == "shu"), "原本的人還能送指令")
	check(peer._enet_refused.is_empty(), "拒絕紀錄有清掉")

	# WebSocket 連線上限（防灌爆，不看有沒有登入）
	peer.max_peers = peer._ws_ids.size()
	var extra := node("extra")
	extra.identity = Identity.open("")
	extra.identity.set_nickname("擠")
	var lost := []
	extra.connection_lost.connect(func(t): lost.append(t))
	extra.join("ws://127.0.0.1:%d" % (port + 1), 0)
	check(await until(func(): return not lost.is_empty(), 12000) and not extra.online, "WebSocket 滿了就拒絕")
	check(web.net.online and peer._ws_refused.is_empty(), "滿了不影響線上的人")
	peer.max_peers = 256

	# 伺服器不見：客戶端幾秒內發現（TCP 連線還開著，只是沒有回應）
	web.net.connection_lost.connect(func(t): lost.append(t))
	lost.clear()
	server.process_mode = Node.PROCESS_MODE_DISABLED
	set_multiplayer(SceneMultiplayer.new(), server.get_parent().get_path())
	check(await until(func(): return not lost.is_empty(), 12000) and not web.net.online, "伺服器沒回應：瀏覽器端判定斷線")

# 邀請開打，回傳雙方是否都收到開始
func duel(x: Client, y: Client) -> bool:
	x.starts.clear()
	y.starts.clear()
	x.net.invite_player.rpc_id(1, y.id(), "solo")
	await until(func(): return not y.invite().is_empty())
	y.net.answer_invite.rpc_id(1, y.invite().serial, true)
	return await until(func(): return x.starts.size() == 1 and y.starts.size() == 1)

func end_match(x: Client, y: Client, winner: int) -> void:
	x.rematch = {}
	y.rematch = {}
	server._finish(server.matches[x.id()], winner, "")
	await until(func(): return not x.rematch.is_empty() and not y.rematch.is_empty())
	await settle()

func rematch_tests() -> void:
	var x := await connect_client("庚", "xiao")
	var y := await connect_client("辛", "wa")
	var z := await connect_client("壬", "dan")
	check(x.sees("庚")[5] == [0, 0, 0], "新玩家戰績是零")
	await duel(x, y)
	await end_match(x, y, 0)
	check(x.rematch.records == [[1, 0, 0], [0, 1, 0]] and y.rematch.records == [[0, 1, 0], [1, 0, 0]], "勝負各記一筆")
	check(z.sees("庚")[5] == [1, 0, 0] and z.sees("辛")[5] == [0, 1, 0], "大廳看得到戰績")
	check(z.sees("庚")[3], "等再戰的人顯示忙線")
	z.notices.clear()
	z.net.invite_player.rpc_id(1, x.id(), "solo")
	check(await until(func(): return z.notices.has("對方忙線中")), "等再戰的人不能被邀請")

	var serial: int = x.rematch.serial
	z.net.rematch.rpc_id(1, serial, true)
	x.starts.clear()
	y.starts.clear()
	x.net.rematch.rpc_id(1, serial, true)
	x.net.rematch.rpc_id(1, serial, true)
	check(await until(func(): return x.rematch.mine and y.rematch.theirs), "一方按再戰，對方看得到")
	await settle()
	check(x.starts.is_empty(), "只有一方按（按兩次也一樣）不會開打")
	y.net.rematch.rpc_id(1, serial, true)
	check(await until(func(): return x.starts.size() == 1 and y.starts.size() == 1), "雙方都按就再戰")
	check(x.starts[0] == [0, ["xiao", "wa"]] and y.starts[0] == [1, ["xiao", "wa"]] and server.rematches.is_empty(), "再戰座位、角色不變")
	check(x.items > 0 and x.items == y.items, "再戰沿用有道具")

	await end_match(x, y, -1)
	check(x.rematch.records == [[1, 0, 1], [0, 1, 1]], "平手另外記")
	y.net.rematch.rpc_id(1, serial, true)  # 上一次的編號
	await settle()
	check(not x.rematch.theirs, "舊編號的回覆不理")
	y.net.rematch.rpc_id(1, y.rematch.serial, false)
	check(await until(func(): return x.rematch.get("closed") == "對方回大廳了"), "一方回大廳，另一方收到通知")
	await settle()
	check(server.rematches.is_empty() and not z.sees("庚")[3], "之後雙方恢復閒置")

	x.starts.clear()
	y.starts.clear()
	x.net.invite_player.rpc_id(1, y.id(), "solo", false)
	await until(func(): return not y.invite().is_empty())
	y.net.answer_invite.rpc_id(1, y.invite().serial, true)
	await until(func(): return x.starts.size() == 1 and y.starts.size() == 1)
	await end_match(x, y, 0)
	x.items = -1
	x.net.rematch.rpc_id(1, x.rematch.serial, true)
	y.net.rematch.rpc_id(1, y.rematch.serial, true)
	check(await until(func(): return x.starts.size() == 2 and y.starts.size() == 2) and x.items == 0 and y.items == 0, "再戰沿用沒道具")
	await end_match(x, y, 0)

	server.rematch_ms = 500
	await duel(x, y)
	await end_match(x, y, 1)
	check(await until(func(): return x.rematch.get("closed") == "沒有等到再戰" and y.rematch.has("closed"), 3000), "再戰逾時")
	server.rematch_ms = Net.REMATCH_TIMEOUT_MS

	await duel(x, y)
	await end_match(x, y, 0)
	x.net.invite_player.rpc_id(1, z.id(), "solo")
	check(await until(func(): return y.rematch.has("closed") and not z.invite().is_empty()), "改去邀別人就取消再戰")
	x.net.cancel_invite.rpc_id(1, x.invite().get("serial", 0))
	await until(func(): return z.invite().is_empty())

	await duel(x, y)
	await end_match(x, y, 0)
	y.net.leave()
	check(await until(func(): return x.rematch.get("closed") == "對方已離線"), "等再戰時對方離線")

	# 中途離線算敗場，也不會問再戰
	await duel(x, z)
	var before: Array = x.sees("庚")[5]
	x.rematch = {}
	server.hold_ms = 500
	z.net.leave()
	check(await until(func(): return not x.ends.is_empty() and x.ends.back() == [0, "對手斷線超過時間，判你勝"] and x.sees("庚")[5][0] == before[0] + 1), "對手中途離線記勝")
	await settle()
	check(x.rematch.is_empty() and server.rematches.is_empty(), "中途離線不問再戰")
	var saved: Array = server.records.of(server.gate.players[x.id()].id)
	var again := preload("res://scripts/records.gd").new()
	check(again.open("user://records.json") and again.of(server.gate.players[x.id()].id) == saved, "戰績寫進檔案，重開讀得回來")
