# 把每隻角色每一招實際跑一遍規則，截下起手、判定、收招，方便逐張看動作和特效。需要畫面（沒有螢幕時用 xvfb-run）：
#   godot --path . --script tests/preview_moves.gd -- 輸出目錄 [角色代號,...] [對手距離]
# 不給距離時，對手站在這招打得到的地方。
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Arena := preload("res://scripts/arena.gd")
const SpriteAtlas := preload("res://scripts/sprite_atlas.gd")

func _init() -> void:
	_go.call_deferred()

func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	DirAccess.make_dir_recursive_absolute(dir)
	root.size = Vector2i(1280, 720)
	for code in (args[1].split(",") if args.size() > 1 else Sim.CHARS):
		var ids: Array = Sim.character(code).moves.keys()
		for id in ids:
			var mv: Dictionary = Sim.character(code).moves[id]
			var far: bool = mv.speed > 0 or mv.sweep > 0 or mv.at_foe or mv.drop or mv.hitbox[2] > 250
			var gap := int(args[2]) if args.size() > 2 else (380 if far else 140)
			var arena := Arena.new()
			arena.show_marker = false
			root.add_child(arena)
			arena.set_process(false)
			var sim := Sim.new([code, "wa"])
			var f: Dictionary = sim.fighters[0]
			f.x = 420 * Sim.SUB
			f.aim = f.x + gap * Sim.SUB
			sim.fighters[1].x = f.aim
			if id.begins_with("j_"):
				f.y = -90 * Sim.SUB
				f.vy = -500
			sim._set_act(f, id)
			for c in [code, "wa"]:
				while not SpriteAtlas.of(c).loaded():
					await process_frame
			var hit: int = mv.startup + mv.active
			var at := {int(mv.startup * 0.85): "1s", mv.startup + int(mv.active * 0.35): "2a", mv.startup + int(mv.active * 0.8): "3a", hit + int(mv.recovery * 0.2): "4r"}
			if mv.speed > 0:  # 飛行道具：再看飛到一半和落地後
				at = {int(mv.startup * 0.85): "1s", hit + 6: "2a", hit + 18: "3a", hit + 45: "4r"}
			for t in range(1, at.keys().max() + 1):
				sim.step([0, 0])
				arena.show_state(sim.snapshot())
				arena._process(1.0 / 60.0)
				if at.has(t):
					await process_frame
					await process_frame
					root.get_texture().get_image().save_png("%s/%s_%02d_%s_%s.png" % [dir, code, ids.find(id), id, at[t]])
			arena.free()
	SpriteAtlas.keep([])
	quit()
