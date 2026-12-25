# 伺服器密碼：新玩家輸對才能註冊，已註冊的人免輸入。同一套情境走手機（UDP）和瀏覽器（WebSocket）各跑一次。
extends SceneTree

const Net := preload("res://scripts/net.gd")
const Identity := preload("res://scripts/auth/identity.gd")
const Throttle := preload("res://scripts/auth/throttle.gd")
const Store := preload("res://scripts/auth/store.gd")
const DATA := "user://test_password_players.json"
const SECRET := "奶家 Pass-123"

var failures := 0
var port := 20000 + randi() % 20000
var server: Node
var count := 0

# 照錄下來的內容回覆；tamper 可以改內容
class Fake extends RefCounted:
	var nickname := "假"
	var password := ""
	var answer: Callable
	func respond(challenge: PackedByteArray) -> PackedByteArray:
		return answer.call(challenge)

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

func person(nickname: String, password := "") -> RefCounted:
	var who := Identity.open("")
	who.set_nickname(nickname)
	who.password = password
	return who

# 連一次，回傳結果："in"、"need"、"wrong"、"wait:秒數"、"refused:原因"、"timeout"
func attempt(identity: RefCounted, address: String) -> String:
	count += 1
	var net := node("c%d" % count)
	var got := []
	net.identity = identity
	net.lobby_changed.connect(func(_p, _m): got.append("in"))
	net.password_needed.connect(func(why, wait): got.append("wait:%d" % wait if why == "wait" else why))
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

func registered(identity: RefCounted) -> bool:
	return server.gate.store.names.has(Identity.player_id(identity.key()))

func scenario(label: String, address: String) -> void:
	print("== " + label)
	var gate: Node = server.gate
	gate.password = SECRET
	gate.throttle = Throttle.new()

	var blank := person("沒輸入")
	check(await attempt(blank, address) == "need" and not registered(blank), "沒輸入：要求密碼，沒有註冊")
	var wrong := person("輸錯", SECRET + "x")
	check(await attempt(wrong, address) == "wrong" and not registered(wrong), "輸錯：說明原因，沒有註冊")
	wrong.password = SECRET
	check(await attempt(wrong, address) == "in" and registered(wrong), "重試輸對：註冊並進大廳")

	# 錄下整個回覆
	var sent := {}
	var real := person("本人", SECRET)
	var spy := Fake.new()
	spy.answer = func(c):
		sent.reply = real.respond(c)
		return sent.reply
	check(await attempt(spy, address) == "in", "本人註冊成功（封包被錄下）")
	var text: String = sent.reply.get_string_from_utf8()
	check(not text.contains(SECRET) and not text.contains(Marshalls.utf8_to_base64(SECRET)), "封包裡沒有密碼明文")
	gate.store.names.erase(Identity.player_id(real.key()))
	var replay := Fake.new()
	replay.answer = func(_c): return sent.reply
	check((await attempt(replay, address)).begins_with("refused:") and not registered(real), "重放整個舊封包被拒")
	# 就算有自己的金鑰，也不能借用錄到的證明，或中途轉送別人這次的證明
	var thief := person("小偷")
	var old_proof := Fake.new()
	old_proof.answer = func(c):
		var mine: Dictionary = JSON.parse_string(thief.respond(c).get_string_from_utf8())
		mine.proof = JSON.parse_string(text).proof
		return JSON.stringify(mine).to_utf8_buffer()
	check(await attempt(old_proof, address) == "wrong" and not registered(thief), "借用錄到的密碼證明被拒")
	var relay := Fake.new()
	relay.answer = func(c):
		var mine: Dictionary = JSON.parse_string(thief.respond(c).get_string_from_utf8())
		mine.proof = JSON.parse_string(real.respond(c).get_string_from_utf8()).proof
		return JSON.stringify(mine).to_utf8_buffer()
	check(await attempt(relay, address) == "wrong" and not registered(thief), "同一個挑戰、別人的證明也不能用（綁公鑰）")
	for junk in ["%%%", "AAAA", 5, []]:
		var odd := Fake.new()
		odd.answer = func(c):
			var mine: Dictionary = JSON.parse_string(thief.respond(c).get_string_from_utf8())
			mine.proof = junk
			return JSON.stringify(mine).to_utf8_buffer()
		check(await attempt(odd, address) != "in" and not registered(thief), "亂填的證明進不來 %s" % [junk])
	gate.throttle = Throttle.new()

	wrong.password = ""
	check(await attempt(wrong, address) == "in", "已註冊：不用再輸入")
	gate.password = "換過的密碼"
	check(await attempt(wrong, address) == "in", "換密碼後，已註冊的人照樣能進")
	check(await attempt(person("新人", SECRET), address) == "wrong", "換密碼後，舊密碼不能註冊")

	# 猜太多次
	gate.throttle = Throttle.new()
	gate.password = SECRET
	var guesser := person("亂猜", "0000")
	var seen := []
	for i in Throttle.FREE:
		seen.append(await attempt(guesser, address))
	check(seen.count("wrong") == Throttle.FREE - 1 and seen.back() == "wait:30", "連錯 %d 次要等 30 秒 %s" % [Throttle.FREE, seen])
	guesser.password = SECRET
	check((await attempt(guesser, address)).begins_with("wait:") and not registered(guesser), "等待中連對的密碼也不收")
	check(await attempt(wrong, address) == "in", "等待中，同一來源已註冊的人不受影響")
	check((await attempt(guesser, address)).begins_with("wait:"), "已註冊的人登入不會把次數歸零")
	for entry in gate.throttle._wrong.values():
		entry.until = Time.get_ticks_msec()
	guesser.password = "1111"
	check(await attempt(guesser, address) == "wait:60", "等完再錯：等待加倍")
	for entry in gate.throttle._wrong.values():
		entry.until = Time.get_ticks_msec()
	guesser.password = SECRET
	check(await attempt(guesser, address) == "in" and gate.throttle._wrong.is_empty(), "等完輸對：註冊，次數歸零")

	# 玩家資料滿了：輸對的人能玩，但不能因此免密碼
	var kept: Dictionary = gate.store.names
	gate.store.names = kept.duplicate()
	var n := 0
	while gate.store.names.size() < Store.MAX_PLAYERS:
		gate.store.names["x%d" % n] = "滿"
		n += 1
	var extra := person("擠不進", SECRET)
	check(await attempt(extra, address) == "in" and not registered(extra), "資料滿了：輸對能玩，但沒有存進去")
	extra.password = ""
	check(await attempt(extra, address) == "need", "資料滿了：沒存進去的人下次還是要密碼")
	check(await attempt(wrong, address) == "in", "資料滿了：已註冊的人不受影響")
	gate.store.names = kept

	# 舊版 App：回覆裡沒有 proof
	var old := person("舊版")
	var old_app := Fake.new()
	old_app.answer = func(c):
		var mine: Dictionary = JSON.parse_string(old.respond(c).get_string_from_utf8())
		mine.erase("proof")
		return JSON.stringify(mine).to_utf8_buffer()
	check((await attempt(old_app, address)).contains("請更新") and not registered(old), "舊版 App 看得到「請更新」")

	gate.password = ""
	var free := person("自由")
	check(await attempt(free, address) == "in" and registered(free), "沒設密碼：誰都能註冊")

func run() -> void:
	OS.set_environment("NAIJIA_DATA", DATA)
	OS.set_environment("NAIJIA_PASSWORD", "  %s \n" % SECRET)
	DirAccess.remove_absolute(DATA)
	server = node("srv")
	check(server.start_server(port, port + 1, "127.0.0.1") == OK, "伺服器啟動")
	check(server.gate.password == SECRET, "從 NAIJIA_PASSWORD 讀密碼，去掉頭尾空白")
	await scenario("手機（UDP）", "127.0.0.1")
	var ws := "ws://127.0.0.1:%d/ws" % (port + 1)
	await scenario("瀏覽器（WebSocket）", ws)

	print("== 來源")
	server.gate.password = SECRET
	server.gate.throttle = Throttle.new()
	var bad := person("壞人", "0000")
	for i in Throttle.FREE:
		await attempt(bad, ws + "?ip=203.0.113.9")
	check(server.gate.throttle.wait_ms("203.0.113.9") > 0, "代理帶來的來源 IP 有用到")
	check(await attempt(person("鄰居", SECRET), ws + "?ip=203.0.113.10") == "in", "別的來源不用一起等")
	check(await attempt(bad, ws + "?ip=xx") == "wrong" and server.gate.throttle._wrong.has("127.0.0.1"), "不是 IP 就用連線位址")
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
