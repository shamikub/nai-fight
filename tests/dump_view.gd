# 給 tests/test_web_view.js 的標準答案：同一份對戰，arena.gd 每一格選的圖、位移和播的聲音。
#   godot --headless --path . --script tests/dump_view.gd -- 輸出檔
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Arena := preload("res://scripts/arena.gd")
const Feed := preload("res://scripts/spectate_feed.gd")
const SpriteAtlas := preload("res://scripts/sprite_atlas.gd")
const BUTTONS := [Sim.PUNCH, Sim.KICK, Sim.SHOT, Sim.SPECIAL | Sim.PUNCH, Sim.SPECIAL | Sim.KICK, Sim.SPECIAL | Sim.SHOT, Sim.SPECIAL]

var _heard := []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var out := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	var arena := Arena.new()
	root.add_child(arena)
	arena.set_process(false)
	arena.sfx.played.connect(func(key): _heard.append(key))
	var rng := RandomNumberGenerator.new()
	rng.seed = 89
	var n := Sim.CHARS.size()
	var games := []
	for i in n:  # 每隻都當過雙方；雙人換角每隻都上過場
		games.append([Sim.CHARS[i], Sim.CHARS[(i + 3) % n]])
	for i in range(0, n, 2):
		games.append([[Sim.CHARS[i], Sim.CHARS[(i + 1) % n]], [Sim.CHARS[(i + 5) % n], Sim.CHARS[(i + 2) % n]]])
	for i in n:  # 三人大亂鬥
		games.append([Sim.CHARS[i], Sim.CHARS[(i + 3) % n], Sim.CHARS[i if i % 4 == 0 else (i + 5) % n]])
	for g in games.size():
		_play(out, arena, rng, Sim.new(games[g], g + 1 if g % 4 else 0), g)  # 四場有一場不開道具
	arena.queue_free()
	SpriteAtlas.keep([])
	await create_timer(0.2).timeout  # 讓音訊執行緒放掉剛播過的聲音
	quit()

func _play(out: FileAccess, arena: Node2D, rng: RandomNumberGenerator, sim: RefCounted, g: int) -> void:
	arena.reset()
	arena._clock = 0.0
	var count: int = sim.fighters.size()
	var input := [0, 0, 0].slice(0, count)
	var until := [0, 0, 0]
	var after := 0
	for t in 5000:
		for i in count:
			if t >= until[i]:  # 亂按，但大多往對手走、常出招
				var toward: int = Sim.RIGHT if sim.fighters[i].x < sim.fighters[1 - i if count == 2 else sim.fighters[i].foe].x else Sim.LEFT
				input[i] = [toward, toward, Sim.LEFT, Sim.RIGHT, Sim.DOWN, 0, toward | Sim.UP, Sim.UP][rng.randi() % 8]
				if rng.randf() < 0.6:
					input[i] |= BUTTONS[rng.randi() % BUTTONS.size()]
				until[i] = t + rng.randi_range(3, 22)
		sim.step(input.duplicate())
		_heard.clear()
		arena.sfx._last.clear()  # 跑得比實際快，不套用重複播放的間隔
		arena.show_state(sim.snapshot())
		arena._process(1.0 / 60.0)
		var frames := []
		var poses := []
		for i in count:
			var atlas := SpriteAtlas.of(arena.snap.chars[i])
			var name: String = arena._frame(i, atlas)
			var o: Dictionary = arena._pose(i, arena.snap.f[i].move != "" and name.begins_with(arena.snap.f[i].move + "_"))
			frames.append(name)
			var mouth: Vector2 = arena._mouth(i, atlas)
			poses.append([o.off.x, o.off.y, o.lean, o.scale.x, o.scale.y, mouth.x, mouth.y])
		_heard.sort()
		out.store_line('{"game":%d,"msg":%s,"frames":%s,"poses":%s,"sounds":%s}' % [g, Feed.message(g + 1, ["甲", "乙", "丙（電腦）"].slice(0, count), g % 3, sim, sim.winner),
			JSON.stringify(frames), JSON.stringify(poses), JSON.stringify(_heard)])
		if sim.winner != -2:
			after += 1
			if after > 30:
				break
