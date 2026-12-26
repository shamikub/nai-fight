# 圖片記憶體與讀圖時間：走真正的畫面流程打 10 場（開打 -> 勝負動畫 -> 回首頁），需要有畫面：
#   xvfb-run -a godot --path . --rendering-driver opengl3 --audio-driver Dummy --script tests/bench_images.gd
extends SceneTree

const CASTS := [["xiao", "wa"], ["dan", "shu"], ["ba", "shi"], ["gema", "dou"], [["xiao", "ba"], ["wa", "shi"]], [["dan", "gema"], ["shu", "dou"]]]
const MATCHES := 10
const SpriteAtlas := preload("res://scripts/sprite_atlas.gd")

var main: Node

func _init() -> void:
	_run.call_deferred()

func _mb(bytes: float) -> float:
	return bytes / 1048576.0

func _textures() -> float:
	return _mb(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED))

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _ready_to_draw(cast: Array) -> bool:
	for code in (cast[0] + cast[1] if cast[0] is Array else cast):
		var atlas := SpriteAtlas.of(code)
		if atlas.has_method("loaded") and not atlas.loaded():
			return false
	return true

func _run() -> void:
	main = load("res://main.tscn").instantiate()
	main.signed_in = true  # 不測登入
	root.add_child(main)
	await _frames(30)
	print("首頁 貼圖 %.1f MB" % _textures())
	for k in MATCHES:
		var cast: Array = CASTS[k % CASTS.size()]
		var began := Time.get_ticks_usec()
		main._on_started(0, cast, k % 3)
		main.set_physics_process(false)  # 沒有伺服器，停在開場畫面
		var blocked := (Time.get_ticks_usec() - began) / 1000.0
		var ready_ms := -1.0  # 上場角色的圖集全部可以畫
		var worst := 0.0
		var last := Time.get_ticks_usec()
		for i in 20:
			if ready_ms < 0.0 and _ready_to_draw(cast):
				ready_ms = (Time.get_ticks_usec() - began) / 1000.0
			await process_frame
			worst = maxf(worst, (Time.get_ticks_usec() - last) / 1000.0)
			last = Time.get_ticks_usec()
		var fight := _textures()
		main._on_ended(0, "", {})
		var peak := 0.0
		var until := Time.get_ticks_msec() + 3000
		while Time.get_ticks_msec() < until:
			await process_frame
			peak = maxf(peak, _textures())
		var shown := _textures()
		main.result._finish()
		var back := 0.0  # 結束演出回首頁後最慢的一格
		last = Time.get_ticks_usec()
		for i in 20:
			await process_frame
			back = maxf(back, (Time.get_ticks_usec() - last) / 1000.0)
			last = Time.get_ticks_usec()
		print("第 %2d 場 %s：開打卡住 %.1f ms、最慢一格 %.1f ms｜對戰 %.1f MB、勝負 %.1f MB（峰值 %.1f）、回首頁 %.1f MB｜程式記憶體 %.1f MB｜圖集就緒 %.1f ms、回首頁最慢一格 %.1f ms" % [
			k + 1, cast, blocked, worst, fight, shown, peak, _textures(), _mb(OS.get_static_memory_usage()), ready_ms, back])
	quit()
