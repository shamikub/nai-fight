# 電腦對手自動對打：困難對簡單的勝率、卡住或打不完的局、每個 tick 的耗時。
#   godot --headless --path . --script tests/bench_bot.gd -- [每隻幾局] [左邊難度] [右邊難度] [只量這些角色,...]
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Bot := preload("res://scripts/local/bot.gd")
const LIMIT := 6 * (99 * 60 + 300)  # 打到這麼久還沒結束就是壞了

# 模擬剛上手的人（只給測試用）：往前走，走到了就隨便按拳腳、偶爾放遠程，從不格擋
class Novice:
	var side := 0
	var rng := RandomNumberGenerator.new()
	var hold := 0
	var button := 0

	func _init(_level: String, seed_value: int, own_side: int) -> void:
		side = own_side
		rng.seed = seed_value

	func bits(sim: RefCounted) -> int:
		var me: Dictionary = sim.fighters[side]
		var other: Dictionary = sim.fighters[1 - side]
		hold -= 1
		if hold <= 0:
			hold = rng.randi_range(12, 26)
			var dice := rng.randf()
			button = Sim.PUNCH if dice < 0.45 else (Sim.KICK if dice < 0.8 else (Sim.SHOT if dice < 0.88 else (Sim.SK1 if dice < 0.95 else Sim.ULT)))
		var toward := Sim.RIGHT if other.x > me.x else Sim.LEFT
		if absi(other.x - me.x) > 170 * Sim.SUB:
			return toward
		return button if hold % 8 < 2 else 0

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var games := int(args[0]) if args.size() > 0 else 40
	var a: String = args[1] if args.size() > 1 else "hard"
	var b: String = args[2] if args.size() > 2 else "easy"
	var cost := {a: [0, 0, 0], b: [0, 0, 0]}  # [總 usec, 次數, 最久]
	var total := [0, 0, 0]
	var left := [0, 0]   # 贏的那局還剩多少血
	var stuck := 0
	var timeouts := 0
	var rounds := 0
	print("%s 對 %s，每隻角色 %d 局（對手角色輪流、左右各半）" % [a, b, games])
	var codes: Array = Array(args[3].split(",")) if args.size() > 3 else Sim.CHARS
	for code: String in codes:
		var score := [0, 0, 0]  # a 勝、b 勝、平手
		var ticks := 0
		for g in games:
			var foe: String = Sim.CHARS[(g / 2) % Sim.CHARS.size()]
			var me := g % 2          # a 坐哪一邊
			var chars := [code, foe] if me == 0 else [foe, code]
			var levels := [a, b] if me == 0 else [b, a]
			var bots := []
			for i in 2:
				bots.append((Novice if levels[i] == "novice" else Bot).new(levels[i], g * 2 + i + 1, i))
			var sim := Sim.new(chars)
			sim.freeze = Sim.INTRO_TICKS
			var t := 0
			var seen_round := 1
			while sim.winner == -2 and t < LIMIT:
				var input := [0, 0]
				for i in 2:
					var start := Time.get_ticks_usec()
					input[i] = bots[i].bits(sim)
					var used := Time.get_ticks_usec() - start
					var c: Array = cost[levels[i]]
					c[0] += used
					c[1] += 1
					c[2] = maxi(c[2], used)
				var clock: int = sim.time_left
				var before: int = sim.pause
				sim.step(input)
				if clock == 1 and before == 0:
					timeouts += 1
				t += 1
			rounds += sim.round_no
			ticks += t
			if sim.winner == -2:
				stuck += 1
			var k := 2 if sim.winner < 0 else (0 if sim.winner == me else 1)
			score[k] += 1
			total[k] += 1
			if k < 2:
				left[k] += sim.fighters[sim.winner].hp
		print("%-5s 勝 %3d　負 %3d　平 %d　勝率 %5.1f%%　平均每場 %.0f 秒" % [code, score[0], score[1], score[2], 100.0 * score[0] / games, ticks / 60.0 / games])
	var n: int = games * codes.size()
	print("合計 %s 勝 %d／%d（%.1f%%），%s 勝 %d，平手 %d" % [a, total[0], n, 100.0 * total[0] / n, b, total[1], total[2]])
	print("贏的那局最後一回合平均剩血：%s %d、%s %d（滿血 %d）" % [a, left[0] / maxi(total[0], 1), b, left[1] / maxi(total[1], 1), Sim.MAX_HP])
	print("打不完的局 %d；時間到才分勝負的回合 %d／%d" % [stuck, timeouts, rounds])
	for level in cost:
		print("%s 電腦每 tick 平均 %.1f usec，最久 %d usec" % [level, float(cost[level][0]) / maxi(cost[level][1], 1), cost[level][2]])
	quit(1 if stuck else 0)
