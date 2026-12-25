# 八隻角色六個按鍵的手機畫面，連同當下的觀戰快照一起存檔；tests/preview_web.js 再用真的瀏覽器畫同一刻。需要畫面：
#   xvfb-run -a godot --path . --rendering-driver opengl3 --audio-driver Dummy --script tests/preview_web.gd -- 輸出目錄 [角色,...]
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Arena := preload("res://scripts/arena.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const Feed := preload("res://scripts/spectate_feed.gd")
const SpriteAtlas := preload("res://scripts/sprite_atlas.gd")

func _init() -> void:
	_go.call_deferred()

func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	DirAccess.make_dir_recursive_absolute(dir)
	root.size = Vector2i(1280, 720)
	for code in (args[1].split(",") if args.size() > 1 else Sim.CHARS):
		for id in ["punch", "kick", "shot", "sk1", "sk2", "ult"]:
			var mv: Dictionary = Sim.character(code).moves[id]
			var far: bool = mv.speed > 0 or mv.sweep > 0 or mv.at_foe or mv.drop or mv.hitbox[2] > 250
			var foe: String = "dan" if code != "dan" else "wa"
			var arena := Arena.new()
			arena.show_marker = false
			root.add_child(arena)
			arena.set_process(false)
			var hud := Hud.new()
			root.add_child(hud)
			hud.set_process(false)
			hud.side = -1
			hud.names = ["甲", "乙"]
			var sim := Sim.new([code, foe])
			sim.freeze = 0
			var f: Dictionary = sim.fighters[0]
			f.x = 420 * Sim.SUB
			f.aim = f.x + (380 if far else 140) * Sim.SUB
			sim.fighters[1].x = f.aim
			arena.show_state(sim.snapshot())
			hud.show_state(sim.snapshot())
			sim._set_act(f, id)
			for c in [code, foe]:
				while not SpriteAtlas.of(c).loaded():
					await process_frame
			var at: int = mv.startup + mv.active + 8 if mv.speed > 0 else mv.startup + maxi(0, int(mv.active * 0.4))
			for t in at:
				sim.step([0, 0])
				arena.show_state(sim.snapshot())
				hud.show_state(sim.snapshot())
				arena._process(1.0 / 60.0)
				hud._process(1.0 / 60.0)
			arena._fx.clear()  # 火花是亂數，兩邊本來就不同，比對時不畫
			arena._shake = 0.0
			arena._process(0.0)
			hud._ult = {}
			hud._process(0.0)
			await process_frame
			await process_frame
			var name := "%s/%s_%s" % [dir, code, id]
			root.get_texture().get_image().save_png(name + "_app.png")
			var look := {"clock": arena._clock, "zoom": arena._zoom, "camX": arena._cam_x, "front": 0 if arena._fighters[0].z_index >= arena._fighters[1].z_index + 1 else 1,
				"hurt": arena._hurt_flash, "turn": arena._turn, "land": arena._land, "shown": hud._shown, "ghost": hud._ghost, "hit": hud._hit,
				"comboShow": hud._combo, "comboT": hud._combo_t, "comboDamage": hud._combo_damage}
			FileAccess.open(name + ".json", FileAccess.WRITE).store_string('{"look":%s,"msg":%s}' % [JSON.stringify(look), Feed.message(1, ["甲", "乙"], 0, sim, sim.winner)])
			arena.free()
			hud.free()
	SpriteAtlas.keep([])
	quit()
