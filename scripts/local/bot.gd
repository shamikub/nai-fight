# 電腦對手。只讀對戰狀態、只回傳和玩家一樣的輸入位元：不改血量、傷害、冷卻。
# 對手的一舉一動要晚 delay 個 tick 才看得到（像人的反應時間），自己的狀態則是即時的。
# 亂數都在這裡，同一個種子、同樣的對局會走出一樣的結果。
extends RefCounted

const Sim := preload("res://scripts/sim.gd")
const ItemSense := preload("res://scripts/local/item_sense.gd")

# delay 反應延遲（tick）；think 閒著時多久想一次；block/dodge/punish/antiair 看到機會時做對的機率；
# attack 有機會時出手的機率；wary 對手愛出手又靠得近時先舉手的機率；route 連招最多幾下；ult 有氣時用必殺的機率；rest 出完一輪後發呆多久；
# item 每次有道具出現時會去搶的機率
const LEVELS := {
	"easy": {"delay": 34, "think": [12, 28], "block": 0.25, "dodge": 0.1, "punish": 0.1, "antiair": 0.1,
		"attack": 0.8, "wary": 0.12, "route": 2, "ult": 0.15, "rest": [10, 30], "item": 0.5},
	"hard": {"delay": 14, "think": [4, 9], "block": 0.85, "dodge": 0.7, "punish": 0.92, "antiair": 0.85,
		"attack": 0.85, "wary": 0.6, "route": 8, "ult": 0.9, "rest": [0, 4], "item": 1.0},
}

# 每隻角色自己的打法在 styles/<代號>.gd 的 STYLE；沒有檔案就用共用打法。欄位都可以省略：
#   keep [近, 遠] 平常想保持的距離（像素）；jump 困難電腦在中距離跳進去的機率
#   tune {難度: {欄位: 值}} 改 LEVELS 的欄位（delay 不能改：反應時間大家一樣）
#   react {連招: {難度: 機率}} 看到對手近身出招時，不格擋、改用這招應付
#   punish [連招] 對手收招時多考慮的連招，用在共用打法不會選的瞬移類
#   rules 平常依序檢查：gap 距離範圍、when 全部成立才算（見 _is）、難度: 每次想到時出手的機率
#   space [近, 遠] 困難電腦想站的距離；pokes [[招, 最近, 最遠, 困難機率, 簡單機率]] 依距離主動出招（機率是每想一次）
#   favor {起手招: 倍數} 挑連招時的偏好；leap [機率, 最近, 最遠] 跳進去接跳攻擊連招，下落打得到才出招（只有困難）
#   antiair 對空可以用的招；guarding 對手縮著格擋時用的招
#   reversal [招, 距離, 困難機率, 簡單機率] 挨完打起身反打；armor [招, 困難機率, 簡單機率] 用霸體招硬吃
static var _styles := {}

static func _style(code: String) -> Dictionary:
	if not _styles.has(code):
		var path := "res://scripts/local/styles/%s.gd" % code
		_styles[code] = load(path).STYLE if ResourceLoader.exists(path) else {}
	return _styles[code]

const FOCUS_TICKS := [30, 90]  # 大亂鬥：多久重新想一次要打誰
const FOCUS_MAX := 0.5          # 盯同一個人的時間超過這個比例，下次就想換人
const FOCUS_FORCE := 0.52       # 超過這個比例，眼前有機會也不打，直接過去找另一個

var side := 1
var foe := 0                 # 現在面對的人（sim 決定的：最近的那個）
var level: Dictionary
var style := {}
var _name := ""
var rng := RandomNumberGenerator.new()

var _seen := {}              # 座位 -> 他最近幾個 tick 的樣子，[0] 是現在看得到的
var _focus := -1             # 大亂鬥：想打的人；和 foe 不同時就往他那邊移動
var _focus_left := 0
var _focus_time := {}        # 座位 -> 面對他多久
var _plan: Array = []        # 正在打的連招（招式 id）
var _at := 0
var _phase := ""             # ""、lead（起跳中）、press、confirm
var _wait := 0
var _move := 0               # 正在按住的方向
var _move_ticks := 0
var _rest := 0
var _last := 0               # 上一個 tick 送出的輸入
var _noticed := ""           # 已經決定過怎麼應付的那一次出招
var _shot_noticed := false
var _swings: Array = []      # 最近看到對手出招的時間（tick）
var _tick := 0
var _blocking := false       # 上一個 tick 在擋
var _was_hit := false
var _rolls := {}
var _code := ""             # 自己的角色

func _init(level_name := "hard", seed_value := 0, own_side := 1) -> void:
	_name = level_name
	level = LEVELS[level_name]
	side = own_side
	rng.seed = seed_value

# 每個 tick 呼叫一次（在 sim.step 之前）
func bits(sim: RefCounted) -> int:
	var out := _decide(sim)
	# 同一顆鍵要放開一下才算再按一次
	var repeat := out & _last & Sim.BUTTON_MASK
	if repeat:
		out &= ~Sim.BUTTON_MASK
		if _phase == "confirm":  # 這一下沒按到：下一 tick 再按
			_phase = "press"
	_last = out
	return out

func _reset() -> void:
	_plan = []
	_phase = ""
	_move = 0
	_move_ticks = 0

# 每個對手都要記，換目標時才不會變成看得到他當下的動作
func _observe(sim: RefCounted) -> Dictionary:
	if foe != sim.fighters[side].foe:
		foe = sim.fighters[side].foe
		_swings.clear()
		_noticed = ""
	for i in sim.fighters.size():
		if i != side:
			_remember(sim, i)
	if sim.melee() and range(sim.fighters.size()).all(sim.alive):  # 只剩一個對手時沒得選，不算
		_focus_time[foe] = _focus_time.get(foe, 0) + 1
	return _seen[foe][0]

func _remember(sim: RefCounted, i: int) -> void:
	var f: Dictionary = sim.fighters[i]
	var now := {"x": f.x / Sim.SUB, "y": f.y / Sim.SUB, "act": f.act, "t": f.t, "face": f.face, "shot": f.shot,
		"shot_by": f.shot_by, "shot_x": f.shot_x / Sim.SUB, "shot_t": f.shot_t, "shot_dir": f.shot_dir,
		"shot_phase": f.shot_phase, "vx": f.vx / Sim.SUB, "code": sim.chars[i]}
	var list: Array = _seen.get_or_add(i, [])
	list.append(now)
	while list.size() > level.delay + 1:
		list.pop_front()

# 大亂鬥要打誰：以最近的為主，盯太久就換另一個
func _choose(sim: RefCounted) -> void:
	_focus_left -= 1
	if _focus >= 0 and _focus_left > 0 and sim.alive(_focus):
		return
	_focus_left = rng.randi_range(FOCUS_TICKS[0], FOCUS_TICKS[1])
	_focus = foe
	for i in sim.fighters.size():
		if i != side and i != foe and sim.alive(i):
			if _share(i) > FOCUS_MAX:
				_focus = i

# 面對眼前這個人的時間，和 other 相比佔幾成
func _share(other: int) -> float:
	var mine: int = _focus_time.get(foe, 0)
	return float(mine) / maxi(mine + _focus_time.get(other, 0), 1)

# 想打的人不是面前這個：走過去，面前的人擋路就跳過去
func _go_to_focus(sim: RefCounted, me: Dictionary, gap: int) -> int:
	var dir := Sim.RIGHT if sim.fighters[_focus].x > me.x else Sim.LEFT
	var blocked: bool = gap < 190 and (sim.fighters[foe].x > me.x) == (dir == Sim.RIGHT)
	return dir | (Sim.UP if blocked else 0)

func _decide(sim: RefCounted) -> int:
	var seen := _observe(sim)
	_tick += 1
	if seen.t == 0 and Sim.character(seen.code).moves.has(seen.act):
		_swings.append(_tick)
	while not _swings.is_empty() and _tick - _swings[0] > 150:
		_swings.pop_front()
	var me: Dictionary = sim.fighters[side]
	if _code != sim.chars[side]:  # 開場或雙人換角
		_code = sim.chars[side]
		style = _style(_code)
		level = LEVELS[_name].merged(style.get("tune", {}).get(_name, {}), true)
	if sim.winner != -2 or sim.freeze > 0 or sim.pause > 0 or me.out > 0:
		_reset()
		_seen.clear()
		return 0
	var mx: int = me.x / Sim.SUB
	var gap: int = absi(seen.x - mx)
	var toward := Sim.RIGHT if sim.fighters[foe].x >= me.x else Sim.LEFT  # 對手在哪一邊一眼就看得出來
	var back := Sim.LEFT if toward == Sim.RIGHT else Sim.RIGHT

	if me.act in ["hurt", "knockdown", "broken", "swap", "enter"]:
		_reset()
		_was_hit = true
		# 挨打時先按住格擋，對方一斷就擋得住
		return Sim.DOWN if me.act == "hurt" and _roll("hold_" + str(sim.time_left / 40), level.block) else 0

	# 剛擋完或剛挨完打
	if me.act in Sim.NEUTRAL and me.y == 0:
		if _blocking:
			_blocking = false
			if rng.randf() < level.punish and _plan_route(sim, me, gap, 13):
				return _follow(sim, me, seen, gap, toward)
		if _was_hit:
			_was_hit = false
			if style.has("reversal") and _reversal(me, seen, gap):
				return _follow(sim, me, seen, gap, toward)
			if rng.randf() < level.wary and me.guard > 300:
				_move = Sim.DOWN
				_move_ticks = rng.randi_range(8, 24)

	var guard := _defend(sim, me, seen, gap, back)
	if guard >= 0:
		return guard

	if not _plan.is_empty():
		return _follow(sim, me, seen, gap, toward)

	if _move_ticks > 0:
		_move_ticks -= 1
	if _rest > 0:
		_rest -= 1

	if not me.act in Sim.NEUTRAL:
		return _move if _move == Sim.DOWN else 0

	if level.route > 2:
		var away := ItemSense.avoid(sim, side, back)
		if away >= 0:
			return away
	var elsewhere := false
	if sim.melee():
		_choose(sim)
		elsewhere = _focus != foe and sim.alive(_focus)
		if elsewhere and _share(_focus) > FOCUS_FORCE:
			_move_ticks = 0
			return _go_to_focus(sim, me, gap)
	var chance := _opening(sim, me, seen, gap)
	if chance >= 0:
		return chance
	if elsewhere:
		_move_ticks = 0
		return _go_to_focus(sim, me, gap)
	if sim.item.phase > 0 and _roll("item%d-%d" % [sim.round_no, sim.item.n], level.item):
		var grab := ItemSense.seek(sim, side)
		if grab >= 0:
			_move_ticks = 0
			return grab
	if _move_ticks > 0:
		return _move
	return _neutral(sim, me, seen, gap, toward, back)

# 同一件事只擲一次骰子
func _roll(what: String, odds: float) -> bool:
	if not _rolls.has(what):
		if _rolls.size() > 40:
			_rolls.clear()
		_rolls[what] = rng.randf() < odds
	return _rolls[what]

# ---- 防守 ----

# 回傳要送的輸入；-1 = 沒有需要防守的事
func _defend(sim: RefCounted, me: Dictionary, seen: Dictionary, gap: int, back: int) -> int:
	if me.act == "block":
		_reset()
		_blocking = true
		return Sim.DOWN
	if me.y < 0 or not me.act in Sim.NEUTRAL:
		return -1
	if me.buff == "invincible":  # 不用擋，趁現在打
		return -1
	# 飛過來的道具
	if seen.shot_t > 0 and seen.shot_phase == 0:
		var mv: Dictionary = Sim.character(seen.shot_by).moves[seen.shot]
		var x: int = seen.shot_x + seen.shot_dir * mv.speed * level.delay
		var ahead: int = (me.x / Sim.SUB - x) * seen.shot_dir
		var eta: int = ahead / maxi(mv.speed, 1)
		if ahead > -60 and eta < 16 and mv.arc.is_empty():
			if not _shot_noticed:
				_shot_noticed = true
				if rng.randf() < level.block:
					_move = Sim.DOWN
					_move_ticks = maxi(eta, 0) + 10
					_plan = []
	else:
		_shot_noticed = false
	# 對手出招
	var mv: Dictionary = Sim.character(seen.code).moves.get(seen.act, {})
	if not mv.is_empty() and mv.damage > 0 and mv.speed == 0:
		var now: int = seen.t + level.delay  # 推算現在打到哪
		var key := "%s@%d" % [seen.act, (sim.time_left + seen.t) / 4]
		if now < mv.startup + mv.active and gap <= _reach(mv, sim.chars[side], sim.fighters[foe].buff) + 50 and key != _noticed:
			_noticed = key
			if mv.grab:
				if rng.randf() < level.dodge:  # 投技擋不住：跳開
					_reset()
					return Sim.UP | back
			elif style.has("armor") and _armor(sim, me, mv, gap, now):
				return _follow(sim, me, seen, gap, Sim.LEFT if back == Sim.RIGHT else Sim.RIGHT)
			elif _react(me):
				return _follow(sim, me, seen, gap, Sim.LEFT if back == Sim.RIGHT else Sim.RIGHT)
			elif rng.randf() < level.block and me.guard > 250:
				_reset()
				_move = Sim.DOWN
				_move_ticks = mv.startup + mv.active - now + 8
	if _move == Sim.DOWN and _move_ticks > 0:
		_move_ticks -= 1
		return Sim.DOWN
	return -1

func _react(me: Dictionary) -> bool:
	var react: Dictionary = style.get("react", {})
	for r in react:
		if rng.randf() < react[r][_name] and _begin(me, r):
			return true
	return false

# ---- 角色打法 ----

# 開始打一套；第一招現在出不來就不打
func _begin(me: Dictionary, r: String) -> bool:
	var plan := _trim(me, r.split(" "))
	if plan.is_empty():
		return false
	_start(plan)
	return true

func _is(what: String, me: Dictionary, seen: Dictionary) -> bool:
	match what:
		"swinging": return _swings.size() >= 2          # 對手最近一直出手
		"guarding": return seen.act in ["guard", "block"]
		"down": return seen.act == "knockdown"
		"busy":                                         # 對手剛出招（還在演）或道具在飛
			var mv: Dictionary = Sim.character(seen.code).moves.get(seen.act, {})
			return not mv.is_empty() and mv.total - seen.t - level.delay > 12 or seen.shot_t > 0 and seen.shot_phase == 0
		"cornered": return me.x < Sim.MIN_X + 130 * Sim.SUB or me.x > Sim.MAX_X - 130 * Sim.SUB
		"stock": return me.meter >= Sim.METER_STOCK
		"need_meter": return me.meter < 2 * Sim.METER_STOCK
	push_error("不認得的條件：" + what)
	return false

func _rule(me: Dictionary, seen: Dictionary, gap: int) -> bool:
	for rule in style.get("rules", []):
		if gap < rule.gap[0] or gap > rule.gap[1] or rng.randf() >= rule[_name]:
			continue
		var when: Array = rule.get("when", [])
		if seen.act == "knockdown" and not "down" in when:
			continue
		if when.all(func(w): return _is(w, me, seen)) and _begin(me, rule.plan):
			return true
	return false

func _odds(rule: Array, from: int) -> float:
	return rule[from] if level.route > 2 else rule[from + 1]

func _usable(me: Dictionary, id: String) -> bool:
	var mv: Dictionary = Sim.character(_code).moves[id]
	return _ready(me, mv) and (id != "ult" or rng.randf() < level.ult)

# 依距離主動出招；招式接得下去就順著示範連招打
func _poke(sim: RefCounted, me: Dictionary, seen: Dictionary, gap: int) -> bool:
	if level.route > 2 and seen.act in ["guard", "block"] and style.has("guarding") and gap <= _reach(Sim.character(_code).moves[style.guarding], seen.code):
		if _usable(me, style.guarding) and rng.randf() < 0.3:
			_start([style.guarding])
			return true
	for rule: Array in style.get("pokes", []):
		if gap < rule[1] or gap > rule[2] or seen.y < 0 or rng.randf() >= _odds(rule, 3):
			continue
		if not _usable(me, rule[0]):
			continue
		var routes: Array = Sim.COMBOS[_code].map(func(r): return String(r).split(" ")).filter(
			func(r): return r[0] == rule[0])
		var plan: Array = [rule[0]]
		if not routes.is_empty():
			var longer := _trim(me, routes[rng.randi_range(0, routes.size() - 1)])
			if not longer.is_empty() and (not "ult" in longer or rng.randf() < level.ult):
				plan = longer
		_start(plan)
		return true
	return false

func _jump_in(me: Dictionary, gap: int, hard: bool) -> bool:
	var rule: Array = style.get("leap", [0.0, 0, 0])
	if not hard or gap < rule[1] or gap > rule[2] or rng.randf() >= rule[0]:
		return false
	var jumps: Array = Sim.COMBOS[_code].filter(func(r): return r.begins_with("j_"))
	if jumps.is_empty():
		return false
	var plan := _trim(me, String(jumps[rng.randi_range(0, jumps.size() - 1)]).split(" "))
	if plan.is_empty():
		return false
	_start(plan)
	return true

func _reversal(me: Dictionary, seen: Dictionary, gap: int) -> bool:
	var rule: Array = style.reversal
	if gap > rule[1] or not _usable(me, rule[0]) or seen.y < -60 or rng.randf() >= _odds(rule, 2):
		return false
	_start([rule[0]])
	return true

# 對手的招還沒打到、自己的霸體招打得到：硬吃換一下
func _armor(sim: RefCounted, me: Dictionary, theirs: Dictionary, gap: int, now: int) -> bool:
	var rule: Array = style.armor
	var mine: Dictionary = Sim.character(_code).moves[rule[0]]
	if theirs.low or now >= theirs.startup or gap > _reach(mine, sim.chars[foe]) - 20 or not _ready(me, mine):
		return false
	if rng.randf() >= _odds(rule, 1):
		return false
	_reset()
	var routes: Array = Sim.COMBOS[_code].map(func(r): return String(r).split(" ")).filter(func(r): return r[0] == rule[0])
	_start(_trim(me, routes[0]) if not routes.is_empty() else [rule[0]])
	return true

# ---- 抓空檔 ----

func _opening(sim: RefCounted, me: Dictionary, seen: Dictionary, gap: int) -> int:
	# 對手收招中或破防
	var free := 0
	var key := ""
	var mv: Dictionary = Sim.character(seen.code).moves.get(seen.act, {})
	if seen.act == "broken":
		free = Sim.BREAK_TICKS - seen.t - level.delay
		key = "b%d" % ((sim.time_left + seen.t) / 4)
	elif not mv.is_empty():
		var now: int = seen.t + level.delay
		if now >= mv.startup + mv.active:
			free = mv.total - now
			key = "p%d" % ((sim.time_left + seen.t) / 4)
	if free > 5 and seen.y == 0 and _roll(key, level.punish):
		for r: String in style.get("punish", []):
			var need := 0
			var first: Dictionary = Sim.character(_code).moves[r.get_slice(" ", 0)]
			var then: Dictionary = Sim.character(_code).moves[r.get_slice(" ", 1)]
			need = first.startup + first.active + then.startup
			if gap > 170 and free > need and _begin(me, r):
				return _follow(sim, me, seen, gap, Sim.RIGHT if sim.fighters[foe].x >= me.x else Sim.LEFT)
		if _plan_route(sim, me, gap, free):
			return _follow(sim, me, seen, gap, Sim.RIGHT if sim.fighters[foe].x >= me.x else Sim.LEFT)
	# 對空
	if seen.y < -20 and gap < 230 and seen.act != "hurt" and _roll("air%d" % (sim.time_left / 40), level.antiair):
		var best := ""
		var top := 0
		for id in style.get("antiair", ["sk2", "punch", "kick", "sk1"]):
			var a: Dictionary = Sim.character(sim.chars[side]).moves[id]
			var high: int = -a.hitbox[1]
			if a.damage > 0 and not a.grab and not a.low and a.speed == 0 and high > top and gap <= _reach(a, seen.code, me.buff) and _ready(me, a) and (id != "ult" or rng.randf() < level.ult):
				top = high
				best = id
		if best != "" and top >= 150:
			_start([best])
			return _follow(sim, me, seen, gap, Sim.RIGHT if sim.fighters[foe].x >= me.x else Sim.LEFT)
	return -1

# ---- 平常 ----

func _neutral(sim: RefCounted, me: Dictionary, seen: Dictionary, gap: int, toward: int, back: int) -> int:
	_move = 0
	_move_ticks = rng.randi_range(level.think[0], level.think[1])
	var moves: Dictionary = Sim.character(sim.chars[side]).moves
	var hard: bool = level.route > 2
	# 對手縮著格擋：高手用投技破
	if hard and seen.act in ["guard", "block"]:
		for mv in moves.values():
			if mv.grab and mv.stance == "stand" and not mv.chain and gap <= _reach(mv, seen.code, me.buff) and _ready(me, mv) and rng.randf() < 0.7:
				_start([mv.id])
				return _follow(sim, me, seen, gap, toward)
	var down: bool = seen.act == "knockdown"
	if _rest == 0 and _rule(me, seen, gap):
		return _follow(sim, me, seen, gap, toward)
	# 對手一直出手又在打得到的距離：先舉手，擋到再反擊
	if not down and _swings.size() >= 3 and gap < 230 and me.guard > 350 and rng.randf() < level.wary:
		_move = Sim.DOWN
		_move_ticks = rng.randi_range(14, 36)
		return _move
	if not style.is_empty() and not down and _rest == 0:
		if _poke(sim, me, seen, gap) or _jump_in(me, gap, hard):
			return _follow(sim, me, seen, gap, toward)
	if _rest == 0 and not down and rng.randf() < level.attack and _plan_route(sim, me, gap, 999):
		return _follow(sim, me, seen, gap, toward)
	# 中距離：跳進去
	if hard and not down and gap > 170 and gap < 330 and rng.randf() < style.get("jump", 0.12):
		var jumps: Array = Sim.COMBOS[sim.chars[side]].filter(func(r): return r.begins_with("j_"))
		if not jumps.is_empty():
			_start(_trim(me, String(jumps[rng.randi_range(0, jumps.size() - 1)]).split(" ")))
			return _follow(sim, me, seen, gap, toward)
	var dice := rng.randf()
	if not hard:  # 簡單：走走停停
		_move = toward if dice < 0.5 and gap > 130 else (back if dice > 0.88 else 0)
	elif down:
		_move = toward if gap > 190 else 0
	elif style.has("space"):  # 維持這隻角色喜歡的距離
		var near: int = style.space[0]
		var far: int = style.space[1]
		if gap > far:
			_move = toward if dice < 0.9 else Sim.DOWN
		elif gap < near:
			_move = back if dice < 0.6 else (Sim.DOWN if dice < 0.75 else toward)
		else:
			_move = toward if dice < 0.35 else (back if dice < 0.6 else (Sim.DOWN if dice < 0.75 else 0))
	elif gap > 170:
		_move = toward if dice < 0.88 else (back if dice < 0.93 else Sim.DOWN)
	else:
		_move = back if dice < 0.3 else (Sim.DOWN if dice < 0.5 else toward)
	var keep: Array = style.get("keep", [])
	if hard and down and not keep.is_empty() and gap < keep[0]:  # 趁對手倒地拉開；背後沒路就跳過去
		if _is("cornered", me, seen):
			_move_ticks = 1
			_move = Sim.UP | toward
		else:
			_move = back
	elif hard and not keep.is_empty() and not down and dice < 0.8:
		if gap < keep[0] and not _is("cornered", me, seen):
			_move = back
		elif gap > keep[1]:
			_move = toward
		elif gap > 170 and _move == toward and rng.randf() < 0.5:
			_move = 0
	if _move == Sim.DOWN and me.guard < 300:
		_move = back
	return _move

# 挑一套打得到的招：優先連招表，傷害越高越常選；free = 對手還有幾 tick 不能動
func _plan_route(sim: RefCounted, me: Dictionary, gap: int, free: int) -> bool:
	var code: String = sim.chars[side]
	var foe: String = sim.chars[foe]
	var moves: Dictionary = Sim.character(code).moves
	var use_ult: bool = me.meter >= Sim.METER_STOCK and me.buff != "invincible" and rng.randf() < level.ult
	var options: Array = []
	var routes: Array = Sim.COMBOS[code].map(func(r): return String(r).split(" "))
	for id in moves:
		if not moves[id].chain and moves[id].stance == "stand":
			routes.append(PackedStringArray([id]))
	for r: PackedStringArray in routes:
		var first: Dictionary = moves[r[0]]
		if first.stance == "air" or first.damage == 0 or first.counter:
			continue
		var plan := _trim(me, r)
		if plan.is_empty() or ("ult" in plan and not use_ult):
			continue
		if first.startup >= free or gap > _reach(first, foe, me.buff) - 12:
			continue
		var damage := 0
		for k in plan.size():
			damage += Sim.scaled(moves[plan[k]].damage, k + 1)
		var weight := float(damage) if level.route > 2 else 1.0
		if level.route > 2:
			weight *= weight
			if free > 30:  # 對手能動：起手慢的招容易被打斷
				var quick := 8.0 / maxf(first.startup, 8)
				weight *= quick * quick * quick
			if "ult" in plan:
				weight *= 3.0
			weight *= style.get("favor", {}).get(r[0], 1.0)
		elif plan.size() == 1 and r[0] in ["punch", "kick"]:
			weight = 4.0
		options.append([plan, weight])
	if options.is_empty():
		return false
	var total := 0.0
	for o in options:
		total += o[1]
	var pick := rng.randf() * total
	for o in options:
		pick -= o[1]
		if pick <= 0.0:
			_start(o[0])
			return true
	_start(options.back()[0])
	return true

# 依難度和目前的怒氣、冷卻，把連招截到能打的長度
func _trim(me: Dictionary, r: PackedStringArray) -> Array:
	var out: Array = []
	var moves: Dictionary = Sim.character(_code).moves
	for id in r:
		if out.size() >= level.route or not _ready(me, moves[id]):
			break
		out.append(id)
	return out

static func _ready(me: Dictionary, mv: Dictionary) -> bool:
	if me.meter < mv.cost or (mv.cooldown > 0 and me[Sim.cooldown_key(mv)] > 0):
		return false
	return mv.speed == 0 or me.shot_t == 0

# 兩人中心相距多少像素以內打得到
static func _reach(mv: Dictionary, foe: String, buff := "") -> int:
	if mv.at_foe or mv.drop or mv.behind:
		return 2000
	var half: int = Sim.BODY[foe][0] / 2
	if mv.speed > 0:
		if not mv.arc.is_empty():  # 拋物線：算落地點
			var y := 0
			var vy: int = mv.arc[0]
			var n := 0
			while n < 200:
				vy += mv.arc[1]
				y += vy
				n += 1
				if y >= -(mv.hitbox[1] + mv.hitbox[3]) * Sim.SUB:
					break
			return mv.speed * n + mv.hitbox[0] + mv.hitbox[2] + half - 30
		return mini(mv.speed * mv.life, 900)
	var box := Sim.reach_box(mv.hitbox, buff)
	var out: int = box[0] + box[2] + half + mv.sweep * mv.active
	out += mv.dash * (mv.startup + mv.active) * 3 / 4
	if not mv.hopping.is_empty():
		out += mv.hopping[1] / Sim.SUB * mv.active * 3 / 4
	elif not mv.hop.is_empty():
		out += mv.hop[1] / Sim.SUB * mv.active / 2
	return out

# ---- 出招 ----

func _start(plan: Array) -> void:
	_plan = plan
	_at = 0
	_wait = 0
	_move = 0
	_move_ticks = 0
	_phase = "press" if plan.is_empty() else "start"

func _end() -> void:
	_reset()
	_rest = rng.randi_range(level.rest[0], level.rest[1])

# 照 _plan 一顆一顆按：出得來才往下，打中（或被擋）才接下一招
func _follow(sim: RefCounted, me: Dictionary, seen: Dictionary, gap: int, toward: int) -> int:
	if _plan.is_empty():
		return 0
	var moves: Dictionary = Sim.character(sim.chars[side]).moves
	var mv: Dictionary = moves[_plan[_at]]
	_wait += 1
	match _phase:
		"start":
			_wait = 0
			if mv.stance == "air":
				_phase = "lead"
				return Sim.UP | toward
			_phase = "confirm"
			return mv.button
		"lead":  # 起跳後往下落時出招
			var close: bool = _wait >= 24 or _wait >= 14 and gap < 120
			if style.has("leap"):  # 往下落、打得到了才出招，落地才接得上
				close = me.vy > 0 and (gap <= _reach(mv, seen.code) - 60 and me.y > -200 * Sim.SUB or me.y > -90 * Sim.SUB)
			if me.y < 0 and close:
				_phase = "confirm"
				_wait = 0
				return mv.button | toward
			if _wait > 45:
				_end()
			return toward
		"press":
			_phase = "confirm"
			_wait = 0
			return mv.button
		"confirm":
			if me.act == mv.id:
				if _at + 1 >= _plan.size():
					_end()
				elif mv.stance != "air" and (me.hit or mv.free_cancel and me.t >= mv.startup + mv.active - 2):
					_next()
					return _follow(sim, me, seen, gap, toward)
				return 0
			if mv.stance == "air" and me.y == 0 and _at + 1 < _plan.size() and me.act in Sim.NEUTRAL and _wait > 6:
				_next()  # 跳攻擊落地後接地面招
				return _follow(sim, me, seen, gap, toward)
			if _wait > Sim.BUFFER + 2:
				_end()  # 揮空或沒出來
	return 0

func _next() -> void:
	_at += 1
	_phase = "press"
	_wait = 0
