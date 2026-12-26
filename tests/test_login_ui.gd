# 登入、註冊的畫面流程：用真的 main.gd，按真的按鈕。會改 user:// 的設定，請用暫時的 XDG_DATA_HOME 跑（見 run.sh）。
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

func open_app() -> void:
	main = load("res://main.tscn").instantiate()
	set_multiplayer(SceneMultiplayer.new(), NodePath("/root/" + String(main.name)))  # 一進場就會自動登入，要先設好
	root.add_child(main)
	await process_frame

func close_app() -> void:
	main.net.leave()
	main.queue_free()
	await process_frame
	await process_frame

func fill(page: Control, user: String, password: String, server_password := "") -> void:
	page.address.text = "127.0.0.1:%d" % port
	page.user.text = user
	page.password.text = password
	page.server_password.text = server_password
	page._send.pressed.emit()

func settled(page: Control) -> bool:
	return await until(func(): return not page._busy)

func run() -> void:
	OS.set_environment("NAIJIA_DATA", "user://test_login_ui/players.json")
	OS.set_environment("NAIJIA_PASSWORD", "abc 123")
	DirAccess.make_dir_recursive_absolute("user://test_login_ui")
	var holder := Node.new()
	holder.name = "srv"
	root.add_child(holder)
	set_multiplayer(SceneMultiplayer.new(), holder.get_path())
	# 節點路徑要和 main.tscn 裡的 Net 一樣（相對於各自的 multiplayer 根）
	server = Net.new()
	server.name = "Net"
	holder.add_child(server)
	check(server.start_server(port, port + 1, "127.0.0.1") == OK, "伺服器啟動")

	await open_app()
	var login: Control = main.pages.login
	var register: Control = main.pages.register
	check(main.screen == "login" and not login._busy, "一開始是登入頁")
	await shot("login")
	for page in ["home", "settings", "lobby", "local_setup", "dojo"]:
		main._open(page)
		check(main.screen == "login", "沒登入不能進 %s" % page)
	login._send.pressed.emit()
	check(login._note != "" and not login._busy, "沒填就按登入：說明缺什麼")
	fill(login, "奶蛙", "secret1")
	check(login._busy and login._send.disabled, "送出後顯示連線中")
	check(await settled(login) and login._note == login.REASONS.wrong and main.screen == "login", "沒註冊過：帳號或密碼不對")
	await shot("login_wrong")

	login._swap.pressed.emit()
	check(main.screen == "register" and register.address.text == "127.0.0.1:%d" % port and login.password.text == "", "按註冊：換頁，伺服器位址帶過去，密碼清掉")
	await shot("register")
	fill(register, "奶蛙", "123", "abc 123")
	check(not register._busy and register._note.contains("至少"), "密碼太短")
	fill(register, "<b>", "secret1", "abc 123")
	check(not register._busy and register._note.contains("帳號"), "帳號不合格")
	fill(register, "奶蛙", "secret1", "猜的")
	check(await settled(register) and register._note == register.REASONS.server and main.screen == "register", "伺服器密碼不對：留在原頁說明原因")
	check(register.user.text == "奶蛙", "填過的不會不見")
	await shot("register_wrong")
	server.gate.throttle.first_wait_ms = 1500
	for i in Throttle.FREE:
		if register._left() > 0:
			break
		fill(register, "奶蛙", "secret1", "猜 %d" % i)
		await settled(register)
	check(register._left() > 0 and register._send.disabled, "輸錯太多次：顯示倒數，不能按")
	await shot("register_wait")
	check(await until(func(): return not register._send.disabled, 4000), "倒數完可以再試")
	fill(register, "奶蛙", "secret1", " abc 123 ")
	check(await until(func(): return main.screen == "home") and main.net.online, "都對：註冊後直接進首頁，已上線")
	check(register.password.text == "" and register.server_password.text == "", "密碼不留在畫面上")
	await shot("home")
	main._open_settings()
	await shot("settings")
	main._save_settings("大奶蛙", "shu")
	check(await until(func(): return main.net.online and main.net.identity._rename == "") and server.gate.store.names.values().has("大奶蛙"), "改暱稱：伺服器有更新")
	var saved := FileAccess.get_file_as_string("user://settings.cfg") + FileAccess.get_file_as_string("user://profile.cfg")
	check(not saved.is_empty() and not saved.contains("abc 123") and not saved.contains("secret1"), "密碼不存進手機")

	# 斷線：留在首頁，自動重連
	main.net.leave()
	main._on_lost("測試斷線")
	check(main.screen == "home", "斷線不會被踢回登入頁")
	main._retry_at = 0
	check(await until(func(): return main.net.online), "自動重連，不用再輸入密碼")

	# 重開 App
	await close_app()
	await open_app()
	login = main.pages.login
	check(main.screen == "login" and login._busy, "重開 App：自動登入中")
	check(await until(func(): return main.screen == "home") and main.net.identity.nickname == "大奶蛙", "自動登入後進首頁")

	# 自動登入時連不上：留在登入頁，不填密碼也能重試
	await close_app()
	var cfg := ConfigFile.new()
	cfg.load("user://settings.cfg")
	cfg.set_value("net", "address", "127.0.0.1:1")
	cfg.save("user://settings.cfg")
	await open_app()
	login = main.pages.login
	login._swap.pressed.emit()
	check(not login._busy and main.screen == "login", "連線中可以取消")
	fill(login, "奶蛙", "")
	check(await until(func(): return main.screen == "home"), "登入過的裝置不填密碼也能登入")

	# 登出
	main._open_settings()
	main.pages.settings.logout.emit()
	check(main.screen == "login" and not main.net.online and login.user.text == "", "登出：回登入頁")
	await create_timer(1.2).timeout
	check(main.screen == "login" and not main.net.online, "登出後不會自己連回去")
	fill(login, "奶蛙", "")
	check(not login._busy and login._note.contains("密碼"), "登出後要重新輸入密碼")
	fill(login, "奶蛙", "secret1")
	check(await until(func(): return main.screen == "home") and main.net.identity.nickname == "大奶蛙", "用帳密登入回同一個帳號")

	# 伺服器不認得這台裝置了
	server.gate.accounts._by_device.clear()
	main.net.leave()
	main._on_lost("測試斷線")
	main._retry_at = 0
	check(await until(func(): return main.screen == "login") and main.pages.login._note == login.REASONS.need, "伺服器不認得這台裝置：回登入頁說明")
	await close_app()
	server.multiplayer.multiplayer_peer.close()
	print("failures=%d" % failures)
	quit(1 if failures else 0)
