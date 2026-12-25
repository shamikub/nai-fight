# 電腦打法：指定角色對八隻各打幾局，列出勝率、每局各招用了幾次、打完整的連招、最久沒動靜多久。
#   godot --headless --path . --script tests/bench_style.gd -- 角色 [幾局] [這隻的難度] [對手難度，可用 novice]
# 角色之間互不相干，要快就一隻開一個行程同時跑。
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Bot := preload("res://scripts/local/bot.gd")
const Bench := preload("res://tests/bench_bot.gd")
const LIMIT := 6 * (99 * 60 + 300)

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var code: String = args[0]
	var games := int(args[1]) if args.size() > 1 else 40
	var mine: String = args[2] if args.size() > 2 else "hard"
	var theirs: String = args[3] if args.size() > 3 else "easy"
	var moves: Dictionary = Sim.character(code).moves
	var used := {}
	var routes := {}
	for id in moves:
		used[id] = 0
	for r in Sim.COMBOS[code]:
		routes[r] = 0
	var won := 0
	var draw := 0
	var stuck := 0
	var quiet := 0       # 雙方血量都沒變的最長時間
	var ticks := 0
	var by_foe := {}
	for g in games:
		var foe: String = Sim.CHARS[(g / 2) % Sim.CHARS.size()]
		var me := g % 2
		var sim := Sim.new([code, foe] if me == 0 else [foe, code])
		sim.freeze = Sim.INTRO_TICKS
		var bots := []
		for i in 2:
			var level := mine if i == me else theirs
			bots.append((Bench.Novice if level == "novice" else Bot).new(level, g * 2 + i + 1, i))
		var chain := []      # 這一輪連段打中的招
		var last_hp := 0
		var calm := 0
		var t := 0
		while sim.winner == -2 and t < LIMIT:
			var shot: String = sim.fighters[me].shot   # 打中的那一 tick 道具會被清掉，先記下來
			var combo: int = sim.fighters[1 - me].combo
			var was_hit: bool = sim.fighters[me].hit
			sim.step([bots[0].bits(sim), bots[1].bits(sim)])
			t += 1
			var f: Dictionary = sim.fighters[me]
			var o: Dictionary = sim.fighters[1 - me]
			if f.t == 0 and moves.has(f.act):
				used[f.act] += 1
			if o.combo == 0 or o.combo < combo:
				chain = []
			if o.combo > 0 and o.combo != combo:
				var hit: String = f.act if f.hit and (not was_hit or shot == "") else shot
				if moves.has(hit) and (chain.is_empty() or chain.back() != hit):
					chain.append(hit)
					var key := " ".join(chain)
					if routes.has(key):
						routes[key] += 1
			var hp: int = f.hp + o.hp
			calm = calm + 1 if hp == last_hp and sim.pause == 0 and sim.freeze == 0 else 0
			last_hp = hp
			quiet = maxi(quiet, calm)
		ticks += t
		stuck += int(sim.winner == -2)
		draw += int(sim.winner == -1)
		won += int(sim.winner == me)
		if sim.winner != me:
			by_foe[foe] = by_foe.get(foe, 0) + 1
	print("%s（%s 對 %s）勝 %d／%d（%.1f%%） 平 %d 打不完 %d 最久沒人掉血 %.1f 秒 平均每場 %.0f 秒 沒贏的對手 %s" % [code, mine, theirs,
		won, games, 100.0 * won / games, draw, stuck, quiet / 60.0, ticks / 60.0 / games, by_foe])
	var line := []
	for id in used:
		line.append("%s %.1f" % [id, float(used[id]) / games])
	print("  每場用招：" + "、".join(line))
	line = []
	for r in routes:
		line.append("[%s] %.1f" % [r, float(routes[r]) / games])
	print("  每場打完的連招：" + "、".join(line))
	quit(1 if stuck else 0)
