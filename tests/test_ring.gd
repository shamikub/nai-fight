# 擂台：排隊規則，以及一台伺服器加多個客戶端走真的網路的輪替、離開、斷線超時、平手、觀看。
# 加 -- --mixed：手機（UDP）和瀏覽器（WebSocket）混在同一個擂台。
extends "res://tests/test_lobby.gd"

const Sim := preload("res://scripts/sim.gd")
const Rings := preload("res://scripts/rings.gd")
const RingWatch := preload("res://scripts/ring_watch.gd")

var watches := {}  # Client -> RingWatch
var seats := {}    # Client -> 這場的座位

func rules() -> void:
	var r := Rings.new()
	var id: int = r.open("a").id
	check(r.open("a").is_empty() and r.join(id, "a", 0) != "", "一個人只能在一個擂台")
	check(r.ready(1000000).is_empty(), "一個人不開打")
	for p in ["b", "c", "d"]:
		r.join(id, p, 1000)
	check(r.ready(1000).is_empty() and r.ready(1000 + r.first_ms).size() == 1, "湊到兩人倒數後開打")
	var ring: Dictionary = r.rings[id]
	ring.match = 1
	check(not r.leave("a") and not r.leave("b") and r.leave("d"), "上場中不能離開，排隊中可以")
	r.result(id, 0, [], 0)
	check(ring.queue == ["a", "c", "b"] and ring.champ == "a" and ring.streak == 1, "贏的留下、輸的回隊尾")
	r.result(id, 0, [], 0)
	check(ring.queue == ["a", "b", "c"] and ring.streak == 2, "連勝累計")
	r.result(id, 1, [], 0)
	check(ring.queue == ["b", "c", "a"] and ring.champ == "b" and ring.streak == 1, "換擂主重算")
	r.result(id, -1, [], 0)
	check(ring.queue == ["a", "b", "c"] and ring.champ == "" and ring.streak == 0, "平手兩人回隊尾，下兩位上場")
	r.result(id, 0, [], 0)
	check(r.leave("a") and ring.champ == "" and ring.streak == 0 and ring.queue == ["c", "b"], "擂主離開，連勝歸零")
	r.result(id, 0, ["b"], 0)
	check(ring.queue == ["c"] and ring.streak == 1, "不在線上的人移出")
	r.leave("c")
	check(r.rings.is_empty(), "沒人了就收掉")
	var two: int = r.open("a").id
	r.join(two, "b", 0)
	r.result(two, -1, ["a", "b"], 0)
	check(r.rings.is_empty(), "雙方都斷線平手，擂台收掉")
	var full: int = r.open("p0").id
	for k in range(1, Rings.MAX_MEMBERS):
		r.join(full, "p%d" % k, 0)
	check(r.join(full, "x", 0) != "" and r.join(999, "x", 0) != "", "滿了或不存在的擂台加不進去")

func connect_ringer(nickname: String, character := "xiao") -> Client:
	var c := await connect_client(nickname, character)
	c.net.match_started.connect(func(side, _chars, _stage, _items):
		seats[c] = side
		watches.erase(c))
	c.net.ring_watch_started.connect(func(info): watches[c] = RingWatch.new(info))
	c.net.ring_watch_fed.connect(func(id, first, a, b, hold):
		if watches.has(c) and watches[c].id == id:
			watches[c].feed(first, a, b, hold))
	c.net.ring_watch_ended.connect(func(id, w, why, state):
		if watches.has(c) and watches[c].id == id:
			watches[c].finish(w, why, state))
	return c

func ring_of(c: Client) -> Dictionary:
	return c.me.get("ring", {})

func order(c: Client) -> Array:
	return ring_of(c).get("queue", []).map(func(p): return p.name)

func current() -> Dictionary:
	return server.games.values()[0] if not server.games.is_empty() else {}

func fighting(x: String, y: String) -> bool:
	return await until(func(): return not current().is_empty() and current().names == [x, y])

func win(side: int) -> void:
	server._finish(current(), side, "")

func run() -> void:
	rules()
	OS.set_environment("NAIJIA_DATA", "user://test_ring_players.json")
	DirAccess.remove_absolute("user://test_ring_players.json")
	DirAccess.remove_absolute("user://records.json")
	server = node("srv")
	check(server.start_server(port, port + 1 if mixed else 0, "127.0.0.1") == OK, "伺服器啟動")
	server.pick_ms = 0  # 湊到就開打；選角在 test_pick.gd
	server.rings.gap_ms = 300
	server.rings.first_ms = 300
	var a := await connect_ringer("甲", "xiao")
	var b := await connect_ringer("乙", "wa")
	var c := await connect_ringer("丙", "dan")
	var d := await connect_ringer("丁", "shu")

	# 開、加入、忙線
	d.net.find_match.rpc_id(1, true)
	await until(func(): return d.me.waiting)
	a.net.invite_player.rpc_id(1, b.id(), "solo")
	await until(func(): return not b.invite().is_empty())
	a.net.ring_open.rpc_id(1)
	check(await until(func(): return order(a) == ["甲"] and b.invite().is_empty()), "開擂台，原本的邀請取消")
	check(await until(func(): return d.me.rings.size() == 1 and d.me.rings[0].first == "甲" and d.sees("甲")[6]), "大廳看得到擂台和誰在裡面")
	d.net.invite_player.rpc_id(1, a.id(), "solo")
	check(await until(func(): return d.notices.has("對方忙線中")), "擂台裡的人不能被邀請")
	a.net.invite_player.rpc_id(1, d.id(), "solo")
	a.net.find_match.rpc_id(1, true)
	check(await until(func(): return a.notices.count("請先離開擂台") == 2) and d.invite().is_empty(), "擂台裡的人不能邀請或配對")
	d.net.find_match.rpc_id(1, false)

	var ring: int = d.me.rings[0].id
	b.net.ring_join.rpc_id(1, ring)
	await until(func(): return order(a).size() == 2)
	c.net.ring_join.rpc_id(1, ring)
	check(await until(func(): return order(c) == ["甲", "乙", "丙"]), "三人排隊，順位一致")
	check(d.me.rings[0].items and ring_of(c).items, "列表和擂台頁標出有道具")
	check(ring_of(c).queue[2].me and not ring_of(c).queue[0].me, "標得出自己")

	# 輪替與觀看
	check(await fighting("甲", "乙"), "前兩位開打")
	check(await until(func(): return watches.has(c)) and not watches.has(a) and not watches.has(d), "只有排隊的人收到觀看")
	var m := current()
	check(m.items and m.match.sim.item.seed > 0, "照開擂台的人的設定：有道具")
	for k in 900:  # 打到第一個道具出現
		m.match.inputs[0].append(Sim.RIGHT if k < 60 else (Sim.PUNCH if k % 20 < 3 else 0))
		m.match.inputs[1].append(Sim.LEFT if k < 30 else 0)
	m.seen = [Time.get_ticks_msec() + 60000, Time.get_ticks_msec() + 60000]  # 這兩支不送輸入，別判斷線
	m.match.advance()
	var played := func():
		if not watches.has(c):
			return false
		watches[c].tick()
		return watches[c].frame == m.match.frame
	check(await until(played) and watches[c].sim.checksum() == m.match.sim.checksum(), "觀看端重算的結果和伺服器一致（frame %d）" % m.match.frame)
	check(watches[c].sim.item.phase != 0, "觀看端看得到道具")

	# 中途加入的人拿到目前狀態
	d.net.ring_join.rpc_id(1, ring)
	check(await until(func(): return watches.has(d) and watches[d].frame == m.match.frame) and watches[d].sim.checksum() == m.match.sim.checksum(), "中途加入的人看到目前這場")
	var watched: RefCounted = watches[c]
	win(0)
	check(await until(func():
		watched.tick()
		return watched.winner == 0), "觀看端收到結果")
	check(await until(func(): return order(c) == ["甲", "丙", "丁", "乙"] and ring_of(c).streak == 1), "贏的留下、輸的回隊尾")
	check(a.rematch.is_empty() and server.rematches.is_empty(), "擂台不問再戰")

	check(await fighting("甲", "丙") and seats[a] == 0, "下一位自動上場")
	d.net.ring_leave.rpc_id(1)
	check(await until(func(): return order(b) == ["甲", "丙", "乙"] and ring_of(d).is_empty()), "排隊中離開")
	a.net.ring_leave.rpc_id(1)
	await settle()
	check(order(b) == ["甲", "丙", "乙"], "上場中不能離開")
	win(0)
	check(await until(func(): return order(b) == ["甲", "乙", "丙"] and ring_of(b).streak == 2), "擂主 2 連勝")

	# 擂主在兩場之間離開
	server.rings.gap_ms = 1500
	await fighting("甲", "乙")
	win(0)
	await until(func(): return ring_of(a).streak == 3 and not ring_of(a).fighting)
	a.net.ring_leave.rpc_id(1)
	check(await until(func(): return order(b) == ["丙", "乙"] and ring_of(b).streak == 0 and ring_of(a).is_empty()), "擂主離開，下兩位接手、連勝歸零")
	server.rings.gap_ms = 300

	# 平手
	a.net.ring_join.rpc_id(1, ring)
	check(await fighting("丙", "乙"), "丙對乙")
	await until(func(): return order(a).size() == 3)
	win(-1)
	check(await until(func(): return order(a) == ["甲", "丙", "乙"] and ring_of(a).streak == 0), "平手兩人回隊尾")
	check(await fighting("甲", "丙"), "平手後下兩位上場")

	# 看到一半離開再加入：重新拿完整狀態
	d.net.ring_join.rpc_id(1, ring)
	check(await until(func(): return watches.has(d) and watches[d].id == current().id), "加入時看到目前這場")
	d.net.ring_leave.rpc_id(1)
	await until(func(): return ring_of(d).is_empty())
	watches.erase(d)
	d.net.ring_join.rpc_id(1, ring)
	check(await until(func(): return watches.has(d)), "離開再加入同一場，又看得到")
	d.net.ring_leave.rpc_id(1)
	await until(func(): return ring_of(d).is_empty())

	# 排隊的人離線（上場中的人收不到名單更新，要看排隊的人）
	d.net.ring_join.rpc_id(1, ring)
	check(await until(func(): return order(d) == ["甲", "丙", "乙", "丁"]), "對戰中加入，排在最後")
	d.net.leave()
	check(await until(func(): return server.rings.rings[ring].queue.size() == 3, 12000), "排隊中離線就移出")

	# 上場的人斷線超時
	server.hold_ms = 500
	watches.erase(b)
	a.net.leave()
	check(await until(func(): return order(b) == ["丙", "乙"] and ring_of(b).streak == 1, 12000), "斷線超時判輸、移出擂台")
	check(ring_of(b).queue[0].champ and c.ends.back() == [1, "對手斷線超過時間，判你勝"], "對手成為擂主")

	# 最後都走光
	await fighting("丙", "乙")
	win(0)
	await until(func(): return not ring_of(b).get("fighting", true))
	b.net.ring_leave.rpc_id(1)
	c.net.ring_leave.rpc_id(1)
	check(await until(func(): return server.rings.rings.is_empty() and b.me.rings.is_empty()), "都離開後擂台收掉")

	# 開的人不要道具
	b.net.ring_open.rpc_id(1, false)
	check(await until(func(): return c.me.rings.size() == 1 and not c.me.rings[0].items), "列表標出沒有道具")
	c.net.ring_join.rpc_id(1, c.me.rings[0].id)
	check(await fighting("乙", "丙") and not current().items and current().match.sim.item.seed == 0, "照開擂台的人的設定：沒有道具")

	print("failures=%d" % failures)
	quit(1 if failures else 0)
