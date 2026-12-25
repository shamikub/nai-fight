# 手機端的一場對戰：rollback、暫停、接回倒數、斷線後重連的時限。不碰畫面和網路，main.gd 和測試共用。
extends RefCounted

const Sim := preload("res://scripts/sim.gd")
const Rollback := preload("res://scripts/rollback.gd")
const GIVE_UP_MS := 15000  # 自己斷線這麼久還連不回來就放棄（伺服器只保留約 10 秒）
const TRY_MS := 3500       # 一次連線嘗試的時限；換網路的當下第一次常常送不出去
const RETRY_MS := 500

var side := 0
var session: RefCounted   # Rollback
var away := 0             # 伺服器說誰不在（每個座位一個 bit）
var chances := [3, 3, 3]  # 各座位還能斷線幾次
var hold_until := 0       # 等待的時限（Time.get_ticks_msec）
var go_at := 0            # 恢復倒數結束的時間，0 = 沒在倒數
var lost_at := 0          # 自己斷線的時間，0 = 連線中
var _next_try := 0

# items：道具順序的種子（伺服器給的），0 = 沒有道具；cpu：電腦的座位
func _init(new_side: int, chars: Array, items := 0, cpu := []) -> void:
	side = new_side
	var sim := Sim.new(chars, items)
	sim.freeze = Sim.INTRO_TICKS
	session = Rollback.new(sim, side, 0, sim.fighters.size(), [], cpu)

# 對戰停住中（等人、倒數、自己重連）
func paused() -> bool:
	return lost_at != 0 or away != 0 or go_at != 0

func suspend(mask: int, left_ms: int, left_chances: Array, now: int) -> void:
	away = mask
	chances = left_chances
	hold_until = now + left_ms
	go_at = 0

# 伺服器送來的完整狀態（net.resume_match 的 info）
func resume(info: Dictionary, now: int) -> void:
	side = info.side
	var sim := Sim.new(info.chars)
	sim.load_state(info.state)
	var gone := range(sim.fighters.size()).filter(func(i): return sim.fighters[i].gone)  # 中途淘汰的人不會再有輸入
	session = Rollback.new(sim, side, info.frame, sim.fighters.size(), gone, info.get("cpu", []))
	lost_at = 0
	away = 0
	go_at = now + info.countdown_ms if info.countdown_ms > 0 else 0

# 每個 physics tick 呼叫；回傳 true 代表模擬前進了。停住時仍要送 session.outgoing()，伺服器才知道人還在
func tick(bits: int, now: int) -> bool:
	if lost_at != 0 or away != 0:
		return false
	if go_at != 0:
		if now < go_at:
			return false
		go_at = 0
	return session.tick(bits)

# 自己和伺服器斷線了
func lose(now: int) -> void:
	if lost_at == 0:
		lost_at = now
		hold_until = now + 10000
		go_at = 0
		_next_try = now
	else:  # 某次重連失敗：稍等再試
		_next_try = now + RETRY_MS

# 重連中，現在該發起一次新的連線嗎
func should_try(now: int) -> bool:
	if lost_at == 0 or now < _next_try:
		return false
	_next_try = now + TRY_MS
	return true

func gave_up(now: int) -> bool:
	return lost_at != 0 and now - lost_at >= GIVE_UP_MS
