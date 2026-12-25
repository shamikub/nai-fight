# 一場本機對戰：不經伺服器，直接跑對戰規則。練習模式的木樁、回血、連招提示也在這裡。
# 不碰畫面，local_play.gd 和測試共用。玩家固定是 0 號位。
extends RefCounted

const Sim := preload("res://scripts/sim.gd")
const HEAL_AFTER := 60          # 雙方都閒下來這麼多 tick 就回滿血
const HEAL_BELOW := 70          # 血低於這個值不等了：練習模式不能有人倒下
const DONE_TICKS := 100         # 「連招完成」停留多久
const RESET_X := [520, 760]     # 重置位置（像素）

var chars: Array
var sim: RefCounted
var training := true
var bot: RefCounted            # 電腦對手；null = 木樁
var inputs: Array[int] = [0, 0]  # 上一個 tick 餵給 sim 的雙方輸入（重播用）
var dummy_guard := false       # 木樁一直格擋
var meter_full := true         # 玩家怒氣常滿

# 連招提示
var combo := 0                 # Sim.COMBOS 的第幾套；-1 = 不提示
var step := 0                  # 打中幾招了
var done := 0                  # 大於 0 = 剛完成整套
var blocked := false           # 上一下被木樁擋掉
var completed := {}            # 完成過的套數
var _pending := ""             # 已經出手、還沒打中的那一招

# 連段統計（玩家打出的）
var hits := 0
var damage := 0
var best_hits := 0
var best_damage := 0
var _idle := 0
var _items := 0                # 道具順序的種子；0 = 不會自己出現

func _init(characters: Array, is_training := true, items := 0) -> void:
	_items = items
	chars = characters.duplicate()
	training = is_training
	restart()

# 整場重來；練習模式就是重置位置
func restart() -> void:
	sim = Sim.new(chars, _items)
	if training:
		for i in 2:
			sim.fighters[i].x = RESET_X[i] * Sim.SUB
		_refill()
	else:
		sim.freeze = Sim.INTRO_TICKS
	step = 0
	done = 0
	_pending = ""
	hits = 0
	damage = 0
	blocked = false

func route() -> PackedStringArray:
	if combo < 0:
		return PackedStringArray()
	return String(Sim.COMBOS[chars[0]][combo]).split(" ")

# 下一個要按的招式 id；沒有提示時是空字串
func next_move() -> String:
	var r := route()
	if r.is_empty() or done > 0:
		return ""
	var k := step + (1 if _pending != "" else 0)
	return r[k] if k < r.size() else ""

# 畫面上亮起幾顆：按對、招式出得來就亮
func lit() -> int:
	return route().size() if done > 0 else step + (1 if _pending != "" else 0)

func choose_combo(index: int) -> void:
	combo = wrapi(index, -1, Sim.COMBOS[chars[0]].size())
	step = 0
	done = 0
	_pending = ""

func tick(bits: int) -> void:
	var other := 0
	if bot != null:
		other = bot.bits(sim)
	elif dummy_guard:
		other = Sim.DOWN
	if training:
		sim.time_left = Sim.ROUND_TICKS  # 沒有時間限制
		_refill()
	var before: int = sim.fighters[1].hp
	inputs = [bits, other]
	sim.step(inputs)
	var lost: int = maxi(before - sim.fighters[1].hp, 0)
	_count(lost)
	if training:
		_follow(lost)
		_heal()

func _refill() -> void:
	var me: Dictionary = sim.fighters[0]
	if meter_full and me.act in Sim.NEUTRAL:
		me.meter = Sim.MAX_METER

func _count(lost: int) -> void:
	var foe: Dictionary = sim.fighters[1]
	if lost == 0:
		return
	blocked = foe.act in ["block", "broken"]
	if blocked:
		return
	damage = damage + lost if foe.combo > 1 else lost
	hits = maxi(foe.combo, 1)
	best_hits = maxi(best_hits, hits)
	best_damage = maxi(best_damage, damage)

# 照著連招表走：招式出來算按對，打中才算接上；中途斷掉就從頭
func _follow(lost: int) -> void:
	var r := route()
	if r.is_empty():
		return
	if done > 0:
		done -= 1
	var me: Dictionary = sim.fighters[0]
	var foe: Dictionary = sim.fighters[1]
	if me.t == 0 and not sim.move(0, me.act).is_empty():  # 這一 tick 出了新招
		done = 0
		var want := step + (1 if _pending != "" else 0)
		if _pending == "" and want < r.size() and me.act == r[want]:
			_pending = me.act
		elif me.act == r[0]:
			step = 0
			_pending = me.act
		else:
			step = 0
			_pending = ""
	if lost > 0 and _pending != "":
		if foe.act in ["block", "broken"]:
			step = 0
			_pending = ""
		else:
			if step > 0 and foe.combo < 2:  # 對手已經恢復過：前面的不算
				step = 0
				if _pending != r[0]:
					_pending = ""
					return
			step += 1
			_pending = ""
			if step >= r.size():
				step = 0
				done = DONE_TICKS
				completed[combo] = true
		return
	var flying: bool = me.shot_t > 0 and me.shot == _pending
	if _pending != "" and me.act != _pending and not flying:  # 揮空
		_pending = ""
		step = 0
	elif _pending == "" and step > 0 and foe.combo == 0:  # 太慢，對手恢復了
		step = 0

# 血量自動回復：雙方都回到待機一陣子就回滿
func _heal() -> void:
	var calm: bool = sim.fighters.all(func(f): return f.act in Sim.NEUTRAL)
	_idle = _idle + 1 if calm else 0
	for f in sim.fighters:
		if _idle >= HEAL_AFTER or f.hp < HEAL_BELOW:
			f.hp = Sim.MAX_HP
			f.guard = Sim.GUARD_MAX if _idle >= HEAL_AFTER else f.guard
