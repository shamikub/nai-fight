# 斷線重連：一台伺服器和幾個客戶端在同一個行程，實際走 UDP。
# 每個客戶端前面有一個中繼，可以「拔網路」（封包全丟）和「換 IP」（伺服器看到的來源位址改變）。
# 客戶端的對戰邏輯就是手機用的 client_match.gd；接畫面的部分由 tests/run.sh 用真的 main.gd 跑。
extends SceneTree

const Net := preload("res://scripts/net.gd")
const Sim := preload("res://scripts/sim.gd")
const Identity := preload("res://scripts/auth/identity.gd")
const ClientMatch := preload("res://scripts/client_match.gd")

var failures := 0
var port := 20000 + randi() % 20000
var server: Node
var clients: Array = []
var relays: Array = []
var count := 0

# 模擬手機和伺服器之間的網路
class Relay:
	var front := PacketPeerUDP.new()
	var port := 0
	var server_port := 0
	var host := 2          # 伺服器看到的來源是 127.0.0.host
	var cut := false
	var delay_ms := 0      # 爛網路：單程延遲、抖動、掉包率
	var jitter_ms := 0
	var loss := 0.0
	var _queue: Array = [] # [送出時間, 送法]
	var ups := {}          # 客戶端的 "ip:port" -> {"udp", "ip", "port"}

	func listen(at: int, to: int) -> void:
		port = at
		server_port = to
		assert(front.bind(at, "127.0.0.1") == OK)

	func _socket() -> PacketPeerUDP:
		var udp := PacketPeerUDP.new()
		assert(udp.bind(0, "127.0.0.%d" % host) == OK)
		udp.set_dest_address("127.0.0.1", server_port)
		return udp

	# 換網路（Wi-Fi 切 4G）：舊連線之後的封包從新位址出去，伺服器不認得
	func change_ip() -> void:
		host += 1
		for up in ups.values():
			up.udp.close()
			up.udp = _socket()

	func poll() -> void:
		while front.get_available_packet_count() > 0:
			var data := front.get_packet()
			var ip := front.get_packet_ip()
			var from := front.get_packet_port()
			var key := "%s:%d" % [ip, from]
			if not ups.has(key):
				ups[key] = {"udp": _socket(), "ip": ip, "port": from}
			if not cut:
				var udp: PacketPeerUDP = ups[key].udp
				_later(func(): udp.put_packet(data))
		for up in ups.values():
			while up.udp.get_available_packet_count() > 0:
				var data: PackedByteArray = up.udp.get_packet()
				if not cut:
					var ip: String = up.ip
					var at: int = up.port
					_later(func():
						front.set_dest_address(ip, at)
						front.put_packet(data))
		var now := Time.get_ticks_msec()
		var waiting: Array = []
		for item in _queue:
			if item[0] <= now:
				item[1].call()
			else:
				waiting.append(item)
		_queue = waiting

	func _later(send: Callable) -> void:
		if loss > 0.0 and randf() < loss:
			return
		if delay_ms == 0 and jitter_ms == 0:
			send.call()
		else:
			_queue.append([Time.get_ticks_msec() + delay_ms + randi() % (jitter_ms + 1), send])

# 一支手機：和 main.gd 做一樣的事，只是沒有畫面
class Client:
	var net: Node
	var relay: Relay
	var address := ""
	var port := 0
	var nickname := ""
	var live: RefCounted
	var me := {}
	var players := []
	var notices := []
	var refusals := []
	var suspends := []   # [away, left_ms, chances]
	var resumes := []    # {"info", "sum"}
	var ends := []       # [winner, reason, state]
	var lost := 0
	var away_sim: Array = []
	var play := Callable()  # 換一種打法；沒給就用下面的 bits()

	func join() -> void:
		net.join(address, port)

	func wire() -> void:
		net.lobby_changed.connect(func(p, m):
			players = p
			me = m
			if live != null and live.lost_at != 0:
				live = null)  # 座位沒了
		net.notice.connect(func(t): notices.append(t))
		net.refused.connect(func(t): refusals.append(t))
		net.match_started.connect(func(side, chars, _stage, items): live = ClientMatch.new(side, chars, items, net.computers))
		net.match_suspended.connect(func(away, left, chances):
			suspends.append([away, left, chances])
			if live != null:
				live.suspend(away, left, chances, Time.get_ticks_msec()))
		net.match_resumed.connect(func(info):
			if live == null:
				live = ClientMatch.new(info.side, info.chars)
			live.resume(info, Time.get_ticks_msec())
			resumes.append({"info": info, "sum": live.session.sim.checksum()}))
		net.inputs_received.connect(func(seat, first, bits, has, advantage):
			if live != null:
				live.session.receive(seat, first, bits, has, advantage))
		net.state_corrected.connect(func(at, state):
			if live != null:
				live.session.resync(at, state))
		net.match_ended.connect(func(w, reason, state):
			ends.append([w, reason, state])
			live = null)
		net.connection_lost.connect(func(_t):
			lost += 1
			if live != null:
				live.lose(Time.get_ticks_msec()))

	# 0 號走近後連續出招，1 號偶爾前進
	func bits() -> int:
		if play.is_valid():
			return play.call()
		var f: int = live.session.frame
		if live.side != 0:
			return Sim.RIGHT if f % 90 < 12 else 0
		var shot: Dictionary = live.session.sim.snapshot()
		if absf(shot.f[1].x - shot.f[0].x) > 150.0:
			return Sim.RIGHT
		if shot.f[0].meter >= Sim.METER_STOCK and f % 20 < 3:
			return Sim.ULT
		return Sim.KICK if f % 40 < 6 else 0

	func tick() -> void:
		if live == null:
			return
		var now := Time.get_ticks_msec()
		if live.lost_at != 0:
			if live.gave_up(now):
				live = null
				net.leave()
			elif live.should_try(now):
				net.leave()
				join()
			return
		if not net.match_live:
			return
		live.tick(bits(), now)
		net.send(live.session.outgoing())
		var report: Array = live.session.checksum_report()
		if not report.is_empty():
			net.report_checksum.rpc_id(1, report[0], report[1])
		net.flush()

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1

func _initialize() -> void:
	physics_frame.connect(func():
		for c in clients:
			c.tick())
	process_frame.connect(func():
		for r in relays:
			r.poll())
	run.call_deferred()

func node(label: String) -> Node:
	var holder := Node.new()
	holder.name = label
	root.add_child(holder)
	set_multiplayer(SceneMultiplayer.new(), holder.get_path())
	var net := Net.new()
	net.name = "Net"
	holder.add_child(net)
	return net

func key(nickname: String) -> RefCounted:
	var identity: RefCounted = Identity.open("")
	identity.set_nickname(nickname)
	return identity

func connect_client(nickname: String, identity: RefCounted = null, websocket := false) -> Client:
	var c := Client.new()
	count += 1
	c.nickname = nickname
	c.net = node("c%d" % count)
	c.net.identity = identity if identity != null else key(nickname)
	if websocket:
		c.address = "ws://127.0.0.1:%d" % (port + 1)
	else:
		c.relay = Relay.new()
		c.relay.listen(port + 10 + count, port)
		relays.append(c.relay)
		c.address = "127.0.0.1"
		c.port = c.relay.port
	c.wire()
	clients.append(c)
	c.join()
	check(await until(func(): return c.me.get("id", 0) != 0 or c.live != null), "%s 連上" % nickname)
	return c

func drop_client(c: Client) -> void:
	clients.erase(c)
	c.net.leave()
	c.net.get_parent().queue_free()

func until(done: Callable, ms := 8000) -> bool:
	var deadline := Time.get_ticks_msec() + ms
	while not done.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await process_frame
	return true

func wait(ms: int) -> void:
	await create_timer(ms / 1000.0).timeout

func game() -> Dictionary:
	return server.games.values()[0] if not server.games.is_empty() else {}

# 邀請開打，打到 frame 以後
func start(a: Client, b: Client, mode := "solo", frame := 240) -> void:
	a.live = null
	b.live = null
	for c in [a, b]:
		c.ends.clear()
		c.suspends.clear()
		c.resumes.clear()
		c.notices.clear()
	a.net.invite_player.rpc_id(1, b.me.id, mode)
	await until(func(): return not b.me.invite.is_empty())
	b.net.answer_invite.rpc_id(1, b.me.invite.serial, true)
	check(await until(func(): return a.live != null and b.live != null and a.live.session.frame >= frame and b.live.session.frame >= frame, 20000), "開打（%s）" % mode)

func stop() -> void:
	for m in server.games.values():
		server._finish(m, 0, "")
	await wait(400)

# 接回當下三方的血量、怒氣、位置
func check_same_state(label: String, a: Client, b: Client) -> void:
	var both := not a.resumes.is_empty() and not b.resumes.is_empty()
	check(both, "%s：雙方都收到接回" % label)
	if not both:
		return
	var x: Dictionary = a.resumes.back()
	var y: Dictionary = b.resumes.back()
	var fields := func(state: Dictionary) -> Array:
		return state.f.map(func(f): return [f.hp, f.meter, f.x, f.y])
	check(x.sum == y.sum and x.info.frame == y.info.frame and x.info.epoch == y.info.epoch
		and fields.call(x.info.state) == fields.call(y.info.state),
		"%s：接回後雙方狀態一致 frame=%d 血量/怒氣/位置=%s" % [label, x.info.frame, fields.call(x.info.state)])
	var m := game()
	check(not m.is_empty() and m.epoch == x.info.epoch, "%s：和伺服器同一輪" % label)

# 接回後繼續打 frames 格，雙方有在前進、伺服器沒有修正過任何一方
func check_plays_on(label: String, a: Client, b: Client, frames := 180) -> void:
	var from: int = game().match.frame if not game().is_empty() else 0
	check(await until(func(): return not game().is_empty() and game().match.frame >= from + frames, 15000)
		and game().match.resyncs == 0, "%s：接著打 %d 格，沒有任何狀態修正" % [label, frames])

func run() -> void:
	OS.set_environment("NAIJIA_DATA", "user://test_rejoin_players.json")
	OS.set_environment("NAIJIA_SPECTATE", "off")
	DirAccess.remove_absolute("user://test_rejoin_players.json")
	server = node("srv")
	check(server.start_server(port, port + 1, "*") == OK, "伺服器啟動")
	server.pick_ms = 0  # 湊到就開打；選角在 test_pick.gd
	check(server.hold_ms == 10000 and server.MAX_DROPS == 3 and server.away_limit_ms == 20000, "保留 10 秒、每場 3 次、合計 20 秒")
	server.resume_ms = 800

	test_protocol()
	var a := await connect_client("甲")
	var b := await connect_client("乙")

	await test_three_seconds(a, b)
	await test_ip_change(a, b)
	await test_duo(a, b)
	await test_both(a, b)
	await test_impostor(a, b)
	b = await test_app_restart(a, b)
	await test_timeout(a, b)
	await test_limits(a, b)
	await test_websocket(a)
	test_give_up()

	print("failures=%d" % failures)
	quit(1 if failures else 0)

# 舊版 App 只認得 enter_lobby 和 refuse 的編號；RPC 編號照名稱排序，不能被新訊息擠掉
func test_protocol() -> void:
	var names: Array = Net.new().get_script().get_rpc_config().keys().map(func(n): return String(n))
	names.sort()
	check(Net.PROTOCOL == 17 and names.find("enter_lobby") == 4 and names.find("refuse") == 11,
		"協定 17；舊版看得到「請更新」（enter_lobby=%d refuse=%d）" % [names.find("enter_lobby"), names.find("refuse")])

func test_three_seconds(a: Client, b: Client) -> void:
	print("== 斷線 3 秒接回並打完")
	await start(a, b)
	var from := Time.get_ticks_msec()
	b.relay.cut = true
	check(await until(func(): return not a.suspends.is_empty(), 5000), "對手收到暫停")
	print("  偵測 %.1f 秒" % ((Time.get_ticks_msec() - from) / 1000.0))
	check(a.live.paused() and a.suspends.back()[0] == 2 and a.suspends.back()[1] > 9000 and a.suspends.back()[2] == [3, 2],
		"暫停內容：誰不在、剩多久、還能斷幾次 %s" % [a.suspends.back()])
	var stopped: int = a.live.session.frame
	await wait(3000 - (Time.get_ticks_msec() - from))
	check(a.live.session.frame == stopped and a.ends.is_empty(), "暫停期間不前進、不判輸")
	b.relay.cut = false
	check(await until(func(): return not a.resumes.is_empty() and not b.resumes.is_empty(), 10000), "3 秒後接回")
	check(a.resumes.back().info.countdown_ms == 800 and a.live.go_at != 0, "恢復前有倒數")
	check_same_state("斷線 3 秒", a, b)
	check(await until(func(): return not a.ends.is_empty() and not b.ends.is_empty(), 90000), "打完")
	check(a.ends[0][0] == 0 and a.ends[0][1] == "" and a.ends[0][2] == b.ends[0][2], "正常分出勝負，雙方最終狀態相同 hp=%s" % [a.ends[0][2].f.map(func(f): return f.hp)])
	await wait(300)

func test_ip_change(a: Client, b: Client) -> void:
	print("== 換 IP 接回")
	await start(a, b)
	var old: int = b.me.id
	var was: String = server.multiplayer.multiplayer_peer.enet.get_peer(game().peers[1]).get_remote_address()
	b.relay.change_ip()
	check(await until(func(): return not a.resumes.is_empty() and not b.resumes.is_empty(), 12000), "換 IP 後接回")
	var now_at: String = server.multiplayer.multiplayer_peer.enet.get_peer(game().peers[1]).get_remote_address()
	check(was != now_at and game().peers[1] != old and b.lost >= 1, "新位址、新連線（%s -> %s），同一個座位" % [was, now_at])
	check_same_state("換 IP", a, b)
	await check_plays_on("換 IP", a, b)
	await stop()

func test_duo(a: Client, b: Client) -> void:
	print("== 雙人換角")
	await start(a, b, "duo")
	b.relay.cut = true
	await wait(3000)
	b.relay.cut = false
	check(await until(func(): return not a.resumes.is_empty() and not b.resumes.is_empty(), 10000), "雙人換角接回")
	check_same_state("雙人換角", a, b)
	check(a.resumes.back().info.state.teams.size() == 2 and a.live.session.sim.duo(), "兩隊都在")
	await check_plays_on("雙人換角", a, b)
	await stop()

func test_both(a: Client, b: Client) -> void:
	print("== 雙方同時斷線")
	await start(a, b)
	a.relay.cut = true
	b.relay.cut = true
	check(await until(func(): return not game().is_empty() and game().away[0] != 0 and game().away[1] != 0, 5000), "雙方都暫停")
	await wait(1500)
	a.relay.cut = false
	b.relay.cut = false
	check(await until(func(): return not a.resumes.is_empty() and not b.resumes.is_empty() and game().away == [0, 0], 12000), "雙方都接回")
	await wait(1200)
	check_same_state("同時斷線", a, b)
	await check_plays_on("同時斷線", a, b)
	await stop()
	# 兩邊都沒回來：平手
	server.hold_ms = 2000
	await start(a, b)
	a.relay.cut = true
	b.relay.cut = true
	check(await until(func(): return server.games.is_empty(), 8000), "雙方都超時：場次結束")
	a.relay.cut = false
	b.relay.cut = false
	check(await until(func(): return a.notices.has("雙方斷線，平手") and b.notices.has("雙方斷線，平手"), 20000), "連回來告知平手")
	check(await until(func(): return a.live == null and b.live == null, 5000), "雙方離開對戰")
	server.hold_ms = 10000

func test_impostor(a: Client, b: Client) -> void:
	print("== 冒用身分")
	await start(a, b)
	var seat: int = game().peers[1]
	b.relay.cut = true
	await until(func(): return game().away[1] != 0)
	# 同樣的暱稱、自己的金鑰
	var fake := await connect_client("乙")
	await wait(600)
	check(fake.live == null and fake.resumes.is_empty() and game().away[1] != 0, "同暱稱不同金鑰：拿不到座位")
	drop_client(fake)
	# 拿受害者的公鑰（公開資訊），但沒有私鑰
	var thief: RefCounted = key("乙")
	var forged := Forged.new()
	forged.victim = b.net.identity
	forged.thief = thief
	var c := Client.new()
	c.net = node("thief")
	c.net.identity = forged
	c.wire()
	c.address = "127.0.0.1"
	c.port = port
	c.join()
	check(await until(func(): return not c.refusals.is_empty(), 8000), "冒用公鑰：驗證失敗")
	check(c.resumes.is_empty() and game().away[1] != 0 and (game().peers[1] == 0 or game().peers[1] == seat), "座位沒有被搶走")
	c.net.leave()
	# 線上的其他人也不能替他送輸入
	var other := await connect_client("路人")
	other.net.send([0, PackedByteArray([16, 16, 16]), 0, 0])
	await wait(300)
	check(game().away[1] != 0, "別人的輸入不算他回來")
	drop_client(other)
	b.relay.cut = false
	check(await until(func(): return not b.resumes.is_empty() and game().away == [0, 0], 10000), "本人回得來")
	await stop()

class Forged extends RefCounted:
	var victim: RefCounted
	var thief: RefCounted
	var nickname := "乙"
	func respond(challenge: PackedByteArray) -> PackedByteArray:
		var mine: Dictionary = JSON.parse_string(thief.respond(challenge).get_string_from_utf8())
		mine.key = JSON.parse_string(victim.respond(challenge).get_string_from_utf8()).key
		return JSON.stringify(mine).to_utf8_buffer()

# App 被系統關掉再打開：只剩金鑰，整場要能重建
func test_app_restart(a: Client, b: Client) -> Client:
	print("== App 重開")
	await start(a, b)
	var identity: RefCounted = b.net.identity
	drop_client(b)
	check(await until(func(): return not a.suspends.is_empty()), "對手收到暫停")
	await wait(500)
	var again := await connect_client("乙", identity)
	check(await until(func(): return not a.resumes.is_empty() and not again.resumes.is_empty()), "重開後接回")
	check(again.live != null and again.live.side == 1, "拿回原本的位置")
	check_same_state("App 重開", a, again)
	await check_plays_on("App 重開", a, again)
	await stop()
	return again

func test_timeout(a: Client, b: Client) -> void:
	print("== 超時判輸")
	server.hold_ms = 2500
	server.max_matches = 1
	await start(a, b)
	b.relay.cut = true
	await until(func(): return not a.suspends.is_empty())
	var from := Time.get_ticks_msec()
	var c := await connect_client("丙")
	var d := await connect_client("丁")
	c.net.find_match.rpc_id(1, true)
	await until(func(): return c.me.get("waiting", false))
	d.net.find_match.rpc_id(1, true)
	check(await until(func(): return d.notices.has("目前對戰場次已滿（1 場），請稍後再試"), 3000) and server.games.size() == 1, "暫停中的場仍佔場數上限")
	check(await until(func(): return not a.ends.is_empty(), 8000), "超時後判定")
	print("  暫停到判定 %.1f 秒" % ((Time.get_ticks_msec() - from) / 1000.0))
	check(a.ends[0][0] == 0 and a.ends[0][1] == "對手斷線超過時間，判你勝", "留下的人獲勝")
	check(server.games.is_empty() and server.matches.is_empty(), "場數釋放")
	d.net.find_match.rpc_id(1, true)
	await until(func(): return d.me.get("waiting", false))
	c.net.find_match.rpc_id(1, true)
	check(await until(func(): return c.live != null and d.live != null), "別人可以開打了")
	await stop()
	b.relay.cut = false
	check(await until(func(): return b.notices.has("你斷線超過時間，這場判負") and b.live == null, 20000), "晚回來的人被告知判負、回到大廳")
	drop_client(c)
	drop_client(d)
	server.max_matches = 30
	server.hold_ms = 10000

# 主動斷掉再連回來
func blink(c: Client) -> void:
	c.net.leave()
	c.live.lose(Time.get_ticks_msec())

func test_limits(a: Client, b: Client) -> void:
	print("== 反覆斷線到上限")
	server.resume_ms = 200
	await start(a, b)
	for k in 3:
		b.resumes.clear()
		blink(b)
		check(await until(func(): return not b.resumes.is_empty() and game().get("away", []) == [0, 0]), "第 %d 次斷線接回" % (k + 1))
		await wait(400)
	check(a.suspends.back()[2] == [3, 0], "告知剩 0 次")
	blink(b)
	check(await until(func(): return not a.ends.is_empty()), "第 4 次直接判定")
	check(a.ends[0][0] == 0 and a.ends[0][1] == "對手斷線次數超過上限，判你勝", "超過次數判輸")
	check(await until(func(): return b.notices.has("你斷線次數超過上限，這場判負") and b.live == null), "斷線方被告知")
	# 合計秒數
	server.away_limit_ms = 3000
	await start(a, b)
	b.relay.cut = true
	await until(func(): return not a.suspends.is_empty())
	check(a.suspends.back()[1] <= 3000, "剩餘時間受合計上限限制")
	check(await until(func(): return not a.ends.is_empty(), 6000) and a.ends[0][0] == 0, "合計時間用完判輸")
	b.relay.cut = false
	await until(func(): return b.live == null, 20000)
	server.away_limit_ms = 20000
	server.resume_ms = 800

# 網頁版走 WebSocket
func test_websocket(a: Client) -> void:
	print("== 手機對網頁（WebSocket）")
	var w := await connect_client("網", null, true)
	await until(func(): return a.live == null and a.me.get("id", 0) != 0, 20000)
	await start(a, w)
	blink(w)
	check(await until(func(): return not a.resumes.is_empty() and not w.resumes.is_empty()), "WebSocket 接回")
	await wait(1000)
	check_same_state("WebSocket", a, w)
	await check_plays_on("WebSocket", a, w)
	await stop()

# 一直連不回來：客戶端自己放棄
func test_give_up() -> void:
	var m := ClientMatch.new(0, ["xiao", "wa"])
	m.lose(1000)
	check(m.should_try(1000) and not m.should_try(1100) and m.should_try(1000 + ClientMatch.TRY_MS), "重連嘗試有間隔")
	m.lose(5000)
	check(not m.should_try(5100) and m.should_try(5000 + ClientMatch.RETRY_MS), "失敗後很快再試")
	check(not m.gave_up(15999) and m.gave_up(1000 + ClientMatch.GIVE_UP_MS), "超過時限放棄")
	check(not m.tick(Sim.RIGHT, 2000), "斷線中不前進")
