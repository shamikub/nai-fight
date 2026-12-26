# 帳號：註冊、登入、裝置記住登入、猜密碼的限制。同一套情境走手機（UDP）和瀏覽器（WebSocket）各跑一次。
extends SceneTree

const Net := preload("res://scripts/net.gd")
const Gate := preload("res://scripts/auth/gate.gd")
const Identity := preload("res://scripts/auth/identity.gd")
const Accounts := preload("res://scripts/auth/accounts.gd")
const Throttle := preload("res://scripts/auth/throttle.gd")
const Store := preload("res://scripts/auth/store.gd")
const DIR := "user://test_accounts"
const SECRET := "奶家 Pass-123"

var failures := 0
var port := 20000 + randi() % 20000
var server: Node
var count := 0
var last: Node  # 最近一次連線的客戶端

# 自訂回覆內容
class Fake extends RefCounted:
	var nickname := "假"
	var answer: Callable
	func respond(challenge: PackedByteArray, server_key: CryptoKey) -> PackedByteArray:
		return answer.call(challenge, server_key)
	func accepted(_user: String, _name: String) -> void:
		pass

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1

func _initialize() -> void:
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

func signing_up(user: String, password: String, server_password := SECRET) -> RefCounted:
	var who := Identity.open("")
	who.register(user, password, server_password)
	return who

func logging_in(user: String, password: String) -> RefCounted:
	var who := Identity.open("")
	who.login(user, password)
	return who

func fake(answer: Callable) -> RefCounted:
	var f := Fake.new()
	f.answer = answer
	return f

# 先照 who 的正常回覆，再用 change 改內容、重新簽名
func forged(who: RefCounted, change: Callable) -> RefCounted:
	return fake(func(c, k):
		var reply: Dictionary = JSON.parse_string(who.respond(c, k).get_string_from_utf8())
		change.call(reply, c, k)
		reply.sig = Marshalls.raw_to_base64(Crypto.new().sign(HashingContext.HASH_SHA256, Identity.digest(c, reply), who.key()))
		return JSON.stringify(reply).to_utf8_buffer())

# 連一次，回傳結果："in"、login_needed 的原因、"wait:秒數"、"refused:原因"、"timeout"
func attempt(identity: RefCounted, address: String) -> String:
	count += 1
	var net := node("c%d" % count)
	var got := []
	net.identity = identity
	net.lobby_changed.connect(func(_p, _m): got.append("in"))
	net.login_needed.connect(func(why, wait): got.append("wait:%d" % wait if why == "wait" else why))
	net.refused.connect(func(text): got.append("refused:" + text))
	net.connection_lost.connect(func(_t): got.append("lost"))
	net.join(address, port)
	var deadline := Time.get_ticks_msec() + 6000
	while got.is_empty() and Time.get_ticks_msec() < deadline:
		await process_frame
	net.leave()
	for i in 5:
		await process_frame
	net.get_parent().queue_free()
	return "timeout" if got.is_empty() else got[0]

func fresh() -> void:
	var gate: Node = server.gate
	gate.password = SECRET
	gate.throttle = Throttle.new()
	gate.login_throttle = Throttle.new()
	gate.spray_throttle = Throttle.new(30)

func scenario(label: String, address: String, tag: String) -> void:
	print("== " + label)
	var gate: Node = server.gate
	var books: RefCounted = gate.accounts
	fresh()
	var user := "Frog" + tag
	check(await attempt(signing_up(user, "secret1", ""), address) == "server" and not books.has(user), "註冊沒填伺服器密碼：擋下")
	check(await attempt(signing_up(user, "secret1", SECRET + "x"), address) == "server" and not books.has(user), "伺服器密碼不對：擋下")
	var me := signing_up(user, "secret1")
	check(await attempt(me, address) == "in" and books.has(user), "都對：註冊並進大廳")
	check(me.user == user and me.nickname == user and me._secret == "" and me.password == "", "手機記得帳號，密碼用完就丟；暱稱先用帳號")
	check(await attempt(me, address) == "in", "同一台裝置再連線不用密碼")
	check(await attempt(signing_up(user.to_upper(), "other12"), address) == "taken", "帳號不分大小寫，不能重複註冊")
	var again := signing_up(user, "secret1")
	again._key = me.key()
	check(await attempt(again, address) == "in", "同一台裝置、同一組帳密重送註冊（上次回覆掉了）：當作登入")

	# 換裝置
	me.set_nickname("大奶蛙")
	check(await attempt(me, address) == "in" and me.nickname == "大奶蛙", "改暱稱")
	var phone := logging_in(user.to_lower(), "secret1")
	check(await attempt(phone, address) == "in", "別台裝置用帳密登入")
	check(phone.nickname == "大奶蛙" and phone.user == user, "暱稱跟著帳號走")
	var row: Dictionary = books.check(user, Identity.stretch("secret1", user, gate.server_key))
	check(row.id == Identity.player_id(me.key()) and row.devices.size() == 2, "兩台裝置是同一個玩家 ID")
	check(await attempt(logging_in(user, "secret2"), address) == "wrong", "密碼不對")
	check(await attempt(logging_in("沒這個人", "secret1"), address) == "wrong", "沒有這個帳號：說法一樣")
	check(await attempt(Identity.open(""), address) == "need", "沒登入過的裝置：要求登入")
	phone.logout()
	check(await attempt(phone, address) == "need", "登出後不會自動登入")

	# 以前沒有帳號的玩家
	var old := Identity.open("")
	var old_id := Identity.player_id(old.key())
	gate.store.remember(old_id, "老玩家")
	check(await attempt(old, address) == "need", "以前的玩家也要先註冊")
	old.register("old" + tag, "secret1", SECRET)
	check(await attempt(old, address) == "in" and old.nickname == "老玩家" and books.check("old" + tag, Identity.stretch("secret1", "old" + tag, gate.server_key)).id == old_id, "在原本的裝置註冊：暱稱和玩家 ID（戰績）都接上")
	var second := signing_up("sec" + tag, "secret1")
	second._key = old.key()
	check(await attempt(second, address) == "in" and books.of_device(old_id).user == "sec" + tag and books.of_device(old_id).id != old_id, "同一把金鑰再註冊別的帳號：是另一個玩家")

	# 錄封包
	var sent := {}
	var victim := logging_in(user, "secret1")
	check(await attempt(fake(func(c, k):
		sent.reply = victim.respond(c, k)
		return sent.reply), address) == "in", "登入成功（封包被錄下）")
	var text: String = sent.reply.get_string_from_utf8()
	check(not text.contains("secret1") and not text.contains(Marshalls.utf8_to_base64("secret1")), "封包裡沒有密碼明文")
	check((await attempt(fake(func(_c, _k): return sent.reply), address)).begins_with("refused:"), "重放整個封包被拒")
	var thief := logging_in(user, "x")
	check(await attempt(forged(thief, func(r, _c, _k): r.secret = JSON.parse_string(text).secret), address) == "wrong", "借用錄到的加密密碼：被拒")
	var other := logging_in(user, "secret1")
	check(await attempt(forged(thief, func(r, c, k): r.secret = JSON.parse_string(other.respond(c, k).get_string_from_utf8()).secret), address) == "wrong", "同一個挑戰、別台裝置的加密密碼也不能用")
	var spoof := signing_up("spoof" + tag, "secret1")
	var honest := signing_up("honest" + tag, "secret1")
	check(await attempt(forged(spoof, func(r, c, k): r.proof = JSON.parse_string(honest.respond(c, k).get_string_from_utf8()).proof), address) == "server", "別人的伺服器密碼證明不能用（綁裝置）")
	check((await attempt(fake(func(c, k):
		var r: Dictionary = JSON.parse_string(other.respond(c, k).get_string_from_utf8())
		r.user = "改過的"
		return JSON.stringify(r).to_utf8_buffer()), address)).begins_with("refused:"), "簽完再改帳號：被拒")
	fresh()
	for junk in ["", "AAAA", "%%%", Marshalls.raw_to_base64(Crypto.new().generate_random_bytes(256))]:
		check(await attempt(forged(thief, func(r, _c, _k): r.secret = junk), address) == "wrong", "亂填的密碼欄位進不來 %s" % junk.left(8))
	for change in [{"op": "admin"}, {"op": 1}, {"user": ""}, {"user": "a\nb"}, {"name": "<b>"}, {"secret": []}]:
		check((await attempt(forged(thief, func(r, _c, _k): r.merge(change, true)), address)).begins_with("refused:"), "不合格的回覆被拒 %s" % [change])
	for junk in ["x", "[]", "{}"]:
		check((await attempt(fake(func(_c, _k): return junk.to_utf8_buffer()), address)).begins_with("refused:"), "垃圾回覆被拒 " + junk)
	check((await attempt(fake(func(_c, _k): return JSON.stringify({"key": "x", "name": "舊", "sig": "x", "proof": ""}).to_utf8_buffer()), address)).contains("請更新"), "舊版 App 看得到「請更新」")

	# 猜帳號密碼
	fresh()
	var seen := []
	for i in Throttle.FREE:
		seen.append(await attempt(logging_in(user, "guess%d" % i), address))
	check(seen.count("wrong") == Throttle.FREE - 1 and seen.back() == "wait:30", "同一個帳號連錯 %d 次要等 30 秒 %s" % [Throttle.FREE, seen])
	check((await attempt(logging_in(user, "secret1"), address)).begins_with("wait:"), "等待中連對的密碼也不收")
	check(await attempt(me, address) == "in", "等待中，登入過的裝置不受影響")
	check(await attempt(logging_in("old" + tag, "secret1"), address) == "in", "等待中，別的帳號可以登入")
	check((await attempt(logging_in(user, "secret1"), address)).begins_with("wait:"), "登入自己的帳號不會把別人的次數歸零")
	for entry in gate.login_throttle._wrong.values():
		entry.until = Time.get_ticks_msec()
	check(await attempt(logging_in(user, "secret1"), address) == "in", "等完輸對：登入")
	gate.spray_throttle = Throttle.new(3)
	for i in 3:
		await attempt(logging_in("亂猜%d" % i, "secret1"), address)
	check((await attempt(logging_in(user, "secret1"), address)).begins_with("wait:"), "輪流猜很多帳號也會被擋")

	# 猜伺服器密碼
	fresh()
	seen = []
	for i in Throttle.FREE:
		seen.append(await attempt(signing_up("g%d%s" % [i, tag], "secret1", "0000"), address))
	check(seen.count("server") == Throttle.FREE - 1 and seen.back() == "wait:30", "伺服器密碼連錯 %d 次要等 30 秒 %s" % [Throttle.FREE, seen])
	check((await attempt(signing_up("g" + tag, "secret1"), address)).begins_with("wait:"), "等待中連對的也不收")
	check(await attempt(logging_in(user, "secret1"), address) == "in", "不影響別人登入")
	fresh()
	gate.password = "換過的密碼"
	check(await attempt(me, address) == "in" and await attempt(logging_in(user, "secret1"), address) == "in", "換伺服器密碼不影響註冊過的人")
	gate.password = ""
	check(await attempt(signing_up("free" + tag, "secret1", ""), address) == "in", "伺服器沒設密碼：誰都能註冊")

func run() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	for f in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR.path_join(f))
	OS.set_environment("NAIJIA_DATA", DIR.path_join("players.json"))
	OS.set_environment("NAIJIA_PASSWORD", "  %s \n" % SECRET)
	server = node("srv")
	check(server.start_server(port, port + 1, "127.0.0.1") == OK, "伺服器啟動")
	check(server.gate.password == SECRET, "從 NAIJIA_PASSWORD 讀密碼，去掉頭尾空白")
	await scenario("手機（UDP）", "127.0.0.1", "1")
	var ws := "ws://127.0.0.1:%d/ws" % (port + 1)
	await scenario("瀏覽器（WebSocket）", ws, "2")

	print("== 帳號數上限")
	fresh()
	var real: Dictionary = server.gate.accounts._table
	server.gate.accounts._table = real.duplicate()
	for i in Store.MAX_PLAYERS:
		server.gate.accounts._table["x%d" % i] = {}
	check(await attempt(signing_up("late", "secret1"), "127.0.0.1") == "full", "滿了不能註冊")
	check(await attempt(logging_in("Frog1", "secret1"), "127.0.0.1") == "in", "滿了照樣能登入")
	server.gate.accounts._table = real
	server.gate.accounts._save()

	print("== 重開伺服器")
	var saved := FileAccess.get_file_as_string(DIR.path_join("accounts.json"))
	check(saved.contains("Frog1") and not saved.contains("secret1"), "帳號檔裡沒有密碼明文")
	var books := Accounts.new()
	check(books.open(DIR.path_join("accounts.json")), "重新讀檔")
	var gate := Gate.new()
	gate.accounts = books
	check(gate._load_server_key(DIR.path_join("server.key")) and gate.server_key.save_to_string() == server.gate.server_key.save_to_string(), "伺服器金鑰不變")
	check(not books.check("frog1", Identity.stretch("secret1", "Frog1", gate.server_key)).is_empty(), "重開後密碼照樣有效")
	check(not gate._load_server_key(DIR.path_join("missing.key")) and not FileAccess.file_exists(DIR.path_join("missing.key")), "有帳號卻少了伺服器金鑰：不啟動，也不自動換新的")
	gate.free()
	for i in Accounts.MAX_DEVICES + 3:
		books.bind("Frog1", "device%d" % i)
	check(books._table.frog1.devices.size() == Accounts.MAX_DEVICES and books.of_device("device0").is_empty() and not books.of_device("device12").is_empty(), "裝置太多就忘記最舊的")
	FileAccess.open(DIR.path_join("broken.json"), FileAccess.WRITE).store_string("broken")
	check(not Accounts.new().open(DIR.path_join("broken.json")), "壞掉的帳號檔不覆蓋")

	print("== 密碼運算")
	var key := CryptoKey.new()
	key.load_from_string(server.gate.server_key.save_to_string(true), true)
	check(Identity.stretch("密碼abc", "User", key) == Identity.stretch("密碼abc", "uSER", key), "帳號大小寫不影響")
	check(Identity.stretch("密碼abc", "User", key) != Identity.stretch("密碼abc", "User", Crypto.new().generate_rsa(2048)), "不同伺服器的結果不同")

	print("== 伺服器位址")
	for row in [["a.b", ["a.b", Net.DEFAULT_PORT]], [" a.b:99 ", ["a.b", 99]], ["https://a.b", ["wss://a.b/ws", 0]], ["https://a.b:7443/", ["wss://a.b:7443/ws", 0]],
			["ws://1.2.3.4:5/ws", ["ws://1.2.3.4:5/ws", 0]], ["", []], ["a.b:x", []], ["a.b:0", []], ["a b", []], ["ftp://a", []], ["https://", []]]:
		check(Net.parse_server(row[0], false) == row[1], "「%s」→ %s" % row)

	print("== 來源")
	fresh()
	for i in Throttle.FREE:
		await attempt(signing_up("壞人", "secret1", "0000"), ws + "?ip=203.0.113.9")
	check(server.gate.throttle.wait_ms("203.0.113.9") > 0, "代理帶來的來源 IP 有用到")
	check(await attempt(signing_up("鄰居", "secret1"), ws + "?ip=203.0.113.10") == "in", "別的來源不用一起等")
	check(await attempt(signing_up("壞人", "secret1", "0000"), ws + "?ip=xx") == "server" and server.gate.throttle._wrong.has("127.0.0.1"), "不是 IP 就用連線位址")
	check(Throttle.source("::ffff:203.0.113.5") == "203.0.113.5", "IPv4 對應位址")
	check(Throttle.source("2001:db8::1") == Throttle.source("2001:DB8:0:0:ffff:0:0:2")
		and Throttle.source("2001:db8::1") != Throttle.source("2001:db8:0:1::1"), "IPv6 以 /64 為單位")
	var t := Throttle.new()
	for i in 40:
		t.fail("a")
	check(t.wait_ms("a") > 890000 and t.wait_ms("a") <= Throttle.MAX_WAIT_MS, "等待最多 15 分鐘")
	for i in Throttle.MAX_SOURCES + 50:
		t.fail("s%d" % i)
	check(t._wrong.size() <= Throttle.MAX_SOURCES and t.wait_ms("a") > 0, "紀錄不會無限長大，等待中的留著")

	server.multiplayer.multiplayer_peer.close()
	print("failures=%d" % failures)
	quit(1 if failures else 0)
