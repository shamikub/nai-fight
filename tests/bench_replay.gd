# 量精彩重播的成本：一場打滿的對戰，紀錄占多少記憶體、每個 tick 多花多少時間、打完挑片段多久。
#   godot --headless --path . --script tests/bench_replay.gd
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Rollback := preload("res://scripts/rollback.gd")
const Recorder := preload("res://scripts/replay/recorder.gd")

func _init() -> void:
	for chars in [["xiao", "wa"], [["xiao", "wa"], ["dan", "shu"]]]:
		_run(chars)
	quit()

func _run(chars: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var session := Rollback.new(Sim.new(chars), 0)
	# 血量一直補滿：每回合都打到時間到，是最長的情況
	var rec := Recorder.new(session.sim.save_state())
	var spent: Array = []
	var held := [0, 0]
	while session.sim.winner == -2 and session.frame < 30000:
		if session.frame % 8 == 0:
			for i in 2:
				held[i] = [0, Sim.LEFT, Sim.RIGHT, Sim.PUNCH, Sim.KICK, Sim.SHOT, Sim.DOWN, Sim.SK1][rng.randi() % 8]
		session.tick(held[0])
		session.receive(1, session.remotes[1].size(), PackedByteArray([held[1]]), session.local.size(), 0)
		for f in session.sim.fighters:
			f.hp = maxi(f.hp, 60)
		for f in rec._sim.fighters:
			f.hp = maxi(f.hp, 60)
		var from := Time.get_ticks_usec()
		rec.follow(session)
		spent.append(Time.get_ticks_usec() - from)
	spent.sort()
	var total := 0
	for v in spent:
		total += v
	var from := Time.get_ticks_usec()
	var clips := rec.clips()
	print("%s：%d frame（%.0f 秒）　紀錄 %.0f KB　每 tick 平均 %.0f µs、p99 %d µs、最大 %d µs　挑片段 %.1f ms（%d 段）" % [
		"雙人" if chars[0] is Array else "單挑", rec.frame(), rec.frame() / 60.0, rec.memory_bytes() / 1024.0,
		float(total) / spent.size(), spent[spent.size() * 99 / 100], spent[-1], (Time.get_ticks_usec() - from) / 1000.0, clips.size()])
