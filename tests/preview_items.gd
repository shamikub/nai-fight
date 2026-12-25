# 道具的畫面驗收：預告、落下、撿取、搶奪、HUD 圖示、加長的揮擊（疊上打擊框比對），身上的特效，以及大廳、邀請、選角、練習頁。
# 對戰的部分同時存下快照，tests/preview_web.js 可以用瀏覽器畫同一刻。需要畫面：
#   xvfb-run -a godot --path . --rendering-driver opengl3 --audio-driver Dummy --script tests/preview_items.gd -- 輸出目錄 [寬x高] [只跑這個開頭的場景]
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Arena := preload("res://scripts/arena.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const Feed := preload("res://scripts/spectate_feed.gd")
const SpriteAtlas := preload("res://scripts/sprite_atlas.gd")

var dir := ""
var only := ""

class Boxes extends Node2D:
	var rects := []
	func _draw() -> void:
		for r in rects:
			draw_rect(r[0], r[1], false, 2.0)

func _init() -> void:
	_go.call_deferred()

func _go() -> void:
	var args := OS.get_cmdline_user_args()
	dir = args[0]
	DirAccess.make_dir_recursive_absolute(dir)
	only = args[2] if args.size() > 2 else ""
	var size := (args[1] if args.size() > 1 else "1280x720").split("x")
	root.size = Vector2i(int(size[0]), int(size[1]))
	await _scene("beam", ["wa", "shu"], [360, 900], func(s): _item(s, "range", 1, 100))
	await _scene("fall", ["wa", "shu"], [360, 900], func(s): _item(s, "power", 1, 11))
	await _scene("pick", ["wa", "shu"], [600, 900], func(s):
		_item(s, "invincible", 2, 400)
		s.item.x = 660 * Sim.SUB, 20)
	await _scene("contest", ["ba", "dou"], [570, 700], func(s): _item(s, "power", 2, 400), 12)
	await _scene("held", ["xiao", "gema"], [400, 860], func(s):
		_hold(s, 0, "power")
		_hold(s, 1, "invincible"), 60)
	# 身上的特效：三種道具 × 八隻，再加跳起、倒地、貼身出拳、快結束的亮和暗
	for kind in Sim.ITEMS:
		for pair in [["xiao", "wa"], ["dan", "shu"], ["ba", "shi"], ["gema", "dou"]]:
			await _scene("aura_%s_%s_%s" % [kind, pair[0], pair[1]], pair, [440, 840], func(s):
				_hold(s, 0, kind)
				_hold(s, 1, kind), 10)
		await _scene("aura_%s_punch" % kind, ["ba", "xiao"], [560, 700], func(s):
			_hold(s, 0, kind)
			_hold(s, 1, "range" if kind == "power" else "power"), 0, "punch", 1)
		await _scene("aura_%s_poses" % kind, ["wa", "shu"], [440, 840], func(s):
			_hold(s, 0, kind)
			_hold(s, 1, kind)
			s.fighters[0].y = -150 * Sim.SUB
			s._set_act(s.fighters[0], "jump")
			s.fighters[1].down = 60
			s.fighters[1].stun = 60
			s._set_act(s.fighters[1], "knockdown"), 14, "", 2)
		for t in [[45, "on"], [39, "off"]]:
			await _scene("aura_%s_%s" % [kind, t[1]], ["dan", "ba"], [440, 840], func(s):
				for i in 2:
					_hold(s, i, kind)
					s.fighters[i].buff_t = t[0], 2)
	for m in [["wa", "sk1"], ["xiao", "kick"], ["ba", "shot"], ["gema", "punch"], ["shi", "shot"], ["dou", "shot"], ["xiao", "ult"], ["wa", "ult"], ["shu", "punch"]]:
		await _scene("range_%s_%s" % m, [m[0], "dan"], [420, 760], func(s): _hold(s, 0, "range"), 0, m[1])
	SpriteAtlas.keep([])
	if only == "":
		await _pages()
	quit()

func _item(sim: Sim, kind: String, phase: int, t: int) -> void:
	sim.drop_item(kind)
	sim.item.phase = phase
	sim.item.t = t

func _hold(sim: Sim, i: int, kind: String) -> void:
	sim.fighters[i].buff = kind
	sim.fighters[i].buff_t = Sim.ITEM_TICKS[kind]

# setup 擺好狀態後跑 ticks 格；move 有寫就讓左邊出那一招，停在打得到的那格
func _scene(name: String, chars: Array, xs: Array, setup: Callable, ticks := 0, move := "", stage := 0) -> void:
	if not name.begins_with(only):
		return
	var arena := Arena.new()
	arena.show_marker = false
	arena.stage = stage
	root.add_child(arena)
	arena.set_process(false)
	var hud := Hud.new()
	root.add_child(hud)
	hud.set_process(false)
	hud.side = -1
	hud.names = ["甲", "乙"]
	var sim := Sim.new(chars, 5)
	sim.freeze = 0
	for i in 2:
		sim.fighters[i].x = xs[i] * Sim.SUB
	setup.call(sim)
	arena.show_state(sim.snapshot())
	hud.show_state(sim.snapshot())
	for c in chars:
		while not SpriteAtlas.of(c).loaded():
			await process_frame
	if move != "":
		var mv: Dictionary = sim.move(0, move)
		sim._set_act(sim.fighters[0], move)
		ticks = mv.startup + 1 + (14 if mv.speed > 0 else mini(mv.active - 1, 2))
	for t in ticks:
		sim.step([0, 0])
		arena.show_state(sim.snapshot())
		hud.show_state(sim.snapshot())
		arena._process(1.0 / 60.0)
		hud._process(1.0 / 60.0)
	arena._fx.clear()
	arena._shake = 0.0
	arena._process(0.0)
	hud._process(0.0)
	await _save(name + "_app")
	var look := {"clock": arena._clock, "zoom": arena._zoom, "camX": arena._cam_x, "front": 0,
		"hurt": arena._hurt_flash, "turn": arena._turn, "land": arena._land, "shown": hud._shown, "ghost": hud._ghost, "hit": hud._hit,
		"comboShow": hud._combo, "comboT": hud._combo_t, "comboDamage": hud._combo_damage}
	FileAccess.open(dir.path_join(name + ".json"), FileAccess.WRITE).store_string('{"look":%s,"msg":%s}' % [JSON.stringify(look), Feed.message(1, ["甲", "乙"], stage, sim, sim.winner)])
	if move != "":  # 白框是原本的打擊框，紅框是 sim 實際判定的
		var f: Dictionary = sim.snapshot().f[0]
		var mv: Dictionary = sim.move(0, move)
		var over := Boxes.new()
		over.z_index = 5
		for w in [[mv.hitbox, Color.WHITE], [Sim.reach_box(mv.hitbox, "range"), Color.RED]]:
			var at := Vector2(f.x + mv.sweep * maxi(0, f.move_t - mv.startup), 600 + f.y)
			if f.shot_t > 0:
				at = Vector2(f.shot_x, 600 + f.shot_y)
			over.rects.append([Rect2(at.x + w[0][0], at.y + w[0][1], w[0][2], w[0][3]), w[1]])
		arena.add_child(over)
		await _save(name + "_box")
	arena.free()
	hud.free()

func _pages() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	main._server = ""  # 不連線
	await _frames(20)
	main._open("lobby")
	main.pages.lobby.update([[1, "甲", "aa11bb", false, "xiao", [0, 0, 0]], [2, "乙", "ab12cd", false, "wa", [3, 1, 0]], [3, "丙", "ef34ab", true, "dan", [0, 2, 0]]],
		{"id": 1, "name": "甲", "tag": "aa11bb", "avatar": "xiao", "char": "xiao", "partner": "wa", "waiting": false, "invite": {}})
	await _frames(20)
	await _save("page_lobby")
	main.pages.lobby.set_items(false)
	await _frames(5)
	await _save("page_lobby_off")
	var queue := [{"name": "乙", "tag": "ab12cd", "avatar": "wa", "me": false, "champ": true}, {"name": "甲", "tag": "aa11bb", "avatar": "xiao", "me": true, "champ": false}]
	main.pages.lobby._update_rings([{"id": 1, "size": 3, "full": false, "first": "乙", "streak": 2, "fighting": true, "items": true},
		{"id": 2, "size": 1, "full": false, "first": "丙", "streak": 0, "fighting": false, "items": false}])
	main.pages.lobby.show_tab(1)
	await _frames(5)
	await _save("page_rings")
	main.pages.ring.update({"id": 1, "queue": queue, "streak": 2, "fighting": false, "items": true, "next_ms": 9000})
	main._open("ring")
	await _frames(5)
	await _save("page_ring")
	main._open("lobby")
	for on in [true, false]:
		main.popup.show_invite({"serial": 1, "incoming": true, "name": "朋友", "tag": "abc123", "mode": "solo", "items": on, "avatar": "ba", "left_ms": 30000})
		await _frames(10)
		await _save("page_invite_%s" % ("on" if on else "off"))
	main.popup.show_invite({})
	main._open("local_setup")
	await _frames(10)
	await _save("page_setup")
	main.local.open("training")
	main.local.start("training", ["wa", "dan"])
	await _frames(60)
	main.local.session.sim.drop_item("power")
	await _frames(20)
	await _save("page_training")
	main.queue_free()
	await _frames(5)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _save(name: String) -> void:
	await _frames(2)
	root.get_texture().get_image().save_png(dir.path_join(name + ".png"))
