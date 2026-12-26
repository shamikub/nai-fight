# 在單一程序裡模擬「兩支或三支手機 + 伺服器」，中間的網路有延遲、抖動、掉包、斷訊。
# 亂數固定種子，每次結果相同。
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Rollback := preload("res://scripts/rollback.gd")
const Match := preload("res://scripts/match.gd")
const Bot := preload("res://scripts/local/bot.gd")
const Feed := preload("res://scripts/spectate_feed.gd")
const TICK := 1000.0 / 60.0
const FRAMES := 3600  # 每個情境打 60 秒

# 永遠不會結束、每個輸入都會影響狀態的模擬：任何一個 frame 用錯輸入都抓得到
class HashSim extends RefCounted:
	var h := 17
	var n := 0
	var winner := -2
	func step(inputs: Array[int]) -> void:
		for bits in inputs:
			h = (h * 1000003 + bits + 1) % 2147483647
		n += 1
	func save_state() -> Dictionary:
		return {"h": h, "n": n}
	func load_state(d: Dictionary) -> void:
		h = d.h
		n = d.n
	func checksum() -> int:  # 刻意和「對 save_state() 做雜湊」不同：連線層只能透過這個介面比對
		return h

var failures := 0
var rng := RandomNumberGenerator.new()
var queue := []  # [到達時間, 序號, Callable]
var serial := 0
var now := 0.0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1

# net: {delay: [每支手機的單程毫秒]（有幾個就是幾人）, bot: 哪個座位是伺服器上的電腦, jitter, loss, outage: [開始, 結束] 毫秒}
func post(net: Dictionary, client: int, reliable: bool, action: Callable) -> void:
	var delay: float = net.delay[client] + rng.randf_range(0.0, net.jitter)
	var out: Array = net.get("outage", [0, 0])
	var lost: bool = rng.randf() < net.loss or (client == 0 and now >= out[0] and now < out[1])
	if lost:
		if not reliable:
			return
		delay += 2.0 * net.delay[client] + 100.0  # 可靠通道：重送
		if client == 0 and now < out[1]:
			delay += out[1] - now
	serial += 1
	queue.append([now + delay, serial, action])

func deliver() -> void:
	queue.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	while not queue.is_empty() and queue[0][0] <= now:
		queue.pop_front()[2].call()

func simulate(net: Dictionary, seed_value: int, make: Callable, corrupt_at := -1) -> Dictionary:
	rng.seed = seed_value
	queue.clear()
	now = 0.0
	var seats: int = net.delay.size()
	var cpu: int = net.get("bot", -1)
	var server := Match.new(make.call(), seats, {cpu: Bot.new("hard", seed_value, cpu)} if cpu >= 0 else {})
	var people := range(seats).filter(func(i): return i != cpu)
	var clients := []
	var next := []
	var period := []
	var held := []
	var hold := []
	for i in seats:
		clients.append(Rollback.new(make.call(), i, 0, seats, [], [cpu] if cpu >= 0 else []) if i != cpu else null)
		next.append(net.get("late", 0.0) + 7.0 * i if i > 0 else 0.0)
		period.append(TICK * net.get("drift", 1.0) if i > 0 else TICK)
		held.append(0)
		hold.append(0)
	var done := false
	while not done and now < FRAMES * TICK * 2.0:
		deliver()
		for i in people:
			if now < next[i]:
				continue
			next[i] += period[i]
			var c = clients[i]
			if c.frame < FRAMES:
				if hold[i] <= 0:  # 像真人一樣，一組按鍵按住幾個 frame
					hold[i] = rng.randi_range(3, 20)
					held[i] = rng.randi_range(0, 255)
				if c.tick(held[i]):
					hold[i] -= 1
				if c.frame == corrupt_at and i == 0:
					_corrupt(c.sim)
					corrupt_at = -1
			var out: Array = c.outgoing()
			post(net, i, false, func():
				server.receive(i, out[0], out[1], out[2])
				for to in people:
					if to != i:
						var relay: Array = server.packet(i, to)
						post(net, to, false, func(): clients[to].receive(i, relay[0], relay[1], relay[2], out[3][to]))
				server.advance()
				if cpu >= 0:
					for to in people:
						var pressed: Array = server.packet(cpu, to)
						post(net, to, false, func(): clients[to].receive(cpu, pressed[0], pressed[1], pressed[2], 0))
				for side in people:
					_correct(net, server, clients, side))
			var report: Array = c.checksum_report()
			if not report.is_empty():
				post(net, i, true, func():
					server.report(i, report[0], report[1])
					_correct(net, server, clients, i))
		now += 1.0
		var settled: bool = people.all(func(i): return clients[i].frame == FRAMES and clients[i].confirmed() >= FRAMES)
		done = settled \
			and (server.frame >= FRAMES or server.sim.winner != -2) and queue.all(func(e): return e[0] > now + 1000.0)
		# 封包一直在送，所以佇列不會空；收齊輸入後再多跑 2 秒讓修正送達
		if not done and settled:
			if not net.has("_drain"):
				net._drain = now + 2000.0
			done = now >= net._drain
	net.erase("_drain")
	for i in people:
		clients[i].settle()
	# 對照組：不經過網路，直接把雙方的輸入照 frame 餵進一份全新的模擬
	var reference = make.call()
	var dropped := false  # 整場有沒有掉過道具
	for f in FRAMES:
		var all: Array[int] = []
		for i in seats:
			all.append(clients[i].local[f] if i != cpu else (server.inputs[i][f] if f < server.inputs[i].size() else 0))
		reference.step(all)
		dropped = dropped or reference is Sim and reference.item.phase > 0
	return {"clients": people.map(func(i): return clients[i]), "server": server, "reference": reference, "done": done, "dropped": dropped}

func _corrupt(sim) -> void:
	var d: Dictionary = sim.save_state()
	d.h += 1
	sim.load_state(d)

func _correct(net: Dictionary, server, clients: Array, side: int) -> void:
	var fix: Array = server.correction(side)
	if not fix.is_empty():
		post(net, side, true, func(): clients[side].resync(fix[0], fix[1]))

func report(name: String, r: Dictionary) -> void:
	for i in r.clients.size():
		var c = r.clients[i]
		var keys: Array = c.depths.keys()
		keys.sort()
		var histogram := " ".join(keys.map(func(d): return "%d:%d" % [d, c.depths[d]]))
		print("  %s 手機%d %s 分布[%s]" % [name, i, c.stats(), histogram])

func resyncs(r: Dictionary) -> int:
	return r.clients.reduce(func(sum, c): return sum + c.resyncs, 0)

func consistent(r: Dictionary) -> bool:
	var want: int = r.reference.checksum()
	# 客戶端停在 FRAMES，伺服器手上多了延遲中的輸入會多算 2 格，所以比它在 FRAMES 時的值
	var server_sum: int = r.server._sums[FRAMES] if r.server.frame >= FRAMES else r.server.sim.checksum()
	return r.done and r.clients.all(func(c): return c.sim.checksum() == want) \
		and server_sum == want

# 觀戰訊息是用範本拼的：八隻角色、單挑、雙人和三人，每個欄位都要和 snapshot() 一樣
func check_feed() -> void:
	var names := ['引"號\\', "換\n行"]
	var wrong := 0
	var seen := {}
	var phases := {}
	rng.seed = 21
	for i in 24:
		var a: String = Sim.CHARS[i % 8]
		var b: String = Sim.CHARS[(i + 3) % 8]
		var sim := Sim.new([a, b] if i < 8 else ([[a, b], [b, a]] if i < 16 else [a, b, Sim.CHARS[(i + 5) % 8]]), i)
		for t in 1500:
			sim.step(range(sim.fighters.size()).map(func(k): return rng.randi_range(0, 255) if t % (5 + k * 2) == 0 else 0))
			if t % 9 != 0:
				continue
			var want: Dictionary = sim.snapshot()
			for key in ["seed", "n", "wait"]:  # 之後會掉什麼不外流
				want.item.erase(key)
			phases[want.item.phase] = true
			for k in want.f.size():
				seen[want.f[k].move] = true
				for key in want.f[k].keys():
					if not key in Feed.INTS + Feed.PIXELS + Feed.CODES + ["move_t"]:
						want.f[k].erase(key)
			var got = JSON.parse_string(Feed.message(7, names, 2, sim, sim.winner))
			if got != JSON.parse_string(JSON.stringify({"m": 7, "names": names, "stage": 2, "s": want})):
				wrong += 1
	check(wrong == 0 and seen.size() > 8 and phases.size() == 3, "觀戰訊息和 snapshot() 一致（看過 %d 種招式）" % seen.size())
	var last = JSON.parse_string(Feed.message(7, names, 2, Sim.new(), 1, "對手離線"))
	check(last.end == "對手離線" and last.s.winner == 1, "結束訊息帶勝方和原因")

func _init() -> void:
	var cases := {
		"區網 5ms": {"delay": [5.0, 5.0], "jitter": 2.0, "loss": 0.0},
		"台灣寬頻 15ms": {"delay": [15.0, 15.0], "jitter": 5.0, "loss": 0.01},
		"行動網路 40ms": {"delay": [40.0, 40.0], "jitter": 25.0, "loss": 0.05},
		"兩邊不對稱 10/90ms": {"delay": [10.0, 90.0], "jitter": 15.0, "loss": 0.02},
		"很差 100ms 掉 20%": {"delay": [100.0, 100.0], "jitter": 50.0, "loss": 0.2},
		"斷訊 1.5 秒": {"delay": [30.0, 30.0], "jitter": 10.0, "loss": 0.02, "outage": [10000.0, 11500.0]},
		"三人 40ms": {"delay": [40.0, 40.0, 40.0], "jitter": 20.0, "loss": 0.05},
		"三人不對稱 10/60/90ms": {"delay": [10.0, 60.0, 90.0], "jitter": 15.0, "loss": 0.05},
		"三人斷訊 1.5 秒 + 時鐘差 1%": {"delay": [30.0, 30.0, 30.0], "jitter": 10.0, "loss": 0.02, "drift": 1.01, "outage": [10000.0, 11500.0]},
		"晚開始 + 時鐘差 1%": {"delay": [30.0, 30.0], "jitter": 10.0, "loss": 0.02, "late": 150.0, "drift": 1.01},
	}
	var seed_value := 1
	for name in cases:
		var r := simulate(cases[name], seed_value, func(): return HashSim.new())
		seed_value += 1
		report(name, r)
		check(consistent(r), "%s：每支手機和伺服器最後狀態一致" % name)
		check(resyncs(r) == 0, "%s：只靠回滾就一致，不需伺服器修正" % name)
		check(r.clients.all(func(c): return c.max_depth <= Rollback.MAX_ROLLBACK), "%s：回滾不超過 8 格" % name)

	var r := simulate(cases["行動網路 40ms"], 99, func(): return HashSim.new(), 1000)
	report("故意改壞手機0的狀態", r)
	check(r.clients[0].resyncs >= 1, "checksum 不一致時伺服器下發完整狀態")
	check(r.clients[0].resyncs <= 2 and r.clients[1].resyncs == 0, "只修正出問題的那一方，不會一直重送")
	check(consistent(r), "修正後兩端狀態一致")

	r = simulate(cases["行動網路 40ms"], 7, func(): return Sim.new())
	report("實際對戰規則", r)
	check(consistent(r) and resyncs(r) == 0, "用 sim.gd 打完，三方狀態一致")

	# 雙人換角：多局亂數輸入（含換人），掉包與回滾下三方仍一致
	var swaps := 0
	for k in 3:
		var net_case: String = ["台灣寬頻 15ms", "行動網路 40ms", "很差 100ms 掉 20%"][k]
		r = simulate(cases[net_case], 31 + k, func(): return Sim.new([["xiao", "wa"], ["dan", "shu"]]))
		report("雙人換角 " + net_case, r)
		check(consistent(r) and resyncs(r) == 0, "雙人換角（%s）：三方狀態一致" % net_case)
		for f in r.reference.fighters:
			swaps += int(f.slot == 1 or f.swap_cd > 0 or f.bench_hp < Sim.MAX_HP)
	check(swaps > 0, "雙人換角的局裡真的換過人")

	# 三人大亂鬥：道具開和關、三個真人或補一台電腦，都要和伺服器一致
	var grabbed := 0
	var cases3 := [["行動網路", 0, -1], ["行動網路", 9, -1], ["很差", 5, -1], ["補電腦", 0, 1], ["補電腦", 9, 2]]
	for k in cases3.size():
		var c: Array = cases3[k]
		var bad: bool = c[0] == "很差"
		r = simulate({"delay": [90.0, 90.0, 90.0] if bad else [40.0, 40.0, 40.0], "jitter": 40.0 if bad else 25.0, "loss": 0.15 if bad else 0.05, "bot": c[2]},
			50 + k, func(): return Sim.new(["shu", "wa", "dan"], c[1]))
		var title := "三人大亂鬥 %s，道具%s" % [c[0], "開" if c[1] else "關"]
		report(title, r)
		check(consistent(r) and resyncs(r) == 0, title + "：每支手機和伺服器一致")
		grabbed += int(r.dropped)
	check(grabbed == 3, "開道具的三場都真的掉過道具")

	var m := Match.new(HashSim.new())
	m.receive(0, 2, PackedByteArray([5, 5]), PackedInt32Array([2, 2]))
	m.receive(0, 2, PackedByteArray([9, 9, 6]), PackedInt32Array([2, 2]))
	check(m.inputs[0] == PackedByteArray([0, 0, 5, 5, 6]), "伺服器收過的輸入不能事後改掉")

	var s := Sim.new()
	for i in 40:
		s.step([Sim.RIGHT, Sim.LEFT | (Sim.PUNCH if i > 30 else 0)])
	var saved: Dictionary = s.save_state()
	var other := Sim.new()
	other.load_state(saved)
	for i in 100:
		s.step([Sim.KICK, Sim.PUNCH])
		other.step([Sim.KICK, Sim.PUNCH])
	check(s.checksum() == other.checksum(), "sim 存讀狀態後結果一致")
	check(saved != s.save_state(), "存下的狀態不會被之後的 step 改到")

	check_feed()
	var Net := preload("res://scripts/net.gd")
	var count: int = preload("res://scripts/ui/emote.gd").TEXTS.size()
	check(Net.emote_allowed(0, -Net.EMOTE_GAP_MS, 0), "嗆聲：開局第一次放行")
	check(not Net.emote_allowed(0, 1000, 1000 + Net.EMOTE_GAP_MS - 1), "嗆聲：限頻時間內擋掉")
	check(Net.emote_allowed(count - 1, 1000, 1000 + Net.EMOTE_GAP_MS), "嗆聲：時間到就能再嗆")
	check(not Net.emote_allowed(-1, 0, 99999) and not Net.emote_allowed(count, 0, 99999), "嗆聲：不存在的台詞擋掉")

	print("failures=%d" % failures)
	quit(1 if failures else 0)
