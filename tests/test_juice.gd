# 打擊停頓、鏡頭和場景分層：只改畫面，不碰對戰狀態。
extends SceneTree

const Juice := preload("res://scripts/juice.gd")
const Stage := preload("res://scripts/stage.gd")
const Arena := preload("res://scripts/arena.gd")
const Sim := preload("res://scripts/sim.gd")

var bad := 0

func check(ok: bool, text: String) -> void:
	if not ok:
		bad += 1
		printerr("FAIL ", text)

# 回傳停住幾個畫面（60 fps）
func _stopped(j: RefCounted) -> int:
	var n := 0
	for i in 60:
		n += int(j.update(1.0 / 60.0))
	return n

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var j := Juice.new()
	j.hit("light", Vector2.ZERO, 1.0)
	check(not j.update(1.0 / 60.0), "打中那一格要先畫出來")
	var light := _stopped(j)
	j.reset()
	j.hit("heavy", Vector2.ZERO, 1.0)
	var heavy_zoom: float = j.zoom
	var heavy := _stopped(j)
	check(light >= 2 and heavy > light and heavy <= 6, "停格長度：輕 %d、重 %d" % [light, heavy])
	check(heavy_zoom > Juice.KINDS.light[1] and j.zoom < 0.001, "重擊鏡頭推得多，之後收回")
	j.reset()
	var total := 0
	for k in 8:  # 多段招：每 6 格打中一次
		j.hit("heavy", Vector2.ZERO, 1.0)
		for i in 6:
			total += int(j.update(1.0 / 60.0))
	check(total < 8 * heavy / 2 + heavy, "連續命中不能一直卡住：%d" % total)

	var arena := Arena.new()
	root.add_child(arena)
	var sim := Sim.new(["xiao", "wa"])
	sim.fighters[0].x = 580 * Sim.SUB
	sim.fighters[1].x = 710 * Sim.SUB
	arena.show_state(sim.snapshot())
	var hit_frames := 0
	for t in 40:
		sim.step([Sim.PUNCH if t == 0 else 0, 0])
		var shot: Dictionary = sim.snapshot()
		var before := sim.checksum()
		var copy := shot.duplicate(true)
		arena.show_state(shot)
		await process_frame
		hit_frames += int(arena._juice.hold > 0.0)
		check(sim.checksum() == before and shot == copy, "畫面改到了對戰狀態")
	check(sim.fighters[1].hp < Sim.MAX_HP and hit_frames > 0, "打中要有停格")

	for i in 3:
		for layer in ["", "far", "mid", "fg"]:
			var tex: Texture2D = load(Stage.path(i, layer))
			var want: int = {"": 1664, "far": 2560, "mid": 1944, "fg": 512}[layer]
			check(tex != null and tex.get_width() == want, "場景圖尺寸不對 " + Stage.path(i, layer))
			var meta := ConfigFile.new()
			meta.load(Stage.path(i, layer) + ".import")
			check(meta.get_value("remap", "path.astc", "") != "", "場景圖沒有壓縮 " + Stage.path(i, layer))
	arena.reset()
	check(arena._scene.current == -1 and arena._scene._tex.is_empty(), "離開對戰要放掉場景圖")
	arena.queue_free()
	await process_frame
	print("test_juice ", "FAILED" if bad else "OK")
	quit(1 if bad else 0)
