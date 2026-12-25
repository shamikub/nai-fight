# 對戰房間：房間規則，以及一台伺服器加四個客戶端走真的網路的開房、加入、準備、補電腦、開打、打完再來一場。
# 加 -- --mixed：手機（UDP）和瀏覽器（WebSocket）混在同一間房。
extends "res://tests/test_lobby.gd"

const Sim := preload("res://scripts/sim.gd")
const Rooms := preload("res://scripts/rooms.gd")

func rules() -> void:
	var r := Rooms.new()
	var id: int = r.open("a", "melee", true).id
	var room: Dictionary = r.rooms[id]
	check(r.open("a", "solo", true).is_empty() and not r.join(id, "a").is_empty() and r.open("z", "duo", true).is_empty(), "一個人只能在一間房，只有單挑和大亂鬥")
	check(r.start("a").is_empty(), "一個人不能開打")
	r.join(id, "b")
	check(r.start("a").is_empty() and r.set_ready("b", true) and r.start("a").is_empty(), "兩個人、沒補電腦，大亂鬥還不能開")
	check(not r.set_cpu("b", "hard", "") and not r.set_cpu("a", "boss", "") and not r.set_cpu("a", "easy", "nobody"), "只有房主能補電腦，等級和角色要存在")
	check(r.set_cpu("a", "hard", "dan") and r.start("a") == room, "兩個真人加電腦，準備好就能開")
	check(r.start("b").is_empty(), "只有房主能開始")
	check(not r.set_items("b", false) and r.set_items("a", false) and room.ready.is_empty() and r.start("a").is_empty(), "房主改道具，大家的準備取消")
	r.set_ready("b", true)
	check(r.set_items("a", false) == false and room.ready.has("b"), "道具沒變就不取消準備")
	check(r.join(id, "c") == "" and room.cpu.is_empty() and r.start("a").is_empty(), "真人來了，電腦讓位，而且他要先準備")
	check(not r.join(id, "d").is_empty() and not r.join(99, "d").is_empty(), "滿了、不存在的房進不去")
	check(not r.set_cpu("a", "easy", ""), "滿三個真人就不能補電腦")
	r.set_ready("c", true)
	check(r.start("a") == room, "三個人都準備好就能開")
	room.match = 7
	check(not r.set_items("a", true) and not r.set_ready("b", false) and not r.set_cpu("a", "", "") and r.start("a").is_empty(), "對戰中不能改設定")
	r.leave("c")
	check(not r.join(id, "d").is_empty(), "開打後不能中途加入")
	r.result(id, [])
	check(room.match == 0 and room.ready.is_empty() and room.members == ["a", "b"], "打完回到房間，重新準備")
	r.set_ready("b", true)
	r.leave("a")
	check(room.members == ["b"] and room.ready.is_empty() and r.set_items("b", true), "房主離開，下一位接手")
	r.result(id, ["b"])
	check(r.rooms.is_empty(), "沒人了就關房")
	var duel: Dictionary = r.open("a", "solo", true)
	check(not r.set_cpu("a", "easy", ""), "單挑房不補電腦")
	r.join(duel.id, "b")
	r.set_ready("b", true)
	check(r.start("a") == duel, "單挑兩個人就能開")

func room_of(c: Client) -> Dictionary:
	return c.me.get("room", {})

func who(c: Client) -> Array:
	return room_of(c).get("members", []).map(func(m): return m.name)

func ready_of(c: Client) -> Array:
	return room_of(c).get("members", []).map(func(m): return m.ready)

func current() -> Dictionary:
	return server.games.values()[0] if not server.games.is_empty() else {}

func run() -> void:
	rules()
	OS.set_environment("NAIJIA_DATA", "user://test_room_players.json")
	for file in ["test_room_players.json", "records.json", "records_melee.json"]:
		DirAccess.remove_absolute("user://" + file)
	server = node("srv")
	check(server.start_server(port, port + 1 if mixed else 0, "127.0.0.1") == OK, "伺服器啟動")
	server.pick_ms = 0  # 湊到就開打；選角在 test_pick.gd
	var a := await connect_client("甲", "xiao")
	var b := await connect_client("乙", "wa")
	var c := await connect_client("丙", "dan")
	var d := await connect_client("丁", "shu")
	var all := [a, b, c, d]

	# 開房、列表、加入
	b.net.invite_player.rpc_id(1, a.id(), "solo")
	await until(func(): return not a.invite().is_empty())
	a.net.room_open.rpc_id(1, "melee", true)
	check(await until(func(): return who(a) == ["甲"] and b.invite().is_empty()), "開房，原本的邀請取消")
	check(await until(func(): return d.me.rooms.size() == 1), "大廳看得到房間")
	var row: Dictionary = d.me.rooms[0]
	check(row.host == "甲" and row.size == 1 and row.seats == 3 and row.mode == "melee" and row.items and d.sees("甲")[7], "列表有房主、人數、模式、道具 %s" % [row])
	var id: int = row.id
	b.net.room_join.rpc_id(1, id)
	check(await until(func(): return who(a) == ["甲", "乙"] and who(b) == who(a)), "點了就進房")
	check(room_of(b).members[1].char == "wa" and room_of(b).members[1].me and room_of(b).members[0].host and ready_of(b) == [true, false], "房內看得到角色、房主、準備狀態")
	d.net.invite_player.rpc_id(1, a.id(), "solo")
	check(await until(func(): return d.notices.has("對方忙線中")), "房裡的人不能被邀請")
	a.net.invite_player.rpc_id(1, d.id(), "solo")
	a.net.find_match.rpc_id(1, true)
	a.net.ring_open.rpc_id(1)
	a.net.room_open.rpc_id(1, "solo", true)
	check(await until(func(): return a.notices.count("請先離開房間") == 4) and server.rings.rings.is_empty(), "房裡的人不能邀請、配對、開擂台")

	# 準備、改道具、換角色
	a.net.room_start.rpc_id(1)
	check(await until(func(): return a.notices.has("還差一個人，也可以補電腦")), "人不夠不能開，告訴房主原因")
	b.net.room_ready.rpc_id(1, true)
	check(await until(func(): return ready_of(a) == [true, true]), "準備好了大家都看得到")
	b.net.room_items.rpc_id(1, false)
	b.net.room_cpu.rpc_id(1, "hard", "")
	b.net.room_start.rpc_id(1)
	await settle()
	check(room_of(a).items and room_of(a).cpu.is_empty() and server.games.is_empty(), "不是房主不能改、不能開始")
	a.net.room_items.rpc_id(1, false)
	check(await until(func(): return not room_of(b).items and ready_of(b) == [true, false]), "房主改道具，準備取消")
	b.net.room_ready.rpc_id(1, true)
	await until(func(): return ready_of(a) == [true, true])
	b.net.set_character.rpc_id(1, "ba")
	check(await until(func(): return room_of(a).members[1].char == "ba" and ready_of(a) == [true, false]), "換角色要重新準備")
	b.net.room_ready.rpc_id(1, true)

	# 補電腦、開打
	a.net.room_cpu.rpc_id(1, "easy", "shi")
	check(await until(func(): return room_of(b).cpu == {"level": "easy", "char": "shi"} and room_of(b).problem == ""), "補了電腦，大家都看得到")
	a.net.room_start.rpc_id(1)
	check(await until(func(): return a.starts.size() == 1 and b.starts.size() == 1), "兩個真人加電腦開打")
	var m := current()
	var cpu: int = m.cpu[0]
	check(m.names[cpu].ends_with("（電腦）"), "名字旁標電腦：%s" % [m.names])
	check(m.chars[cpu] == "shi" and m.match.bots[cpu]._name == "easy" and a.names == m.names and a.items == 0, "電腦的角色、等級、道具開關照房間的設定")
	check(await until(func(): return d.me.rooms[0].fighting), "列表標出對戰中")
	d.net.room_join.rpc_id(1, id)
	check(await until(func(): return d.notices.has("這間房正在對戰，打完才能進去")), "開打後不能中途加入")
	server._finish(m, m.peers.find(a.id()), "")
	check(await until(func(): return a.ends.size() == 1 and room_of(a).get("fighting", true) == false and who(b) == ["甲", "乙"]), "打完回到同一間房")
	check(server.rematches.is_empty() and server.melee_records._table.is_empty() and server.records._table.is_empty(), "有電腦的場次不計入戰績")
	check(ready_of(a) == [true, false] and room_of(a).cpu.level == "easy", "重新準備，電腦還在")

	# 真人進來，電腦讓位
	c.net.room_join.rpc_id(1, id)
	check(await until(func(): return who(a) == ["甲", "乙", "丙"] and room_of(a).cpu.is_empty()), "真人進房，電腦讓位")
	d.net.room_join.rpc_id(1, id)
	check(await until(func(): return d.notices.has("這間房滿了（3 人）")), "滿房進不去")
	b.net.room_ready.rpc_id(1, true)
	c.net.room_ready.rpc_id(1, true)
	await until(func(): return room_of(a).problem == "")
	a.net.room_start.rpc_id(1)
	check(await until(func(): return c.starts.size() == 1), "直接再來一場")
	m = current()
	check(m.cpu.is_empty() and m.peers.size() == 3, "三個真人")
	var winner: int = m.peers.find(c.id())
	server._finish(m, winner, "")
	check(await until(func(): return room_of(a).members.map(func(x): return x.records) == [[0, 1, 0], [0, 1, 0], [1, 0, 0]]) and a.sees("丙")[5] == [0, 0, 0], "大亂鬥戰績和單挑分開記")

	# 座位會洗牌
	var firsts := {}
	for k in 12:
		b.net.room_ready.rpc_id(1, true)
		c.net.room_ready.rpc_id(1, true)
		await until(func(): return room_of(a).problem == "")
		a.net.room_start.rpc_id(1)
		await until(func(): return not current().is_empty())
		firsts[current().names[0]] = true
		server._finish(current(), -1, "")
		await until(func(): return room_of(a).get("problem", "") == "還有人沒準備好" and not room_of(a).fighting)
	check(firsts.size() > 1, "座位每場重排，房主不會每次站同一邊 %s" % [firsts.keys()])

	# 房主離開、離線
	a.net.room_leave.rpc_id(1)
	check(await until(func(): return who(b) == ["乙", "丙"] and room_of(b).members[0].host and room_of(a).is_empty()), "房主離開，下一位接手")
	b.net.leave()
	check(await until(func(): return who(c) == ["丙"], 12000), "房主離線也一樣")
	c.net.room_leave.rpc_id(1)
	check(await until(func(): return d.me.rooms.is_empty() and server.rooms.rooms.is_empty()), "沒人就關房")

	# 單挑房
	c.net.room_open.rpc_id(1, "solo", false)
	await until(func(): return not d.me.rooms.is_empty())
	d.net.room_join.rpc_id(1, d.me.rooms[0].id)
	await until(func(): return who(c).size() == 2)
	d.net.room_ready.rpc_id(1, true)
	await until(func(): return room_of(c).problem == "")
	c.net.room_start.rpc_id(1)
	check(await until(func(): return d.starts.size() == 1), "單挑房開打")
	server._finish(current(), 0, "")
	check(await until(func(): return who(d) == ["丙", "丁"] and d.sees("丙")[5] == [1, 0, 0]), "單挑房照一般戰績記")

	# 打到一半有人離線超時：單挑判輸，離線的人移出房間
	server.hold_ms = 300
	d.net.room_ready.rpc_id(1, true)
	await until(func(): return room_of(c).problem == "")
	c.net.room_start.rpc_id(1)
	await until(func(): return d.starts.size() == 2)
	server.matches[c.id()].seen.fill(Time.get_ticks_msec() + 60000)
	d.net.leave()
	check(await until(func(): return c.ends.back() == [0, "對手斷線超過時間，判你勝"] and who(c) == ["丙"], 15000), "斷線超時判輸，離線的人移出房間")

	print("failures=%d" % failures)
	quit(1 if failures else 0)
