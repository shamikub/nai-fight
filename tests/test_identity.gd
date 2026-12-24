# 身分驗證：正確簽章通過；錯誤簽章、重放、不合格暱稱被拒；重新開啟後資料還在。
# 在同一個行程開一台伺服器和多個客戶端，實際走 UDP。
extends SceneTree

const Gate := preload("res://scripts/auth/gate.gd")
const Identity := preload("res://scripts/auth/identity.gd")
const Nickname := preload("res://scripts/auth/nickname.gd")
const Store := preload("res://scripts/auth/store.gd")

var failures := 0
var port := 20000 + randi() % 20000
var server := SceneMultiplayer.new()
var gate := Gate.new()

func check(ok: bool, name: String) -> void:
	print(("PASS " if ok else "FAIL ") + name)
	if not ok:
		failures += 1

func _initialize() -> void:
	run.call_deferred()

# 用 answer(挑戰) 的結果回覆伺服器；回傳是否通過驗證
func attempt(answer: Callable) -> bool:
	var client := SceneMultiplayer.new()
	var result := {}
	client.auth_callback = func(id: int, data: PackedByteArray):
		if data[0] == "C".unicode_at(0):
			client.send_auth(id, answer.call(data.slice(1)))
		else:
			result.ok = data.get_string_from_ascii() == "OK"
			if result.ok:
				client.complete_auth(id)
	var peer := ENetMultiplayerPeer.new()
	peer.create_client("127.0.0.1", port)
	client.multiplayer_peer = peer
	var deadline := Time.get_ticks_msec() + 5000
	var connected := {}
	client.connected_to_server.connect(func(): connected.yes = true)
	while Time.get_ticks_msec() < deadline:
		client.poll()
		server.poll()
		if result.has("ok") and (not result.ok or connected.has("yes")):
			break
		await process_frame
	check(result.has("ok"), "伺服器有回應")
	var passed: bool = result.get("ok", false) and connected.has("yes") and not server.get_peers().is_empty()
	peer.close()
	for i in 10:
		server.poll()
		await process_frame
	return passed

func run() -> void:
	var dir := "user://test_identity"
	DirAccess.make_dir_recursive_absolute(dir)
	for f in ["identity.key", "profile.cfg", "players.json"]:
		DirAccess.remove_absolute(dir.path_join(f))
	OS.set_environment("NAIJIA_DATA", dir.path_join("players.json"))

	for good in ["奶蛙", "Frog_01", "a b.c-d", "  前後空白  "]:
		check(Nickname.clean(good) == good.strip_edges(), "接受暱稱「%s」" % good)
	for bad in ["", "   ", "...", "一二三四五六七八九十甲乙丙", "a\nb", "a\u200bb", "\u202eabc", "\u3164", "<b>", "🐸"]:
		check(Nickname.clean(bad) == "", "拒絕暱稱 %s" % bad.c_escape())

	root.add_child(gate)
	var enet := ENetMultiplayerPeer.new()
	check(enet.create_server(port) == OK and gate.attach_server(server), "伺服器啟動")
	server.multiplayer_peer = enet

	var me := Identity.open(dir)
	me.set_nickname("奶蛙")
	var captured := {}
	check(await attempt(func(c):
		captured.reply = me.respond(c)
		return captured.reply), "正確簽章通過")
	check(gate.store.names.values() == ["奶蛙"], "記下暱稱")
	var my_id: String = gate.store.names.keys()[0]

	check(not await attempt(func(_c): return captured.reply), "重放舊簽章被拒")

	var other := Identity.open("")
	other.set_nickname("路人")
	check(not await attempt(func(c):  # 拿別人的公鑰、用自己的私鑰簽
		var reply: Dictionary = JSON.parse_string(other.respond(c).get_string_from_utf8())
		reply.key = me.key().save_to_string(true)
		return JSON.stringify(reply).to_utf8_buffer()), "冒用公鑰被拒")
	check(not await attempt(func(c):
		var reply: Dictionary = JSON.parse_string(me.respond(c).get_string_from_utf8())
		reply.name = "改過的"
		return JSON.stringify(reply).to_utf8_buffer()), "簽完再改暱稱被拒")
	check(not await attempt(func(c):
		other.nickname = "a\u202eb"  # 繞過手機端檢查
		return other.respond(c)), "簽章正確但暱稱不合格被拒")
	for junk in ["x", "OK", "[]", "{}", "{\"key\":1,\"name\":2,\"sig\":3}"]:
		check(not await attempt(func(_c): return junk.to_utf8_buffer()), "垃圾回覆被拒 " + junk)

	# 手機重開：同一把金鑰、同一個 ID，改暱稱只更新名字
	var reopened := Identity.open(dir)
	check(reopened.nickname == "奶蛙", "手機重開後暱稱還在")
	reopened.set_nickname("大奶蛙")
	check(await attempt(func(c): return reopened.respond(c)), "手機重開後仍可驗證")
	check(gate.store.names == {my_id: "大奶蛙"}, "同一個 ID，暱稱已更新")

	# 伺服器重開
	var again := Store.new()
	check(again.open(dir.path_join("players.json")) and again.names == {my_id: "大奶蛙"}, "重新讀檔後身分仍在")
	FileAccess.open(dir.path_join("players.json"), FileAccess.WRITE).store_string("broken")
	check(not Store.new().open(dir.path_join("players.json")), "壞掉的資料檔不覆蓋")

	enet.close()
	print("failures=%d" % failures)
	quit(1 if failures else 0)
