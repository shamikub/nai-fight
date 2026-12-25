# 三人大亂鬥的規則：每一條都有斷言，另外換座位重打一次，確認座位先後不影響結果。
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Bot := preload("res://scripts/local/bot.gd")
const SUB := Sim.SUB
const SEAT_KEYS := ["foe", "by", "led"]
const STILL := [0, 0, 0]
var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1

func _init() -> void:
	_test_rounds()
	_test_hits()
	_test_facing()
	_test_down()
	_test_combo()
	_test_lock()
	_test_items()
	_test_eliminate()
	_test_ranking()
	_test_seats()
	_test_state()
	_test_bot()
	print("failures=%d" % failures)
	quit(1 if failures else 0)

# 三人站在指定的位置（像素），倒數已過
func stand(xs: Array, chars := ["xiao", "wa", "dan"], item_seed := 0) -> Sim:
	var s := Sim.new(chars, item_seed)
	for i in 3:
		s.fighters[i].x = xs[i] * SUB
	s._aim_all()
	for i in 3:
		s.fighters[i].face = 1 if s.fighters[s.fighters[i].foe].x >= s.fighters[i].x else -1
	return s

func run(s: Sim, inputs: Array, ticks: int) -> void:
	for i in ticks:
		s.step(inputs)

func lost(s: Sim, i: int) -> int:
	return Sim.MAX_HP - s.fighters[i].hp

# 直接把血扣光，走一個 tick 讓規則處理
func drop(s: Sim, who: Array) -> void:
	for i in who:
		s.fighters[i].hp = 0
	s.step(STILL)

func next_round(s: Sim) -> void:
	run(s, STILL, Sim.ROUND_PAUSE + Sim.INTRO_TICKS)

func _test_rounds() -> void:
	var s := Sim.new(["xiao", "wa", "dan"])
	check(s.melee() and s.fighters.map(func(f): return f.x / SUB) == [300, 640, 980], "三人開場站左、中、右")
	drop(s, [1])
	check(s.pause == 0 and s.winner == -2, "倒一個人，剩下兩人繼續打")
	drop(s, [2])
	check(s.fighters[0].wins == 1 and s.pause > 0 and s.winner == -2, "活到最後的人贏一回合")
	next_round(s)
	check(s.round_no == 2 and s.fighters.all(func(f): return f.hp == Sim.MAX_HP and f.out == 0), "下一回合三個人都補滿血重新上場")
	check(s.fighters.map(func(f): return f.x / SUB) == [640, 980, 300], "每回合輪流換位置")
	drop(s, [1, 2])
	check(s.winner == 0, "先贏兩回合的人獲勝")

	s = Sim.new(["xiao", "wa", "dan"])
	for who in [[0, 1], [0, 2], [1, 2]]:
		drop(s, who)
		check(s.winner == -2, "還沒有人兩勝就繼續")
		next_round(s)
	check(s.round_no == 4, "最多打到第四回合")
	drop(s, [0, 1, 2])
	check(s.winner == -1 and s.fighters.map(func(f): return f.wins) == [1, 1, 1], "四回合沒人兩勝就平手")

	s = Sim.new(["xiao", "wa", "dan"])
	drop(s, [2])
	drop(s, [0, 1])
	check(s.pause > 0 and s.fighters.all(func(f): return f.wins == 0), "最後兩人同時倒下，沒人贏這回合")

	s = Sim.new(["xiao", "wa", "dan"])
	s.fighters[0].hp = 50
	s.fighters[1].hp = 90
	s.time_left = 1
	s.step(STILL)
	check(s.fighters[2].wins == 1, "時間到比剩血，最高的贏")
	s = Sim.new(["xiao", "wa", "dan"])
	s.fighters[0].hp = 50
	s.time_left = 1
	s.step(STILL)
	check(s.pause > 0 and s.fighters.all(func(f): return f.wins == 0), "時間到最高的兩人同血，都不算贏")

func _test_hits() -> void:
	var wide := _find(func(m): return m.hitbox[2] >= 240 and m.hitbox[0] >= 0 and m.stance == "stand" and m.hits <= 1 and m.dash == 0 and m.speed == 0 and not m.grab and m.active >= 3 and m.damage > 0)
	var s := stand([500, 610, 720], [wide[0], "wa", "dan"])
	s.fighters[0].face = 1
	s._set_act(s.fighters[0], wide[1])
	var mv := s.move(0, wide[1])
	run(s, STILL, mv.startup + 1)
	check(lost(s, 1) == mv.damage and lost(s, 2) == mv.damage, "打擊框碰到兩個人，兩人都中（%s）" % [wide])
	check(s.fighters[1].by == 0 and s.fighters[2].by == 0, "記得是誰打的")
	var hp: Array = s.fighters.map(func(f): return f.hp)
	run(s, STILL, mv.active)
	check(hp == s.fighters.map(func(f): return f.hp), "同一下不會重複打中同一個人")

	var grab := _find(func(m): return m.grab and m.speed == 0 and m.stance == "stand" and m.command != "ULT")
	if grab.is_empty():
		grab = _find(func(m): return m.grab)
	check(not grab.is_empty(), "找得到投技：%s" % [grab])
	s = stand([500, 610, 612], [grab[0], "wa", "dan"])
	s.fighters[2].x = 640 * SUB
	s.fighters[0].meter = Sim.MAX_METER
	s._set_act(s.fighters[0], grab[1])
	s.fighters[0].aim = 610 * SUB
	for i in s.move(0, grab[1]).total:
		s.fighters[1].y = 0
		s.step(STILL)
		if lost(s, 1) + lost(s, 2) > 0:
			break
	check(lost(s, 1) > 0 and lost(s, 2) == 0, "投技只抓最近的一個")

	# 背後挨打擋不住；正面照樣擋
	mv = Sim.character("xiao").moves.punch
	for back in [false, true]:
		s = stand([500, 610, 900], ["xiao", "xiao", "dan"])
		s.fighters[1].face = 1 if back else -1
		s._set_act(s.fighters[1], "guard")
		run(s, [Sim.PUNCH, Sim.DOWN, 0], mv.startup + 2)
		check(s.fighters[1].act == ("hurt" if back else "block"), "背後挨打不能格擋" if back else "正面照樣擋得住")

func _find(test: Callable) -> Array:
	for c in Sim.CHARS:
		for m in Sim.character(c).moves.values():
			if test.call(m):
				return [c, m.id]
	return []

func _test_facing() -> void:
	var s := stand([600, 400, 1000])
	s.step(STILL)
	check(s.fighters[0].foe == 1 and s.fighters[0].face == -1, "自動面向最近的對手")
	s.fighters[2].x = 750 * SUB  # 距離 150，比目前的 200 近 50
	run(s, STILL, 3)
	check(s.fighters[0].foe == 1, "距離差不到 60 像素，維持原本的目標")
	s.fighters[2].x = 740 * SUB
	run(s, STILL, 3)
	check(s.fighters[0].foe == 2 and s.fighters[0].face == 1, "差到 60 像素就轉過去")
	for act in ["punch", "hurt", "block", "guard"]:
		s = stand([600, 400, 1000])
		s._set_act(s.fighters[0], act)
		s.fighters[0].stun = 20
		s.fighters[2].x = 700 * SUB
		run(s, [Sim.DOWN if act == "guard" else 0, 0, 0], 3)
		check(s.fighters[0].foe == 1 and s.fighters[0].face == -1, "%s 途中不轉向" % act)
	s = stand([600, 400, 1000])
	drop(s, [1])
	run(s, STILL, 2)
	check(s.fighters[0].foe == 2 and s.fighters[2].foe == 0, "目標倒下就改面對還活著的人")

func _test_down() -> void:
	var s := stand([500, 600, 1000])
	s.fighters[1].buff = "power"
	drop(s, [1])
	check(s.fighters[1].act == "knockdown" and s.fighters[1].buff == "", "倒下時先躺著，道具跟著消失")
	run(s, STILL, Sim.OUT_TICKS)
	var f: Dictionary = s.fighters[1]
	check(f.act == "out" and f.x in [Sim.MIN_X, Sim.MAX_X], "然後退到畫面邊")
	run(s, [0, Sim.PUNCH | Sim.RIGHT, 0], 30)
	check(f.act == "out" and f.x in [Sim.MIN_X, Sim.MAX_X], "倒下的人按什麼都不會動")
	s.fighters[0].x = f.x + 40 * SUB
	s.fighters[0].face = -1
	var x: int = s.fighters[0].x
	run(s, [Sim.LEFT, 0, 0], 15)
	check(s.fighters[0].x < x and s.fighters[0].x == Sim.MIN_X, "倒下的人不擋路")
	check(not s.hurtbox(1).has_area(), "倒下的人不吃打擊")
	s.time_left = 1
	s.fighters[0].hp = 10
	s.step(STILL)
	check(s.fighters[2].wins == 1, "看到回合結束")

func _test_combo() -> void:
	var s := stand([500, 610, 900])
	s.fighters[1].combo = Sim.MAX_COMBO - 2
	s.fighters[1].led = 0
	s._set_act(s.fighters[1], "hurt")
	s.fighters[1].stun = 60
	var mv := s.move(0, "punch")
	s._apply_hit(0, 1, mv, 1, true, true, "")
	check(s.fighters[1].act == "hurt", "第 7 下還站著")
	s._apply_hit(2, 1, mv, -1, true, true, "")
	check(s.fighters[1].act == "knockdown" and not s.hurtbox(1).has_area(), "兩個人合計 8 下，強制倒地而且打不到")

	s = stand([500, 610, 720])
	s._apply_hit(0, 1, mv, 1, true, true, "")
	var hp: int = s.fighters[1].hp
	s._apply_hit(2, 1, mv, -1, true, true, "")
	check(hp - s.fighters[1].hp == Sim.scaled(mv.damage, 2) * 60 / 100, "同一串連段換人接手，傷害打 6 折")
	hp = s.fighters[1].hp
	s._apply_hit(0, 1, mv, 1, true, true, "")
	check(hp - s.fighters[1].hp == Sim.scaled(mv.damage, 3), "開頭的那個人繼續打，不打折")
	s = stand([500, 610, 720])
	s._apply_hit(2, 1, mv, -1, true, true, "")
	check(lost(s, 1) == mv.damage, "新的一串從誰開始都不打折")

func _test_lock() -> void:
	var s := stand([500, 610, 900])
	s._set_act(s.fighters[1], "knockdown")
	s.fighters[1].stun = 1
	s.step(STILL)
	check(s.fighters[1].act == "idle" and not s.hurtbox(1).has_area(), "倒地起身有一小段時間打不到")
	run(s, STILL, Sim.SAFE_TICKS)
	check(s.hurtbox(1).has_area(), "時間到就恢復")
	s.fighters[1].safe = Sim.SAFE_TICKS
	run(s, [0, Sim.PUNCH, 0], 2)
	check(s.hurtbox(1).has_area(), "自己一出招，保護就結束")
	# 每隔一下就空出幾 tick 再打，連段數一直重算，也不能打個沒完
	s = stand([500, 610, 900])
	var stuck := 0
	var longest := 0
	for t in 600:
		var f: Dictionary = s.fighters[1]
		f.hp = Sim.MAX_HP
		if s.hurtbox(1).has_area() and f.act == "idle":
			s._apply_hit(0 if t % 2 else 2, 1, s.move(0, "punch"), 1, false, true, "")
		s.step(STILL)
		stuck = stuck + 1 if f.lock > 0 else 0
		longest = maxi(longest, stuck)
	check(longest < 180, "斷斷續續一直挨打，也不會超過 3 秒不能動（%d tick）" % longest)

func _test_items() -> void:
	var s := stand([100, 400, 1100], ["xiao", "wa", "dan"], 7)
	s.item.wait = 1
	s.step(STILL)
	check(s.item.phase == 1 and s.item.x == 750 * SUB, "道具落在相鄰兩人最寬空隙的正中間")
	s = stand([100, 180, 300], ["xiao", "wa", "dan"], 7)
	s.item.wait = 1
	s.step(STILL)
	check(s.item.x == Sim.ITEM_MIN_X, "落點夾在 300 以上")
	s = stand([100, 1090, 1200], ["xiao", "wa", "dan"], 7)
	s.fighters[1].hp = 0
	run(s, STILL, 2)
	s.fighters[0].x = 1000 * SUB
	s.item.wait = 1
	s.step(STILL)
	check(s.item.x == Sim.ITEM_MAX_X, "倒下的人不算，落點夾在 980 以下")
	for both in [true, false]:
		s = stand([600, 1000 if not both else 710, 300], ["xiao", "wa", "dan"], 7)
		s.item.merge({"phase": 2, "kind": "power", "x": 650 * SUB, "t": 600}, true)
		run(s, STILL, Sim.ITEM_PICK - 1)
		check(s.fighters[0].pick == (0 if both else Sim.ITEM_PICK - 1), "圈內兩個人，誰都不累積" if both else "圈內一個人照常累積")
		s.step(STILL)
		check((s.fighters[0].buff == "power") != both, "兩個人搶就沒人拿到" if both else "站滿時間就撿到")
	s = stand([100, 400, 1100])
	run(s, STILL, Sim.ITEM_FIRST + 10)
	check(s.item.phase == 0 and s.item.n == 0, "道具關掉就不會出現")

func _test_eliminate() -> void:
	var s := stand([400, 600, 900])
	s.eliminate(1)
	check(s.winner == -2 and s.pause == 0 and s.fighters[1].act == "out", "斷線超時只淘汰那個人，剩下兩人繼續打")
	drop(s, [2])
	check(s.fighters[0].wins == 1, "剩下兩人照樣分勝負")
	next_round(s)
	check(s.fighters[1].hp == 0 and s.fighters[1].act == "out" and s.fighters[0].hp == Sim.MAX_HP, "下一回合他也不會回來")
	check(s.fighters[0].foe == 2 and s.fighters[2].foe == 0, "剩下兩人互相面對")
	s.eliminate(2)
	check(s.winner == 0, "只剩一個人沒離開，整場結束")
	s = stand([400, 600, 900])
	drop(s, [0])
	s.eliminate(1)
	check(s.fighters[2].wins == 1 and s.winner == -2, "場上剩最後一個活著的人，這回合算他贏，整場還沒結束")

func _test_ranking() -> void:
	var s := stand([400, 600, 900])
	s.fighters[1].wins = 2
	s.fighters[0].wins = 1
	check(Sim.ranking(s.fighters, 1) == [2, 1, 3], "名次先比勝場")
	s = stand([400, 600, 900])
	s.fighters[2].wins = 2
	s.fighters[0].merge({"hp": 0, "fell": 500}, true)
	s.fighters[1].merge({"hp": 0, "fell": 900}, true)
	check(Sim.ranking(s.fighters, 2) == [2, 3, 1], "勝場相同，晚倒下的在前面")
	s.fighters[1].fell = 500
	check(Sim.ranking(s.fighters, 2) == [2, 2, 1], "一起倒下就同名次")
	s.fighters[0].gone = true
	check(Sim.ranking(s.fighters, 2) == [3, 2, 1], "中途離開的墊底")

# ---- 換座位 ----

# 把 a 的狀態照 seats（舊座位 -> 新座位）搬到新的一場
func permuted(a: Sim, seats: Array) -> Sim:
	var d := a.save_state()
	var chars := [null, null, null]
	var list := [null, null, null]
	for i in 3:
		chars[seats[i]] = d.chars[i]
		var f: Dictionary = d.f[i]
		for key in SEAT_KEYS:
			f[key] = seats[f[key]] if f[key] >= 0 else -1
		var struck := 0
		for j in 3:
			if f.struck & 1 << j:
				struck |= 1 << seats[j]
		f.struck = struck
		list[seats[i]] = f
	d.chars = chars
	d.f = list
	var b := Sim.new(chars)
	b.load_state(d)
	return b

func _test_seats() -> void:
	var swaps := [[0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]
	var rng := RandomNumberGenerator.new()
	var bad := {}
	var ticks := 0
	var both := 0
	for g in 60:
		rng.seed = g
		var cast := range(3).map(func(_i): return Sim.CHARS[rng.randi() % 8])
		if g % 3 == 0:  # 三個人同一隻、擠在一起，最容易同一 tick 互相打中
			cast = [cast[0], cast[0], cast[0]]
		var a := Sim.new(cast, g + 1 if g % 2 else 0)
		a.fighters.map(func(f): f.meter = 300)
		if g % 3 == 0:
			for i in 3:
				a.fighters[i].x = (560 + 80 * i) * SUB
		var seats: Array = swaps[g % swaps.size()]
		var b := permuted(a, seats)
		var bots := range(3).map(func(i): return Bot.new("hard", g * 3 + i, i))
		var held := [0, 0, 0]
		for t in 2400:
			if a.pause > 0 or a.winner != -2:
				break
			var bits := [0, 0, 0]
			for i in 3:
				if g % 2:
					bits[i] = bots[i].bits(a)
				else:
					if t % 5 == 0:
						held[i] = rng.randi() & Sim.INPUT_MASK
					bits[i] = held[i]
			var other := [0, 0, 0]
			for i in 3:
				other[seats[i]] = bits[i]
			var hp := a.fighters.map(func(f): return f.hp)
			a.step(bits)
			b.step(other)
			ticks += 1
			both += int(range(3).filter(func(i): return a.fighters[i].hp < hp[i]).size() > 1)
			if t % 10 == 9 and permuted(a, seats).checksum() != b.checksum():  # 一旦不同就會一直不同，不必每 tick 比
				var want := permuted(a, seats)
				for i in 3:
					for key in want.fighters[i]:
						if want.fighters[i][key] != b.fighters[i][key]:
							bad.get_or_add(key, [g, t, i, want.fighters[i][key], b.fighters[i][key]])
				if want.item != b.item:
					bad.get_or_add("item", [g, t, want.item, b.item])
				break
	check(bad.is_empty() and both > 50, "換座位重打 60 局 %d tick，結果都一樣（其中 %d tick 同時有兩人受傷）%s" % [ticks, both, bad if bad else ""])

# ---- 存讀檔 ----

func has_float(v) -> bool:
	if v is float or v is Vector2:
		return true
	if v is Dictionary:
		return v.values().any(has_float)
	return v is Array and v.any(has_float)

func _test_state() -> void:
	for item_seed in [0, 5]:
		var s := Sim.new(["dan", "wa", "shu"], item_seed)
		var bots := range(3).map(func(i): return Bot.new("hard", i, i))
		var saved := {}
		var log := []
		var whole := true
		for t in 3000:
			if t == 1000:
				saved = s.save_state()
			var bits := bots.map(func(b): return b.bits(s))
			s.step(bits)
			whole = whole and (t % 10 > 0 or not has_float(s.save_state()))
			if t >= 1000:
				log.append([bits, s.checksum()])
		check(whole, "整場狀態只有整數（道具%s）" % ("開" if item_seed else "關"))
		var again := Sim.new(["xiao", "xiao", "xiao"])
		again.load_state(saved)
		var same := true
		for row in log:
			again.step(row[0])
			same = same and again.checksum() == row[1]
		check(same, "讀回第 1000 tick 重算 2000 tick，checksum 都相同（道具%s）" % ("開" if item_seed else "關"))
	# 像回滾那樣：先用猜錯的輸入往前算 8 格，再讀檔重算。save_state() 以外不能偷留東西
	var bad := 0
	for g in 8:
		var clean := Sim.new(["ba", "wa", "shi"], g)
		var rolled := Sim.new(["ba", "wa", "shi"], g)
		var bots := range(3).map(func(i): return Bot.new("hard", g * 3 + i, i))
		while clean.winner == -2:
			var bits := bots.map(func(b): return b.bits(clean))
			if clean.time_left % 6 == 0 or clean.pause % 6 == 1:
				var before := rolled.save_state()
				for k in 8:
					rolled.step([bits[1], 0, bits[0]])
				rolled.load_state(before)
			clean.step(bits)
			rolled.step(bits)
			if clean.checksum() != rolled.checksum():
				bad += 1
				break
	check(bad == 0, "猜錯再重算，結果和沒猜錯過一樣（%d 場不同）" % bad)
	# 回合結束的停頓中，有人被推到牆邊：推不動的距離當場算完，不能留到下一回合
	var wall := stand([90, 200, 900])
	wall.fighters[0].merge({"push": -300 * SUB, "recoil": true, "by": 1}, true)
	drop(wall, [2])
	wall.fighters[0].hp = 0
	wall.step(STILL)
	wall.fighters[0].merge({"push": -300 * SUB, "recoil": true, "by": 1}, true)
	run(wall, STILL, 5)
	check(wall.pause > 0 and wall._owed.is_empty(), "停頓中的推擠不會留到下一回合")
	var one := Sim.new(["dan", "wa", "shu"])
	for key in Sim.MELEE_KEYS:
		var before := one.checksum()
		var old = one.fighters[1][key]
		one.fighters[1][key] = not old if old is bool else old + 1
		check(one.checksum() != before, "checksum 算得到 %s" % key)
		one.fighters[1][key] = old

func _test_bot() -> void:
	# 兩台電腦夾著一個人：不會一直盯著同一個
	var aimed := 0
	var total := 0
	for g in 12:
		var s := Sim.new(["xiao", "wa", "shu"])
		var bots := range(3).map(func(i): return Bot.new("hard" if i else "easy", g * 3 + i, i))
		while s.winner == -2:
			s.step(bots.map(func(b): return b.bits(s)))
			if range(3).all(s.alive) and s.pause == 0 and s.freeze == 0:
				total += 2
				aimed += int(s.fighters[1].foe == 0) + int(s.fighters[2].foe == 0)
	check(aimed <= total * 0.6, "兩台電腦盯同一個人的時間 %.0f%%，不超過六成" % (100.0 * aimed / total))
