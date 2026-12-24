# 圖集：每隻角色該有的動作都有圖、範圍沒超出圖集，而且亂打時每個 tick 都挑得到格子。
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Arena := preload("res://scripts/arena.gd")
const SpriteAtlas := preload("res://scripts/sprite_atlas.gd")
const COMMON := {"idle": 4, "walk": 8, "jump": 3, "fall": 1, "flip": 4, "crouch": 1, "turn": 2, "guard": 1, "block": 1,
	"broken": 4, "hurt": 2, "knockdown": 2, "lie": 1, "rise": 1, "win": 3}

var bad := 0

func check(ok: bool, text: String) -> void:
	if not ok:
		bad += 1
		printerr("FAIL ", text)

func _init() -> void:
	_go.call_deferred()  # 等根節點就緒，Arena 的 _ready 才會跑

func _go() -> void:
	for code in Sim.CHARS:
		var began := Time.get_ticks_msec()
		var atlas := SpriteAtlas.of(code)
		if atlas.still:  # 逐動作圖還沒到位：只要求單張圖和每個動作都挑得到
			check(FileAccess.file_exists("res://assets/chars/%s_front.png" % code), "%s 缺正面圖" % code)
			print("%s 暫用單張圖" % code)
			continue
		var size: Vector2 = atlas.texture.get_size()
		print("%s %d 格 %s 載入 %d ms，貼圖 %.1f MB" % [code, atlas.frames.size(), size, Time.get_ticks_msec() - began, atlas.texture.get_image().get_data_size() / 1048576.0])
		check(size.x <= 2048 and size.y <= 4096, "%s 圖集太大" % code)
		check(atlas.texture.get_image().is_compressed(), "%s 圖集沒有壓縮，會多佔 4 倍記憶體" % code)
		for act in COMMON:
			check(atlas.counts.get(act, 0) == COMMON[act], "%s 缺 %s" % [code, act])
		for id in Sim.character(code).moves:
			for part in ["_s", "_a", "_r"]:
				check(atlas.has(id + part), "%s 缺 %s%s" % [code, id, part])
		for name in atlas.frames:
			check(Rect2(Vector2.ZERO, size).encloses(atlas.frames[name][0]), "%s %s 超出圖集" % [code, name])
	# 亂打：各種動作都走到，每次挑的格子都存在
	var rng := RandomNumberGenerator.new()
	rng.seed = 75
	var seen := {}
	for cast in [["xiao", "wa"], ["dan", "shu"], ["ba", "shi"], ["gema", "dou"], [["wa", "ba"], ["shi", "gema"]], [["dou", "dan"], ["shu", "xiao"]]]:
		var arena := Arena.new()
		root.add_child(arena)
		var sim := Sim.new(cast)
		var keys := [0, 0]
		for t in 6000:
			for i in 2:
				if t % 7 == i:
					keys[i] = rng.randi() & Sim.INPUT_MASK
			sim.step(keys)
			arena.show_state(sim.snapshot())
			arena._process(1.0 / 60.0)
			for i in 2:
				var atlas := SpriteAtlas.of(arena.snap.chars[i])
				var name: String = arena._frame(i, atlas)
				seen[name] = true
				check(atlas.frames.has(name), "%s 沒有 %s" % [arena.snap.chars[i], name])
			if bad > 20:
				break
		arena.free()
	print("亂打用到 %d 種格子" % seen.size())
	SpriteAtlas.keep([])
	print("test_sprites ", "FAILED" if bad else "OK")
	await process_frame  # 剛跑完長迴圈，第一格的 delta 很大，先跳過計時器才準
	await create_timer(2.0).timeout  # 讓音訊執行緒放掉剛播過的聲音
	quit(1 if bad else 0)
