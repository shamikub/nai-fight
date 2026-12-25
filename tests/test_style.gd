# 角色打法（scripts/local/styles/）：奶霸、奶屎、奶格瑪、奶豆的資料正確、招式都用得到，練習模式逐鍵提示正確。
#   godot --headless --path . --script tests/test_style.gd
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Session := preload("res://scripts/local/session.gd")
const Bot := preload("res://scripts/local/bot.gd")
const Kit := preload("res://scripts/ui/kit.gd")
const CODES := ["ba", "shi", "gema", "dou"]
var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1

func _init() -> void:
	for code in CODES:
		_test_data(code)
		_test_hints(code)
		_test_moves_used(code)
	print("failures=%d" % failures)
	quit(1 if failures else 0)

func _test_data(code: String) -> void:
	var moves: Dictionary = Sim.character(code).moves
	var style: Dictionary = Bot._style(code)
	var bad := []
	var plans: Array = style.punish.duplicate() if style.has("punish") else []
	plans.append_array(style.react.keys())
	for rule in style.rules:
		plans.append(rule.plan)
		if rule.gap[0] >= rule.gap[1] or not rule.has("easy") or not rule.has("hard"):
			bad.append(rule)
	for level in style.tune:
		if style.tune[level].has("delay") or not Bot.LEVELS[level].has_all(style.tune[level].keys()):
			bad.append(style.tune)
	for plan: String in plans:
		var r := plan.split(" ")
		for k in r.size():
			if not moves.has(r[k]):
				bad.append(plan)
			elif k > 0 and moves[r[k - 1]].stance != "air" and not r[k] in moves[r[k - 1]].cancel_into:
				bad.append(plan)
	check(not style.is_empty() and bad.is_empty(), "%s 打法資料：招式存在、接得起來 %s" % [code, bad])

# 每一步只看畫面上的提示按鍵：提示要是下一招、亮起的顆數要對，最後整套完成
func _test_hints(code: String) -> void:
	var bad := []
	for index in Sim.COMBOS[code].size():
		var s := Session.new([code, "wa"])
		s.choose_combo(index)
		var r := s.route()
		var air: bool = s.sim.move(0, r[0]).stance == "air"
		for t in 200:
			if s.sim.fighters[1].x - s.sim.fighters[0].x <= (150 if air else 130) * Sim.SUB:
				break
			s.tick(Sim.RIGHT)
		s.tick(0)
		if air:
			s.tick(Sim.UP)
			for t in 25:
				s.tick(0)
		for k in r.size():
			var me: Dictionary = s.sim.fighters[0]
			if k > 0:
				var prev: Dictionary = s.sim.move(0, r[k - 1])
				for t in 90:
					if (me.y == 0 and me.act != prev.id) if prev.stance == "air" else (me.hit or me.act != prev.id):
						break
					s.tick(0)
			var id := s.next_move()
			var key = Sim.COMMANDS.find_key(s.sim.move(0, id).get("button", -1))
			if id != r[k] or s.lit() != k or key != s.sim.move(0, r[k]).command or not Kit.KEY_INFO.has(key):
				bad.append("第 %d 套第 %d 步提示 %s" % [index + 1, k + 1, id])
				break
			s.tick(Sim.COMMANDS[key])
			for t in Sim.BUFFER:
				if me.act == r[k]:
					break
				s.tick(0)
		for t in 90:
			if s.done > 0:
				break
			s.tick(0)
		if not s.completed.has(index) or s.next_move() != "" or s.lit() != r.size():
			bad.append("第 %d 套沒完成" % (index + 1))
	check(bad.is_empty(), "%s 的 %d 套連招照提示逐鍵打完 %s" % [code, Sim.COMBOS[code].size(), bad])

func _test_moves_used(code: String) -> void:
	for level in ["easy", "hard"]:
		var used := {}
		var stuck := 0
		for g in 8:
			var sim := Sim.new([code, Sim.CHARS[g]])
			var bots := [Bot.new(level, g * 2 + 1, 0), Bot.new("easy" if level == "hard" else "hard", g * 2 + 2, 1)]
			for t in 6 * (99 * 60 + 300):
				if sim.winner != -2:
					break
				sim.step([bots[0].bits(sim), bots[1].bits(sim)])
				if sim.fighters[0].t == 0:
					used[sim.fighters[0].act] = used.get(sim.fighters[0].act, 0) + 1
			stuck += int(sim.winner == -2)
		var missing := ["shot", "sk1", "sk2", "ult", "punch", "kick", "kick2"].filter(func(id): return not used.has(id))
		check(missing.is_empty() and stuck == 0, "%s 的%s電腦遠程、技1、技2、必殺、連招都會用，沒有打不完 %s" % [code, "困難" if level == "hard" else "簡單", missing])
