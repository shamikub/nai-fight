# 輸入密碼的畫面流程：用真的 main.gd，按真的按鈕。會改 user:// 的設定，請用暫時的 XDG_DATA_HOME 跑（見 run.sh）。
# 加 -- <資料夾>：每一步存截圖（要有畫面，不能 --headless）。
extends SceneTree

const Net := preload("res://scripts/net.gd")
const Throttle := preload("res://scripts/auth/throttle.gd")

var failures := 0
var port := 20000 + randi() % 20000
var server: Node
var main: Node

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1

func _initialize() -> void:
	run.call_deferred()

func until(done: Callable, ms := 8000) -> bool:
	var deadline := Time.get_ticks_msec() + ms
	while not done.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await process_frame
	return true

func shot(label: String) -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		return
	await create_timer(0.3).timeout
	root.get_texture().get_image().save_png("%s/%s_%dx%d.png" % [args[0], label, root.size.x, root.size.y])

func enter(text: String) -> void:
	var page: Control = main.pages.password
	page.field.text = text
	page.field.text_submitted.emit(text)

func run() -> void:
	OS.set_environment("NAIJIA_DATA", "user://test_password_ui_players.json")
	OS.set_environment("NAIJIA_PASSWORD", "abc 123")
	var holder := Node.new()
	holder.name = "srv"
	root.add_child(holder)
	set_multiplayer(SceneMultiplayer.new(), holder.get_path())
	# 節點路徑要和 main.tscn 裡的 Net 一樣（相對於各自的 multiplayer 根）
	server = Net.new()
	server.name = "Net"
	holder.add_child(server)
	check(server.start_server(port, port + 1, "127.0.0.1") == OK, "伺服器啟動")

	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	set_multiplayer(SceneMultiplayer.new(), main.get_path())
	await process_frame
	var page: Control = main.pages.password
	main._open_settings()
	main._save_settings("新人", "wa", "127.0.0.1:%d" % port)
	check(await until(func(): return main.screen == "password"), "存好設定、連上後，跳出輸入密碼")
	check(page._send.disabled, "沒輸入時不能按加入")
	await shot("ui_need")
	enter("猜的")
	check(page._busy, "送出後顯示連線中")
	check(await until(func(): return not page._busy) and page._note.contains("不對") and main.screen == "password", "輸錯：留在原頁說明原因")
	await shot("ui_wrong")
	page.back.emit()
	check(main.screen == "home", "可以返回首頁")
	main._retry_at = 0
	await create_timer(1.2).timeout
	check(main.screen == "home", "返回後不會一直跳出來")
	main._battle()
	check(await until(func(): return main.screen == "password"), "按「戰鬥」再問一次")
	check(server.gate.throttle._wrong["127.0.0.1"].count == 1 and page._note == "", "輸錯過的密碼不會自動再送")
	server.gate.throttle.first_wait_ms = 2000
	for i in Throttle.FREE:
		if page._left() > 0:
			break
		enter("猜 %d" % i)
		await until(func(): return not page._busy)
	check(page._left() > 0 and page._send.disabled, "輸錯太多次：顯示倒數，不能按")
	await shot("ui_wait")
	enter("abc 123")
	check(not page._busy, "倒數中按 Enter 也不會送出")
	check(await until(func(): return not page._send.disabled, 4000), "倒數完可以再試")
	enter(" abc 123 ")
	check(await until(func(): return main.screen == "lobby") and main.net.online, "輸對：直接進大廳")
	await shot("ui_lobby")
	main._store()
	var saved := FileAccess.get_file_as_string("user://settings.cfg") + FileAccess.get_file_as_string("user://profile.cfg")
	check(not saved.is_empty() and not saved.contains("abc 123"), "密碼不存進手機")

	main.net.identity.password = ""
	main.net.leave()
	main._on_lost("測試斷線")
	main._battle()
	check(await until(func(): return main.screen == "lobby" and main.net.online), "再連線不用輸入密碼")

	main.net.identity.password = "abc 123"
	main._save_settings("新人", "wa", "127.0.0.1:1")
	check(main.net.identity.password == "" and page.field.text == "", "換伺服器：忘記上一台的密碼")
	main.net.leave()
	main.queue_free()
	await process_frame
	server.multiplayer.multiplayer_peer.close()
	print("failures=%d" % failures)
	quit(1 if failures else 0)
