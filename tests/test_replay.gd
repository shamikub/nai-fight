# 精彩重播：兩支沒有畫面的手機透過中繼打完整場（和 test_rejoin.gd 同一套），邊打邊記。
# 對照組是伺服器：用伺服器最後的完整輸入從頭重算，每個 frame 的 checksum 就是當時確定的狀態。
extends "res://tests/test_rejoin.gd"

const Recorder := preload("res://scripts/replay/recorder.gd")
const Playback := preload("res://scripts/replay/playback.gd")
const Bot := preload("res://scripts/local/bot.gd")

class Phone:
	extends "res://tests/test_rejoin.gd".Client
	var recorder: RefCounted
	var last_memory := 0

	# 和 main.gd 的掛鉤一樣
	func wire() -> void:
		super()
		net.match_started.connect(func(_s, _c, _st, _items): recorder = load("res://scripts/replay/recorder.gd").new(live.session.sim.save_state()))
		net.match_resumed.connect(func(info): recorder.restart(info.frame, info.state))
		# 要排在 super 的處理之前拿到 session，所以重接
		for hook in net.state_corrected.get_connections():
			net.state_corrected.disconnect(hook.callable)
		net.state_corrected.connect(func(at, state):
			if live != null:
				recorder.follow(live.session)
				if at >= 0 and at <= live.session.local.size():
					recorder.corrected(at, state)
				live.session.resync(at, state)
				corrections += 1)
		for hook in net.match_ended.get_connections():
			net.match_ended.disconnect(hook.callable)
		net.match_ended.connect(func(w, reason, state):
			if live != null:
				recorder.finish(live.session, state, reason.is_empty())
			ends.append([w, reason, state])
			live = null)

	var corrections := 0

	# 雙人模式裡偶爾換人
	func bits() -> int:
		if live.session.sim.duo() and live.session.frame % 400 >= 300 and live.session.frame % 400 < 303:
			return Sim.SWAP
		return super()

	func tick() -> void:
		super()
		if live != null and recorder != null and net.match_live:
			recorder.follow(live.session)

func connect_phone(nickname: String) -> Client:
	var c := Phone.new()
	count += 1
	c.nickname = nickname
	c.net = node("c%d" % count)
	c.net.identity = key(nickname)
	c.relay = Relay.new()
	c.relay.listen(port + 10 + count, port)
	relays.append(c.relay)
	c.address = "127.0.0.1"
	c.port = c.relay.port
	c.wire()
	clients.append(c)
	c.join()
	check(await until(func(): return c.me.get("id", 0) != 0), "%s 連上" % nickname)
	return c

var _match: RefCounted   # 伺服器上這一場
var _initial: Dictionary
var _items_seen := 0

func begin(a: Client, b: Client, mode := "solo") -> void:
	await start(a, b, mode, 30)
	_match = game().match
	_initial = _match.sim.save_state()

# 伺服器的每個 frame 的 checksum。用最後的完整輸入重算（frame 0 起的狀態和開場相同）
func reference(mode_chars: Array) -> Array:
	var sim := Sim.new(mode_chars, _initial.item.seed)
	sim.freeze = Sim.INTRO_TICKS
	var sums: Array = [sim.checksum()]
	for f in _match.frame:
		var both: Array[int] = [_match.inputs[0][f], _match.inputs[1][f]]
		sim.step(both)
		_items_seen += int(sim.item.phase == 1 and sim.item.t == Sim.ITEM_BEAM)
		sums.append(sim.checksum())
	check(sim.checksum() == _match.sim.checksum(), "對照組和伺服器最後狀態相同")
	return sums

# 每個片段逐格重播，checksum 要和伺服器當時的相同
func check_clips(label: String, phone: Client, sums: Array, want_final := true) -> Array:
	var clips: Array = phone.recorder.clips()
	check(clips.size() >= 1 and clips.size() <= Recorder.MAX_CLIPS, "%s %s：%d 段 %s" % [label, phone.nickname, clips.size(), clips.map(func(c): return "%s[%d-%d]" % [c.title, c.start, c.end])])
	var frames := 0
	var wrong := 0
	var longest := 0
	for k in clips.size():
		var c: Dictionary = clips[k]
		var seg: Dictionary = phone.recorder.segments[c.seg]
		var play := Playback.new(seg, c)
		var ticks := 0
		while not play.done and ticks < 1000:
			if play.sim.checksum() != sums[play.frame]:
				wrong += 1
			play.tick()
			ticks += 1
		frames += c.end - c.start
		longest = maxi(longest, ticks)
		if k > 0 and clips[k - 1].seg == c.seg and c.start < clips[k - 1].end:
			wrong += 1
		check(c.end - c.start <= Recorder.MAX_LEN and ticks <= 362, "%s：片段長度 %d 格，播 %.1f 秒" % [label, c.end - c.start, ticks / 60.0])
	check(wrong == 0 and frames > 0, "%s %s：重播 %d 格，checksum 和伺服器一致、不重疊（不符 %d）" % [label, phone.nickname, frames, wrong])
	if want_final:
		check(clips.any(func(c): return c.final and "K.O." in c.title), "%s %s：有決勝 K.O." % [label, phone.nickname])
	return clips

func finish_match(a: Client, b: Client) -> void:
	check(await until(func(): return not a.ends.is_empty() and not b.ends.is_empty(), 150000), "打完")
	await wait(200)

func run() -> void:
	OS.set_environment("NAIJIA_DATA", "user://test_replay_players.json")
	OS.set_environment("NAIJIA_SPECTATE", "off")
	DirAccess.remove_absolute("user://test_replay_players.json")
	server = node("srv")
	check(server.start_server(port, port + 1, "*") == OK, "伺服器啟動")
	server.pick_ms = 0  # 湊到就開打；選角在 test_pick.gd
	server.resume_ms = 800
	test_picking()
	test_melee()
	var a := await connect_phone("甲")
	var b := await connect_phone("乙")

	print("== 正常網路")
	await begin(a, b)
	await finish_match(a, b)
	var sums := reference(["xiao", "xiao"])
	check_clips("正常", a, sums)
	check_clips("正常", b, sums)
	var full: int = a.recorder.segments[-1].end
	check(full == _match.frame, "紀錄到最後一格 %d/%d" % [full, _match.frame])
	print("  紀錄 %d frame、%.1f KB" % [full, a.recorder.memory_bytes() / 1024.0])

	print("== 爛網路（延遲、抖動、掉包）")
	for c in [a, b]:
		c.relay.delay_ms = 60
		c.relay.jitter_ms = 30
		c.relay.loss = 0.08
	await begin(a, b)
	await finish_match(a, b)
	sums = reference(["xiao", "xiao"])
	check_clips("爛網路", a, sums)
	check_clips("爛網路", b, sums)
	for c in [a, b]:
		c.relay.delay_ms = 0
		c.relay.jitter_ms = 0
		c.relay.loss = 0.0

	print("== 斷線接回")
	await begin(a, b)
	await until(func(): return a.live.session.sim.item.phase != 0, 20000)  # 道具預告中斷線
	b.relay.cut = true
	await wait(3000)
	b.relay.cut = false
	check(await until(func(): return not a.resumes.is_empty() and not b.resumes.is_empty(), 12000), "接回")
	check(a.resumes.back().info.state.item.phase != 0 and a.resumes.back().sum == b.resumes.back().sum, "場上有道具時接回，雙方一致")
	await finish_match(a, b)
	sums = reference(["xiao", "xiao"])
	check(a.recorder.segments.size() == 2 and b.recorder.segments.size() == 2, "紀錄分成兩段")
	check(a.recorder.segments[0].end > 300, "斷線前的紀錄保留 %d 格" % a.recorder.segments[0].end)
	check_clips("接回", a, sums)
	check_clips("接回", b, sums)

	print("== 伺服器修正（畫面上的預測算錯）")
	await begin(a, b)
	await until(func(): return a.live.session.frame > 400, 20000)
	a.live.session.sim.fighters[1].hp -= 7
	check(await until(func(): return a.corrections > 0, 8000), "收到修正")
	await finish_match(a, b)
	sums = reference(["xiao", "xiao"])
	print("  紀錄段落 %s" % [a.recorder.segments.map(func(s): return [s.base, s.end])])
	check_clips("修正", a, sums)

	print("== 伺服器修正（紀錄本身也算錯）")
	await begin(a, b)
	await until(func(): return a.live.session.frame > 400, 20000)
	var before: int = a.corrections
	a.live.session.sim.fighters[1].hp -= 7
	a.recorder._sim.fighters[1].hp -= 7
	var broken_at: int = a.recorder.frame()
	check(await until(func(): return a.corrections > before, 8000), "收到修正")
	await finish_match(a, b)
	sums = reference(["xiao", "xiao"])
	check(a.recorder.segments.size() == 2 and a.recorder.segments[0].end <= broken_at, "算錯之後的紀錄丟掉（留到 %d，出錯在 %d）" % [a.recorder.segments[0].end if a.recorder.segments.size() == 2 else -1, broken_at])
	check_clips("紀錄算錯", a, sums)

	print("== 雙人換角")
	await begin(a, b, "duo")
	await finish_match(a, b)
	var sim_chars: Array = _initial.teams
	sums = reference(sim_chars)
	check_clips("雙人", a, sums)
	check_clips("雙人", b, sums)

	print("== 結尾幾格沒收到對手輸入")
	await begin(a, b)
	await until(func(): return a.live.session.frame > 300, 20000)
	test_missing_tail(a.recorder)

	print("== 對手直接離線")
	await stop()
	await begin(a, b)
	b.net.leave()
	clients.erase(b)
	check(await until(func(): return not a.ends.is_empty(), 30000), "斷線判決")
	check(a.ends[0][1] != "" and a.recorder.clips().is_empty(), "沒打出東西：沒有片段（不顯示按鈕）")

	check(_items_seen > 0, "重播對照的對戰裡掉過 %d 個道具" % _items_seen)
	print("failures=%d" % failures)
	quit(1 if failures else 0)

# 結束時手上少了最後幾格：對得上伺服器才補，對不上只接伺服器的最後一格
func test_missing_tail(_unused: RefCounted) -> void:
	var sim := Sim.new(["xiao", "xiao"])
	sim.fighters[1].x = sim.fighters[0].x + 100 * Sim.SUB
	sim.fighters[1].hp = 5
	sim.rounds_to_win = 1
	for guess_right in [true, false]:
		var session := preload("res://scripts/rollback.gd").new(_clone(sim), 0)
		var server_sim := _clone(sim)
		var rec := Recorder.new(sim.save_state())
		var theirs := 0 if guess_right else Sim.DOWN  # 沒收到的那幾格，對手其實按著格擋
		var f := 0
		while server_sim.winner == -2 and f < 200:
			var mine: int = session.local[f] if f < session.local.size() else 0
			var both: Array[int] = [mine, 0 if f < 2 else theirs]
			session.tick(Sim.PUNCH if f % 20 < 3 else 0)
			server_sim.step(both)
			if f < 2 or guess_right:
				session.receive(1, f, PackedByteArray([0]), session.local.size(), 0)
			f += 1
			rec.follow(session)
		if not guess_right:
			server_sim.fighters[1].hp = 0  # 伺服器的結果和本機猜的不同
			server_sim.fighters[1].act = "knockdown"
			server_sim.winner = 0
		var known: int = rec.frame()
		rec.finish(session, server_sim.save_state(), true)
		var seg: Dictionary = rec.segments[0]
		if guess_right:
			check(seg.final.is_empty() and seg.end >= known and rec._sim.checksum() == server_sim.checksum(), "猜對：補上結尾")
		else:
			check(seg.end == known and not seg.final.is_empty() and rec._sim.checksum() == server_sim.checksum(),
				"猜錯：不補猜的格子，只接伺服器最後一格")
		check(rec.clips().any(func(c): return c.final), "%s：決勝 K.O. 還在" % ("猜對" if guess_right else "猜錯"))

func _clone(sim: RefCounted) -> RefCounted:
	var out := Sim.new(sim.chars)
	out.load_state(sim.save_state())
	return out

# 挑片段的規則：太普通的不選、重疊的合併、最多三段
func test_picking() -> void:
	var rec := Recorder.new(Sim.new(["xiao", "wa"]).save_state())
	var idle: Array[int] = [0, 0]
	for f in 3000:
		rec._step(idle)
	check(rec.clips().is_empty(), "什麼都沒發生：沒有片段")
	var events: Array = rec.segments[0].events
	events.append({"type": "combo", "by": 0, "start": 500, "at": 520, "hits": 3, "damage": 30})
	check(rec.clips().is_empty(), "三下的小連段不選")
	events.clear()
	events.append({"type": "combo", "by": 0, "start": 500, "at": 560, "hits": 7, "damage": 80})
	events.append({"type": "ko", "by": 0, "start": 570, "at": 570, "ult": true, "final": true})
	var clips := rec.clips()
	check(clips.size() == 1 and clips[0].title == "必殺 K.O.・7 連擊" and clips[0].end - clips[0].start <= Recorder.KO_LEN,
		"重疊的合併成一段：%s" % [clips.map(func(c): return c.title)])
	events.append({"type": "ult", "by": 1, "start": 1200, "at": 1200, "damage": 50})
	events.append({"type": "comeback", "by": 1, "start": 1900, "at": 1900})
	events.append({"type": "ko", "by": 1, "start": 2600, "at": 2600, "ult": false, "final": false})
	clips = rec.clips()
	check(clips.size() == Recorder.MAX_CLIPS and clips[0].start < clips[1].start and clips[1].start < clips[2].start,
		"最多三段、照時間排：%s" % [clips.map(func(c): return c.title)])

# 三人大亂鬥：三台電腦打完整場，每段重播逐格和當時相同，標的是真的打倒人的那一個
func test_melee() -> void:
	var rng := RandomNumberGenerator.new()
	for g in 4:
		rng.seed = g
		var sim := Sim.new([Sim.CHARS[g], Sim.CHARS[(g + 3) % 8], Sim.CHARS[(g + 5) % 8]], g + 1 if g % 2 else 0)
		var bots := range(3).map(func(i): return Bot.new("hard", g * 3 + i + 1, i))
		var rec := Recorder.new(sim.save_state())
		var sums := [sim.checksum()]
		var downs := {}  # 倒下的 frame -> 打倒他的人
		while sim.winner == -2 and sums.size() < 30000:
			var keys: Array[int] = []
			for b in bots:
				keys.append(b.bits(sim))
			var before: Array = sim.fighters.map(func(f): return f.hp)
			sim.step(keys)
			rec._step(keys)
			sums.append(sim.checksum())
			for i in 3:
				if before[i] > 0 and sim.fighters[i].hp <= 0:
					downs[sums.size() - 1] = [i, sim.fighters[i].by]
		var clips: Array = rec.clips()
		var wrong := 0
		var frames := 0
		for c in clips:
			var play := Playback.new(rec.segments[c.seg], c)
			while not play.done:
				wrong += int(play.sim.checksum() != sums[play.frame])
				frames += 1
				play.tick()
		var kos: Array = rec.segments[0].events.filter(func(e): return e.type == "ko")
		var named: bool = kos.all(func(e): return downs.values().any(func(d): return d[1] == e.by) and (downs.has(e.at) or downs.has(e.at + 1)))
		check(clips.size() >= 1 and wrong == 0 and named and not kos.is_empty(), "三人大亂鬥第 %d 場：%d 段重播 %d 格都和當時相同（不符 %d），%d 個 K.O. 都標對人 %s" % [
			g + 1, clips.size(), frames, wrong, kos.size(), clips.map(func(c): return c.title)])
