# 新舊動態並排：同一串輸入跑兩次，每 2 tick 存一張。
#   xvfb-run -a godot --path . --script tests/preview_lively.gd -- 輸出目錄 角色
extends SceneTree
const Sim := preload("res://scripts/sim.gd")
const Arena := preload("res://scripts/arena.gd")
const SpriteAtlas := preload("res://scripts/sprite_atlas.gd")

func _init() -> void:
	_go.call_deferred()

func _go() -> void:
	var args := OS.get_cmdline_user_args()
	root.size = Vector2i(1280, 720)
	var code := args[1]
	for lively in [false, true]:
		Arena.lively = lively
		var arena := Arena.new()
		root.add_child(arena)
		arena.set_process(false)
		var sim := Sim.new([code, "xiao"])
		sim.freeze = 0
		for c in [code, "xiao"]:
			while not SpriteAtlas.of(c).loaded():
				await process_frame
		sim.fighters[0].x = 430 * Sim.SUB
		sim.fighters[1].x = 760 * Sim.SUB
		sim.fighters[0].meter = Sim.MAX_METER
		# [開始 tick, 結束 tick, 按鍵]
		var plan := [[25, 48, 2], [60, 62, 16], [95, 97, 32], [150, 152, 64 + 0], [205, 207, 128]]
		var n := 0
		for t in 290:
			var keys := 0
			for p in plan:
				if t >= p[0] and t < p[1]:
					keys |= p[2]
			sim.step([keys, 0])
			arena.show_state(sim.snapshot())
			arena._process(1.0 / 60.0)
			if t % 2 == 0:
				await process_frame
				await process_frame
				root.get_texture().get_image().save_jpg("%s/%d_%03d.jpg" % [args[0], int(lively), n], 0.9)
				n += 1
		arena.free()
	quit()
