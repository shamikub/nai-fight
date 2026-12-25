# 三人大亂鬥電腦互打：最長多久不能操作、電腦集中打同一人的比例、各座位與各角色勝率、打不完的局。印出可以相加的計數。
#   GODOT=/path/to/godot tests/bench_melee.sh [幾場] [同時幾個行程]
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Bot := preload("res://scripts/local/bot.gd")
const REACT := 12   # 能動的時間不到這麼多 tick，人來不及反應，算同一次
const LIMIT := 5 * (99 * 60 + 300)

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var seats := [0, 0, 0, 0]    # 各座位贏幾場、平手
	var spots := [0, 0, 0, 0]    # 各開場位置贏幾回合、沒人贏
	var chars := {}
	var locks := {}              # 每次不能操作多久（以 10 tick 一格）-> 次數
	var longest := 0
	var worst := []
	var focus := []              # 每場：0 號電腦面對最常打的那人的時間比例（兩人都活著時）
	var rounds := [0, 0]         # 回合、打到時間到
	var stuck := 0
	var ticks := 0
	for g in int(args[0]):
		if g % int(args[2]) != int(args[1]):
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = g + 1
		var cast := range(3).map(func(_i): return Sim.CHARS[rng.randi() % 8])
		var sim := Sim.new(cast, g * 7919 + 1 if g % 2 else 0)
		sim.freeze = Sim.INTRO_TICKS
		var bots := range(3).map(func(i): return Bot.new("hard", g * 3 + i + 1, i))
		var stun := [0, 0, 0]
		var free := [0, 0, 0]
		var aimed := [0, 0, 0]
		var t := 0
		while sim.winner == -2 and t < LIMIT:
			var pause: int = sim.pause
			var wins := sim.fighters.map(func(f): return f.wins)
			sim.step([bots[0].bits(sim), bots[1].bits(sim), bots[2].bits(sim)])
			t += 1
			if pause == 0 and (sim.pause > 0 or sim.winner != -2):
				rounds[0] += 1
				rounds[1] += int(sim.time_left <= 0)
				var who := -1
				for i in 3:
					if sim.fighters[i].wins > wins[i]:
						who = i
				spots[3 if who < 0 else (who + sim.round_no - 1) % 3] += 1
			if sim.alive(1) and sim.alive(2) and sim.alive(0) and sim.pause == 0 and sim.freeze == 0:
				aimed[sim.fighters[0].foe] += 1
			for i in 3:
				var f: Dictionary = sim.fighters[i]
				var helpless: bool = f.hp > 0 and sim.pause == 0 and (f.act in ["hurt", "knockdown", "broken", "block"] or f.frozen > 0)
				if helpless:
					stun[i] += 1 + (free[i] if stun[i] > 0 else 0)
					free[i] = 0
					continue
				free[i] += 1
				if stun[i] > 0 and (free[i] >= REACT or f.hp <= 0 or sim.pause > 0):
					locks[stun[i] / 10] = locks.get(stun[i] / 10, 0) + 1
					if stun[i] > longest:
						longest = stun[i]
						worst = [g, t, cast]
					stun[i] = 0
		ticks += t
		stuck += int(sim.winner == -2)
		seats[3 if sim.winner < 0 else sim.winner] += 1
		focus.append(float(maxi(aimed[1], aimed[2])) / maxi(aimed[1] + aimed[2], 1))
		for i in 3:
			var row: Array = chars.get_or_add(cast[i], [0, 0])
			row[0] += int(sim.winner == i)
			row[1] += 1
	print("DATA " + JSON.stringify({"seats": seats, "spots": spots, "chars": chars, "locks": locks, "longest": longest, "worst": worst,
		"focus": focus, "rounds": rounds, "stuck": stuck, "ticks": ticks}))
	quit()
