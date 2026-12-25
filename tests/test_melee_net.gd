# 三人大亂鬥走真的網路（延遲、抖動、掉包），手機端和 main.gd 做一樣的事。分成幾段，可以同時跑：
#   -- three   三支手機打完整場，三邊和伺服器一致（道具開）
#   -- cpu     兩支手機加一台電腦打完整場（道具關）
#   -- drop    斷線接回、超時淘汰、剩下的人繼續打、同時斷線
extends "res://tests/test_rejoin.gd"

const Bot := preload("res://scripts/local/bot.gd")

func run() -> void:
	var part: String = OS.get_cmdline_user_args()[0]
	port += ["three", "cpu", "drop"].find(part) * 100
	OS.set_environment("NAIJIA_DATA", "user://test_melee_%s.json" % part)
	OS.set_environment("NAIJIA_SPECTATE", "off")
	for file in ["test_melee_%s.json" % part, "records.json", "records_melee.json"]:
		DirAccess.remove_absolute("user://" + file)
	server = node("srv")
	check(server.start_server(port, port + 1, "*") == OK, "伺服器啟動")
	server.pick_ms = 0  # 湊到就開打；選角在 test_pick.gd
	server.resume_ms = 800
	var people: Array = []
	for name in (["甲", "乙"] if part == "cpu" else ["甲", "乙", "丙"]):
		var c := await connect_client(name)
		var bot := []
		c.play = func() -> int:  # 每支手機用電腦的打法按鍵，座位可能每場不同
			if bot.is_empty() or bot[0].side != c.live.side:
				bot.assign([Bot.new("hard", people.find(c) + 1, c.live.side)])
			return bot[0].bits(c.live.session.sim)
		people.append(c)
	people[0].net.room_open.rpc_id(1, "melee", part != "cpu")
	await until(func(): return not people[1].me.rooms.is_empty())
	for c in people.slice(1):
		c.net.room_join.rpc_id(1, people[1].me.rooms[0].id)
	if part == "drop":
		await _drops(people)
	else:
		await _whole(people, part)
	print("failures=%d" % failures)
	quit(1 if failures else 0)

func _begin(people: Array, frame := 200) -> bool:
	for c in people:
		c.live = null
		c.ends.clear()
		c.suspends.clear()
		c.resumes.clear()
		c.notices.clear()
		c.net.room_ready.rpc_id(1, true)
	await until(func(): return people[0].me.room.get("problem", "?") == "")
	people[0].net.room_start.rpc_id(1)
	return await until(func(): return people.all(func(c): return c.live != null and c.live.session.frame >= frame), 20000)

func _seat(c: Client) -> int:
	return c.live.side

func _whole(people: Array, part: String) -> void:
	if part == "cpu":
		await until(func(): return people[0].me.room.get("members", []).size() == 2)
		people[0].net.room_cpu.rpc_id(1, "hard", "")
	else:
		await until(func(): return people[0].me.room.get("members", []).size() == 3)
	for c in people:
		c.relay.delay_ms = 40
		c.relay.jitter_ms = 20
		c.relay.loss = 0.05
	check(await _begin(people), "開打")
	var m := game()
	var stats := people.map(func(c): return c.live.session)
	check(await until(func(): return people.all(func(c): return not c.ends.is_empty()), 400000), "打完整場（%d tick，第 %d 回合結束）" % [m.match.frame, m.match.sim.round_no])
	check(people.all(func(c): return c.ends.back()[0] == m.match.sim.winner and c.ends.back()[1] == ""), "每支手機收到一樣的結果")
	check(m.match.resyncs == 0 and stats.all(func(s): return s.resyncs == 0 and s.max_depth <= 8), "整場 checksum 都和伺服器一致，沒有修正過")
	# 手機自己算到的最後狀態，補上晚到的輸入後要和伺服器相同
	var whole := true
	for s in stats:
		s.settle()
		var sim := Sim.new(m.chars, m.match.sim.item.seed)
		sim.freeze = Sim.INTRO_TICKS
		for f in mini(s.confirmed(), m.match.frame):
			var row: Array[int] = []
			for seat in 3:
				row.append(m.match.inputs[seat][f])
				whole = whole and (s.local[f] if seat == s.side else s.remotes[seat][f]) == row[seat]
			sim.step(row)
		whole = whole and m.match.frame - s.confirmed() < 30
	check(whole, "每支手機收到的每個按鍵都和伺服器一樣")
	for s in stats:
		print("  ", s.stats())
	check(await until(func(): return people[1].me.room.get("members", []).size() == people.size() and not people[1].me.room.fighting), "回到同一間房")
	if part == "cpu":
		check(server.melee_records._table.is_empty(), "有電腦不計戰績")
	else:
		var won: int = people.reduce(func(n, c): return n + server.melee_records.of(_id(c))[0], 0)
		check(server.melee_records._table.size() == 3 and won == int(m.match.sim.winner >= 0), "三個人各記一筆戰績")

func _id(c: Client) -> String:
	return Identity.player_id(c.net.identity.key())

func _drops(people: Array) -> void:
	var a: Client = people[0]
	var b: Client = people[1]
	var c: Client = people[2]
	await until(func(): return a.me.room.get("members", []).size() == 3)
	for x in people:
		x.relay.delay_ms = 20
		x.relay.jitter_ms = 10
		x.relay.loss = 0.03
	for items in [true, false]:
		var tag := "道具%s" % ("開" if items else "關")
		a.net.room_items.rpc_id(1, items)
		await until(func(): return a.me.room.get("items") == items)
		check(await _begin(people), "%s：開打" % tag)
		b.relay.cut = true
		check(await until(func(): return not a.suspends.is_empty() and not c.suspends.is_empty()), "%s：有人斷線，另外兩人都暫停" % tag)
		check(a.suspends.back()[0] == 1 << b.live.side and a.suspends.back()[2].size() == 3, "%s：知道是誰不在" % tag)
		await wait(1500)
		b.relay.cut = false
		check(await until(func(): return people.all(func(x): return not x.resumes.is_empty()), 12000), "%s：接回" % tag)
		if people.all(func(x): return not x.resumes.is_empty()):
			var sums := people.map(func(x): return [x.resumes.back().sum, x.resumes.back().info.frame])
			check(sums[0] == sums[1] and sums[1] == sums[2], "%s：接回後三邊狀態一致 %s" % [tag, sums[0]])
		await check_plays_on(tag, a, b)
		if items:
			await stop()
			await until(func(): return a.me.room.get("fighting") == false)

	# 接回之後再超時：只淘汰他，剩下兩人繼續
	server.hold_ms = 1200
	var out: int = b.live.side
	var ids := [_id(a), _id(b), _id(c)]
	a.resumes.clear()
	c.resumes.clear()
	b.relay.cut = true
	check(await until(func(): return not a.resumes.is_empty() and not c.resumes.is_empty(), 12000), "超時：剩下兩人接著打")
	check(a.ends.is_empty() and a.live.session.sim.fighters[out].gone and a.live.session.sim.checksum() == c.live.session.sim.checksum(), "超時的人被淘汰，兩邊狀態一致")
	var from: int = game().match.frame
	check(await until(func(): return not game().is_empty() and game().match.frame >= from + 200, 15000) and game().match.resyncs == 0, "剩下兩人繼續打，沒有狀態修正")
	b.relay.cut = false
	check(await until(func(): return b.live == null and b.notices.any(func(t): return "淘汰" in t) or not b.ends.is_empty(), 20000), "他連回來會知道自己被淘汰了")
	check(server._seat_of(ids[1]).is_empty() and server.lobby.size() == 3, "座位已經收掉，可以去玩別場")

	# 又一個人超時：最後一人獲勝，戰績記三筆
	c.relay.cut = true
	check(await until(func(): return not a.ends.is_empty(), 15000) and a.ends.back()[1] == "其他人都斷線了，判你勝", "只剩一個人，判他贏 %s" % [a.ends.map(func(e): return e.slice(0, 2))])
	check(server.melee_records.of(ids[0])[0] >= 1, "贏的人記一勝")
	check(server.melee_records.of(ids[1])[1] >= 1 and server.melee_records.of(ids[2])[1] >= 1, "斷線的兩人記敗")
	c.relay.cut = false
	check(await until(func(): return server.lobby.size() == 3 and a.me.get("room", {}).get("members", []).size() == 1, 20000), "斷線超時的人移出房間")

	# 三個人一起斷線
	for x in [b, c]:
		await until(func(): return not x.me.get("rooms", []).is_empty() and x.live == null)
		x.net.room_join.rpc_id(1, x.me.rooms[0].id)
	await until(func(): return a.me.room.members.size() == 3)
	check(await _begin(people, 100), "再開一場")
	for x in people:
		x.relay.cut = true
	check(await until(func(): return server.games.is_empty(), 20000), "三個人都斷線超時，整場收掉")
	check(server.rooms.rooms.is_empty() or await until(func(): return server.rooms.rooms.is_empty(), 12000), "房間也收掉")
