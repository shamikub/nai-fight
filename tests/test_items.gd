# 對戰道具的規則：出現、撿取、三種效果、清除，以及存讀狀態與回滾。
#   godot --headless --path . --script tests/test_items.gd
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
var failures := 0

func _init() -> void:
	_test_items()
	_test_item_effects()
	_test_item_state()
	print("failures=%d" % failures)
	quit(1 if failures else 0)

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1

func close(dist := 130, chars := ["xiao", "wa"]) -> Sim:
	var s := Sim.new(chars)
	s.fighters[0].x = 500 * Sim.SUB
	s.fighters[1].x = (500 + dist) * Sim.SUB
	s.rounds_to_win = 1
	return s

func run(s: Sim, a: int, b: int, ticks: int) -> void:
	for i in ticks:
		s.step([a, b])

func lost(s: Sim, i: int) -> int:
	return Sim.MAX_HP - s.fighters[i].hp

func has_float(v) -> bool:
	if v is float or v is Vector2:
		return true
	if v is Dictionary:
		return v.values().any(has_float)
	if v is Array:
		return v.any(has_float)
	return false

func noise(tick: int, side: int) -> int:
	var seeded := RandomNumberGenerator.new()
	seeded.seed = (tick / 5) * 2 + side + 1
	var bits := seeded.randi() & 255
	# 多半往對手靠近，才打得到
	if seeded.randi() % 2:
		bits = (bits & ~3) | (Sim.RIGHT if side == 0 else Sim.LEFT)
	if seeded.randi() % 8:
		bits &= ~Sim.UP
	if seeded.randi() % 4:
		bits &= ~Sim.DOWN
	# 技能鍵不和其他攻擊鍵混按（和觸控按鍵一樣）
	return bits & ~(Sim.PUNCH | Sim.KICK | Sim.SHOT) | Sim.PUNCH if bits & Sim.SPECIAL else bits

func duo(dist := 130, a := ["xiao", "wa"], b := ["dan", "shu"]) -> Sim:
	var s := Sim.new([a, b])
	s.fighters[0].x = 500 * Sim.SUB
	s.fighters[1].x = (500 + dist) * Sim.SUB
	return s

# ---- 道具 ----

# 道具已經落在 0 號腳下的場面；1 號在 dist 像素外
func with_item(kind: String, dist := 400, chars := ["xiao", "wa"]) -> Sim:
	var s := close(dist, chars)
	s.item.kind = kind
	s.item.phase = 2
	s.item.x = s.fighters[0].x
	s.item.t = Sim.ITEM_STAY
	return s

# 0 號已經帶著道具
func holding(kind: String, dist := 130, chars := ["xiao", "wa"]) -> Sim:
	var s := close(dist, chars)
	s.fighters[0].buff = kind
	s.fighters[0].buff_t = Sim.ITEM_TICKS[kind]
	return s

func _test_items() -> void:
	# 出現：時間、次數、種類
	var s := Sim.new(["xiao", "wa"], 77)
	s.freeze = Sim.INTRO_TICKS
	run(s, 0, 0, Sim.INTRO_TICKS)
	var beams := []
	var lands := []
	var ends := []
	var kinds := []
	var t := 0
	while s.round_no == 1 and s.winner == -2 and s.pause == 0:
		var before: int = s.item.phase
		s.step([0, 0])
		t += 1
		if s.item.phase != before:
			[ends, beams, lands][s.item.phase].append(t)
			if s.item.phase == 1:
				kinds.append(s.item.kind)
	check(lands[0] == Sim.ITEM_FIRST and beams[0] == Sim.ITEM_FIRST - Sim.ITEM_BEAM, "第一個道具在開打後 15 秒落地，前 3 秒先預告")
	check(ends[0] == lands[0] + Sim.ITEM_STAY and lands[1] == ends[0] + Sim.ITEM_GAP, "沒人撿 10 秒後消失，再過 18 秒才落下一個")
	kinds.sort()
	var all: Array = Sim.ITEMS.duplicate()
	all.sort()
	check(kinds == all, "一回合三種道具各出現一次")
	check(Sim.ROUND_TICKS - lands[-1] >= Sim.ITEM_LAST, "最後 10 秒不再出現")
	s = Sim.new(["xiao", "wa"], 77)
	s.time_left = Sim.ITEM_LAST + Sim.ITEM_BEAM
	s.item.wait = 1
	run(s, 0, 0, 400)
	check(s.item.phase == 0, "剩下的時間不夠就不預告")
	s = Sim.new(["xiao", "wa"])
	var none := true
	for k in 3000:
		s.step([0, 0])
		none = none and s.item.phase == 0
	check(none, "關掉道具時整回合都不出現")
	# 順序只由種子和回合決定，六種排列都會出現
	var orders := {}
	for k in range(1, 600):
		var o: Array = Sim.item_order(k, 1)
		orders[str(o)] = orders.get(str(o), 0) + 1
		if o != Sim.item_order(k, 1) or o.size() != 3:
			check(false, "同一個種子順序要一樣")
	check(orders.size() == 6 and orders.values().min() > 60, "六種順序的機會差不多 %s" % [orders.values()])
	check(range(1, 20).any(func(k): return Sim.item_order(k, 1) != Sim.item_order(k, 2)), "每回合順序會變")
	# 落點
	for place in [[90, 210, 300], [1080, 1190, 980], [400, 700, 550]]:
		s = Sim.new(["xiao", "wa"])
		s.fighters[0].x = place[0] * Sim.SUB
		s.fighters[1].x = place[1] * Sim.SUB
		s.drop_item("range")
		check(s.item.x == place[2] * Sim.SUB, "落點是兩人正中間，不會掉在牆角（%d）" % place[2])
	# 撿取
	s = with_item("power")
	s.step([0, 0])
	check(s.fighters[0].buff == "power" and s.fighters[0].buff_t == Sim.ITEM_TICKS.power and s.item.phase == 0, "站在上面馬上拿到，道具消失")
	check(s.item.wait == Sim.ITEM_GAP - Sim.ITEM_BEAM, "撿走後重新計時")
	run(s, 0, 0, Sim.ITEM_TICKS.power - 1)
	check(s.fighters[0].buff == "power", "效果持續整整 8 秒")
	s.step([0, 0])
	check(s.fighters[0].buff == "" and s.fighters[0].buff_t == 0, "時間到就沒了")
	for keys in [[Sim.DOWN, "格擋"], [Sim.PUNCH, "出招"]]:
		s = with_item("range")
		run(s, keys[0], 0, 1)
		check(s.fighters[0].buff == "range", "%s的時候也拿得到" % keys[1])
	s = with_item("range")
	s.fighters[0].x -= 300 * Sim.SUB
	var far := true  # 還沒拿到之前都在圈外
	for k in 160:
		far = far and (s.fighters[0].buff != "" or not s.in_item(s.fighters[0]))
		s.step([Sim.RIGHT, 0])
		if s.fighters[0].buff != "":
			break
	check(far and s.fighters[0].buff == "range" and s.fighters[0].act == "walk", "走過去，一踏進圈就拿到")
	s = with_item("range")
	s.item.phase = 1
	s.item.t = 5
	run(s, 0, 0, 5)
	check(s.fighters[0].buff == "" and s.item.phase == 2, "落地前拿不到")
	s.step([0, 0])
	check(s.fighters[0].buff == "range", "先站好的人，落地就拿到")
	s = with_item("range")
	s.fighters[0].y = -100 * Sim.SUB
	s.fighters[0].act = "jump"
	s.step([0, 0])
	check(s.fighters[0].buff == "" and s.item.phase == 2, "在空中拿不到")
	for act in ["hurt", "knockdown", "broken", "swap", "enter"]:
		s = with_item("range")
		s.fighters[0].act = act
		check(not s._pick_up() and s.item.phase == 2, "%s 的時候拿不到" % act)
	for side in 2:
		s = with_item("range", 120)
		s.item.x = s.fighters[0].x + (50 if side == 0 else 70) * Sim.SUB
		s.step([0, 0])
		check(s.fighters[side].buff == "range" and s.fighters[1 - side].buff == "", "兩人都在圈內：給比較近的 %d 號" % side)
	s = with_item("range", 120)
	s.item.x = s.fighters[0].x + 60 * Sim.SUB
	run(s, 0, 0, 60)
	check(s.fighters[0].buff == "" and s.fighters[1].buff == "" and s.item.phase == 2, "一樣近：先不給，不偏向哪一邊")
	run(s, 0, Sim.RIGHT, 5)
	check(s.fighters[0].buff == "range" and s.fighters[1].buff == "", "有一方離開就給另一方")
	s = with_item("power")
	s.fighters[0].buff = "range"
	s.fighters[0].buff_t = 400
	s.fighters[0].bonus = 9
	s.step([0, 0])
	check(s.fighters[0].buff == "power" and s.fighters[0].buff_t == Sim.ITEM_TICKS.power and s.fighters[0].bonus == 0, "撿新的會換掉舊的")
	# 清掉
	s = holding("power")
	s.rounds_to_win = 2
	s.fighters[1].hp = 1
	s.drop_item("range")
	run(s, Sim.PUNCH, 0, 12)
	check(s.pause > 0 and s.fighters[0].buff == "" and s.item.phase == 0, "回合結束清掉道具")
	run(s, 0, 0, Sim.ROUND_PAUSE)
	check(s.round_no == 2 and s.item.n == 0 and s.item.wait == Sim.ITEM_FIRST - Sim.ITEM_BEAM, "下一回合重新開始")
	s = duo(400)
	s.fighters[0].buff = "range"
	s.fighters[0].buff_t = 300
	run(s, Sim.SWAP, 0, 1)
	check(s.fighters[0].act == "swap" and s.fighters[0].buff == "" and s.fighters[0].buff_t == 0, "換人下場就清掉")
	s = duo()
	s.fighters[1].buff = "power"
	s.fighters[1].buff_t = 300
	s.fighters[1].hp = 1
	run(s, Sim.PUNCH, 0, 10)
	check(s.fighters[1].down > 0 and s.fighters[1].buff == "", "被 K.O. 就清掉")

func _test_item_effects() -> void:
	# 範圍：每隻每招的打擊框和飛行道具都只往前加長
	var wrong := []
	for c in Sim.CHARS:
		for mv in Sim.character(c).moves.values():
			for box in [mv.hitbox, mv.burst]:
				if box.is_empty():
					continue
				var far: Array = Sim.reach_box(box, "range")
				if far[0] != box[0] or far[1] != box[1] or far[3] != box[3] or far[2] != box[2] + mini(box[2] * 50 / 100, 90):
					wrong.append(mv.id)
	check(wrong.is_empty(), "範圍：往前加長 50%，最多 90 像素，高度和身後不變")
	var s := close()
	var mv := s.move(0, "punch")
	var edge: int = mv.hitbox[0] + mv.hitbox[2] + Sim.BODY.wa[0] / 2
	for face in [1, -1]:
		var got := []
		for kind in ["", "range"]:
			s = close()
			s.fighters[1].x = s.fighters[0].x + face * (edge + 8) * Sim.SUB
			s.fighters[0].buff = kind
			s.fighters[0].buff_t = 400 if kind != "" else 0
			run(s, Sim.PUNCH, 0, 20)
			got.append(lost(s, 1))
		check(got[0] == 0 and got[1] == mv.damage, "差一點打不到的拳，帶著範圍就打得到（面向 %d）" % face)
	s = holding("range", 700)
	run(s, Sim.SHOT, 0, s.move(0, "shot").startup + 3)
	mv = s.move(0, "shot")
	check(s.shotbox(0).size.x == Sim.reach_box(mv.hitbox, "range")[2] * Sim.SUB, "飛行道具也加長")
	s.fighters[0].buff_t = 1
	s.step([0, 0])
	check(s.fighters[0].buff == "" and s.shotbox(0).size.x == Sim.reach_box(mv.hitbox, "range")[2] * Sim.SUB, "放出去之後道具到期，那一發不會變短")
	# 攻擊
	for id in ["punch", "kick", "ult"]:
		s = holding("power")
		s.fighters[0].meter = Sim.METER_STOCK
		mv = s.move(0, id)
		run(s, mv.button, 0, mv.startup + 1)
		check(lost(s, 1) == mv.damage + (mv.damage * 15 + 50) / 100, "攻擊：%s 傷害 %d → %d" % [id, mv.damage, lost(s, 1)])
	s = holding("power", 100, ["shu", "wa"])
	mv = s.move(0, "punch")
	run(s, Sim.PUNCH, 0, mv.startup + 1)
	check(mv.damage == 3 and lost(s, 1) == 4, "攻擊：再輕的招也至少多 1")
	s = holding("power")
	s.fighters[0].bonus = Sim.POWER_MAX - 1
	mv = s.move(0, "kick")
	run(s, Sim.KICK, 0, mv.startup + 1)
	check(lost(s, 1) == mv.damage + 1 and s.fighters[0].bonus == Sim.POWER_MAX, "攻擊：整個道具最多多打 30")
	s = holding("power")
	run(s, 0, Sim.DOWN, 1)
	mv = s.move(0, "kick")
	run(s, Sim.KICK, Sim.DOWN, mv.startup + 1)
	check(lost(s, 1) == mv.chip and s.fighters[1].guard == Sim.GUARD_MAX - mv.guard, "攻擊：被擋時削血和破防不加成")
	var meters := []
	for kind in ["", "power"]:
		s = close()
		s.fighters[0].buff = kind
		s.fighters[0].buff_t = 300 if kind != "" else 0
		run(s, Sim.KICK, 0, 16)
		meters.append([s.fighters[0].meter, s.fighters[1].meter])
	check(meters[0] == meters[1] and meters[0][0] > 0, "攻擊：怒氣照原本的傷害算")
	# 無敵（帶著的是 0 號，由 1 號打）
	s = holding("invincible")
	mv = s.move(1, "kick")
	var x: int = s.fighters[0].x
	run(s, 0, Sim.KICK, mv.startup + 20)
	check(lost(s, 0) == 0 and s.fighters[0].act == "idle", "無敵：不扣血、不硬直")
	check(s.fighters[0].x < x, "無敵：還是會被推開")
	s = holding("invincible")
	run(s, Sim.DOWN, 0, 1)
	run(s, Sim.DOWN, Sim.KICK, mv.startup + 5)
	check(lost(s, 0) == 0 and s.fighters[0].guard == Sim.GUARD_MAX, "無敵：格擋中也不削血、不扣耐久")
	for c in Sim.CHARS:
		for grab in Sim.character(c).moves.values().filter(func(m): return m.grab and m.stance == "stand" and not m.chain):
			s = holding("invincible", 120, ["xiao", c])
			s.fighters[1].meter = Sim.MAX_METER
			run(s, 0, grab.button, grab.startup + 2)
			check(s.fighters[0].act == "knockdown" and lost(s, 0) > 0, "無敵：會被 %s 的投技抓" % c)
	s = holding("invincible", 400)
	s.fighters[0].meter = Sim.METER_STOCK
	run(s, Sim.ULT, 0, 1)
	check(s.fighters[0].act == "ult" and s.fighters[0].buff == "", "無敵：自己放必殺就立刻結束")
	s = holding("invincible", 400)
	run(s, Sim.SK1, 0, 1)
	check(s.fighters[0].buff == "invincible", "無敵：放技能不會結束")

# 道具開著、亂按的對戰：從任一存檔重算、回滾，結果都一樣；三種道具都要真的被撿到
func _test_item_state() -> void:
	var picked := {}
	for k in 8:
		var chars: Array = [Sim.CHARS[k], Sim.CHARS[(k + 3) % 8]]
		if k % 4 == 3:
			chars = [[Sim.CHARS[k], Sim.CHARS[(k + 1) % 8]], [Sim.CHARS[(k + 2) % 8], Sim.CHARS[(k + 5) % 8]]]
		var a := Sim.new(chars, 1000 + k)
		a.rounds_to_win = 9
		var saves := []
		var sums := []
		var log := []
		for t in 6000:
			if t % 100 == 0:
				saves.append(bytes_to_var(var_to_bytes(a.save_state())))
			var keys := [noise(t + k * 7000, 0), noise(t + k * 7000, 1)]
			if a.item.phase == 2:  # 有道具時輪流走過去站著，才撿得到
				var who: int = (t / 90) % 2
				var off: int = a.item.x - a.fighters[who].x
				keys[who] = 0 if absi(off) < Sim.ITEM_R / 2 else (Sim.RIGHT if off > 0 else Sim.LEFT)
				keys[1 - who] = Sim.LEFT if off > 0 else Sim.RIGHT
			log.append(keys)
			a.step(keys.duplicate())
			sums.append(a.checksum() if t % 100 in [9, 99] else 0)  # 算 checksum 比模擬還久，挑幾個 tick 比就好
			for f in a.fighters:
				if f.buff != "":
					picked[f.buff] = true
		var ok := not has_float(a.save_state())
		var b := Sim.new()
		for n in saves.size():
			b.load_state(saves[n])
			for t in range(n * 100, mini(n * 100 + 110, 6000)):
				b.step(log[t].duplicate())
				ok = ok and (sums[t] == 0 or b.checksum() == sums[t])
		check(ok, "道具開：%s 從任一存檔重算結果一致" % [chars])
	check(picked.size() == 3, "三種道具都有人撿到過 %s" % [picked.keys()])
	var a := with_item("range")
	var saved := a.save_state()
	var sum := a.checksum()
	a.step([0, 0])
	check(a.item.phase == 0 and saved.item.phase == 2 and saved.item.t == Sim.ITEM_STAY and saved.f[0].buff == "", "存檔不會跟著道具狀態變")
	a.load_state(saved)
	for key in Sim.ITEM_KEYS:
		var b := Sim.new()
		b.load_state(saved)
		if key == "kind":
			b.item.kind = "power"
		else:
			b.item[key] += 1
		check(b.checksum() != sum, "checksum 看得出道具的 %s 不同" % key)
	check(a.item.keys() == Sim.ITEM_KEYS and Sim.new().fighters[0].keys().all(func(k): return k in Sim.FIGHTER_KEYS + Sim.MELEE_KEYS), "狀態欄位都有進 checksum")
	check(a.snapshot().item.x == 500, "snapshot 的道具位置是像素")
