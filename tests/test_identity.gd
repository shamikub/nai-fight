# 暱稱規則、裝置金鑰的簽章、手機端存檔。帳號登入的流程在 test_accounts.gd。
extends SceneTree

const Gate := preload("res://scripts/auth/gate.gd")
const Identity := preload("res://scripts/auth/identity.gd")
const Nickname := preload("res://scripts/auth/nickname.gd")
const Store := preload("res://scripts/auth/store.gd")

var failures := 0

func check(ok: bool, name: String) -> void:
	print(("PASS " if ok else "FAIL ") + name)
	if not ok:
		failures += 1

func _initialize() -> void:
	var dir := "user://test_identity"
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))

	for good in ["奶蛙", "Frog_01", "a b.c-d", "  前後空白  "]:
		check(Nickname.clean(good) == good.strip_edges(), "接受暱稱「%s」" % good)
	for bad in ["", "   ", "...", "一二三四五六七八九十甲乙丙", "a\nb", "a\u200bb", "\u202eabc", "\u3164", "<b>", "🐸"]:
		check(Nickname.clean(bad) == "", "拒絕暱稱 %s" % bad.c_escape())

	var crypto := Crypto.new()
	var server_key := crypto.generate_rsa(2048)
	var challenge := crypto.generate_random_bytes(32)
	var me := Identity.open(dir)
	me.login("奶蛙", "secret1")
	var reply: Dictionary = JSON.parse_string(me.respond(challenge, server_key).get_string_from_utf8())
	var pack := func(r: Dictionary): return JSON.stringify(r).to_utf8_buffer()
	check(Gate.verify(challenge, pack.call(reply)).get("device") == Identity.player_id(me.key()), "正確簽章通過")
	check(Gate.verify(crypto.generate_random_bytes(32), pack.call(reply)).is_empty(), "換一個挑戰就不通過")
	for field in ["user", "name", "secret", "proof", "op"]:
		var changed := reply.duplicate()
		changed[field] = "login" if reply[field] == "register" else ("register" if field == "op" else "改")
		check(Gate.verify(challenge, pack.call(changed)).is_empty(), "簽完再改 %s 被拒" % field)
	var stolen := reply.duplicate()
	stolen.key = crypto.generate_rsa(2048).save_to_string(true)
	check(Gate.verify(challenge, pack.call(stolen)).is_empty(), "換成別人的公鑰被拒")

	me.accepted("奶蛙", "大奶蛙")
	var files := FileAccess.get_file_as_string(dir.path_join("profile.cfg")) + FileAccess.get_file_as_string(dir.path_join("identity.key"))
	check(files.contains("奶蛙") and not files.contains("secret1"), "密碼不存進手機")
	var reopened := Identity.open(dir)
	check(reopened.user == "奶蛙" and reopened.nickname == "大奶蛙" and Identity.player_id(reopened.key()) == Identity.player_id(me.key()), "手機重開後還是登入的")
	reopened.logout()
	var after := Identity.open(dir)
	check(after.user == "" and Identity.player_id(after.key()) != Identity.player_id(me.key()), "登出後換一把金鑰")

	var store := Store.new()
	FileAccess.open(dir.path_join("players.json"), FileAccess.WRITE).store_string("broken")
	check(not store.open(dir.path_join("players.json")), "壞掉的資料檔不覆蓋")
	print("failures=%d" % failures)
	quit(1 if failures else 0)
