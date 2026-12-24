extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Pad := preload("res://scripts/pad.gd")
var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1

# 兩人相距 dist 像素；傷害等數值一律從招式資料讀，匯入招式表後不用改測試
func close(dist := 130, chars := ["long", "wa"]) -> Sim:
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

# 打出一招（side 0），回傳對手損血
func attack(input: int, guard: int, dist := 130) -> Sim:
	var s := close(dist)
	run(s, 0, guard, 1)
	run(s, input, guard, 30)
	return s

# 依序輸入方向（相對 side 的面向）最後按鍵，回傳出的招
func motion(s: Sim, side: int, dirs: Array, button: int) -> String:
	var forward: int = Sim.RIGHT if s.fighters[side].face > 0 else Sim.LEFT
	var back: int = (Sim.LEFT | Sim.RIGHT) ^ forward
	var table := {1: Sim.DOWN | back, 2: Sim.DOWN, 3: Sim.DOWN | forward, 4: back, 5: 0, 6: forward}
	var inputs := [0, 0]
	for k in dirs.size():
		inputs[side] = table[dirs[k]] | (button if k == dirs.size() - 1 else 0)
		s.step(inputs)
	return s.fighters[side].act

func has_float(v) -> bool:
	if v is float or v is Vector2:
		return true
	if v is Dictionary:
		return v.values().any(has_float)
	if v is Array:
		return v.any(has_float)
	return false

func _init() -> void:
	_test_data()
	_test_hits()
	_test_guard()
	_test_movement()
	_test_commands()
	_test_combos()
	_test_routes()
	_test_button_routes()
	_test_round()
	_test_match()
	_test_rage()
	_test_state()
	_test_pad()
	print("failures=%d" % failures)
	quit(1 if failures else 0)

func _test_data() -> void:
	for c in Sim.CHARS:
		var moves: Dictionary = Sim.character(c).moves
		var ok := moves.size() > 0
		for mv in moves.values():
			ok = ok and mv.startup > 0 and mv.active > 0 and mv.cancel_into.all(func(id): return moves.has(id))
		check(ok, "%s 招式資料完整，cancel_into 都找得到" % c)
		for id in ["lp", "hp", "lk", "hk", "c_lp", "c_hp", "c_lk", "c_hk", "j_lp", "j_hp", "j_lk", "j_hk", "sp1", "sp2", "sp3"]:
			if not moves.has(id):
				check(false, "%s 缺少 %s" % [c, id])

func _test_hits() -> void:
	var s := attack(Sim.LP, 0)
	check(lost(s, 1) == s.move(0, "lp").damage, "拳打中一次只扣一次血（按住不連打）")
	check(lost(attack(Sim.LP, 0, 600), 1) == 0, "距離太遠打不到")
	s = close()
	var mv := s.move(0, "lp")
	run(s, Sim.LP, 0, mv.startup)
	check(lost(s, 1) == 0 and not s.hitbox(0).has_area(), "startup 期間沒有打擊框")
	s.step([0, 0])
	check(s.fighters[1].act == "hurt" and lost(s, 1) == mv.damage, "active 第一格命中")
	run(s, 0, Sim.RIGHT, mv.hitstun - 1)
	check(s.fighters[1].act == "hurt", "硬直中不能移動")
	s.step([0, 0])
	check(s.fighters[1].act == "idle", "硬直結束回到待機")
	check(s.fighters[1].x == (630 + mv.push) * Sim.SUB, "擊退距離等於招式的 push")
	s = close()
	s.fighters[0].x = (Sim.MAX_X - 130 * Sim.SUB)
	s.fighters[1].x = Sim.MAX_X
	run(s, Sim.LP, 0, 40)
	check(s.fighters[0].x == Sim.MAX_X - (130 + mv.push) * Sim.SUB, "對手在牆邊時改由攻擊方後退")
	s = close()
	run(s, Sim.LP, Sim.LP, 30)
	check(lost(s, 0) == s.move(1, "lp").damage or lost(s, 1) == s.move(0, "lp").damage, "對打有人受傷")
	s = close(130, ["wa", "wa"])
	run(s, Sim.LP, Sim.LP, 30)
	check(lost(s, 0) == lost(s, 1) and lost(s, 0) > 0, "同角色同時出拳雙方都受傷")
	check(lost(attack(Sim.LP, Sim.DOWN), 1) > 0, "站拳打得到蹲著的人（身高內）")
	s = attack(Sim.DOWN | Sim.HK, 0)
	check(s.fighters[1].act == "knockdown", "掃腿讓對手倒地")
	var hp: int = s.fighters[1].hp
	s.fighters[0].act = "idle"
	run(s, 0, 0, 1)
	run(s, Sim.LK, 0, 20)
	check(s.fighters[1].hp == hp, "倒地中無敵")
	run(s, 0, 0, Sim.KNOCKDOWN_TICKS)
	check(s.fighters[1].act == "idle", "倒地後起身")

func _test_guard() -> void:
	var back := Sim.RIGHT  # side 1 面向左，後方是右
	var s := attack(Sim.LP, back)
	check(lost(s, 1) == s.move(0, "lp").chip, "後退防禦中段只受削血")
	s = attack(Sim.LP, back | Sim.DOWN)
	check(lost(s, 1) == s.move(0, "lp").chip, "蹲防擋得住中段")
	s = attack(Sim.DOWN | Sim.LK, back)
	check(lost(s, 1) == s.move(0, "c_lk").damage, "站防擋不住下段")
	s = attack(Sim.DOWN | Sim.LK, back | Sim.DOWN)
	check(lost(s, 1) == s.move(0, "c_lk").chip, "蹲防擋得住下段")
	for guard in [back, back | Sim.DOWN]:
		s = close()
		s.fighters[0].x = Sim.MAX_X - 130 * Sim.SUB  # 防禦方靠牆，按住後退不會走遠
		s.fighters[1].x = Sim.MAX_X
		run(s, Sim.UP, guard, 20)
		run(s, Sim.HK, guard, 30)
		var mv := s.move(0, "j_hk")
		var want: int = mv.chip if guard == back else mv.damage
		check(lost(s, 1) == want, "跳攻擊是上段：%s" % ("站防擋得住" if guard == back else "蹲防擋不住"))
	s = close()
	run(s, Sim.LP, back, s.move(0, "lp").startup + 1)
	check(s.fighters[1].act == "block", "進入防禦硬直")
	run(s, 0, 0, s.move(0, "lp").blockstun)
	check(s.fighters[1].act == "idle", "防禦硬直結束")
	s = attack(Sim.LP, Sim.LEFT)
	check(lost(s, 1) == s.move(0, "lp").damage, "往前走不算防禦")

func _test_movement() -> void:
	var s := close(600)
	run(s, Sim.LEFT, Sim.RIGHT, 600)
	check(s.fighters[0].x == Sim.MIN_X and s.fighters[1].x == Sim.MAX_X, "不會走出場外")
	s = close(600)
	run(s, Sim.UP | Sim.RIGHT, 0, 1)
	run(s, 0, 0, 10)
	check(s.fighters[0].y < 0 and s.fighters[0].act == "jump", "跳起")
	run(s, 0, 0, 60)
	check(s.fighters[0].y == 0 and s.fighters[0].x > 500 * Sim.SUB, "斜跳往前落地")
	s = close(600)
	run(s, Sim.DOWN | Sim.RIGHT, 0, 10)
	check(s.fighters[0].act == "crouch" and s.fighters[0].x == 500 * Sim.SUB, "蹲下不移動")
	check(s.hurtbox(0).size.y < s.hurtbox(1).size.y, "蹲下受擊框變矮")
	s = close(130)
	run(s, Sim.UP | Sim.RIGHT, 0, 60)
	check(s.fighters[0].x > s.fighters[1].x and s.fighters[0].face == -1 and s.fighters[1].face == 1, "跳過對手後雙方換面向")
	s = close(130)
	s.fighters[0].x = Sim.MIN_X
	s.fighters[1].x = Sim.MIN_X
	s.step([0, 0])
	check(absi(s.fighters[0].x - s.fighters[1].x) == Sim.BODY_W, "牆角重疊時推開")
	s = close(600)
	run(s, Sim.UP, 0, 5)
	run(s, Sim.LP, 0, 1)
	var first: String = s.fighters[0].act
	run(s, 0, 0, 24)
	run(s, Sim.HP, 0, 1)
	check(first == "j_lp" and s.fighters[0].act == "jump", "一次跳躍只能出一招")

func _test_commands() -> void:
	for side in 2:
		check(motion(close(400), side, [2, 3, 6], Sim.LP) == "sp1", "side %d：236+LP" % side)
		check(motion(close(400), side, [6, 2, 3], Sim.HP) == "sp2", "side %d：623+HP" % side)
		check(motion(close(400), side, [2, 1, 4], Sim.LK) == "sp3", "side %d：214+LK" % side)
	check(motion(close(400), 0, [6, 3, 2], Sim.LP) == "c_lp", "順序錯誤只出一般招")
	var slow := [2]
	slow.resize(Sim.HISTORY + 1)
	slow.fill(5)
	slow[0] = 2
	check(motion(close(400), 0, slow + [3, 6], Sim.LP) == "lp", "指令太慢不成立")
	for c in Sim.CHARS:
		var ok := true
		for mv in Sim.character(c).moves.values():
			var s := close(400, [c, c])
			s.fighters[0].meter = Sim.MAX_METER
			if mv.stance == "air":
				run(s, Sim.UP, 0, 3)
			if mv.motion != "":
				var dirs := []
				for ch in mv.motion:
					dirs.append(int(ch))
				motion(s, 0, dirs, mv.button)
			else:
				s.step([(Sim.HP | Sim.HK if mv.cost > 0 else mv.button) | (Sim.DOWN if mv.stance == "crouch" else 0), 0])
			ok = ok and s.fighters[0].act == mv.id
		check(ok, "%s 每一招都按得出來" % c)

func _test_combos() -> void:
	var s := close()
	var lp := s.move(0, "lp")
	var hp := s.move(0, "hp")
	var sp := s.move(0, "sp1")
	run(s, Sim.LP, 0, lp.startup + 1)
	run(s, Sim.HP, 0, 1)
	check(s.fighters[0].act == "hp", "打中後可取消成重拳")
	run(s, 0, 0, hp.startup)
	check(s.fighters[1].combo == 2, "輕拳接重拳是連段")
	motion(s, 0, [2, 3, 6], Sim.LP)
	check(s.fighters[0].act == "sp1", "重拳取消成指令技")
	run(s, 0, 0, sp.startup)
	check(s.fighters[1].combo == 3 and lost(s, 1) == lp.damage + Sim.scaled(hp.damage, 2) + Sim.scaled(sp.damage, 3), "三段連招全部命中，傷害遞減")
	run(s, 0, 0, 80)
	check(s.fighters[1].combo == 0, "硬直結束連段歸零")
	s = close(600)
	run(s, Sim.LP, 0, lp.startup + 1)
	run(s, Sim.HP, 0, 1)
	check(s.fighters[0].act == "lp", "揮空不能取消")
	s = close()
	run(s, Sim.LP, Sim.RIGHT, lp.startup + 1)
	run(s, Sim.HP, Sim.RIGHT, 1)
	check(s.fighters[0].act == "hp", "被擋也能取消")
	s = close()
	run(s, Sim.LP, 0, lp.startup + 1)
	run(s, Sim.HK, 0, 1)
	check(s.fighters[0].act == "lp", "不在 cancel_into 的招不能接")
	s = close(600)
	run(s, Sim.LP, 0, 1)
	run(s, 0, 0, lp.total - 4)
	run(s, Sim.LK, 0, 5)
	check(s.fighters[0].act == "lk", "收招前幾格的按鍵會保留")

func _perform(s: Sim, mv: Dictionary) -> void:
	if mv.cost > 0:
		s.fighters[0].meter = Sim.MAX_METER
		s.step([Sim.HP | Sim.HK, 0])
		return
	if mv.motion == "":
		s.step([mv.button | (Sim.DOWN if mv.stance == "crouch" else 0), 0])
		return
	var dirs := []
	for ch in mv.motion:
		dirs.append(int(ch))
	motion(s, 0, dirs, mv.button)

func _test_routes() -> void:
	for c in Sim.COMBOS:
		for route: String in Sim.COMBOS[c]:
			var s := close(130, [c, "long"])
			var total := 0
			var ok := true
			var prev := {}
			if route.begins_with("j_"):
				run(s, Sim.UP, 0, 16)
			for id in route.split(" "):
				var mv := s.move(0, id)
				total += Sim.scaled(mv.damage, route.split(" ").find(id) + 1)
				if not prev.is_empty():
					# 一般招等打中再按；指令技照實際打法，在前一招打中前就開始搖
					while s.fighters[0].act == prev.id and not s.fighters[0].hit and s.fighters[0].t < prev.total - 1 \
							and (mv.motion == "" or s.fighters[0].t < prev.startup - 3):
						s.step([0, 0])
				_perform(s, mv)
				for tick in Sim.BUFFER:
					if s.fighters[0].act == id:
						break
					s.step([0, 0])
				ok = ok and s.fighters[0].act == id
				prev = mv
			run(s, 0, 0, prev.startup + prev.active)
			check(ok and lost(s, 1) == total and s.fighters[1].combo == route.split(" ").size(),
				"%s 連招 %s（傷害 %d）" % [c, route, total])
	var s := close(240, ["wa", "long"])
	_perform(s, s.move(0, "sp1"))
	run(s, 0, 0, 50)
	check(lost(s, 1) == s.move(0, "sp1").damage and s.fighters[1].x - s.fighters[0].x < 240 * Sim.SUB, "鋼索舌把對手拉近")

func _test_round() -> void:
	var s := close()
	s.fighters[1].hp = 1
	run(s, Sim.LP, 0, 20)
	check(s.winner == 0 and s.fighters[0].act == "win", "血量歸零判定勝負")
	s = close(600)
	run(s, 0, 0, Sim.ROUND_TICKS)
	check(s.winner == -1, "時間到同血量為平手")

# 可重現的假輸入（只用在測試）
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
	return bits

func play(s: Sim, from: int, to: int) -> Array:
	var sums := []
	for t in range(from, to):
		s.step([noise(t, 0), noise(t, 1)])
		sums.append(s.checksum())
	return sums

func _test_match() -> void:
	var s := close()
	s.rounds_to_win = 2
	s.fighters[1].hp = 1
	run(s, Sim.LP, 0, 20)
	check(s.winner == -2 and s.fighters[0].wins == 1 and s.pause > 0, "第一回合 KO 後比賽還沒結束")
	run(s, 0, 0, Sim.ROUND_PAUSE)
	check(s.round_no == 2 and s.freeze > 0 and s.fighters[1].hp == Sim.MAX_HP, "換回合：血量回滿、倒數")
	var x: int = s.fighters[0].x
	run(s, Sim.RIGHT, 0, 30)
	check(s.fighters[0].x == x, "倒數中不能動")
	run(s, 0, 0, Sim.INTRO_TICKS)
	s.fighters[0].x = 500 * Sim.SUB
	s.fighters[1].x = 630 * Sim.SUB
	s.fighters[1].hp = 1
	run(s, Sim.LP, 0, 20)
	check(s.winner == 0, "先拿兩回合獲勝")
	for c in Sim.CHARS:
		check(Sim.COMBOS[c].size() >= 5, "%s 至少五套連招" % c)
	s = close()
	run(s, Sim.HP | Sim.HK, 0, 2)
	check(s.fighters[0].act != "ult", "氣不滿放不出大招")
	for pair in [[Sim.LP | Sim.LK, "sp1"], [Sim.LP | Sim.HP, "sp2"], [Sim.LK | Sim.HK, "sp3"]]:
		s = close(600)
		s.step([pair[0], 0])
		check(s.fighters[0].act == pair[1], "兩鍵出招 %s" % pair[1])
	s = close(600)
	s.fighters[0].meter = Sim.MAX_METER
	s.step([Sim.HP | Sim.HK, 0])
	check(s.fighters[0].act == "ult" and s.fighters[0].meter == Sim.MAX_METER - Sim.METER_STOCK, "大招消耗一格怒氣")

func _test_rage() -> void:
	check(Sim.MAX_METER == 3 * Sim.METER_STOCK, "怒氣最多 3 格")
	for c in Sim.CHARS:
		check(Sim.character(c).moves.ult.cost == Sim.METER_STOCK, "%s 必殺耗一格" % c)
	var s := close(600)
	s.fighters[0].meter = Sim.METER_STOCK - 1
	s.step([Sim.HP | Sim.HK, 0])
	check(s.fighters[0].act != "ult" and s.fighters[0].meter == Sim.METER_STOCK - 1, "不滿一格放不出必殺")
	s = close(600)
	s.fighters[0].meter = Sim.MAX_METER
	for n in 3:
		s.step([Sim.HP | Sim.HK, 0])
		check(s.fighters[0].act == "ult" and Sim.stocks(s.fighters[0].meter) == 2 - n, "連放第 %d 次必殺，剩 %d 格" % [n + 1, 2 - n])
		run(s, 0, 0, s.move(0, "ult").total + 1)
	s.step([Sim.HP | Sim.HK, 0])
	check(s.fighters[0].act != "ult", "三格用完就放不出")
	for guard in [0, Sim.RIGHT]:
		s = close()
		s.fighters[0].meter = Sim.MAX_METER
		run(s, Sim.HP | Sim.HK, guard, 1)
		run(s, 0, guard, 60)
		check(s.fighters[1].hp < Sim.MAX_HP and s.fighters[0].meter == Sim.MAX_METER - Sim.METER_STOCK,
			"必殺%s都剛好耗一格" % ("打中" if guard == 0 else "被擋"))
	s = close()
	s.fighters[0].meter = Sim.MAX_METER - 1
	run(s, Sim.LP, 0, 20)
	check(s.fighters[0].meter == Sim.MAX_METER, "怒氣不超過上限")
	s = close()
	s.rounds_to_win = 2
	s.fighters[0].meter = 250
	s.fighters[1].meter = 130
	s.fighters[1].hp = 1
	run(s, Sim.LP, 0, 20)
	var kept := [s.fighters[0].meter, s.fighters[1].meter]
	run(s, 0, 0, Sim.ROUND_PAUSE)
	check(s.round_no == 2 and kept[0] > 250 and s.fighters[0].meter == kept[0] and s.fighters[1].meter == kept[1], "怒氣跨回合保留")
	var copy := Sim.new()
	copy.load_state(s.save_state())
	check(copy.fighters[0].meter == kept[0] and copy.checksum() == s.checksum(), "怒氣格數隨存讀狀態保留")

# 手機上技能鍵是兩鍵同按，不搖指令：每套連招用按鍵也要接得上
func _test_button_routes() -> void:
	var chords := {}
	for chord in Sim.CHORDS:
		chords[chord[1]] = chord[0]
	for c in Sim.COMBOS:
		var bad := []
		for route: String in Sim.COMBOS[c]:
			var s := close(130, [c, "long"])
			s.fighters[0].meter = Sim.METER_STOCK
			var prev := ""
			var ok := true
			for id in route.split(" "):
				while prev != "" and s.fighters[0].act == prev and not s.fighters[0].hit and s.fighters[0].t < s.move(0, prev).total - 1:
					s.step([0, 0])
				var mv := s.move(0, id)
				s.step([chords.get(id, mv.button | (Sim.DOWN if mv.stance == "crouch" else 0)), 0])
				for tick in Sim.BUFFER:
					if s.fighters[0].act == id:
						break
					s.step([0, 0])
				ok = ok and s.fighters[0].act == id
				prev = id
			run(s, 0, 0, s.move(0, prev).startup + s.move(0, prev).active)
			if not ok or s.fighters[1].combo != route.split(" ").size():
				bad.append(route)
		check(bad.is_empty(), "%s 連招用手機按鍵接得上 %s" % [c, bad])

func _test_state() -> void:
	var a := close(130, ["dan", "shu"])
	play(a, 0, 200)
	var saved := a.save_state()
	var sum := a.checksum()
	var want := play(a, 200, 900)
	print("random match hp=%d/%d" % [a.fighters[0].hp, a.fighters[1].hp])
	check(a.fighters[0].hp < Sim.MAX_HP and a.fighters[1].hp < Sim.MAX_HP, "隨機對戰有打到人")
	check(not has_float(a.save_state()), "狀態裡沒有浮點數")

	var b := Sim.new()
	b.load_state(bytes_to_var(var_to_bytes(saved)))  # 模擬經過網路傳送
	check(b.checksum() == sum and b.chars == ["dan", "shu"], "讀檔後 checksum 相同")
	check(play(b, 200, 900) == want, "讀檔後重跑每一 tick 結果一致")

	# 回滾：從同一份存檔重讀多次（存檔本身不能被改到）
	var ok := true
	for k in 3:
		a.load_state(saved)
		for t in 8:
			a.step([noise(t + 999 + k, 0), noise(t + 999 + k, 1)])
		a.load_state(saved)
		ok = ok and play(a, 200, 900) == want
	check(ok, "回滾重算結果一致")

	var reordered := {}
	var keys: Array = saved.f[0].keys()
	keys.reverse()
	for key in keys:
		reordered[key] = saved.f[0][key]
	var shuffled := saved.duplicate(true)
	shuffled.f[0] = reordered
	b.load_state(shuffled)
	check(b.checksum() == sum, "checksum 不受欄位順序影響")
	b.fighters[0].x += 1
	check(b.checksum() != sum, "狀態不同 checksum 不同")

	var s := close()
	run(s, Sim.LK, 0, 3)
	var snap := s.snapshot()
	check(snap.f[0].move == "lk" and snap.f[0].move_t == 2 and snap.f[0].x == 500, "snapshot 提供像素座標與招式 id")
	check(s.fighters[0].act == "lk", "snapshot 不改動狀態")

func _test_pad() -> void:
	check(Pad.stick_bits(Vector2(80, 80)) == Sim.RIGHT | Sim.DOWN and Pad.stick_bits(Vector2(-90, 0)) == Sim.LEFT
		and Pad.stick_bits(Vector2(0, -90)) == Sim.UP and Pad.stick_bits(Vector2(5, 5)) == 0, "搖桿八方向與死區")
