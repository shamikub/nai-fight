# 電腦對手的打法：每隻角色各招出手次數、打成的示範連招、困難對簡單勝率、有沒有卡住。
#   godot --headless --path . --script tests/bench_combos.gd -- [每隻幾局] [角色,...]
# 量的那隻左右各半、對手八隻輪流。招式次數分開算：困難（當主角時）、簡單（當主角時，對手是困難）。
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Bot := preload("res://scripts/local/bot.gd")
const LIMIT := 6 * (99 * 60 + 300)
const STUCK := 20 * 60   # 這麼久雙方血量都沒動，或電腦站著完全沒移動、沒出招 8 秒，算卡住
const IDLE := 8 * 60
const SHOWN := ["shot", "sk1", "sk2", "ult"]

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var games := int(args[0]) if args.size() > 0 else 80
	var codes: Array = Array(args[1].split(",")) if args.size() > 1 else Sim.CHARS
	var bad := 0
	for code: String in codes:
		print("== %s" % code)
		for level: String in ["hard", "easy"]:
			bad += measure(code, level, games)
	quit(1 if bad else 0)

func measure(code: String, level: String, games: int) -> int:
	var used := {}       # 招式 -> 出手次數
	var routes := {}     # 示範連招 -> 打成次數
	var won := 0
	var stuck := 0
	var longest := [0, 0]  # 血量沒動、電腦沒動作（tick）
	var spacing := 0.0
	var ticks := 0
	var jumps := 0
	for g in games:
		var foe: String = Sim.CHARS[(g / 2) % Sim.CHARS.size()]
		var me := g % 2
		var chars := [code, foe] if me == 0 else [foe, code]
		var bots := []
		for i in 2:
			var l := level if i == me else ("easy" if level == "hard" else "hard")
			bots.append(Bot.new(l, g * 2 + i + 1, i))
		var sim := Sim.new(chars)
		sim.freeze = Sim.INTRO_TICKS
		var t := 0
		var chain: Array = []
		var quiet := 0
		var idle := 0
		var last_hp := []
		var last_x := 0
		var last_y := 0
		while sim.winner == -2 and t < LIMIT:
			var input := [bots[0].bits(sim), bots[1].bits(sim)]
			var before: int = sim.fighters[1 - me].hp
			sim.step(input)
			t += 1
			var f: Dictionary = sim.fighters[me]
			var other: Dictionary = sim.fighters[1 - me]
			var live: bool = sim.freeze == 0 and sim.pause == 0
			if live and f.t == 0 and not sim.move(me, f.act).is_empty():
				used[f.act] = used.get(f.act, 0) + 1
			if live:
				spacing += absi(f.x - other.x) / float(Sim.SUB)
				ticks += 1
				if f.y < 0 and last_y == 0 and f.vy < 0 and f.act in ["jump", "idle", "walk"]:
					jumps += 1
			last_y = f.y
			# 打中的招接成一串（被擋、對手恢復就重算）
			if other.hp < before and not other.act in ["block", "broken"]:
				var id: String = f.act if not sim.move(me, f.act).is_empty() else f.shot
				if other.combo < 2:
					chain = []
				if chain.is_empty() or chain.back() != id:
					chain.append(id)
					for r: String in Sim.COMBOS[code]:
						var want := r.split(" ")
						if chain.size() >= want.size() and chain.slice(-want.size()) == Array(want):
							routes[r] = routes.get(r, 0) + 1
			var hp := [sim.fighters[0].hp, sim.fighters[1].hp]
			quiet = quiet + 1 if live and hp == last_hp else 0
			last_hp = hp
			idle = idle + 1 if live and f.x == last_x and f.y == 0 and f.act in ["idle", "guard"] else 0
			last_x = f.x
			longest[0] = maxi(longest[0], quiet)
			longest[1] = maxi(longest[1], idle)
			if quiet == STUCK or idle == IDLE:
				stuck += 1
		if sim.winner == -2:
			stuck += 1
		won += int(sim.winner == me)
	var line := PackedStringArray()
	for id: String in Sim.character(code).moves:
		line.append("%s %.1f" % [id, float(used.get(id, 0)) / games])
	print("%s：勝率 %.1f%%（%d／%d），平均距離 %.0f，跳 %.1f 次，卡住 %d（最久沒人扣血 %.1f 秒、電腦站著不動 %.1f 秒）" % [level, 100.0 * won / games, won, games, spacing / maxi(ticks, 1), float(jumps) / games, stuck, longest[0] / 60.0, longest[1] / 60.0])
	print("  每場出手：" + "　".join(line))
	var made := PackedStringArray()
	for r: String in Sim.COMBOS[code]:
		made.append("[%s] %.2f" % [r, float(routes.get(r, 0)) / games])
	print("  每場打成：" + "　".join(made))
	var missing: Array = SHOWN.filter(func(id): return not used.has(id))
	if not missing.is_empty():
		print("  沒用過：%s" % [missing])
	return stuck + missing.size()
