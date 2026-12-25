# 單機對戰：練習模式（用按鍵位元照著提示打完每一套連招、回血、怒氣、重置）。
#   godot --headless --path . --script tests/test_local.gd
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Session := preload("res://scripts/local/session.gd")
var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1

func _init() -> void:
	_test_combos()
	_test_training()
	print("failures=%d" % failures)
	quit(1 if failures else 0)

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
