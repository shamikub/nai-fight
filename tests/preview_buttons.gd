# 驗收用：八隻角色每顆按鍵真的「按」一次（觸控事件 -> pad.gd -> 對戰規則 -> 畫面），
# 每換一格動作圖就截一張，最後檢查圖集裡的每一格都在對戰畫面出現過。需要畫面（沒有螢幕時用 xvfb-run）：
#   godot --path . --script tests/preview_buttons.gd -- 輸出目錄 [角色代號,...] [寬x高]
# 檔名是「角色_情境_順序_格名.png」。招式的效果和傷害由 test_sim.gd 檢查，這裡只看「按了有沒有出對的招、畫面對不對」。
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Arena := preload("res://scripts/arena.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const Pad := preload("res://scripts/pad.gd")
const Kit := preload("res://scripts/ui/kit.gd")
const SpriteAtlas := preload("res://scripts/sprite_atlas.gd")

# 六顆攻擊鍵：[情境, 按鍵, 應該出的招]
const PRESSES := [["punch", Sim.PUNCH, "punch"], ["kick", Sim.KICK, "kick"], ["shot", Sim.SHOT, "shot"],
	["sk1", Sim.SK1, "sk1"], ["sk2", Sim.SK2, "sk2"], ["ult", Sim.ULT, "ult"]]

var arena: Node2D
var hud: Control
var pad: Control
var sim: RefCounted
var dir := ""
var code := ""
var scene := ""
var shots := 0
var last := ""
var seen := {}
var bad := []

func _init() -> void:
	_go.call_deferred()

func _go() -> void:
	var args := OS.get_cmdline_user_args()
	dir = args[0]
	DirAccess.make_dir_recursive_absolute(dir)
	var size := (args[2] if args.size() > 2 else "1280x720").split("x")
	root.size = Vector2i(int(size[0]), int(size[1]))
	ThemeDB.fallback_font = Kit.font(500)
	var stage := Node2D.new()
	root.add_child(stage)
	arena = Arena.new()
	hud = Hud.new()
	pad = Pad.new()
	for n in [arena, hud, pad]:
		stage.add_child(n)
	var extra := maxf(root.get_visible_rect().size.x - Kit.W, 0.0) / 2.0  # 和 main.gd 的 _fit 相同
	stage.position.x = extra
	pad.margin = minf(extra * 0.75, 170.0)
	arena.set_process(false)
	for c in (args[1].split(",") if args.size() > 1 and args[1] != "" else Sim.CHARS):
		code = c
		seen = {}
		await _character()
		var missing: Array = SpriteAtlas.of(code).frames.keys().filter(func(k): return not seen.has(k))
		print("%s：畫面出現 %d 格，沒出現 %s" % [code, seen.size(), missing])
	print("按鍵與出招不符：%s" % [bad])
	SpriteAtlas.keep([])
	ThemeDB.fallback_font = null
	Kit.clear_cache()
	quit(0 if bad.is_empty() else 1)

func _character() -> void:
	var moves: Dictionary = Sim.character(code).moves
	for p in PRESSES:
		var mv: Dictionary = moves[p[2]]
		var gap := 140
		if mv.speed > 0 or mv.sweep > 0 or mv.at_foe or mv.drop or mv.behind or mv.hitbox[2] > 250:
			gap = 340
		elif mv.dash != 0 or not mv.hopping.is_empty():
			gap = 230
		await _start(p[0], gap)
		await _press(p[1], p[2])
		await _run(mv.total + (45 if mv.speed > 0 else 6), 0, 18 if mv.speed > 0 or mv.active > 20 else 0)
	for pair in [["j_punch", Sim.PUNCH], ["j_kick", Sim.KICK]]:
		await _start(pair[0], 170)
		await _press(Sim.UP, "")
		await _run(3)  # 早點出招，落地前才看得到收招
		await _press(pair[1], pair[0])
		await _run(40)
	# 接招：照自己的連招表打出第 2、3 下
	for id in ["punch2", "punch3", "kick2"]:
		if not moves.has(id):
			continue
		var route: Array = []
		for r: String in Sim.COMBOS[code]:
			var list := Array(r.split(" "))
			if id in list and not list[0].begins_with("j_"):
				route = list.slice(0, list.find(id) + 1)
				break
		await _start(id, 130)
		await _press(moves[route[0]].button, route[0])
		for k in range(1, route.size()):
			for t in 60:
				if sim.fighters[0].hit:
					break
				await _tick(0, 0, false)
			await _press(moves[route[k]].button, route[k])
		await _run(moves[id].total + 6)
	for w in [["walk_fwd", Sim.RIGHT], ["walk_back", Sim.LEFT]]:
		await _start(w[0], 500)
		await _run(40, w[1])
	for j in [["jump", 0], ["jump_fwd", Sim.RIGHT], ["jump_back", Sim.LEFT]]:
		await _start(j[0], 400)
		await _press(Sim.UP | j[1], "")
		await _run(50, j[1])
	await _start("idle", 300)
	await _run(60)
	await _start("turn", 200)  # 對手換到另一邊
	await _run(3)
	sim.fighters[1].x = sim.fighters[0].x - 200 * Sim.SUB
	await _run(20)
	await _start("guard", 140)  # 按住下，對手打過來
	await _run(12, Sim.DOWN)
	await _run(40, Sim.DOWN, 0, Sim.PUNCH)
	await _start("broken", 140)
	sim.fighters[0].guard = 10
	await _run(12, Sim.DOWN, 0, Sim.PUNCH)
	await _run(60)
	await _start("hurt", 140)
	await _run(40, 0, 0, Sim.PUNCH)
	await _start("knockdown", 140)
	sim.fighters[1].meter = Sim.MAX_METER
	await _press(0, "")
	await _run(12, 0, 0, Sim.ULT)
	await _run(80)
	await _start("win", 140)
	sim.fighters[1].hp = 1
	await _press(Sim.PUNCH, "punch")
	await _run(80)

# ---- 一個情境 ----

func _start(name: String, gap: int) -> void:
	scene = name
	shots = 0
	last = ""
	sim = Sim.new([code, "dan" if code == "wa" else "wa"])
	sim.fighters[0].x = (640 - gap / 2) * Sim.SUB
	sim.fighters[1].x = (640 + gap / 2) * Sim.SUB
	sim.fighters[0].meter = Sim.METER_STOCK
	arena.reset()
	hud.reset()
	hud.names = ["左邊", "右邊"]
	arena.show_state(sim.snapshot())
	for c in sim.chars:
		while not SpriteAtlas.of(c).loaded():
			await process_frame
	for t in 25:  # 鏡頭先就定位
		arena._process(1.0 / 60.0)

# 手指按在畫面上那顆鍵的位置，由 pad.gd 換成輸入位元
func _touch(bits: int, down: bool) -> void:
	var at := []
	for btn in Pad.BUTTONS:
		if bits & Sim.BUTTON_MASK == btn[0]:
			at.append(btn[2] + Vector2(pad.margin, 0))
	if bits & 15:
		var way := Vector2(int(bits & Sim.RIGHT != 0) - int(bits & Sim.LEFT != 0), int(bits & Sim.DOWN != 0) - int(bits & Sim.UP != 0))
		at.append(Pad.STICK - Vector2(pad.margin, 0) + way.normalized() * 90.0)
	for k in at.size():
		var e := InputEventScreenTouch.new()
		e.index = k
		e.pressed = down
		e.position = pad.get_global_transform_with_canvas() * at[k]
		pad._input(e)

func _press(bits: int, want: String) -> void:
	_touch(bits, true)
	for t in 4:
		await _tick(pad.bits())
	_touch(bits, false)
	if want == "":
		return
	for t in Sim.BUFFER:
		if sim.fighters[0].act == want:
			return
		await _tick(0)
	if sim.fighters[0].act != want:
		bad.append("%s %s 出了 %s" % [code, scene, sim.fighters[0].act])

# every > 0：動作圖沒換也每隔幾 tick 截一張（看飛行道具、持續的特效）
func _run(ticks: int, bits := 0, every := 0, foe := 0) -> void:
	if bits:
		_touch(bits, true)
	for t in ticks:
		await _tick(pad.bits(), foe if t % 12 < 4 else 0, true, every > 0 and t % every == every - 1)
	if bits:
		_touch(bits, false)

func _tick(bits: int, foe := 0, keep := true, force := false) -> void:
	sim.step([bits, foe])
	var s: Dictionary = sim.snapshot()
	arena.show_state(s)
	hud.show_state(s)
	pad.stocks = Sim.stocks(s.f[0].meter)
	pad.show_cooldowns(code, s.f[0])
	arena._process(1.0 / 60.0)
	var name: String = arena._frame(0, SpriteAtlas.of(code))
	if not keep or name == last and not force:
		return
	last = name
	if seen.has(name) and name.get_slice("_", 0) in ["idle", "crouch"] and scene != "idle" and not force:
		return
	seen[name] = true
	pad.queue_redraw()
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png("%s/%s_%s_%02d_%s.png" % [dir, code, scene, shots, name])
	shots += 1
