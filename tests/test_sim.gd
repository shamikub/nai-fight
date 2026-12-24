extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Pad := preload("res://scripts/pad.gd")
var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1

# 兩人相距 dist 像素；傷害等數值一律從招式資料讀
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

func _init() -> void:
	_test_data()
	_test_hits()
	_test_guard()
	_test_shot()
	_test_movement()
	_test_buttons()
	_test_cancel()
	_test_routes()
	_test_corner()
	_test_round()
	_test_match()
	_test_rage()
	_test_state()
	_test_duo()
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
		for id in ["punch", "kick", "shot", "sk1", "sk2", "ult", "j_punch", "j_kick"]:
			if not moves.has(id):
				check(false, "%s 缺少 %s" % [c, id])
		check(moves.shot.speed > 0 and moves.shot.cooldown > 0, "%s 遠程是有冷卻的飛行道具" % c)

func _test_hits() -> void:
	var s := close()
	var mv := s.move(0, "punch")
	run(s, Sim.PUNCH, 0, 30)
	check(lost(s, 1) == mv.damage, "拳打中一次只扣一次血（按住不連打）")
	s = close(600)
	run(s, Sim.PUNCH, 0, 30)
	check(lost(s, 1) == 0, "距離太遠打不到")
	s = close()
	run(s, Sim.PUNCH, 0, mv.startup)
	check(lost(s, 1) == 0 and not s.hitbox(0).has_area(), "startup 期間沒有打擊框")
	s.step([0, 0])
	check(s.fighters[1].act == "hurt" and lost(s, 1) == mv.damage, "active 第一格命中")
	run(s, 0, Sim.RIGHT, mv.hitstun - 1)
	check(s.fighters[1].act == "hurt", "硬直中不能移動")
	s.step([0, 0])
	check(s.fighters[1].act == "idle", "硬直結束回到待機")
	check(s.fighters[1].x == (630 + mv.push) * Sim.SUB, "擊退距離等於招式的 push")
	s = close()
	s.fighters[0].x = Sim.MAX_X - 130 * Sim.SUB
	s.fighters[1].x = Sim.MAX_X
	run(s, Sim.PUNCH, 0, 40)
	check(s.fighters[0].x == Sim.MAX_X - (130 + mv.push) * Sim.SUB, "對手在牆邊時改由攻擊方後退")
	s = close(130, ["wa", "wa"])
	run(s, Sim.PUNCH, Sim.PUNCH, 30)
	check(lost(s, 0) == lost(s, 1) and lost(s, 0) > 0, "同角色同時出拳雙方都受傷")
	s = close()
	run(s, Sim.KICK, 0, 16)
	run(s, 0, 0, 1)
	run(s, Sim.KICK, 0, 16)
	check(s.fighters[1].act == "knockdown", "腳接第二下把人踢倒")
	var hp: int = s.fighters[1].hp
	run(s, 0, 0, 20)
	s.fighters[0].x = s.fighters[1].x - 130 * Sim.SUB
	run(s, Sim.PUNCH, 0, 8)
	check(s.fighters[1].hp == hp, "倒地中無敵")
	run(s, 0, 0, Sim.KNOCKDOWN_TICKS)
	check(s.fighters[1].act == "idle", "倒地後起身")

func _test_guard() -> void:
	for c in Sim.CHARS:
		for id in ["punch", "kick", "shot", "sk1", "sk2", "ult"]:
			var s := close(130, [c, "xiao"])
			s.fighters[0].meter = Sim.METER_STOCK
			var mv := s.move(0, id)
			run(s, 0, Sim.DOWN, 1)
			run(s, mv.button, Sim.DOWN, 1)
			run(s, 0, Sim.DOWN, 60)
			check(lost(s, 1) == mv.chip and s.fighters[1].act == "guard", "%s 的 %s 擋得住，只削血" % [c, id])
	for dir in [Sim.RIGHT, Sim.LEFT]:
		var s := close()
		run(s, Sim.PUNCH, dir, 12)
		check(lost(s, 1) == s.move(0, "punch").damage, "按方向不算防禦（%s）" % ("後退" if dir == Sim.RIGHT else "前進"))
	var s := close()
	run(s, 0, Sim.DOWN | Sim.RIGHT, 30)
	check(s.fighters[1].act == "guard" and s.fighters[1].x == 630 * Sim.SUB, "按住下是格擋，不移動")
	check(s.hurtbox(1).size.y == Sim.BODY.wa[1] * Sim.SUB, "格擋時受擊框不變矮")
	s = close()
	run(s, Sim.UP, Sim.DOWN, 20)
	run(s, Sim.KICK, Sim.DOWN, 30)
	check(lost(s, 1) == s.move(0, "j_kick").chip, "跳攻擊也擋得住")
	s = close()
	var mv := s.move(0, "punch")
	run(s, Sim.PUNCH, Sim.DOWN, mv.startup + 1)
	check(s.fighters[1].act == "block" and s.fighters[1].guard == Sim.GUARD_MAX - mv.guard, "擋下扣格擋耐久")
	run(s, 0, 0, mv.blockstun)
	check(s.fighters[1].act == "idle", "防禦硬直結束")
	var spent: int = s.fighters[1].guard
	run(s, 0, Sim.DOWN, 30)
	check(s.fighters[1].guard == spent, "舉著格擋時耐久不回復")
	run(s, 0, 0, 10)
	check(s.fighters[1].guard == spent + 10 * Sim.GUARD_REGEN, "放開後耐久回復")
	s = close()
	s.fighters[1].guard = 1
	run(s, Sim.PUNCH, Sim.DOWN, mv.startup + 1)
	check(s.fighters[1].act == "broken" and s.fighters[1].guard == 0, "耐久打光就破防")
	run(s, 0, Sim.DOWN, Sim.BREAK_TICKS - 1)
	check(s.fighters[1].act == "broken", "破防中按住下也擋不了")
	run(s, 0, 0, 1)
	check(s.fighters[1].act == "idle" and s.fighters[1].guard == Sim.GUARD_MAX, "破防結束耐久回滿")
	# 一直龜著被打，一定會破防
	for c in Sim.CHARS:
		s = close(130, [c, "xiao"])
		s.fighters[0].x = Sim.MAX_X - 130 * Sim.SUB
		s.fighters[1].x = Sim.MAX_X
		var broke := false
		for t in 1800:
			var near: bool = s.fighters[1].x - s.fighters[0].x <= 130 * Sim.SUB
			s.step([(Sim.PUNCH if t % 2 else 0) if near else Sim.RIGHT, Sim.DOWN])
			broke = broke or s.fighters[1].act == "broken"
		check(broke, "%s 連打能把龜著的人打到破防" % c)

func _test_shot() -> void:
	for c in Sim.CHARS:
		var s := close(600, [c, "xiao"])
		var mv := s.move(0, "shot")
		run(s, Sim.SHOT, 0, mv.startup)
		check(s.fighters[0].shot_t == 0, "%s 出手前還沒有飛行道具" % c)
		s.step([0, 0])
		check(s.shotbox(0).has_area() and lost(s, 1) == 0, "%s 飛行道具出現" % c)
		run(s, 0, 0, 80)
		check(lost(s, 1) == mv.damage and not s.shotbox(0).has_area(), "%s 飛行道具打中後消失" % c)
	var s := close(600)
	var mv := s.move(0, "shot")
	run(s, Sim.SHOT, 0, 1)
	run(s, 0, 0, mv.cooldown - 2)
	s.step([Sim.SHOT, 0])
	check(s.fighters[0].act != "shot", "冷卻中丟不出來")
	run(s, 0, 0, 10)
	s.step([Sim.SHOT, 0])
	check(s.fighters[0].act == "shot", "冷卻好了可以再丟")
	s = close(900, ["xiao", "xiao"])
	run(s, Sim.SHOT, Sim.SHOT, 120)
	check(lost(s, 0) == 0 and lost(s, 1) == 0 and s.fighters[0].shot_t == 0 and s.fighters[1].shot_t == 0, "兩顆飛行道具相撞抵銷")
	s = close(600)
	s.fighters[1].x = Sim.MAX_X
	run(s, Sim.SHOT, 0, 90)
	check(lost(s, 1) > 0 and s.fighters[0].x == 500 * Sim.SUB, "牆邊中彈不會把丟的人往後推")
	s = close(600)
	run(s, Sim.SHOT, 0, 20)
	var copy := Sim.new()
	copy.load_state(bytes_to_var(var_to_bytes(s.save_state())))
	run(s, 0, 0, 60)
	run(copy, 0, 0, 60)
	check(copy.checksum() == s.checksum() and lost(copy, 1) > 0, "飛到一半存讀狀態結果一致")
	s = close(600)
	run(s, Sim.SHOT, 0, 20)
	for key in ["shot_x", "shot_t", "cd", "guard"]:
		var sum := s.checksum()
		s.fighters[0][key] += 1
		check(s.checksum() != sum, "checksum 涵蓋 %s" % key)
	s = close(600)
	s.fighters[1].hp = 1
	s.rounds_to_win = 2
	run(s, Sim.SHOT, 0, 90)
	check(s.pause > 0 and s.fighters[0].shot_t == 0, "KO 後飛行道具清掉")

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
	run(s, Sim.PUNCH, 0, 1)
	var first: String = s.fighters[0].act
	run(s, 0, 0, 24)
	run(s, Sim.KICK, 0, 1)
	check(first == "j_punch" and s.fighters[0].act == "jump", "一次跳躍只能出一招")
	s = close(600)
	run(s, Sim.UP, 0, 5)
	run(s, Sim.SHOT, 0, 1)
	check(s.fighters[0].act == "jump", "空中不能丟飛行道具")

func _test_buttons() -> void:
	for c in Sim.CHARS:
		var bad := []
		for mv in Sim.character(c).moves.values():
			if mv.chain:
				continue
			for side in 2:
				var s := close(400, [c, c])
				s.fighters[side].meter = Sim.MAX_METER
				var inputs := [0, 0]
				if mv.stance == "air":
					inputs[side] = Sim.UP
					for t in 3:
						s.step(inputs)
				inputs[side] = mv.button
				s.step(inputs)
				if s.fighters[side].act != mv.id:
					bad.append(mv.id)
		check(bad.is_empty(), "%s 每個按鍵都出得了招 %s" % [c, bad])
	var s := close(400)
	run(s, Sim.PUNCH, 0, 1)
	run(s, 0, 0, 40)
	s.step([Sim.DOWN | Sim.PUNCH, 0])
	check(s.fighters[0].act == "punch", "按著下出拳還是站拳（沒有蹲攻擊）")
	s = close(400)
	s.fighters[0].meter = Sim.MAX_METER
	s.step([Sim.PUNCH, 0])
	s.step([Sim.SK1, 0])
	run(s, 0, 0, 4)
	check(s.fighters[0].act == "punch", "拳接著按技1不會誤變成必殺")

# 照實際打法按一套連招；回傳是否每一招都接上而且整套都算在同一個連段
func perform(s: Sim, route: PackedStringArray) -> bool:
	var prev := ""
	if route[0].begins_with("j_"):
		run(s, Sim.UP, 0, 1)
		run(s, 0, 0, 25)
	for id in route:
		var mv := s.move(0, id)
		if prev != "":
			# 取消：等前一招打中；跳攻擊沒有取消，等落地
			var last := s.move(0, prev)
			for t in 90:
				if last.stance == "air":
					if s.fighters[0].y == 0 and s.fighters[0].act != last.id:
						break
				elif s.fighters[0].hit or s.fighters[0].act != prev:
					break
				s.step([0, 0])
		s.step([mv.button, 0])
		for t in Sim.BUFFER:
			if s.fighters[0].act == id:
				break
			s.step([0, 0])
		if s.fighters[0].act != id:
			return false
		prev = id
	for t in 90:
		if s.fighters[1].combo >= route.size():
			break
		s.step([0, 0])
	return s.fighters[1].combo == route.size()

func _test_routes() -> void:
	for c in Sim.CHARS:
		check(Sim.COMBOS[c].size() >= 5, "%s 至少五套連招" % c)
		for route: String in Sim.COMBOS[c]:
			var ids := route.split(" ")
			# 不同對手、場中和牆角都要接得上
			var bad := []
			var total := 0
			for foe in Sim.CHARS:
				for corner in [false, true]:
					var dist := 150 if ids[0].begins_with("j_") else 130
					var s := close(dist, [c, foe])
					if corner:
						s.fighters[0].x = Sim.MAX_X - dist * Sim.SUB
						s.fighters[1].x = Sim.MAX_X
					s.fighters[0].meter = Sim.METER_STOCK
					var want := 0
					for k in ids.size():
						want += Sim.scaled(s.move(0, ids[k]).damage, k + 1)
					if not perform(s, ids) or lost(s, 1) != want:
						bad.append("%s%s(%d/%d,%d hit)" % [foe, "@牆角" if corner else "", lost(s, 1), want, s.fighters[1].combo])
					total = want
			check(bad.is_empty(), "%s 連招 %s（傷害 %d）%s" % [c, route, total, bad])
	var s := close(260, ["wa", "xiao"])
	s.step([Sim.SK1, 0])
	run(s, 0, 0, 40)
	check(lost(s, 1) == s.move(0, "sk1").damage and s.fighters[1].x - s.fighters[0].x < 200 * Sim.SUB, "鋼索舌把對手拉近")

# 把對手壓在牆角亂按：固定節奏的各種按鍵組合 + 隨機輸入，連段都有上限，對手一定拿回控制
func _test_corner() -> void:
	var buttons := [Sim.PUNCH, Sim.KICK, Sim.SHOT, Sim.SK1, Sim.SK2, Sim.UP, Sim.UP | Sim.PUNCH, Sim.RIGHT]
	for c in Sim.CHARS:
		var worst := 0
		var damage := 0
		var longest := 0
		var rng := RandomNumberGenerator.new()
		rng.seed = 20
		for trial in 400:
			var s := close(130, [c, "dan"])
			s.fighters[0].x = Sim.MAX_X - 130 * Sim.SUB
			s.fighters[1].x = Sim.MAX_X
			var a: int = buttons[trial % 8]
			var b: int = buttons[(trial / 8) % 8]
			var gap := 2 + (trial / 64) * 3
			var held := 0
			var stuck := 0
			var before := 0
			for t in 600:
				if trial < 256:
					held = (a if (t / gap) % 2 == 0 else b) if t % gap == 0 else 0
				elif t % 4 == 0:
					held = buttons[rng.randi_range(0, 7)]
				var o: Dictionary = s.fighters[1]
				var reeling: bool = o.act in ["hurt", "knockdown"]
				if not reeling:
					o.hp = Sim.MAX_HP
					o.guard = Sim.GUARD_MAX
				s.step([held, Sim.DOWN if reeling else 0])
				o = s.fighters[1]
				worst = maxi(worst, o.combo)
				damage = maxi(damage, Sim.MAX_HP - o.hp)
				stuck = stuck + 1 if o.act in ["hurt", "knockdown"] else 0
				longest = maxi(longest, stuck)
		print("  %s 牆角：最長 %d 下、單套最多 %d 傷害、最久 %d tick 不能動" % [c, worst, damage, longest])
		check(worst <= Sim.MAX_COMBO and longest < 300 and damage < Sim.MAX_HP / 2, "%s 牆角沒有無限連" % c)

func _test_cancel() -> void:
	var s := close()
	var p := s.move(0, "punch")
	run(s, Sim.PUNCH, 0, p.startup + 1)
	run(s, 0, 0, 1)
	run(s, Sim.PUNCH, 0, 1)
	check(s.fighters[0].act == "punch2", "打中後再按拳接第二下")
	s = close(600)
	run(s, Sim.PUNCH, 0, p.startup + 1)
	run(s, 0, 0, 1)
	run(s, Sim.PUNCH, 0, 1)
	check(s.fighters[0].act == "punch", "揮空不能取消")
	s = close()
	run(s, Sim.PUNCH, Sim.DOWN, p.startup + 1)
	run(s, 0, Sim.DOWN, 1)
	run(s, Sim.PUNCH, Sim.DOWN, 1)
	check(s.fighters[0].act == "punch2", "被擋也能取消")
	s = close()
	run(s, Sim.PUNCH, 0, p.startup + 1)
	run(s, Sim.KICK, 0, 1)
	check(s.fighters[0].act == "punch", "不在 cancel_into 的招不能接")
	s = close(600)
	run(s, Sim.PUNCH, 0, 1)
	run(s, 0, 0, p.total - 4)
	run(s, Sim.KICK, 0, 5)
	check(s.fighters[0].act == "kick", "收招前幾格的按鍵會保留")

func _test_round() -> void:
	var s := close()
	s.fighters[1].hp = 1
	run(s, Sim.PUNCH, 0, 20)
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
	# 技能鍵不和其他攻擊鍵混按（和觸控按鍵一樣）
	return bits & ~(Sim.PUNCH | Sim.KICK | Sim.SHOT) | Sim.PUNCH if bits & Sim.SPECIAL else bits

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
	run(s, Sim.PUNCH, 0, 20)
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
	run(s, Sim.PUNCH, 0, 20)
	check(s.winner == 0, "先拿兩回合獲勝")
func _test_rage() -> void:
	check(Sim.MAX_METER == 3 * Sim.METER_STOCK, "怒氣最多 3 格")
	for c in Sim.CHARS:
		check(Sim.character(c).moves.ult.cost == Sim.METER_STOCK, "%s 必殺耗一格" % c)
	var s := close(600)
	s.fighters[0].meter = Sim.METER_STOCK - 1
	s.step([Sim.ULT, 0])
	check(s.fighters[0].act != "ult" and s.fighters[0].meter == Sim.METER_STOCK - 1, "不滿一格放不出必殺")
	s = close(600)
	s.fighters[0].meter = Sim.MAX_METER
	for n in 3:
		s.step([Sim.ULT, 0])
		check(s.fighters[0].act == "ult" and Sim.stocks(s.fighters[0].meter) == 2 - n, "連放第 %d 次必殺，剩 %d 格" % [n + 1, 2 - n])
		run(s, 0, 0, s.move(0, "ult").total + 1)
	s.step([Sim.ULT, 0])
	check(s.fighters[0].act != "ult", "三格用完就放不出")
	for guard in [0, Sim.DOWN]:
		s = close()
		s.fighters[0].meter = Sim.MAX_METER
		run(s, Sim.ULT, guard, 1)
		run(s, 0, guard, 60)
		check(s.fighters[1].hp < Sim.MAX_HP and s.fighters[0].meter == Sim.MAX_METER - Sim.METER_STOCK,
			"必殺%s都剛好耗一格" % ("打中" if guard == 0 else "被擋"))
	s = close()
	s.fighters[0].meter = Sim.MAX_METER - 1
	run(s, Sim.PUNCH, 0, 20)
	check(s.fighters[0].meter == Sim.MAX_METER, "怒氣不超過上限")
	s = close()
	s.rounds_to_win = 2
	s.fighters[0].meter = 250
	s.fighters[1].meter = 130
	s.fighters[1].hp = 1
	run(s, Sim.PUNCH, 0, 20)
	var kept := [s.fighters[0].meter, s.fighters[1].meter]
	run(s, 0, 0, Sim.ROUND_PAUSE)
	check(s.round_no == 2 and kept[0] > 250 and s.fighters[0].meter == kept[0] and s.fighters[1].meter == kept[1], "怒氣跨回合保留")
	var copy := Sim.new()
	copy.load_state(s.save_state())
	check(copy.fighters[0].meter == kept[0] and copy.checksum() == s.checksum(), "怒氣格數隨存讀狀態保留")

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
	run(s, Sim.KICK, 0, 3)
	var snap := s.snapshot()
	check(snap.f[0].move == "kick" and snap.f[0].move_t == 2 and snap.f[0].x == 500, "snapshot 提供像素座標與招式 id")
	check(s.fighters[0].act == "kick", "snapshot 不改動狀態")

func duo(dist := 130, a := ["xiao", "wa"], b := ["dan", "shu"]) -> Sim:
	var s := Sim.new([a, b])
	s.fighters[0].x = 500 * Sim.SUB
	s.fighters[1].x = (500 + dist) * Sim.SUB
	return s

func _test_duo() -> void:
	var s := duo(600)
	check(s.duo() and s.chars == ["xiao", "dan"] and s.fighters[0].bench_hp == Sim.MAX_HP
		and s.rounds_to_win == 1 and s.time_left == Sim.DUO_TICKS, "雙人模式：前面那隻先上場、一場定勝負")
	var solo := close(600)
	solo.step([Sim.SWAP, 0])
	check(not solo.duo() and solo.fighters[0].act == "idle" and solo.chars == ["xiao", "wa"], "單挑按換人沒有作用")

	s.fighters[0].hp = 100
	s.fighters[0].meter = 250
	s.fighters[0].guard = 400
	s.step([Sim.SWAP, 0])
	var f: Dictionary = s.fighters[0]
	check(s.chars[0] == "wa" and f.act == "swap" and f.hp == Sim.MAX_HP and f.bench_hp == 100, "換人：換上隊友，場下保留血量")
	check(f.meter == 250 and f.guard == Sim.GUARD_MAX and f.bench_guard >= 400, "怒氣整隊共用，格擋耐久各自計算")
	check(s.hurtbox(0).has_area(), "主動換人的進場打得到")
	run(s, Sim.PUNCH, 0, 1)
	check(s.fighters[0].act == "swap", "進場動作中不能出招")
	run(s, 0, 0, Sim.SWAP_TICKS)
	check(s.fighters[0].act == "idle", "進場動作結束回到待機")
	run(s, Sim.SWAP, 0, 1)
	check(s.chars[0] == "wa", "冷卻中不能換")
	run(s, 0, 0, Sim.SWAP_CD)
	run(s, Sim.SWAP, 0, 1)
	check(s.chars[0] == "xiao" and s.fighters[0].hp == 100 and s.fighters[0].meter == 250, "冷卻 5 秒後換回，血量不變")
	run(s, 0, 0, Sim.SWAP_CD + 1)
	run(s, Sim.SWAP, 0, 1)
	run(s, Sim.SWAP, 0, Sim.SWAP_CD + 60)
	check(s.chars[0] == "wa", "按住換人鍵只換一次")

	s = duo()
	run(s, Sim.PUNCH, 0, 2)
	run(s, Sim.SWAP, 0, 1)
	check(s.chars[0] == "xiao" and s.fighters[0].act == "punch", "出招中不能換")
	s = duo()
	run(s, Sim.PUNCH, 0, s.move(0, "punch").startup + 1)
	run(s, 0, Sim.SWAP, 1)
	check(s.fighters[1].act == "hurt" and s.chars[1] == "dan", "受擊中不能換")
	s = duo()
	s.fighters[1].guard = 1
	run(s, Sim.PUNCH, Sim.DOWN, s.move(0, "punch").startup + 1)
	run(s, 0, Sim.SWAP, 1)
	check(s.fighters[1].act == "broken" and s.chars[1] == "dan", "破防中不能換")
	s = duo(600)
	run(s, Sim.UP, 0, 3)
	run(s, Sim.SWAP, 0, 1)
	check(s.chars[0] == "xiao", "空中不能換")

	s = duo(600)
	var want_move := s.move(0, "shot")
	run(s, Sim.SHOT, 0, want_move.total + 1)
	check(s.fighters[0].shot_t > 0, "飛行道具還在飛")
	run(s, Sim.SWAP, 0, 1)
	run(s, 0, 0, 90)
	check(s.chars[0] == "wa" and lost(s, 1) == want_move.damage, "換人後飛行道具照原角色的傷害命中")

	# KO：倒地後下一隻自動進場
	s = duo()
	s.fighters[1].hp = 1
	s.fighters[1].meter = 120
	run(s, Sim.PUNCH, 0, s.move(0, "punch").startup + 1)
	check(s.winner == -2 and s.fighters[1].act == "knockdown" and s.fighters[1].down == Sim.KO_TICKS, "倒一隻還沒輸")
	check(not s.hurtbox(1).has_area(), "倒下後打不到")
	run(s, 0, Sim.RIGHT | Sim.SWAP, Sim.KO_TICKS - 1)
	check(s.chars[1] == "dan", "倒下期間不能操作")
	s.step([0, 0])
	f = s.fighters[1]
	check(s.chars[1] == "shu" and f.act == "enter" and f.hp == Sim.MAX_HP and f.bench_hp == 0, "下一隻自動進場")
	check(f.meter > 120, "怒氣留給下一隻")
	check(not s.hurtbox(1).has_area(), "自動進場中打不到")
	run(s, 0, 0, Sim.ENTER_TICKS)
	check(s.fighters[1].act == "idle" and s.hurtbox(1).has_area(), "進場結束可以行動")
	run(s, 0, Sim.SWAP, 1)
	check(s.chars[1] == "shu", "隊友倒下後不能換")
	s.fighters[1].x = s.fighters[0].x + 130 * Sim.SUB
	s.fighters[1].hp = 1
	run(s, 0, 0, 30)
	run(s, Sim.PUNCH, 0, 20)
	check(s.winner == 0 and s.fighters[0].wins == 1, "兩隻都倒下才輸")

	# 兩邊同一 tick 倒下
	s = duo(130, ["wa", "xiao"], ["wa", "xiao"])
	s.fighters[0].hp = 1
	s.fighters[1].hp = 1
	run(s, Sim.PUNCH, Sim.PUNCH, 20)
	check(s.winner == -2 and s.fighters[0].down > 0 and s.fighters[1].down > 0, "同時倒下各自換下一隻")
	run(s, 0, 0, Sim.KO_TICKS + Sim.ENTER_TICKS)
	s.fighters[0].x = 500 * Sim.SUB
	s.fighters[1].x = 630 * Sim.SUB
	s.fighters[0].hp = 1
	s.fighters[1].hp = 1
	run(s, Sim.PUNCH, Sim.PUNCH, 20)
	check(s.winner == -1, "最後兩隻同時倒下算平手")

	s = duo(600)
	s.fighters[0].hp = 50
	s.fighters[0].bench_hp = 100
	s.fighters[1].hp = 100
	s.fighters[1].bench_hp = 10
	s.time_left = 1
	s.step([0, 0])
	check(s.winner == 0, "時間到比全隊剩下的血")

	# 存讀狀態與回滾
	var a := duo(130)
	var mixed := func(sim: Sim, from: int, to: int) -> Array:
		var sums := []
		for t in range(from, to):
			var inputs: Array[int] = [noise(t, 0), noise(t, 1)]
			for i in 2:
				if (t + i * 137) % 400 < 3:
					inputs[i] = Sim.SWAP
			sim.step(inputs)
			sums.append(sim.checksum())
		return sums
	mixed.call(a, 0, 300)
	var saved := a.save_state()
	var sum := a.checksum()
	var want: Array = mixed.call(a, 300, 3000)
	var b := Sim.new()
	b.load_state(bytes_to_var(var_to_bytes(saved)))
	check(b.duo() and b.checksum() == sum and mixed.call(b, 300, 3000) == want, "雙人模式讀檔後逐 tick 一致")
	var ok := true
	for k in 3:
		a.load_state(saved)
		for t in 8:
			a.step([Sim.SWAP, noise(t + 999 + k, 1)])
		a.load_state(saved)
		ok = ok and mixed.call(a, 300, 3000) == want
	check(ok, "雙人模式回滾重算結果一致")
	b.load_state(saved)
	for key in ["slot", "bench_hp", "bench_guard", "bench_cd", "swap_cd", "down"]:
		b.fighters[0][key] += 1
		check(b.checksum() != sum, "checksum 涵蓋 %s" % key)
		b.fighters[0][key] -= 1
	b.teams[0].reverse()
	check(b.checksum() != sum, "checksum 涵蓋隊伍")
	check(not has_float(a.save_state()), "雙人狀態裡沒有浮點數")

func _test_pad() -> void:
	check(Pad.combine([Sim.SWAP]) == Sim.SWAP and Pad.combine([Sim.SWAP, Sim.PUNCH]) == Sim.PUNCH
		and Pad.combine([Sim.SWAP, Sim.SK1]) == Sim.SK1, "換人鍵不會和攻擊鍵湊成技能")
	check(Pad.stick_bits(Vector2(80, 80)) == Sim.RIGHT | Sim.DOWN and Pad.stick_bits(Vector2(-90, 0)) == Sim.LEFT
		and Pad.stick_bits(Vector2(0, -90)) == Sim.UP and Pad.stick_bits(Vector2(5, 5)) == 0, "搖桿八方向與死區")
	var names := Pad.BUTTONS.map(func(b): return b[1])
	check(names == ["拳", "腳", "遠程", "技1", "技2", "必殺", "換人"], "六顆招式鍵加換人鍵")
	var pad := Pad.new()
	pad.duo = true
	var apart := true
	for a in Pad.BUTTONS:
		apart = apart and pad.button_at(a[2]) == a[0] and Rect2(0, 0, 1280, 720).encloses(Rect2(a[2] - Vector2.ONE * a[3], Vector2.ONE * a[3] * 2))
		for b in Pad.BUTTONS:
			apart = apart and (a == b or a[2].distance_to(b[2]) >= a[3] + b[3])
	pad.free()
	check(apart, "按鍵不重疊、不超出畫面")
	check(Pad.combine([Sim.SHOT, Sim.DOWN, Sim.SK1]) == Sim.SK1 | Sim.DOWN, "按著遠程再按技1不會變成必殺")
