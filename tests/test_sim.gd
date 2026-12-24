extends SceneTree

const Sim := preload("res://scripts/sim.gd")
var failures := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1

func close(dist := 130.0) -> RefCounted:
	var s := Sim.new()
	s.fighters[0].x = 500.0
	s.fighters[1].x = 500.0 + dist
	return s

func run(s, a: int, b: int, ticks: int) -> void:
	for i in ticks:
		s.step([a, b])

func _init() -> void:
	var s = close()
	run(s, Sim.PUNCH, 0, 30)
	check(s.fighters[1].hp == 94, "拳打中一次只扣一次血（按住不連打）")
	s = close()
	run(s, Sim.KICK, Sim.BLOCK, 30)
	check(s.fighters[1].hp == 98, "防禦只受少量傷害")
	s = close(600.0)
	run(s, Sim.KICK, 0, 30)
	check(s.fighters[1].hp == 100, "距離太遠打不到")
	s = close()
	run(s, Sim.PUNCH, Sim.PUNCH, 30)
	check(s.fighters[0].hp == 94 and s.fighters[1].hp == 94, "同時出拳雙方都受傷")
	s = close()
	run(s, Sim.KICK, Sim.KICK, 30)
	check(s.fighters[0].hp == 90 and s.fighters[1].hp == 90, "同時出腳雙方都受傷")
	s = close(200.0)
	run(s, Sim.SPECIAL, 0, 50)
	run(s, 0, 0, 1)
	run(s, Sim.SPECIAL, 0, 40)
	check(s.fighters[1].hp == 80, "必殺技有冷卻時間")
	s = close()
	s.fighters[1].hp = 3
	run(s, Sim.PUNCH, 0, 20)
	check(s.winner == 0, "血量歸零判定勝負")
	s = close(600.0)
	run(s, 0, 0, Sim.ROUND_TICKS)
	check(s.winner == -1, "時間到同血量為平手")
	s = close(600.0)
	run(s, Sim.LEFT, Sim.RIGHT, 600)
	check(s.fighters[0].x == Sim.MIN_X and s.fighters[1].x == Sim.MAX_X, "不會走出場外")
	s = close()
	run(s, Sim.JUMP, 0, 5)
	var up: bool = s.fighters[0].y < 0.0
	run(s, 0, 0, 60)
	check(up and s.fighters[0].y == 0.0, "跳起後會落地")
	print("failures=%d" % failures)
	quit(1 if failures else 0)
