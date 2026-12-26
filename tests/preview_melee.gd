# 房間和三人大亂鬥的畫面驗收：大廳房間列表、房間頁、對打、三人同一隻、有人倒下、斷線、結算。需要畫面：
#   xvfb-run -a -s "-screen 0 2400x1080x24" godot --path . --rendering-driver opengl3 --audio-driver Dummy --script tests/preview_melee.gd -- 輸出目錄 [寬x高]
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Bot := preload("res://scripts/local/bot.gd")
const Feed := preload("res://scripts/spectate_feed.gd")
const SpriteAtlas := preload("res://scripts/sprite_atlas.gd")
const NAMES := ["小明", "阿奶愛吃布丁", "奶霸（電腦）"]

var dir := ""
var main: Node

func _init() -> void:
	_go.call_deferred()

func _go() -> void:
	var args := OS.get_cmdline_user_args()
	dir = args[0]
	DirAccess.make_dir_recursive_absolute(dir)
	var size := (args[1] if args.size() > 1 else "1280x720").split("x")
	root.size = Vector2i(int(size[0]), int(size[1]))
	main = load("res://main.tscn").instantiate()
	main.signed_in = true  # 不測登入
	root.add_child(main)
	main._server = ""  # 不連線
	await _frames(20)
	main._fit()
	await _rooms()
	await _fights()
	main.queue_free()
	await _frames(5)
	quit()

func _member(name: String, code: String, me: bool, host: bool, ready: bool, record: Array) -> Dictionary:
	return {"name": name, "tag": "aa11bb", "me": me, "host": host, "char": code, "avatar": code, "ready": ready or host, "records": record}

func _rooms() -> void:
	main._open("lobby")
	var rows := [{"id": 1, "host": "小明", "size": 2, "seats": 3, "cpu": true, "mode": "melee", "items": true, "full": false, "fighting": false},
		{"id": 2, "host": "阿奶愛吃布丁", "size": 2, "seats": 2, "cpu": false, "mode": "solo", "items": false, "full": true, "fighting": true},
		{"id": 3, "host": "丙", "size": 3, "seats": 3, "cpu": false, "mode": "melee", "items": true, "full": true, "fighting": false}]
	main.pages.lobby.update([[1, "甲", "aa11bb", false, "xiao", [12, 3, 1], false, false], [2, "乙", "ab12cd", false, "wa", [3, 1, 0], false, true]],
		{"id": 1, "avatar": "xiao", "char": "xiao", "partner": "wa", "waiting": false, "invite": {}, "rooms": rows})
	main.pages.lobby.show_tab(2)
	await _shot("lobby_rooms")
	var room := {"id": 1, "host": "小明", "size": 2, "seats": 3, "mode": "melee", "items": true, "full": false, "fighting": false, "cpu": {},
		"members": [_member("小明", "xiao", true, true, true, [4, 2, 0]), _member("阿奶愛吃布丁", "wa", false, false, false, [0, 1, 0])], "problem": "還差一個人，也可以補電腦"}
	main._apply_room(room)
	await _shot("room_host")
	room.cpu = {"level": "hard", "char": "ba"}
	room.members[1].ready = true
	room.problem = ""
	main._apply_room(room)
	main.pages.room._for_cpu = true
	main.pages.room._refresh()
	await _shot("room_cpu")
	room.cpu = {}
	room.members = [_member("阿奶愛吃布丁", "wa", false, true, true, [0, 1, 0]), _member("小明", "xiao", true, false, false, [4, 2, 0]), _member("丙", "gema", false, false, true, [1, 1, 1])]
	main._apply_room(room)
	await _shot("room_guest")
	room.mode = "solo"
	room.seats = 2
	room.members.pop_back()
	main._apply_room(room)
	await _shot("room_solo")
	main._room = {}

# 開一場，擺好位置後用電腦打 ticks 格
func _fight(chars: Array, side: int, ticks: int, setup := Callable()) -> Sim:
	main._enter_match(side, chars, 1, NAMES, 3)
	var sim: Sim = main.live.session.sim
	sim.freeze = 0
	if setup.is_valid():
		setup.call(sim)
	main.set_physics_process(false)
	main._show(sim.snapshot())
	for c in chars:
		while not SpriteAtlas.of(c).loaded():
			await process_frame
	var bots := range(3).map(func(i): return Bot.new("hard", i + 5, i))
	for t in ticks:
		sim.step(bots.map(func(b): return b.bits(sim)))
		main._show(sim.snapshot())
		if t % 2 == 0:
			await process_frame
	return sim

func _fights() -> void:
	await _fight(["xiao", "wa", "ba"], 0, 2)
	await _shot("fight_start", 2)
	await _fight(["xiao", "wa", "ba"], 0, 260)
	await _shot("fight", 2)
	_dump("fight")
	await _fight(["dan", "dan", "dan"], 1, 200)
	await _shot("fight_same", 2)
	await _fight(["xiao", "wa", "ba"], 0, 3, func(s):
		for i in 3:
			s.fighters[i].x = [600, 660, 720][i] * Sim.SUB)
	await _shot("fight_close", 2)
	var sim := await _fight(["xiao", "wa", "ba"], 0, 90, func(s): s.fighters[1].hp = 0)
	await _shot("down_other", 2)
	_dump("down_other")
	sim = await _fight(["xiao", "wa", "ba"], 0, 90, func(s): s.fighters[0].hp = 0)
	await _shot("down_me", 2)
	main.live.suspend(1 << 1, 9000, [3, 2, 3], Time.get_ticks_msec())
	main.hold.names = NAMES
	main.hold.chars = main.arena.snap.chars
	main.hold.show_state(main.live)
	await _shot("suspend")
	for who in [0, 1]:
		sim = await _fight(["xiao", "wa", "ba"], 0, 2, func(s):
			s.fighters[who].wins = 1
			s.fighters[2].wins = 1)
		sim.fighters[1 - who].hp = 0
		sim.step([0, 0, 0])
		sim.fighters[2].hp = 0
		sim.step([0, 0, 0])
		main._on_ended(who, "", sim.save_state())
		await create_timer(4.5).timeout
		await _shot("result_%s" % ("win" if who == 0 else "lose"), 1)
		main._open("home")

func _dump(name: String) -> void:
	var sim: Sim = main.live.session.sim
	FileAccess.open(dir.path_join(name + ".json"), FileAccess.WRITE).store_string(Feed.message(1, NAMES, 1, sim, sim.winner))

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(name: String, wait := 12) -> void:
	await _frames(wait)
	root.get_texture().get_image().save_png(dir.path_join(name + ".png"))
