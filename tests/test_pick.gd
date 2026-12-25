# 選角頁的規則：配對、邀請、再戰後先選角，鎖定或時間到才開打；有人離開、斷線就取消。
# 手機（UDP）和瀏覽器（WebSocket）各一半，在同一個大廳。
extends SceneTree

const Net := preload("res://scripts/net.gd")
const Identity := preload("res://scripts/auth/identity.gd")

var failures := 0
var port := 20000 + randi() % 20000
var server: Node
var count := 0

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
	var pick := {}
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
	c.net.select_changed.connect(func(i): c.pick = i)
	if count % 2 == 0:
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

# 甲邀請、乙接受，兩邊都進選角
func pair(a: Client, b: Client, mode := "solo") -> void:
	await until(func(): return a.invite().is_empty() and b.invite().is_empty())  # 上一次的名單更新可能還在路上
	for c in [a, b]:
		c.pick = {}
		c.starts.clear()
		c.ends.clear()
		c.notices.clear()
	a.net.invite_player.rpc_id(1, b.id(), mode, false)
	await until(func(): return not b.invite().is_empty())
	b.net.answer_invite.rpc_id(1, b.invite().serial, true)
	check(await until(func(): return a.pick.has("serial") and b.pick.has("serial")), "接受邀請後進選角（%s）" % mode)

func lock(c: Client) -> void:
	c.net.select_lock.rpc_id(1, c.pick.serial)

func end() -> void:
	for m in server.games.values():
		server._finish(m, 0, "")
	await settle()

func run() -> void:
	OS.set_environment("NAIJIA_DATA", "user://test_pick_players.json")
	DirAccess.remove_absolute("user://test_pick_players.json")
	DirAccess.remove_absolute("user://records.json")
	server = node("srv")
	check(server.start_server(port, port + 1, "127.0.0.1") == OK, "伺服器啟動")
	check(server.pick_ms == 20000, "選角 20 秒")
	var a := await connect_client("甲", "xiao")
	var b := await connect_client("乙", "wa")
	var c := await connect_client("丙", "dan")
	await until(func(): return c.players.size() == 3)

	# 邀請：兩邊都能選，馬上看得到對方選誰
	await pair(a, b)
	check(a.pick.side == 0 and b.pick.side == 1 and a.pick.names == ["甲", "乙"] and not a.pick.items and a.pick.left_ms > 15000, "邀請的人是 0 號位，暱稱、道具設定、倒數都有")
	check(a.pick.chars[0][0] == "xiao" and a.pick.chars[1][0] == "wa", "先帶入大廳選的角色")
	check(await until(func(): return c.sees("甲")[3] and c.sees("乙")[3]), "其他人看到他們忙線")
	b.net.select_char.rpc_id(1, b.pick.serial, "gema", "wa")
	check(await until(func(): return a.pick.chars[1][0] == "gema" and b.pick.chars[1][0] == "gema"), "被邀請的人能換角色，對方看得到")
	for bad in [["亂填", "wa"], ["wa", "wa"], ["wa", "亂填"]]:
		b.net.select_char.rpc_id(1, b.pick.serial, bad[0], bad[1])
	b.net.select_char.rpc_id(1, b.pick.serial + 1, "dou", "wa")
	c.net.select_char.rpc_id(1, a.pick.serial, "dou", "wa")
	c.net.select_lock.rpc_id(1, a.pick.serial)
	c.net.select_leave.rpc_id(1, a.pick.serial)
	a.net.find_match.rpc_id(1, true)
	a.net.room_open.rpc_id(1, "solo", true)
	a.net.set_character.rpc_id(1, "shi")
	c.net.invite_player.rpc_id(1, a.id(), "solo")
	check(await until(func(): return c.notices.has("對方忙線中")), "選角中邀不到")
	await settle()
	check(a.pick.chars == [["xiao", "wa"], ["gema", "wa"]] and a.pick.locked == [false, false] and not a.me.waiting and a.me.room.is_empty(), "不合規則、編號不對、別人送的、大廳的操作都不理")
	lock(b)
	check(await until(func(): return a.pick.locked == [false, true]), "對方鎖定看得到")
	b.net.select_char.rpc_id(1, b.pick.serial, "dou", "wa")
	lock(b)
	await settle()
	check(a.pick.chars[1][0] == "gema" and a.starts.is_empty(), "鎖定後不能換，只有一邊鎖定不開打")
	a.net.select_char.rpc_id(1, a.pick.serial, "ba", "xiao")
	lock(a)
	check(await until(func(): return a.starts == [[0, ["ba", "gema"]]] and b.starts == [[1, ["ba", "gema"]]]), "都鎖定就開打，用鎖定的角色")
	check(server.selects.is_empty() and a.items == 0, "選角結束、道具設定照邀請的")
	await until(func(): return a.me.char == "ba")

	# 再戰：先回到選角，可以換
	await end()
	check(await until(func(): return a.rematch.has("serial") and b.rematch.has("serial")), "打完可以再戰")
	a.pick = {}
	a.net.rematch.rpc_id(1, a.rematch.serial, true)
	b.net.rematch.rpc_id(1, b.rematch.serial, true)
	check(await until(func(): return a.pick.has("serial") and a.pick.chars[0][0] == "ba" and b.pick.serial == a.pick.serial), "再戰先選角，預設上一場的角色")
	b.net.select_leave.rpc_id(1, b.pick.serial)
	check(await until(func(): return a.pick.get("closed", "") == "乙 離開了，這場取消"), "有人離開：通知對方")
	check(await until(func(): return not a.sees("乙")[3] and not c.sees("甲")[3]) and server.selects.is_empty() and server.records.of(server.gate.players[b.id()].id) == [0, 1, 0], "回到閒置，不多算勝負")

	# 雙人換角
	await pair(b, a, "duo")
	a.net.select_char.rpc_id(1, a.pick.serial, "dou", "shi")
	b.net.select_char.rpc_id(1, b.pick.serial, "wa", "gema")
	await until(func(): return a.pick.chars == [["wa", "gema"], ["dou", "shi"]])
	lock(a)
	lock(b)
	check(await until(func(): return a.starts == [[1, [["wa", "gema"], ["dou", "shi"]]]]), "雙人換角：先發和接替照選的")
	await end()

	# 快速配對 + 時間到自動鎖定
	server.pick_ms = 700
	for x in [a, b]:
		x.net.rematch.rpc_id(1, x.rematch.serial, false)
	await settle()
	for x in [a, b]:
		x.pick = {}
		x.starts.clear()
		x.net.find_match.rpc_id(1, true)
	check(await until(func(): return a.pick.has("serial") and b.pick.has("serial")), "快速配對後進選角")
	lock(a)
	check(await until(func(): return not a.starts.is_empty() and not b.starts.is_empty(), 3000) and server.selects.is_empty(), "時間到自動鎖定開打")
	await end()
	for x in [a, b]:
		x.net.rematch.rpc_id(1, x.rematch.serial, false)
	await settle()
	server.pick_ms = 20000

	# 場次滿了：選角中的也算
	server.max_matches = 1
	await pair(a, b)
	var d := await connect_client("丁")
	c.net.find_match.rpc_id(1, true)
	await until(func(): return c.me.waiting)
	d.net.find_match.rpc_id(1, true)
	check(await until(func(): return d.notices.any(func(t): return t.contains("已滿"))) and c.pick.is_empty(), "選角中的場也佔名額")
	server.max_matches = 0  # 選角時名額被別人占走
	lock(a)
	lock(b)
	check(await until(func(): return a.pick.has("closed") and b.pick.has("closed")) and a.starts.is_empty(), "開打時滿了：回大廳並說明")
	server.max_matches = 30

	# 選角中斷線
	await pair(c, b)
	c.net.leave()
	check(await until(func(): return b.pick.get("closed", "") == "對方已離線", 12000) and server.selects.is_empty() and server.games.is_empty(), "選角中斷線：取消，不會開打")
	await pair(a, b)
	lock(a)
	lock(b)
	check(await until(func(): return not b.starts.is_empty()), "取消之後還能照常再打")
	for x in [a, b, d]:
		x.net.leave()
	server.multiplayer.multiplayer_peer.close()
	print("failures=%d" % failures)
	quit(1 if failures > 0 else 0)
