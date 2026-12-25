# 單機對戰和線上的交界，接真的伺服器：練習中收到邀請、拒絕後繼續、接受後換成線上對戰；
# 伺服器斷掉不會把人踢出練習。run.sh 會開伺服器和邀請方。
#   godot --headless --path . --script tests/test_local_online.gd -- 伺服器位址
extends SceneTree

var main: Node2D
var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1

func _init() -> void:
	_go.call_deferred()

func until(condition: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while not condition.call() and Time.get_ticks_msec() < end:
		await process_frame
	return condition.call()

func _go() -> void:
	var address: String = OS.get_cmdline_user_args()[0]
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	# 不寫進這台電腦的設定：直接換掉身分和位址
	main.net.identity = load("res://scripts/auth/identity.gd").open("")
	main.net.identity.set_nickname("練習生")
	main.bot = true   # 只為了讓設定不落地
	main._server = ""
	main.local.open("training")
	main.local.start("training", ["wa", "dan"])
	check(main.screen == "local", "沒設定伺服器也能開練習")
	main._server = address
	main._linked = ""
	main._join()
	check(await until(func(): return main.popup.visible, 30), "練習中收得到邀請")
	var clock: int = main.local.session.sim.fighters[0].t
	await create_timer(0.3).timeout
	check(main.screen == "local" and main.local.session.sim.fighters[0].t == clock, "彈窗開著時練習停住")
	main.popup.answered.emit(main.popup._invite.serial, false)
	check(await until(func(): return not main.popup.visible, 10), "可以拒絕")
	await create_timer(0.3).timeout
	check(main.screen == "local" and main.local.session.sim.fighters[0].t > clock, "拒絕後繼續練習")
	check(await until(func(): return main.popup.visible, 30), "再收到一次邀請")
	main.popup.answered.emit(main.popup._invite.serial, true)
	check(await until(func(): return main.screen == "match", 15), "接受後進線上對戰")
	check(main.local.session == null and not main.local.overlay.visible and main.arena.show_marker and not main.hud.endless,
		"單機對戰收乾淨")
	main.net.leave()
	main._linked = ""
	main._open("home")
	main.local.start("easy", ["wa", "dan"])
	main._on_lost("和伺服器的連線中斷")
	check(main.screen == "local" and main.local.session != null, "斷線不會踢出單機對戰")
	main.bot = false
	main._on_password_needed("這台伺服器要輸入密碼", 0)
	main.bot = true
	check(main.screen == "local" and main.local.session != null, "伺服器要密碼時不會踢出單機對戰")
	main.screen = "replay"  # 電腦對戰的精彩重播
	main._on_lost("和伺服器的連線中斷")
	check(main.screen == "replay" and main.local.session != null, "看重播時斷線也不會被踢出")
	main._leave_replay()
	check(main.screen == "local_setup" and main.local.session == null and main.local.recorder == null, "重播看完回選角頁")
	var ring := {"id": 1, "owner": "朋友", "queue": [], "streak": 0}
	main._open("home")
	main.screen = "replay"  # 擂台打完在看重播，名單更新不能把它切掉
	main._apply_ring(ring)
	check(main.screen == "replay", "看重播時不會被擂台名單切走")
	main._drop_ring()
	main._server = ""
	main.net.leave()
	print("failures=%d" % failures)
	quit(1 if failures else 0)
