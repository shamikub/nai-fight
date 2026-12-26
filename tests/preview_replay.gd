# 看精彩重播的畫面：用真的 main.tscn，在本機打完一場（兩邊亂數出招），截結算和重播畫面。
# 需要畫面（沒有螢幕時用 xvfb-run）：
#   godot --path . --fixed-fps 60 --script tests/preview_replay.gd -- 輸出目錄 [寬x高] [solo|duo]
# 1280 寬時重播每 4 個 tick 存一張 play_*.png（15 fps），可以接成 GIF；更大的畫面只抽查幾張。
extends SceneTree

const Sim := preload("res://scripts/sim.gd")

var dir := ""

func _init() -> void:
	_go.call_deferred()

func _go() -> void:
	var args := OS.get_cmdline_user_args()
	dir = args[0]
	DirAccess.make_dir_recursive_absolute(dir)
	var size := (args[1] if args.size() > 1 else "1280x720").split("x")
	root.size = Vector2i(int(size[0]), int(size[1]))
	var main: Node = load("res://main.tscn").instantiate()
	main.signed_in = true  # 不測登入
	root.add_child(main)
	main._server = ""  # 不連線（本機可能存著別次測試的伺服器位址）
	await _frames(5)
	var duo := args.size() > 2 and args[2] == "duo"
	var chars: Array = [["xiao", "wa"], ["dan", "shu"]] if duo else ["xiao", "wa"]
	main.set_physics_process(false)
	main._enter_match(0, chars, 1, ["阿明", "小美"])
	_fight(main.live.session, main.recorder)
	var sim: RefCounted = main.live.session.sim
	main._show(sim.snapshot())
	main._on_ended(sim.winner, "", sim.save_state())
	main.set_physics_process(true)
	await _frames(200)
	await _save("result")
	# 有再戰面板時的樣子（本機沒有伺服器，直接給一份狀態）
	main._rematch = {"serial": 1, "mine": false, "theirs": true, "left_ms": 20000, "got": Time.get_ticks_msec(), "records": [[3, 1, 0], [1, 3, 0]]}
	main.result.skip()
	await _frames(10)
	await _save("panel")
	var clips: Array = main.recorder.clips()
	print("片段：%s" % [clips.map(func(c): return "%s[%d-%d]" % [c.title, c.start, c.end])])
	main.rematch_panel.replay_button.pressed.emit()
	var n := 0
	var every := 4 if root.size.x <= 1280 else 45
	while main.replay.playing():
		if n % every == 0:
			await _save("play_%04d" % (n / every))
		else:
			await process_frame
		n += 1
	await _frames(20)
	await _save("end")
	print("播了 %.1f 秒，離開前畫面=%s" % [n / 60.0, main.screen])
	main.replay._exit.pressed.emit()
	await _frames(10)
	await _save("back")
	print("離開後畫面=%s 再戰面板=%s" % [main.screen, main.rematch_panel.visible])
	quit()

# 近身亂打到分出勝負
func _fight(session: RefCounted, recorder: RefCounted) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var held := [0, 0]
	while session.sim.winner == -2 and session.frame < 30000:
		if session.frame % 7 == 0:
			var gap: int = session.sim.fighters[1].x - session.sim.fighters[0].x
			for i in 2:
				var toward := Sim.RIGHT if (gap > 0) == (i == 0) else Sim.LEFT
				if absi(gap) > 150 * Sim.SUB:
					held[i] = toward
				else:
					held[i] = [Sim.PUNCH, Sim.PUNCH, Sim.KICK, Sim.KICK, Sim.ULT, Sim.SK1, 0, Sim.DOWN if i == 1 else 0][rng.randi() % 8]
		elif session.frame % 7 == 4:
			held = held.map(func(b): return b if b & Sim.BUTTON_MASK == 0 else 0)
		session.tick(held[0])
		session.receive(1, session.remotes[1].size(), PackedByteArray([held[1]]), session.local.size(), 0)
		recorder.follow(session)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/%s.png" % [dir, name])
