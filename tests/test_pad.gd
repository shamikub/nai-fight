# 按鍵自訂（位置、大小、透明度、存檔）與震動。
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Pad := preload("res://scripts/pad.gd")
const Haptics := preload("res://scripts/haptics.gd")
const Arena := preload("res://scripts/arena.gd")

var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1

func touch(pad: Control, finger: int, at: Vector2, down := true) -> void:
	var e := InputEventScreenTouch.new()
	e.index = finger
	e.position = at
	e.pressed = down
	pad._input(e)

func drag(pad: Control, finger: int, at: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = finger
	e.position = at
	pad._input(e)

func inside(pad: Control) -> bool:
	for id in Pad.ids():
		var at: Vector2 = pad.center(id)
		var r: float = pad.radius(id)
		var ok := at.y - r >= Pad.TOP - 0.01 and at.y + r <= Pad.BOTTOM + 0.01 and at.x - r >= -0.01 and at.x + r <= 1280.01
		if not ok or at.x + r > Pad.SIDE_W + 0.01 and at.x - r < 1280 - Pad.SIDE_W - 0.01:
			return false
	return true

func _init() -> void:
	await process_frame  # 等視窗就緒，觸控座標才換算得出來
	_test_layout()
	_test_touch()
	_test_save()
	_test_vibration()
	print("pad: %s" % ("ALL OK" if failures == 0 else "%d FAILED" % failures))
	quit(1 if failures else 0)

func _new_pad(margin := 0.0) -> Control:
	var pad := Pad.new()
	root.add_child(pad)
	pad.margin = margin
	return pad

func _test_layout() -> void:
	var pad := _new_pad()
	check(inside(pad) and pad.overlapping().is_empty(), "預設配置在可放的範圍內、不重疊")
	for id in Pad.ids():
		pad.place(id, pad.center(id), pad.scale_of(id))
	check(Pad.ids().all(func(id): return pad.center(id).is_equal_approx(Vector2(Pad._default(id).x, Pad._default(id).y))), "預設位置不會被拉走")
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var ok := true
	for k in 2000:
		pad.place(Pad.ids()[k % 8], Vector2(rng.randf_range(-500, 1800), rng.randf_range(-300, 1100)), rng.randf_range(0.0, 3.0))
		ok = ok and inside(pad)
	check(ok, "怎麼拖都在畫面內、不擋中央和血條")
	pad.place(Sim.PUNCH, Vector2(1100, 600), 1.0)
	pad.place(Sim.KICK, Vector2(1120, 600), 1.0)
	check(Sim.PUNCH in pad.overlapping() and Sim.KICK in pad.overlapping(), "疊在一起會標出來")
	pad.reset_layout()
	check(pad.spots.is_empty() and pad.opacity == 1.0 and pad.overlapping().is_empty(), "還原預設")
	pad.free()

func _test_touch() -> void:
	for margin in [0.0, 120.0]:
		var pad := _new_pad(margin)
		var tag := "（寬螢幕）" if margin > 0 else ""
		pad.duo = true
		var ok := true
		for btn in Pad.BUTTONS:
			touch(pad, 0, btn[2] + Vector2(margin, 0))
			ok = ok and pad.bits() == btn[0]
			touch(pad, 0, Vector2.ZERO, false)
		check(ok, "預設位置每顆鍵都按得到" + tag)
		pad.place(Sim.PUNCH, Vector2(300, 250), 1.4)  # 移到左邊
		touch(pad, 0, Vector2(300 - margin + 80, 250))
		check(pad.bits() == Sim.PUNCH, "移動、放大後在新位置按得到" + tag)
		touch(pad, 0, Vector2.ZERO, false)
		touch(pad, 0, Vector2(1066 + margin, 640))
		check(pad.bits() == 0, "舊位置不再有反應" + tag)
		touch(pad, 0, Vector2.ZERO, false)
		# 左右對調：搖桿放右邊
		pad.reset_layout()
		pad.place(Pad.STICK_ID, Vector2(1100, 540), 1.0)
		var home: Vector2 = pad.on_screen(Pad.STICK_ID)
		for btn in Pad.BUTTONS:
			pad.place(btn[0], Vector2(1280 - btn[2].x, btn[2].y), 1.0)
		touch(pad, 0, home + Vector2(90, 0))
		touch(pad, 1, pad.on_screen(Sim.SK1))
		check(pad.bits() == Sim.RIGHT | Sim.SK1, "左右對調後可以邊走邊出招" + tag)
		drag(pad, 0, home + Vector2(-700, 0))
		check(pad.bits() & 15 == Sim.LEFT, "手指滑出搖桿仍算方向" + tag)
		pad.free()
	var pad := _new_pad()
	pad.place(Pad.STICK_ID, Vector2(180, 540), 0.7)
	touch(pad, 0, Vector2(180 + 26, 540))
	check(pad.bits() == Sim.RIGHT, "搖桿縮小，死區跟著縮小")
	touch(pad, 0, Vector2.ZERO, false)
	pad.place(Sim.KICK, Vector2(330, 540), 0.7)  # 緊貼搖桿外圍
	touch(pad, 0, Vector2(330, 540))
	check(pad.bits() == Sim.KICK, "搖桿旁邊的按鍵不會被當成方向")
	touch(pad, 0, Vector2.ZERO, false)
	pad.reset_layout()
	touch(pad, 0, Vector2(1210, 348))
	check(pad.bits() == 0, "單挑時看不到的換人鍵沒有作用")
	touch(pad, 0, Vector2.ZERO, false)
	pad.take()
	touch(pad, 0, Vector2(1066, 640))
	touch(pad, 0, Vector2.ZERO, false)
	check(pad.take() == Sim.PUNCH and pad.take() == 0, "兩個 tick 之間點一下就放開，仍算按一次")
	for pressed in [true, false]:
		var key := InputEventKey.new()
		key.physical_keycode = KEY_I
		key.pressed = pressed
		pad._input(key)
	check(pad.take() == Sim.SK2 and pad.take() == 0, "鍵盤快速點一下也不會漏掉")
	pad.free()

func _test_save() -> void:
	var a := _new_pad()
	var b := _new_pad()
	a.place(Sim.ULT, Vector2(1000, 300), 1.25)
	a.place(Pad.STICK_ID, Vector2(200, 500), 0.8)
	a.opacity = 0.45
	var cfg := ConfigFile.new()
	a.save_layout(cfg)
	var again := ConfigFile.new()
	check(again.parse(cfg.encode_to_text()) == OK, "配置寫得成文字檔")
	b.load_layout(again)
	check(b.spots == a.spots and is_equal_approx(b.opacity, 0.45), "存檔後讀回來一樣")
	a.reset_layout()
	a.save_layout(cfg)
	b.load_layout(cfg)
	check(b.spots.is_empty() and b.opacity == 1.0, "還原預設後舊配置不會留在存檔")
	b.load_layout(ConfigFile.new())
	check(b.spots.is_empty() and b.opacity == 1.0, "沒有存檔就用預設")
	var bad := ConfigFile.new()
	bad.set_value("pad", "key_%d" % Sim.PUNCH, "x")
	bad.set_value("pad", "key_%d" % Sim.KICK, Vector3(NAN, 1, 1))
	bad.set_value("pad", "key_%d" % Sim.SHOT, Vector3(99999, -99999, 50))
	bad.set_value("pad", "opacity", 0.0)
	b.load_layout(bad)
	check(inside(b) and b.spots.size() == 1 and b.opacity == Pad.MIN_OPACITY, "壞掉的存檔不會讓按鍵消失")
	a.free()
	b.free()

func _test_vibration() -> void:
	check(Haptics.pulse(0, "ko", true).is_empty(), "關閉就不震")
	var ok := true
	for kind in Haptics.TIMES:
		for mine in [false, true]:
			var soft := Haptics.pulse(1, kind, mine)
			var hard := Haptics.pulse(2, kind, mine)
			ok = ok and soft[0] >= 20 and hard[0] > soft[0] and hard[1] > soft[1] and hard[1] <= 1.0
	check(ok, "強比弱震得久、震得重")
	# 用真的模擬打一段，看場地有沒有在對的時候通知
	var arena := Arena.new()
	root.add_child(arena)
	var seen := []
	arena.struck.connect(func(target, kind): seen.append([target, kind]))
	var sim := Sim.new(["dan", "wa"])
	var hits := 0
	for k in 6000:
		if sim.winner != -2:
			break
		var gap: float = absf(sim.snapshot().f[1].x - sim.snapshot().f[0].x)
		var hp: int = sim.snapshot().f[1].hp
		sim.step([Sim.RIGHT if gap > 140 else (Sim.KICK if k % 40 < 6 else 0), Sim.DOWN if k < 700 else 0] as Array[int])
		var shot := sim.snapshot()
		hits += int(shot.f[1].hp < hp)
		arena.show_state(shot)
	var kinds := seen.map(func(s): return s[1])
	check(sim.winner == 0 and "block" in kinds and "broken" in kinds and ("hit" in kinds or "heavy" in kinds), "格擋、破防、打中都會通知")
	check(seen.filter(func(s): return s[1] in ["hit", "heavy", "block"]).size() == hits, "扣幾次血就通知幾次")
	check(kinds.count("ko") == 2, "兩個回合各震一次 K.O.")
	arena.free()
