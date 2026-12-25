# 量測模擬耗時：單步，以及回滾 8 frame（讀狀態 + 重算 8 步並逐步存狀態）。
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Match := preload("res://scripts/match.gd")
const Bot := preload("res://scripts/local/bot.gd")
const ROUNDS := 20000

func _initialize() -> void:
	for mode in ["單挑", "雙人", "三人"]:
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		var chars: Array = {"單挑": ["xiao", "wa"], "雙人": [["xiao", "wa"], ["dan", "shu"]], "三人": ["xiao", "wa", "dan"]}[mode]
		var seats: int = chars.size()
		var sim := Sim.new(chars)
		var inputs: Array[int] = []
		inputs.resize(seats)
		var steps: Array[float] = []
		var rolls: Array[float] = []
		var snaps: Array[float] = []
		for n in ROUNDS:
			if n % 9 == 0:
				for i in seats:
					inputs[i] = rng.randi_range(0, 255)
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
	_server()
	quit()

# 伺服器每算一個 frame 的時間：權威模擬、存 checksum，有電腦的話加上電腦想要按什麼
func _server() -> void:
	for row in [["單挑", 2, 0], ["三人", 3, 0], ["三人（兩真人＋一台困難電腦）", 3, 1]]:
		var count: int = row[1]
		var chars := ["xiao", "wa", "ba"].slice(0, count)
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		var times: Array[float] = []
		var m: RefCounted
		var keys := [0, 0, 0]
		for n in ROUNDS / 2:
			if m == null or m.sim.winner != -2:
				var bots := {}
				if row[2]:
					bots[2] = Bot.new("hard", n + 1, 2)
				m = Match.new(Sim.new(chars, n + 1), count, bots)
			for i in count - row[2]:
				if n % 9 == 0:
					keys[i] = rng.randi_range(0, 255)
				m.receive(i, m.inputs[i].size(), PackedByteArray([keys[i]]), PackedInt32Array(range(count).map(func(k): return m.inputs[k].size())))
			var before: int = m.frame
			var t := Time.get_ticks_usec()
			m.advance()
			t = Time.get_ticks_usec() - t
			if m.frame > before:
				times.append(float(t) / (m.frame - before))
		times.sort()
		var sum := 0.0
		for t in times:
			sum += t
		print("BENCH 伺服器 %s：每 frame 平均 %.0f、p50 %d、p99 %d us（%d 格）" % [row[0], sum / times.size(), times[times.size() / 2], times[times.size() * 99 / 100], times.size()])
