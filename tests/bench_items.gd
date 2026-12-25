# 道具平衡：電腦（困難）八隻互打，兩邊交換座位。印出可以相加的原始計數，tests/bench_items.sh 平行跑再彙總。
#   godot --headless --path . --script tests/bench_items.gd -- 開(1)/關(0) 第幾份 共幾份 每組幾局 [難度]
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Bot := preload("res://scripts/local/bot.gd")
const LIMIT := 6 * (99 * 60 + 300)

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var on: bool = args[0] == "1"
	var part := int(args[1])
	var parts := int(args[2])
	var games := int(args[3])
	var level: String = args[4] if args.size() > 4 else "hard"
	var chars := {}   # 角色 -> [勝, 場]
	var kinds := {}   # 道具 -> [撿到的人贏那回合, 分出勝負的回合, 出現, 被撿走, 撿到時血量領先, 沒領先時贏, 沒領先時場次]
	for c in Sim.CHARS:
		chars[c] = [0, 0]
	for k in Sim.ITEMS:
		kinds[k] = [0, 0, 0, 0, 0, 0, 0]
	var rounds := [0, 0, 0]  # 回合、有人撿到的回合、打到時間到
	var stuck := 0
	var n := 0
	for a in Sim.CHARS.size():
		for b in Sim.CHARS.size():
			if a == b:
				continue
			for g in games:
				n += 1
				if n % parts != part:
					continue
				var sim := Sim.new([Sim.CHARS[a], Sim.CHARS[b]], n * 7919 + 1 if on else 0)
				sim.freeze = Sim.INTRO_TICKS
				var bots := [Bot.new(level, n * 2 + 1, 0), Bot.new(level, n * 2 + 2, 1)]
				var picks := []   # 這回合的 [誰, 哪一種, 撿到時領先嗎]
				var t := 0
				while sim.winner == -2 and t < LIMIT:
					var phase: int = sim.item.phase
					var held := [sim.fighters[0].buff_t, sim.fighters[1].buff_t]
					var wins := [sim.fighters[0].wins, sim.fighters[1].wins]
					var pause: int = sim.pause
					sim.step([bots[0].bits(sim), bots[1].bits(sim)])
					t += 1
					if phase == 0 and sim.item.phase == 1:
						kinds[sim.item.kind][2] += 1
					for i in 2:
						if sim.fighters[i].buff_t > held[i]:
							var ahead: bool = sim.fighters[i].hp > sim.fighters[1 - i].hp
							picks.append([i, sim.fighters[i].buff, ahead])
							kinds[sim.fighters[i].buff][3] += 1
							kinds[sim.fighters[i].buff][4] += int(ahead)
					if pause == 0 and (sim.pause > 0 or sim.winner != -2):
						rounds[0] += 1
						rounds[1] += int(not picks.is_empty())
						rounds[2] += int(sim.time_left <= 0)
						for i in 2:
							if sim.fighters[i].wins > wins[i]:
								for p in picks:
									kinds[p[1]][0] += int(p[0] == i)
									kinds[p[1]][1] += 1
									if not p[2]:
										kinds[p[1]][5] += int(p[0] == i)
										kinds[p[1]][6] += 1
						picks.clear()
				stuck += int(sim.winner == -2)
				if sim.winner >= 0:
					chars[Sim.CHARS[a if sim.winner == 0 else b]][0] += 1
				chars[Sim.CHARS[a]][1] += 1
				chars[Sim.CHARS[b]][1] += 1
	print("DATA " + JSON.stringify({"chars": chars, "kinds": kinds, "rounds": rounds, "stuck": stuck}))
	quit()
