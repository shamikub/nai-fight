# 身體動態開（1）或關（0）：同一串輸入，每 2 tick 存一張，兩次的圖並排就能比較。
#   xvfb-run -a godot --path . --script tests/preview_lively.gd -- 輸出目錄 角色 0|1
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
	Arena.lively = args[2] == "1"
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
	# [開始 tick, 結束 tick, 自己按的, 對手按的]
	var plan := [[8, 34, Sim.RIGHT, 0], [40, 42, Sim.PUNCH, 0], [72, 74, Sim.KICK, 0], [112, 114, Sim.SPECIAL | Sim.SHOT, 0], [185, 215, 0, Sim.LEFT], [216, 218, 0, Sim.PUNCH]]
	var n := 0
	for t in 250:
		var keys := [0, 0]
		for p in plan:
			if t >= p[0] and t < p[1]:
				keys = [p[2], p[3]]
		sim.step(keys)
		arena.show_state(sim.snapshot())
		arena._process(1.0 / 60.0)
		if t % 2 == 0:
			await process_frame
			await process_frame
			root.get_texture().get_image().save_jpg("%s/%d_%03d.jpg" % [args[0], int(Arena.lively), n], 0.9)
			n += 1
	arena.free()
	quit()
