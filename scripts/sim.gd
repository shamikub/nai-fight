# 對戰規則。固定 60 tick、只用整數；不讀時間、節點、隨機數，同樣的輸入在任何裝置都算出同樣結果。
# 座標內部單位是 1/100 像素（SUB），畫面用 snapshot() 取得像素值。
extends RefCounted

enum { LEFT = 1, RIGHT = 2, UP = 4, DOWN = 8, LP = 16, HP = 32, LK = 64, HK = 128 }
const JUMP := UP
const PUNCH := LP
const KICK := LK
const INPUT_MASK := 255
const DIR_MASK := 15
const BUTTON_MASK := 240

const CHARS := ["long", "wa", "dan", "shu"]
const TICKS := 60
const ROUND_TICKS := 99 * TICKS
const MAX_HP := 180
const METER_STOCK := 100        # 一格怒氣；必殺耗一格（招式資料的 cost）
const MAX_METER := 3 * METER_STOCK
const ROUNDS_TO_WIN := 2        # 三戰兩勝
const ROUND_PAUSE := 150        # KO 後停多久換下一回合
const INTRO_TICKS := 90         # 回合開始前的倒數，期間不能動
const SUB := 100
const MIN_X := 80 * SUB
const MAX_X := 1200 * SUB
const BODY_W := 110 * SUB
const JUMP_V := -1700
const GRAVITY := 90
const BUFFER := 6           # 按鍵最多提早這麼多 tick 仍算數
const HISTORY := 16         # 指令輸入的時間窗
const KNOCKDOWN_TICKS := 40 # 倒地後到起身，期間無敵
const AIR_POP := -800       # 空中被打中時的上彈速度
const MOTIONS := ["623", "236", "214"]  # 同時符合時排前面的優先
const BUTTON_ORDER := [HK, HP, LK, LP]
const BUTTON_NAMES := {"LP": LP, "HP": HP, "LK": LK, "HK": HK}
# 兩鍵同按＝招式（手機上的技能鍵就是送這兩個位元），不必搖桿指令
const CHORDS := [[HP | HK, "ult"], [LP | LK, "sp1"], [LP | HP, "sp2"], [LK | HK, "sp3"]]
# 每個角色的主要連招（招式表畫面和自動測試共用；測試保證每一套都接得上）
const COMBOS := {
	"long": ["lp hp sp1", "c_lk c_lp c_hp sp2", "lk hk", "c_lk c_hk", "lp c_hp sp1", "lp hp ult"],
	"wa": ["lk hk", "c_lp c_hp sp1", "c_lk c_hk", "lp lk sp3", "lp hp sp1", "lk hp ult"],
	"dan": ["lp hp sp1", "c_lk c_lp c_hp sp1", "hp sp3", "c_lk c_hk", "lk hk", "lp hp ult"],
	"shu": ["lk hp hk sp3", "c_lk c_lp c_hp sp1", "lp lk hp sp1", "c_lp c_lk c_hk", "lp lk hp ult"],
}
# 受擊框寬高（像素），依角色體型：[站寬, 站高]；蹲下高度七成，空中四分之三
const BODY := {"long": [130, 195], "wa": [96, 228], "dan": [140, 190], "shu": [112, 205]}
const FIGHTER_KEYS := ["x", "y", "vx", "vy", "push", "hp", "face", "act", "t", "stun", "hit",
	"air_used", "low", "prev", "dirs", "buf", "motions", "age", "combo", "meter", "wins"]
const NEUTRAL := ["idle", "walk", "crouch"]
const GUARDABLE := ["idle", "walk", "crouch", "block", "crouch_block"]

static var _data := {}  # 角色代號 -> {"walk": int, "moves": {id: move}}

var chars: Array = []
var fighters: Array = []
var time_left := ROUND_TICKS
var winner := -2  # 整場比賽：-2 進行中，-1 平手，0/1 勝方
var rounds_to_win := ROUNDS_TO_WIN
var round_no := 1
var freeze := 0    # 倒數中，雙方不能動
var pause := 0     # 回合結束後的停頓

func _init(characters: Array = ["long", "wa"]) -> void:
	chars = characters.duplicate()
	for c in chars:
		character(c)
	for i in 2:
		fighters.append(_fresh(i))

func _fresh(i: int) -> Dictionary:
	return {"x": (360 if i == 0 else 920) * SUB, "y": 0, "vx": 0, "vy": 0, "push": 0,
		"hp": MAX_HP, "face": 1 if i == 0 else -1, "act": "idle", "t": 0, "stun": 0, "hit": false,
		"air_used": false, "low": false, "prev": 0, "dirs": [], "buf": 0, "motions": [], "age": 0,
		"combo": 0, "meter": 0, "wins": 0}

func _next_round() -> void:
	for i in 2:
		var old: Dictionary = fighters[i]
		var f := _fresh(i)
		f.meter = old.meter  # 氣條和勝場帶到下一回合
		f.wins = old.wins
		f.prev = old.prev
		fighters[i] = f
	time_left = ROUND_TICKS
	round_no += 1
	freeze = INTRO_TICKS

# ---- 招式資料 ----

static func character(code: String) -> Dictionary:
	if _data.has(code):
		return _data[code]
	var path := "res://data/moves/%s.json" % code
	var raw = JSON.parse_string(FileAccess.get_file_as_string(path))
	var out := {"walk": 5, "moves": {}}
	if not raw is Dictionary or not raw.has("moves"):
		push_error("招式資料讀取失敗：" + path)
		return out
	out.walk = int(raw.get("walk", 5))
	for src in raw.moves:
		var mv := _parse_move(src)
		if mv.is_empty():
			push_error("招式格式錯誤：%s %s" % [path, src])
		else:
			out.moves[mv.id] = mv
	_data[code] = out
	return out

# command：LP｜2+LP（蹲）｜j.LP（空中）｜236+LP（指令技，面向右的數字鍵方向）
static func _parse_move(src: Dictionary) -> Dictionary:
	for key in ["id", "command", "startup", "active", "recovery", "damage", "hitstun", "blockstun",
			"push", "hitbox", "height", "cancel_into"]:
		if not src.has(key):
			return {}
	var cmd: String = src.command
	var stance := "stand"
	var motion := ""
	if cmd.begins_with("j."):
		stance = "air"
		cmd = cmd.substr(2)
	elif cmd.begins_with("2+"):
		stance = "crouch"
		cmd = cmd.substr(2)
	elif cmd == "HP+HK":
		stance = "stand"
		cmd = "HP"
	elif "+" in cmd:
		motion = cmd.get_slice("+", 0)
		cmd = cmd.get_slice("+", 1)
		if not motion in MOTIONS:
			return {}
	if not BUTTON_NAMES.has(cmd) or not src.height in ["high", "mid", "low"] or src.hitbox.size() != 4:
		return {}
	var mv := {"id": String(src.id), "stance": stance, "motion": motion, "button": BUTTON_NAMES[cmd],
		"height": String(src.height), "cancel_into": Array(src.cancel_into),
		"knockdown": bool(src.get("knockdown", false)), "hitbox": [],
		# 起手／命中／收招的逐格張數，只給畫面播圖用
		"frames": Array(src.get("frames", [])).map(func(v): return int(v))}
	for v in src.hitbox:
		mv.hitbox.append(int(v))
	for key in ["startup", "active", "recovery", "damage", "hitstun", "blockstun", "push"]:
		mv[key] = int(src[key])
	mv["chip"] = int(src.get("chip", mv.damage / 5))
	mv["cost"] = int(src.get("cost", 0))
	mv["total"] = mv.startup + mv.active + mv.recovery
	return mv

# 第 i 位角色的招式；id 不是招式時回傳空字典
func move(i: int, id: String) -> Dictionary:
	return character(chars[i]).moves.get(id, {})

# ---- 模擬 ----

func step(inputs: Array) -> void:
	if winner != -2:
		return
	if freeze > 0:
		freeze -= 1
		for i in 2:
			fighters[i].prev = int(inputs[i]) & INPUT_MASK
		return
	if pause > 0:
		# 回合已分勝負：只讓擊飛、倒地的動作演完
		pause -= 1
		for i in 2:
			fighters[i].t += 1
			_physics(i)
		if pause == 0:
			_next_round()
		return
	var xs := [fighters[0].x, fighters[1].x]  # 雙方都依移動前的位置決定面向
	for i in 2:
		_control(i, int(inputs[i]) & INPUT_MASK, xs[1 - i])
	for i in 2:
		_physics(i)
	_separate()
	# 先記下雙方打中的招式再一起套用，同一 tick 對打才公平
	var hits := [_contact(0), _contact(1)]
	for i in 2:
		if not hits[i].is_empty():
			_apply_hit(i, hits[i])
	time_left -= 1
	var a: int = fighters[0].hp
	var b: int = fighters[1].hp
	if a <= 0 or b <= 0 or time_left <= 0:
		_end_round(-1 if a == b else (0 if a > b else 1))

func _end_round(who: int) -> void:
	if who >= 0:
		fighters[who].wins += 1
		_set_act(fighters[who], "win")
	for i in 2:
		if fighters[i].hp <= 0:
			fighters[i].stun = ROUND_PAUSE * 2
			_set_act(fighters[i], "knockdown")
	var w0: int = fighters[0].wins
	var w1: int = fighters[1].wins
	if w0 >= rounds_to_win or w1 >= rounds_to_win:
		winner = 0 if w0 > w1 else 1
	elif round_no >= rounds_to_win * 2 + 1:  # 一直平手時不能無限打下去
		winner = -1 if w0 == w1 else (0 if w0 > w1 else 1)
	elif rounds_to_win == 1:
		winner = who
	else:
		pause = ROUND_PAUSE

func _control(i: int, input: int, other_x: int) -> void:
	var f: Dictionary = fighters[i]
	var pressed: int = input & ~int(f.prev)
	f.prev = input
	f.dirs.append(input & DIR_MASK)
	if f.dirs.size() > HISTORY:
		f.dirs.pop_front()
	_advance(i)
	if f.act in NEUTRAL and f.y == 0:
		f.face = 1 if other_x >= f.x else -1

	if pressed & BUTTON_MASK:
		f.buf = (f.buf if f.age <= 2 else 0) | (pressed & BUTTON_MASK)
		f.motions = MOTIONS.filter(func(m): return _motion_done(f, m))
		f.age = 0
	elif f.buf:
		f.age += 1
		if f.age > BUFFER:
			_clear_buffer(f)

	if f.buf:
		var id := _pick(i, input)
		if id != "" and _can_start(i, id):
			f.meter -= move(i, id).cost
			_set_act(f, id)
			_clear_buffer(f)

	if f.act in NEUTRAL and f.y == 0:
		var dir := int(input & RIGHT != 0) - int(input & LEFT != 0)
		if input & UP:
			f.vy = JUMP_V
			f.vx = dir * character(chars[i]).walk * SUB * 3 / 2  # 跳躍水平速度是走路的 1.5 倍
			_set_act(f, "jump")
		elif input & DOWN:
			_change_act(f, "crouch")
		elif dir != 0:
			f.x += dir * character(chars[i]).walk * SUB
			_change_act(f, "walk")
		else:
			_change_act(f, "idle")

# 推進目前動作的時間，結束就回到待機
func _advance(i: int) -> void:
	var f: Dictionary = fighters[i]
	f.t += 1
	var mv := move(i, f.act)
	if not mv.is_empty():
		if f.t >= mv.total:
			_set_act(f, "jump" if f.y < 0 else "idle")
	elif f.act in ["hurt", "block", "crouch_block"] or (f.act == "knockdown" and f.y == 0):
		f.stun -= 1
		if f.stun <= 0:
			f.combo = 0
			_set_act(f, "idle")

func _motion_done(f: Dictionary, motion: String) -> bool:
	var next := 0
	for d in f.dirs:
		var h := (int(d & RIGHT != 0) - int(d & LEFT != 0)) * int(f.face)
		var v := int(d & UP != 0) - int(d & DOWN != 0)
		if 5 + h + 3 * v == motion.unicode_at(next) - 48:
			next += 1
			if next == motion.length():
				return true
	return false

# 依暫存的按鍵和目前姿勢挑招式：指令技優先，其次一般招
func _pick(i: int, input: int) -> String:
	var f: Dictionary = fighters[i]
	var airborne: bool = f.y < 0 or f.act == "jump"
	var stance := "air" if airborne else ("crouch" if input & DOWN else "stand")
	var wanted: Array = [""] if airborne else f.motions + [""]
	var moves: Dictionary = character(chars[i]).moves
	if not airborne:
		for chord in CHORDS:
			var id: String = chord[1]
			if f.buf & chord[0] == chord[0] and moves.has(id) and f.meter >= moves[id].cost:
				return id
	for motion in wanted:
		for button in BUTTON_ORDER:
			if not f.buf & button:
				continue
			for mv in moves.values():
				if mv.cost == 0 and mv.button == button and mv.motion == motion and (motion != "" or mv.stance == stance):
					return mv.id
	return ""

func _can_start(i: int, id: String) -> bool:
	var f: Dictionary = fighters[i]
	if f.act in NEUTRAL:
		return true
	if f.act == "jump":
		return not f.air_used and move(i, id).stance == "air"
	# 連招取消：目前招式打中（或被擋）之後才能接 cancel_into 裡的招
	var cur := move(i, f.act)
	return not cur.is_empty() and f.hit and id in cur.cancel_into

func _physics(i: int) -> void:
	var f: Dictionary = fighters[i]
	if f.y < 0 or f.vy < 0:
		f.vy += GRAVITY
		f.y = mini(f.y + f.vy, 0)
		f.x += f.vx
		if f.y == 0:
			f.vy = 0
			f.vx = 0
			f.air_used = false
			if f.act == "jump" or move(i, f.act).get("stance", "") == "air":
				_set_act(f, "idle")
	if f.push != 0:
		# 先快後慢，每 tick 至少 1 像素
		var amount: int = clampi(maxi((absi(f.push) + 4) / 5, SUB), 0, absi(f.push)) * signi(f.push)
		f.x += amount
		f.push -= amount
		# 被推到牆邊時，推不動的距離改由對手後退
		var over: int = f.x - clampi(f.x, MIN_X, MAX_X)
		if over != 0:
			var o: Dictionary = fighters[1 - i]
			o.x = clampi(o.x - over, MIN_X, MAX_X)
	f.x = clampi(f.x, MIN_X, MAX_X)

func _separate() -> void:
	var a: Dictionary = fighters[0]
	var b: Dictionary = fighters[1]
	var overlap: int = BODY_W - absi(a.x - b.x)
	if overlap <= 0 or absi(a.y - b.y) > 100 * SUB:
		return
	var s := 1 if a.x <= b.x else -1
	a.x = clampi(a.x - s * (overlap / 2), MIN_X, MAX_X)
	b.x = clampi(b.x + s * (overlap - overlap / 2), MIN_X, MAX_X)
	# 一方卡在牆邊時，剩下的距離由另一方讓開
	var rest: int = BODY_W - absi(a.x - b.x)
	if rest > 0:
		a.x = clampi(a.x - s * rest, MIN_X, MAX_X)
		rest = BODY_W - absi(a.x - b.x)
		b.x = clampi(b.x + s * rest, MIN_X, MAX_X)

static func _rect(f: Dictionary, box: Array) -> Rect2i:
	var left: int = box[0] if f.face > 0 else -(box[0] + box[2])
	return Rect2i(f.x + left * SUB, f.y + box[1] * SUB, box[2] * SUB, box[3] * SUB)

# 目前的受擊框；倒地時沒有（無敵）
func hurtbox(i: int) -> Rect2i:
	var f: Dictionary = fighters[i]
	if f.act == "knockdown":
		return Rect2i()
	var stance := "stand"
	if f.y < 0:
		stance = "air"
	elif f.act in ["crouch", "crouch_block"] or (f.act == "hurt" and f.low) \
			or move(i, f.act).get("stance", "") == "crouch":
		stance = "crouch"
	var body: Array = BODY[chars[i]]
	var w: int = body[0]
	var h: int = body[1]
	if stance == "crouch":
		h = h * 7 / 10
	elif stance == "air":
		h = h * 3 / 4
	return _rect(f, [-w / 2, -h, w, h])

# 目前的打擊框；不在判定時間或已經打中過則為空
func hitbox(i: int) -> Rect2i:
	var f: Dictionary = fighters[i]
	var mv := move(i, f.act)
	if mv.is_empty() or f.hit or f.t < mv.startup or f.t >= mv.startup + mv.active:
		return Rect2i()
	return _rect(f, mv.hitbox)

func _contact(i: int) -> Dictionary:
	var box := hitbox(i)
	var target := hurtbox(1 - i)
	if not box.has_area() or not target.has_area() or not box.intersects(target):
		return {}
	return move(i, fighters[i].act)

func _guards(f: Dictionary, attacker_x: int, height: String) -> bool:
	if f.y < 0 or not f.act in GUARDABLE:
		return false
	var back := LEFT if attacker_x >= f.x else RIGHT
	if f.prev & (LEFT | RIGHT) != back:
		return false
	if height == "high":
		return not f.prev & DOWN
	if height == "low":
		return f.prev & DOWN != 0
	return true

func _apply_hit(i: int, mv: Dictionary) -> void:
	var f: Dictionary = fighters[i]
	var o: Dictionary = fighters[1 - i]
	f.hit = true
	var away: int = signi(o.x - f.x) if o.x != f.x else f.face
	o.push = away * mv.push * SUB
	o.low = o.prev & DOWN != 0
	if _guards(o, f.x, mv.height):
		o.hp = maxi(o.hp - mv.chip, 0)
		if mv.cost == 0:  # 必殺不論打中或被擋都不回氣，剛好耗一格
			_gain(f, mv.damage / 2)
		_gain(o, mv.damage / 2)
		o.stun = mv.blockstun
		_set_act(o, "crouch_block" if o.low else "block")
		return
	o.combo = o.combo + 1 if o.act in ["hurt", "knockdown"] else 1
	var damage: int = scaled(mv.damage, o.combo)
	o.hp = maxi(o.hp - damage, 0)
	if mv.cost == 0:
		_gain(f, mv.damage)
	_gain(o, mv.damage * 3 / 4)
	o.vx = 0
	if o.y < 0 or mv.knockdown:
		if o.y < 0:
			o.vy = AIR_POP
		o.stun = KNOCKDOWN_TICKS
		_set_act(o, "knockdown")
	else:
		# 超過 5 段後硬直逐下遞減，避免牆角無限連
		o.stun = maxi(mv.hitstun - maxi(o.combo - 5, 0) * 2, 1)
		_set_act(o, "hurt")

# 連段越長，每一下的傷害越低（最低五成）
static func scaled(damage: int, combo: int) -> int:
	return damage * maxi(100 - 10 * (combo - 1), 50) / 100

func _gain(f: Dictionary, amount: int) -> void:
	f.meter = mini(f.meter + amount, MAX_METER)

func _set_act(f: Dictionary, act: String) -> void:
	# 空中出過招，落地前不能再出
	if f.y < 0 and act == "jump" and f.act != "jump":
		f.air_used = true
	f.act = act
	f.t = 0
	f.hit = false

func _change_act(f: Dictionary, act: String) -> void:
	if f.act != act:
		_set_act(f, act)

func _clear_buffer(f: Dictionary) -> void:
	f.buf = 0
	f.motions = []
	f.age = 0

# ---- 狀態 ----

func save_state() -> Dictionary:
	return {"chars": chars.duplicate(), "f": fighters.duplicate(true), "time": time_left, "winner": winner,
		"round": round_no, "freeze": freeze, "pause": pause, "need": rounds_to_win}

func load_state(d: Dictionary) -> void:
	chars = d.chars.duplicate()
	fighters = d.f.duplicate(true)
	time_left = d.time
	winner = d.winner
	round_no = d.round
	freeze = d.freeze
	pause = d.pause
	rounds_to_win = d.need

# 32 位元 FNV-1a；欄位順序固定，不受 Dictionary 的插入順序影響
func checksum() -> int:
	var values: Array = [chars, time_left, winner, round_no, freeze, pause, rounds_to_win]
	for f in fighters:
		for key in FIGHTER_KEYS:
			values.append(f[key])
	var h := 2166136261
	for byte in var_to_bytes(values):
		h = ((h ^ byte) * 16777619) & 0xffffffff
	return h

# 怒氣值換成可用的格數
static func stocks(meter: int) -> int:
	return meter / METER_STOCK

# 畫面用：座標換成像素。出招中的角色 move = 招式 id、move_t = 招式進行到第幾 tick
func snapshot() -> Dictionary:
	var out := save_state()
	for i in 2:
		var f: Dictionary = out.f[i]
		f.x /= SUB
		f.y /= SUB
		var mv := move(i, f.act)
		f["move"] = mv.get("id", "")
		f["move_t"] = f.t if not mv.is_empty() else 0
	out["chars"] = chars.duplicate()
	return out
