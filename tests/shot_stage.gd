# 截圖檢查用（要有畫面，不在 run.sh 裡）：三個場景各一張，每角色每招截出招、命中、收招。
# godot --path . --resolution 2400x1080 --fixed-fps 60 --script tests/shot_stage.gd -- <輸出資料夾> stages
# godot --path . --resolution 1200x540 --fixed-fps 60 --script tests/shot_stage.gd -- <輸出資料夾> moves [角色…]
# 沒有顯示卡的機器用 Xvfb；招式圖縮小解析度跑比較快。
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Arena := preload("res://scripts/arena.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const SpriteAtlas := preload("res://scripts/sprite_atlas.gd")

# 招式 -> [按鍵, 兩人距離]
const MOVES := {"punch": [Sim.PUNCH, 130], "kick": [Sim.KICK, 140], "shot": [Sim.SHOT, 360],
	"sk1": [Sim.SK1, 190], "sk2": [Sim.SK2, 150], "ult": [Sim.ULT, 220]}
const GAPS := {"ba shot": 240, "ba sk1": 130}  # 射程短、投技要貼身

var out := ""
var arena: Node2D
var hud: Control

func _init() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _grab() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

func _setup(code: String, foe: String, stage: int, gap: int) -> RefCounted:
	var sim := Sim.new([code, foe])
	sim.fighters[0].x = (640 - gap / 2) * Sim.SUB
	sim.fighters[1].x = (640 + gap / 2) * Sim.SUB
	sim.fighters[0].meter = Sim.MAX_METER - 1
	arena.reset()
	arena.stage = stage
	arena.show_state(sim.snapshot())
	hud.show_state(sim.snapshot())
	while not (SpriteAtlas.of(code).loaded() and SpriteAtlas.of(foe).loaded()):
		await process_frame
	await _frames(60)  # 等鏡頭到位
	return sim

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	var stills := args[1] == "stages"
	var codes: Array = [] if stills else (args.slice(2) if args.size() > 2 else Sim.CHARS)
	var frame := Node2D.new()  # 和 main.gd 一樣，寬螢幕時把 1280 寬的內容置中
	root.add_child(frame)
	frame.position.x = maxf(root.get_visible_rect().size.x - 1280.0, 0.0) / 2.0
	arena = Arena.new()
	frame.add_child(arena)
	hud = Hud.new()
	frame.add_child(hud)
	hud.names = ["甲", "乙"]
	for stage in (3 if stills else 0):
		for gap in [200, 1000]:
			await _setup("xiao", "wa", stage, gap)
			(await _grab()).save_png(out.path_join("stage%d_%d.png" % [stage, gap]))
	for code: String in codes:
		var i := Sim.CHARS.find(code)
		var sheet := Image.create(1800, 6 * 270, false, Image.FORMAT_RGB8)
		var row := 0
		for id: String in MOVES:
			var sim := await _setup(code, "wa" if code != "wa" else "xiao", i % 3, GAPS.get(code + " " + id, MOVES[id][1]))
			var mv: Dictionary = Sim.character(code).moves[id]
			var shots := {}
			var hp: int = sim.fighters[1].hp
			for t in 150:
				sim.step([MOVES[id][0] if t == 0 else 0, 0])
				var s: Dictionary = sim.snapshot()
				arena.show_state(s)
				hud.show_state(s)
				await process_frame
				if not shots.has(0) and t >= mv.startup / 2:
					shots[0] = await _grab()
				if not shots.has(1) and sim.fighters[1].hp < hp:
					await _frames(1)
					shots[1] = await _grab()
					print("%s %s 命中 t=%d 傷害 %d" % [code, id, t, hp - sim.fighters[1].hp])
				if not shots.has(1) and t == mv.startup + mv.active + 2 and id != "shot":  # 沒打到（架式、位移招）：留判定剛過的畫面
					shots[1] = await _grab()
					print("%s %s 沒打到，截判定中" % [code, id])
				if t >= mv.startup + mv.active + mv.recovery / 2 and (shots.has(1) or t > 90 or id != "shot"):
					if not shots.has(2):
						shots[2] = await _grab()
					if shots.has(1) or t > 100:
						break
			if not shots.has(1):  # 飛行道具沒打到
				shots[1] = await _grab()
				print("%s %s 沒打到，截結束畫面" % [code, id])
			for k in shots:
				var im: Image = shots[k]
				im.convert(Image.FORMAT_RGB8)
				im.resize(600, roundi(600.0 * im.get_height() / im.get_width()), Image.INTERPOLATE_LANCZOS)
				sheet.blit_rect(im, Rect2i(Vector2i.ZERO, im.get_size()), Vector2i(k * 600, row * 270))
			row += 1
		sheet.save_jpg(out.path_join("moves_%s.jpg" % code), 0.9)
	quit(0)
