# 量測模擬耗時：單步，以及回滾 8 frame（讀狀態 + 重算 8 步並逐步存狀態）。
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const ROUNDS := 20000

func _initialize() -> void:
	for mode in ["單挑", "雙人"]:
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		var chars: Array = ["xiao", "wa"] if mode == "單挑" else [["xiao", "wa"], ["dan", "shu"]]
		var sim := Sim.new(chars)
		var inputs: Array[int] = [0, 0]
		var steps: Array[float] = []
		var rolls: Array[float] = []
		var snaps: Array[float] = []
		for n in ROUNDS:
			if n % 9 == 0:
				inputs = [rng.randi_range(0, 255), rng.randi_range(0, 255)]
			if sim.winner != -2:
				sim = Sim.new(chars)
			var t := Time.get_ticks_usec()
			sim.step(inputs)
			steps.append(Time.get_ticks_usec() - t)
			if n % 20 == 0:
				var saved := sim.save_state()
				t = Time.get_ticks_usec()
				sim.load_state(saved)
				for k in 8:
					sim.save_state()
					sim.step(inputs)
				rolls.append(Time.get_ticks_usec() - t)
				sim.load_state(saved)
				t = Time.get_ticks_usec()
				sim.snapshot()
				snaps.append(Time.get_ticks_usec() - t)
		for row in [["單步", steps], ["回滾 8 frame", rolls], ["snapshot", snaps]]:
			var a: Array = row[1]
			a.sort()
			print("BENCH %s %s: p50=%d p99=%d max=%d us" % [mode, row[0], a[a.size() / 2], a[a.size() * 99 / 100], a[-1]])
	quit()
