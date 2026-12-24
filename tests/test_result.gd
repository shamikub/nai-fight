# 勝負演出：每隻角色都有圖、格數和眼睛座標對得上、時間到或點一下只結束一次、關掉後不再觸發。
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Result := preload("res://scripts/ui/result.gd")
const Data := preload("res://scripts/ui/result_data.gd")

var failures := 0
var ended := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	failures += 0 if ok else 1

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	for code in Sim.CHARS:
		for kind in ["win", "lose"]:
			var key := "%s_%s" % [code, kind]
			if not Data.SHEETS.has(key):
				check(ResourceLoader.exists("res://assets/chars/%s_front.png" % code), key + " 沒有專屬動畫，改用正面圖")
				continue
			var d: Dictionary = Data.SHEETS[key]
			var tex: Texture2D = load("res://assets/result/%s.webp" % key)
			var rows := ceili(float(d.n) / d.cols)
			check(tex != null and tex.get_size() == (Vector2(d.cell.x * d.cols, d.cell.y * rows) / 4.0).ceil() * 4.0, key + " 拼圖大小和格子對得上（邊長是 4 的倍數）")
			if kind == "lose":
				var inside := true
				for pair in d.eyes:
					for e in pair:
						inside = inside and Rect2(Vector2.ZERO, d.cell).has_point(e)
				check(d.eyes.size() == d.n and inside, key + " 每格都有眼睛座標")
	var n := Result.new()
	root.add_child(n)
	n.finished.connect(func(): ended += 1)
	var tap := InputEventMouseButton.new()
	tap.pressed = true
	for outcome in ["win", "lose", "draw"]:
		ended = 0
		n.play(outcome, {"code": "wa", "name": "甲"}, {"code": "wa", "name": "乙"}, "2 : 1", 0, 3.0)
		n._process(0.3)
		n._gui_input(tap)
		check(ended == 0 and n.visible, outcome + "：剛開始時點了不會誤跳過")
		for i in 60:
			n._process(0.1)
		check(ended == 1, outcome + "：時間到只結束一次")
		n.close()
	ended = 0
	n.play("win", {"code": "xiao", "name": "甲"}, {"code": "dan", "name": "乙"}, "2 : 0", 1, 6.5)
	n._process(1.2)
	n._gui_input(tap)
	n._gui_input(tap)
	check(ended == 1, "點一下就結束，連點也只算一次")
	n.play("win", {"code": "未知", "name": "甲"}, {"code": "dan", "name": "乙"}, "2 : 0", 1, 1.0)
	ended = 0
	n.close()
	n._process(5.0)
	check(ended == 0 and not n.visible, "中途離開就不再觸發")
	n.queue_free()
	await process_frame
	preload("res://scripts/ui/kit.gd").clear_cache()
	print("failures=%d" % failures)
	quit(1 if failures else 0)
