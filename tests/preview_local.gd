# 單機對戰的畫面驗收：照玩家的操作（滑鼠點畫面、按鍵盤）從首頁進練習、簡單、困難，各玩一輪回首頁，沿路截圖。
# 需要畫面（沒有螢幕時用 xvfb-run）：
#   godot --path . --script tests/preview_local.gd -- 輸出目錄 [寬x高]
extends SceneTree

const Sim := preload("res://scripts/sim.gd")

var main: Node2D
var dir := ""
var bad := []

func _init() -> void:
	_go.call_deferred()

func _go() -> void:
	var args := OS.get_cmdline_user_args()
	dir = args[0]
	DirAccess.make_dir_recursive_absolute(dir)
	var size := (args[1] if args.size() > 1 else "1280x720").split("x")
	root.size = Vector2i(int(size[0]), int(size[1]))
	main = load("res://main.tscn").instantiate()
	main.signed_in = true  # 不測登入
	root.add_child(main)
	await wait(30)
	await shot("01_home")
	# 練習模式：首頁 -> 選角 -> 照提示打一套連招
	await click(Vector2(154, 410), "local_setup")
	await click(Vector2(112 + 144, 310))           # 自己：奶蛙
	await click(Vector2(736 + 2 * 144, 310))       # 木樁：奶蛋
	await shot("02_setup_training")
	await click(Vector2(640, 646), "local")
	await wait(40)
	await shot("03_training")
	await hold(KEY_D, 40)
	for k in 90:  # 走近到打得到
		if main.local.session.sim.fighters[1].x - main.local.session.sim.fighters[0].x <= 130 * Sim.SUB:
			break
		await hold(KEY_D, 1)
	await hold(KEY_K, 3)
	for k in 90:
		if main.local.session.sim.fighters[0].hit:
			break
		await wait(1)
	await hold(KEY_K, 3)  # 打中的當下馬上按下一顆（截圖很花時間，放到後面）
	await shot("04_combo_second_key")
	for k in 90:
		if main.local.session.done > 0:
			break
		await wait(1)
	check(main.local.session.done > 0, "鍵盤打完第一套連招")
	await wait(8)
	await shot("05_combo_done")
	await click(Vector2(735, 171))            # 木樁格擋
	await click(Vector2(956, 231))                 # 下一套
	await wait(20)
	await shot("06_dummy_guard")
	await click(Vector2(456, 171))                 # 暫停
	await wait(10)
	check(main.local.paused, "暫停鍵")
	await shot("07_pause")
	# 單機對戰中收到邀請：停住，彈窗在最上面；收掉就繼續
	await click(Vector2(640, 251))
	main.popup.show_invite({"serial": 1, "incoming": true, "name": "朋友", "tag": "abc123", "mode": "solo", "avatar": "ba", "left_ms": 30000})
	var clock: int = main.local.session.sim.fighters[0].t
	await wait(20)
	check(main.local.session.sim.fighters[0].t == clock, "有邀請時停住")
	await shot("07b_invite")
	main.popup.show_invite({})
	await wait(20)
	check(main.local.session.sim.fighters[0].t > clock, "邀請收掉後繼續")
	await click(Vector2(456, 171))
	await click(Vector2(640, 435), "local_setup")  # 重選角色再開始：上面的按鈕要還在
	await click(Vector2(640, 646), "local")
	await wait(40)
	await shot("07c_training_again")
	await click(Vector2(351, 171), "local_setup")  # 返回鍵
	await click(Vector2(74, 56), "home")
	# 電腦對戰：簡單、困難各打到分出勝負
	for level in ["easy", "hard"]:
		await click(Vector2(154, 320), "local_setup")
		if level == "hard":
			await click(Vector2(880, 156))
		await shot("08_setup_%s" % level)
		await click(Vector2(640, 646), "local")
		await wait(Sim.INTRO_TICKS + 30)
		await press(KEY_ESCAPE)
		check(main.local.paused, "Esc 暫停")
		await press(KEY_ESCAPE)
		check(not main.local.paused, "Esc 繼續")
		var t := 0
		var taken := false
		while main.screen == "local" and not main.local._done and t < 60 * 400:
			# 亂打：往前走、輪流按拳腳
			key(KEY_D, t % 40 < 20)
			key(KEY_J, t % 20 < 3)
			key(KEY_K, t % 34 < 3)
			await physics_frame
			t += 1
			if t == 240:
				taken = true
				await shot("09_fight_%s" % level)
		for k in [KEY_D, KEY_J, KEY_K]:
			key(k, false)
		check(taken and main.local._done, "%s 打到分出勝負" % level)
		await create_timer(2.0).timeout
		await shot("10_result_%s" % level)
		if level == "easy":  # 精彩重播：看一段再返回
			await click(Vector2(1160, 658), "replay")
			await wait(60)
			check(main.replay.playing() and main.arena.visible and not main.local.overlay.visible, "電腦對戰有精彩重播")
			await shot("10b_replay")
			await click(Vector2(1140, 592), "local_setup")
			check(not main.replay.visible and main.local.session == null and not main.arena.visible, "看完重播收乾淨")
		else:
			await click(Vector2(640, 500), "local_setup")
		await click(Vector2(74, 56), "home")       # 返回鍵
	await shot("11_home_again")
	print("失敗：%s" % [bad])
	quit(0 if bad.is_empty() else 1)

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		bad.append(what)

func wait(n: int) -> void:
	for i in n:
		await physics_frame

func key(code: Key, down: bool) -> void:
	if Input.is_physical_key_pressed(code) == down:
		return
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func hold(code: Key, ticks: int) -> void:
	key(code, true)
	await wait(ticks)
	key(code, false)

func press(code: Key) -> void:
	await hold(code, 3)
	await wait(3)

# at 是 1280x720 版面上的位置；want：點完應該在哪一頁
func click(at: Vector2, want := "") -> void:
	var pos: Vector2 = root.get_final_transform() * (main.position + at)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = pos
		e.global_position = pos
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		for i in 4:
			await process_frame
	await wait(3)
	if want != "":
		check(main.screen == want, "點 %s 到 %s（現在 %s）" % [at, want, main.screen])

func shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png("%s/%s.png" % [dir, name])
