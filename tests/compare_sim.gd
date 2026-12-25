# 由 compare_sim.sh 啟動：同樣的輸入同時餵給舊版和現在的 sim.gd，每個 tick 比 checksum。
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Bot := preload("res://scripts/local/bot.gd")
const LIMIT := 9000

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var source := GDScript.new()
	source.source_code = FileAccess.get_file_as_string(args[0])
	if source.reload() != OK:
		quit(1)
		return
	var games := int(args[1])
	var ticks := 0
	var ended := 0
	for g in games:
		if g % int(args[3]) != int(args[2]):
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = g + 1
		var a: String = Sim.CHARS[g % 8]
		var b: String = Sim.CHARS[(g / 8 + g) % 8]
		var duo := g % 4 == 3
		var chars: Array = [[a, Sim.CHARS[(g + 1) % 8]], [b, Sim.CHARS[(g / 8 + g + 3) % 8]]] if duo else [a, b]
		var item_seed := g * 7919 if g % 3 else 0
		var now := Sim.new(chars, item_seed)
		var old: RefCounted = source.new(chars, item_seed)
		# 一半是電腦對打（真的連招），一半是亂按
		var bots := [Bot.new("hard", g * 2 + 1, 0), Bot.new("hard", g * 2 + 2, 1)] if g % 2 and not duo else []
		var held := [0, 0]
		for t in LIMIT:
			for i in 2:
				if not bots.is_empty():
					held[i] = bots[i].bits(now)
				elif rng.randi() % 7 == 0:
					held[i] = rng.randi() & 255
					if rng.randi() % 2:
						held[i] = held[i] & ~3 | (1 if now.fighters[i].x > now.fighters[1 - i].x else 2)
			now.step(held.duplicate())
			old.step(held.duplicate())
			ticks += 1
			if now.checksum() != old.checksum():
				print("FAIL 第 %d 場第 %d tick 不同：%s" % [g, t, chars])
				quit(1)
				return
			if now.winner != -2:
				ended += 1
				break
	print("PASS 第 %s 份：%d tick 全部相同，打完 %d 場" % [args[2], ticks, ended])
	quit()
