# 單機對戰：練習模式（用按鍵位元照著提示打完每一套連招、回血、怒氣、重置）。
#   godot --headless --path . --script tests/test_local.gd
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Session := preload("res://scripts/local/session.gd")
const Bot := preload("res://scripts/local/bot.gd")
const Recorder := preload("res://scripts/replay/recorder.gd")
const Playback := preload("res://scripts/replay/playback.gd")
var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1

func _init() -> void:
	_test_combos()
	_test_training()
	_test_bot()
	_test_items()
	_test_styles()
	_test_replay()
	_test_screen.call_deferred()  # 要等視窗就緒才能掛畫面

# 用真的 main.gd 按按鈕：從暫停選單離開再進來，上面那排按鈕和道具列要還在
func _test_screen() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	main.signed_in = true  # 不測登入
	root.add_child(main)
	await process_frame
	var local: Node = main.local
	var bar: Control = local.overlay._bar
	for mode in ["training", "easy"]:
		var names := ["暫停"]
		if mode == "training":
			names += ["返回", "重置位置", "＋範圍", "＋攻擊", "＋無敵"]
		local.open(mode)
		local.page.start.emit(mode, ["wa", "dan"])
		for way in ["重選角色", "回首頁", "重新開始"]:
			press(bar, "暫停")
			press(local.overlay._menu, way)
			if way != "重新開始":
				if way == "回首頁":
					local.open(mode)
				local.page.start.emit(mode, ["dan", "wa"])
			var gone := names.filter(func(n): return not button(bar, n).is_visible_in_tree())
			check(gone.is_empty(), "%s：暫停 → %s 之後按鈕都在 %s" % [mode, way, gone])
		if mode == "training":
			press(bar, "返回")
			check(main.screen == "local_setup" and local.session == null, "練習模式按返回鍵直接回選角頁")
		else:
			check(not button(bar, "返回").is_visible_in_tree(), "電腦對戰畫面上沒有返回鍵")
			main._open("home")
	main._open("dojo")
	press(main.pages.dojo, "")
	check(main.screen == "home", "招式示範的返回鍵回首頁")
	main.queue_free()
	await process_frame
	print("failures=%d" % failures)
	quit(1 if failures else 0)

func button(parent: Control, label: String) -> Button:
	for b in parent.find_children("*", "Button", true, false):
		if b.get("label") == label:
			return b
	return null

func press(parent: Control, label: String) -> void:
	button(parent, label).pressed.emit()

func gap(s: Session) -> int:
	return (s.sim.fighters[1].x - s.sim.fighters[0].x) / Sim.SUB

# 和真人一樣：走近、照提示的下一招按鍵，前一招打中（跳攻擊是落地）才按下一顆
func play(s: Session, dist := 0) -> void:
	var r := s.route()
	var air: bool = s.sim.move(0, r[0]).stance == "air"
	if dist == 0:
		dist = 150 if air else 130
	for t in 200:
		if gap(s) <= dist:
			break
		s.tick(Sim.RIGHT)
	s.tick(0)
	if air:
		s.tick(Sim.UP)
		for t in 25:
			s.tick(0)
	var prev := ""
	for k in r.size():
		var mv: Dictionary = s.sim.move(0, r[k])
		if prev != "":
			var last: Dictionary = s.sim.move(0, prev)
			for t in 90:
				if last.stance == "air":
					if s.sim.fighters[0].y == 0 and s.sim.fighters[0].act != prev:
						break
				elif s.sim.fighters[0].hit or s.sim.fighters[0].act != prev:
					break
				s.tick(0)
		s.tick(mv.button)
		for t in Sim.BUFFER:
			if s.sim.fighters[0].act == r[k]:
				break
			s.tick(0)
		prev = r[k]
	for t in 90:
		if s.done > 0:
			break
		s.tick(0)

func _test_combos() -> void:
	for c in Sim.CHARS:
		var bad := []
		for k in Sim.COMBOS[c].size():
			for foe in Sim.CHARS:
				var s := Session.new([c, foe])
				s.choose_combo(k)
				play(s)
				if s.done == 0 or not s.completed.has(k) or s.hits < s.route().size():
					bad.append("%s#%d(打中 %d)" % [foe, k + 1, s.hits])
		check(bad.is_empty(), "%s 的 %d 套連招都能在練習模式完成（木樁八種）%s" % [c, Sim.COMBOS[c].size(), bad])

# 練習模式：按了才有道具；電腦對戰：照種子掉，關掉就整場沒有
func _test_items() -> void:
	var s := Session.new(["wa", "dan"])
	var came := false
	for t in 40 * 60:
		s.tick(0)
		came = came or s.sim.item.phase != 0
	check(not came, "練習模式不會自己掉道具")
	for kind in Sim.ITEMS:
		s.restart()
		s.sim.drop_item(kind)
		var spot: int = s.sim.item.x
		for t in 400:
			if s.sim.fighters[0].buff != "":
				break
			s.tick(Sim.RIGHT if s.sim.fighters[0].x < spot - 40 * Sim.SUB else 0)
		check(s.sim.fighters[0].buff == kind, "練習模式選「%s」就撿得到" % kind)
	for on in [true, false]:
		var bots := [Bot.new("hard", 3, 0), Bot.new("hard", 4, 1)]
		var sim := Sim.new(["wa", "shu"], 7 if on else 0)
		var seen := 0
		for t in 60 * 300:
			var both: Array[int] = [bots[0].bits(sim), bots[1].bits(sim)]
			sim.step(both)
			seen += int(sim.item.phase != 0)
			if sim.winner != -2:
				break
		check(sim.winner != -2 and (seen > 0) == on, "電腦對打一場，道具%s（有道具的格數 %d）" % ["開" if on else "關：整場沒有", seen])

func _test_training() -> void:
	var s := Session.new(["wa", "dan"])
	check(s.next_move() == "kick" and s.lit() == 0, "一開始提示第一顆")
	for t in 200:
		if gap(s) <= 130:
			break
		s.tick(Sim.RIGHT)
	s.tick(Sim.KICK)
	check(s.lit() == 1 and s.next_move() == "kick2", "按對就亮、提示下一顆")
	for t in 90:
		s.tick(0)
	check(s.lit() == 0 and s.step == 0, "太慢沒接上就從頭")
	s.tick(Sim.PUNCH)
	check(s.lit() == 0, "按錯不亮")
	for t in 200:
		s.tick(0)
	check(s.sim.fighters[1].hp == Sim.MAX_HP, "血量自動回復")
	check(s.hits >= 1 and s.damage > 0 and s.best_damage >= s.damage, "有連段數和傷害")
	check(s.sim.time_left > Sim.ROUND_TICKS - 2, "沒有時間限制")
	for t in 99 * 60:
		s.tick(Sim.PUNCH if t % 30 < 2 else (Sim.RIGHT if gap(s) > 130 else 0))
	check(s.sim.winner == -2 and s.sim.round_no == 1 and s.sim.fighters[1].hp > 0, "打再久也不會分出勝負")
	s.tick(Sim.ULT)
	for t in 120:
		s.tick(0)
	check(s.sim.fighters[0].meter == Sim.MAX_METER, "怒氣常滿")
	s.meter_full = false
	s.restart()
	s.sim.fighters[0].meter = 0
	s.tick(0)
	check(s.sim.fighters[0].meter == 0, "可以關掉怒氣常滿")
	s.tick(Sim.LEFT)
	s.restart()
	check(gap(s) == Session.RESET_X[1] - Session.RESET_X[0], "重置位置")
	# 木樁：站著挨打、或一直格擋
	for t in 200:
		if gap(s) <= 130:
			break
		s.tick(Sim.RIGHT)
	s.dummy_guard = true
	s.choose_combo(0)
	s.tick(Sim.KICK)
	for t in 40:
		s.tick(0)
	check(s.blocked and s.hits == 0 and s.lit() == 0, "一直格擋的木樁擋得住，連招不算")
	s.choose_combo(-1)
	check(s.route().is_empty() and s.next_move() == "", "可以關掉連招提示")

# 有角色打法的：招式名稱沒寫錯，簡單和困難都會用到遠程、技1、技2、必殺
func _test_styles() -> void:
	for code in ["xiao", "wa", "dan", "shu"]:
		var style: Dictionary = Bot._style(code)
		var moves: Dictionary = Sim.character(code).moves
		var named: Array = style.pokes.map(func(r): return r[0]) + style.favor.keys() + style.antiair
		for key in ["reversal", "armor"]:
			if style.has(key):
				named.append(style[key][0])
		if style.has("guarding"):
			named.append(style.guarding)
		check(named.all(func(id): return moves.has(id)), "%s 打法裡的招式都存在" % code)
		for level in ["easy", "hard"]:
			var used := {}
			for k in 24:  # 簡單很少放必殺：用齊了就停
				if ["shot", "sk1", "sk2", "ult"].all(func(id): return used.has(id)):
					break
				var s := Session.new([code, Sim.CHARS[k % Sim.CHARS.size()]], false)
				var mine := Bot.new(level, k + 1, 0)
				s.bot = Bot.new("easy" if level == "hard" else "hard", k + 100)
				for t in 6 * 99 * 60:
					if s.sim.winner != -2:
						break
					s.tick(mine.bits(s.sim))
					used[s.sim.fighters[0].act] = true
			var missing: Array = ["shot", "sk1", "sk2", "ult"].filter(func(id): return not used.has(id))
			check(missing.is_empty(), "%s %s 電腦用得到遠程、技1、技2、必殺 %s" % [code, level, missing])

# 打一整場，回傳每個 tick 雙方送出的輸入和最後的 checksum
func fight(chars: Array, levels: Array, seed_value: int) -> Array:
	var s := Session.new(chars, false)
	var left := Bot.new(levels[0], seed_value, 0)
	s.bot = Bot.new(levels[1], seed_value + 1)
	var log := PackedByteArray()
	var legal := true
	for t in 6 * 99 * 60:
		if s.sim.winner != -2:
			break
		var bits: int = left.bits(s.sim)
		legal = legal and bits >= 0 and bits <= Sim.INPUT_MASK
		log.append(bits)
		s.tick(bits)
	return [log, s.sim.checksum(), s.sim.winner, legal]

func _test_bot() -> void:
	var a := fight(["wa", "dan"], ["hard", "easy"], 7)
	var b := fight(["wa", "dan"], ["hard", "easy"], 7)
	check(a == b, "同一個種子打出一樣的對局")
	check(fight(["wa", "dan"], ["hard", "easy"], 8)[0] != a[0], "換種子就不一樣")
	check(a[2] == 0 and a[3], "困難打贏簡單，只送 1 byte 的輸入")
	var bad := []
	for code in Sim.CHARS:  # 八隻都能當電腦（左右都坐過）：三場至少贏兩場
		var won := 0
		for k in 3:
			var side := k % 2
			var chars := [code, "wa"] if side == 0 else ["wa", code]
			var levels := ["hard", "easy"] if side == 0 else ["easy", "hard"]
			var r := fight(chars, levels, 3 + k * 10)
			won += int(r[2] == side)
			if r[2] == -2:
				bad.append("%s 打不完" % code)
		if won < 2:
			bad.append("%s 只贏 %d" % [code, won])
	check(bad.is_empty(), "八隻角色的困難電腦都打得贏簡單 %s" % [bad])
	# 反應延遲：對手一出手，看得到之前電腦不能有任何不同
	for level in ["easy", "hard"]:
		var delay: int = Bot.LEVELS[level].delay
		var runs := []
		for press in [0, Sim.KICK]:
			var s := Session.new(["wa", "dan"], false)
			s.sim.freeze = 0
			s.sim.fighters[0].x = 500 * Sim.SUB
			s.sim.fighters[1].x = 900 * Sim.SUB
			var bot := Bot.new(level, 5)
			var out := []
			for t in 120:
				var mine: int = press if t == 60 else 0
				var bits: int = bot.bits(s.sim)
				out.append(bits)
				s.sim.step([mine, bits])
			runs.append(out)
		check(runs[0].slice(0, 60 + delay) == runs[1].slice(0, 60 + delay), "%s 電腦至少 %d tick 後才看得到對手出招" % [level, delay])

# 電腦對戰打完能剪出精彩片段，重算出來和當場一樣
func _test_replay() -> void:
	var s := Session.new(["wa", "dan"], false)
	s.bot = Bot.new("hard", 7)
	var mine := Bot.new("easy", 3, 0)
	var rec := Recorder.new(s.sim.save_state())
	for t in 60 * 400:
		if s.sim.winner != -2:
			break
		s.tick(mine.bits(s.sim))
		rec.add(s.inputs)
	check(s.sim.winner != -2, "錄影的那場打得完")
	var clips := rec.clips()
	check(not clips.is_empty() and clips.any(func(c): return c.final), "有決勝片段（%d 段）" % clips.size())
	var seg: Dictionary = rec.segments[0]
	check(rec.segments.size() == 1 and Recorder.rebuild(seg, seg.end).checksum() == s.sim.checksum(), "紀錄重算和當場完全一樣")
	for c in clips:
		var play := Playback.new(rec.segments[c.seg], c)
		for t in 2000:
			if play.done:
				break
			play.tick()
		check(play.done, "片段播得完：%s" % c.title)
