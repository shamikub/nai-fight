# 對戰規則。固定 60 tick、只用整數；不讀時間、節點、隨機數，同樣的輸入在任何裝置都算出同樣結果。
# 座標內部單位是 1/100 像素（SUB），畫面用 snapshot() 取得像素值。
extends RefCounted

enum { LEFT = 1, RIGHT = 2, UP = 4, DOWN = 8, PUNCH = 16, KICK = 32, SHOT = 64, SPECIAL = 128 }
# 技能鍵和必殺鍵同時送兩個位元；SPECIAL 單獨出現 = 換人（雙人模式），輸入維持 1 byte
const SK1 := SPECIAL | PUNCH
const SK2 := SPECIAL | KICK
const ULT := SPECIAL | SHOT
const SWAP := SPECIAL
const JUMP := UP
const INPUT_MASK := 255
const BUTTON_MASK := 240

const CHARS := ["xiao", "wa", "dan", "shu"]
const TICKS := 60
const ROUND_TICKS := 99 * TICKS
const MAX_HP := 180
const METER_STOCK := 100        # 一格怒氣；必殺耗一格（招式資料的 cost）
const MAX_METER := 3 * METER_STOCK
const ROUNDS_TO_WIN := 2        # 三戰兩勝
const ROUND_PAUSE := 150        # KO 後停多久換下一回合
const INTRO_TICKS := 90         # 回合開始前的倒數，期間不能動
# 雙人換角：每人兩隻、一場定勝負、怒氣整隊共用
const DUO_TICKS := 150 * TICKS  # 要打倒兩隻，時間比單挑長
const SWAP_CD := 5 * TICKS      # 換人後多久才能再換
const SWAP_TICKS := 30          # 主動換人的進場動作：不能動，但打得到
const ENTER_TICKS := 40         # 隊友倒下後自動進場：不能動，也打不到
const KO_TICKS := 60            # 倒下到下一隻進場
const SUB := 100
const MIN_X := 80 * SUB
const MAX_X := 1200 * SUB
const BODY_W := 110 * SUB
const JUMP_V := -1700
const GRAVITY := 90
const BUFFER := 6           # 按鍵最多提早這麼多 tick 仍算數
const KNOCKDOWN_TICKS := 40 # 倒地後到起身，期間無敵
const AIR_POP := -800       # 空中被打中時的上彈速度
const MAX_COMBO := 8        # 連段第 8 下強制打倒（倒地無敵），任何情況都沒有無限連
const GUARD_MAX := 1000     # 格擋耐久；擋一下扣招式的 guard，扣到 0 破防
const GUARD_REGEN := 4      # 沒在格擋時每 tick 回復
const BREAK_TICKS := 60     # 破防後不能動多久，結束時耐久回滿
const BUTTON_ORDER := [SHOT, KICK, PUNCH]
# 招式資料的 command -> 按鍵位元
const COMMANDS := {"P": PUNCH, "K": KICK, "S": SHOT, "SK1": SK1, "SK2": SK2, "ULT": ULT}
# 每個角色的主要連招（招式表畫面和自動測試共用；測試保證每一套都接得上）
const COMBOS := {
	"xiao": ["punch punch2 punch3 sk1", "punch punch2 kick2", "kick shot", "kick kick2", "j_kick punch punch2 sk2", "punch punch2 punch3 ult"],
	"wa": ["kick kick2", "kick shot", "kick sk1 punch punch2", "punch punch2 sk2", "j_kick kick sk1 punch", "punch punch2 ult"],
	"dan": ["punch punch2 sk1", "punch punch2 sk2", "kick kick2", "kick ult", "j_punch punch punch2 shot", "punch kick2"],
	"shu": ["punch punch2 punch3 kick kick2", "punch punch2 kick2", "kick punch punch2 sk1", "punch punch2 punch3 sk2", "j_punch punch punch2 shot", "kick punch punch2 punch3 ult"],
}
# 受擊框寬高（像素），依角色體型
const BODY := {"xiao": [120, 170], "wa": [96, 228], "dan": [140, 190], "shu": [112, 205]}
const FIGHTER_KEYS := ["x", "y", "vx", "vy", "push", "recoil", "hp", "face", "act", "t", "stun", "hit",
	"air_used", "prev", "buf", "age", "combo", "meter", "wins", "guard", "cd", "shot", "shot_by", "shot_x", "shot_t", "shot_dir",
	"slot", "bench_hp", "bench_guard", "bench_cd", "swap_cd", "down"]
const NEUTRAL := ["idle", "walk", "guard"]
const GUARDABLE := ["idle", "walk", "guard", "block"]

static var _data := {}  # 角色代號 -> {"walk": int, "moves": {id: move}}

var chars: Array = []   # 雙方場上的角色
var teams: Array = []   # 雙人換角：[[代號, 代號], [代號, 代號]]；單挑是空陣列
var fighters: Array = []
var time_left := ROUND_TICKS
var winner := -2  # 整場比賽：-2 進行中，-1 平手，0/1 勝方
var rounds_to_win := ROUNDS_TO_WIN
var round_no := 1
var freeze := 0    # 倒數中，雙方不能動
var pause := 0     # 回合結束後的停頓

# 單挑給兩個代號；雙人換角給兩隊，例如 [["xiao", "wa"], ["dan", "shu"]]（前面那隻先上場）
func _init(characters: Array = ["xiao", "wa"]) -> void:
	if characters[0] is Array:
		teams = characters.duplicate(true)
		chars = [teams[0][0], teams[1][0]]
		rounds_to_win = 1
		time_left = DUO_TICKS
	else:
		chars = characters.duplicate()
	for c in (teams[0] + teams[1] if duo() else chars):
		character(c)
	for i in 2:
		fighters.append(_fresh(i))

func duo() -> bool:
	return not teams.is_empty()

func _fresh(i: int) -> Dictionary:
	return {"x": (360 if i == 0 else 920) * SUB, "y": 0, "vx": 0, "vy": 0, "push": 0,
		"hp": MAX_HP, "face": 1 if i == 0 else -1, "act": "idle", "t": 0, "stun": 0, "hit": false,
		"air_used": false, "recoil": false, "prev": 0, "buf": 0, "age": 0, "combo": 0, "meter": 0, "wins": 0,
		"guard": GUARD_MAX, "cd": 0, "shot": "", "shot_by": "", "shot_x": 0, "shot_t": 0, "shot_dir": 1,
		"slot": 0, "bench_hp": MAX_HP if duo() else 0, "bench_guard": GUARD_MAX, "bench_cd": 0, "swap_cd": 0, "down": 0}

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

# command：P（拳）｜K（腳）｜S（遠程）｜SK1｜SK2｜ULT｜j.P｜j.K（跳起時）
# chain = true 的招只能從別招的 cancel_into 接出來
static func _parse_move(src: Dictionary) -> Dictionary:
	for key in ["id", "name", "command", "startup", "active", "recovery", "damage", "hitstun", "blockstun",
			"push", "hitbox", "cancel_into"]:
		if not src.has(key):
			return {}
	var cmd: String = src.command
	var stance := "stand"
	if cmd.begins_with("j."):
		stance = "air"
		cmd = cmd.substr(2)
	if not COMMANDS.has(cmd) or src.hitbox.size() != 4:
		return {}
	var mv := {"id": String(src.id), "name": String(src.name), "command": cmd, "stance": stance,
		"button": COMMANDS[cmd], "cancel_into": Array(src.cancel_into), "chain": bool(src.get("chain", false)),
		"knockdown": bool(src.get("knockdown", false)), "hitbox": []}
	for v in src.hitbox:
		mv.hitbox.append(int(v))
	for key in ["startup", "active", "recovery", "damage", "hitstun", "blockstun", "push"]:
		mv[key] = int(src[key])
	mv["chip"] = int(src.get("chip", mv.damage / 5))
	mv["guard"] = int(src.get("guard", mv.damage * 20))  # 削多少格擋耐久
	mv["cost"] = int(src.get("cost", 0))
	mv["dash"] = int(src.get("dash", 0))          # 起手和判定期間每 tick 往前衝幾像素
	mv["cooldown"] = int(src.get("cooldown", 0))  # 出招起算，幾 tick 內不能再用
	mv["speed"] = int(src.get("speed", 0))        # > 0 = 飛行道具，每 tick 飛幾像素
	mv["life"] = int(src.get("life", 0))          # 飛行道具存在幾 tick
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
	for i in 2:
		_fly(i)
	_clash()
	# 先記下雙方打中的招式再一起套用，同一 tick 對打才公平
	var hits := [_contact(0), _contact(1)]
	var shots := [_shot_contact(0), _shot_contact(1)]
	for i in 2:
		if not hits[i].is_empty():
			fighters[i].hit = true
			_apply_hit(i, hits[i], signi(fighters[1 - i].x - fighters[i].x), true)
	for i in 2:
		if not shots[i].is_empty():
			var dir: int = fighters[i].shot_dir
			_clear_shot(fighters[i])
			_apply_hit(i, shots[i], dir, false)
	time_left -= 1
	for f in fighters:
		if f.hp <= 0 and f.bench_hp > 0 and f.down == 0:
			_knock_out(f)
	var a: int = fighters[0].hp + fighters[0].bench_hp  # 全隊剩下的血
	var b: int = fighters[1].hp + fighters[1].bench_hp
	if a <= 0 or b <= 0 or time_left <= 0:
		_end_round(-1 if a == b else (0 if a > b else 1))

func _end_round(who: int) -> void:
	for f in fighters:
		_clear_shot(f)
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
	if f.down > 0:  # 已倒下，等隊友進場
		f.prev = input
		f.t += 1
		f.down -= 1
		if f.down == 0:
			_change_fighter(i)
			f.stun = ENTER_TICKS
			_set_act(f, "enter")
		return
	var pressed: int = input & ~int(f.prev) & BUTTON_MASK
	# 按著拳再按技能鍵：SPECIAL 是新按的，拳那個位元也要算進來
	if pressed and input & SPECIAL:
		pressed = input & BUTTON_MASK
	f.prev = input
	f.cd = maxi(f.cd - 1, 0)
	f.swap_cd = maxi(f.swap_cd - 1, 0)
	f.bench_cd = maxi(f.bench_cd - 1, 0)
	f.bench_guard = mini(f.bench_guard + GUARD_REGEN, GUARD_MAX)
	_advance(i)
	if f.act in NEUTRAL and f.y == 0:
		f.face = 1 if other_x >= f.x else -1

	if pressed:
		# 兩鍵前後只差 1、2 tick 視為同按；技能鍵不和其他鍵混在一起
		var merge: bool = f.age <= 2 and not (int(f.buf) | pressed) & SPECIAL
		f.buf = (f.buf if merge else 0) | pressed
		f.age = 0
	elif f.buf:
		f.age += 1
		if f.age > BUFFER:
			_clear_buffer(f)

	if f.buf == SWAP and can_swap(i):
		_clear_buffer(f)
		_change_fighter(i)
		f.swap_cd = SWAP_CD
		f.stun = SWAP_TICKS
		_set_act(f, "swap")
	elif f.buf:
		var id := _pick(i)
		if id != "" and _can_start(i, id):
			var mv := move(i, id)
			f.meter -= mv.cost
			if mv.cooldown > 0:
				f.cd = mv.cooldown
			_set_act(f, id)
			_clear_buffer(f)

	if f.act in NEUTRAL and f.y == 0:
		var dir := int(input & RIGHT != 0) - int(input & LEFT != 0)
		if input & UP:
			f.vy = JUMP_V
			f.vx = dir * character(chars[i]).walk * SUB * 3 / 2  # 跳躍水平速度是走路的 1.5 倍
			_set_act(f, "jump")
		elif input & DOWN:
			_change_act(f, "guard")
		elif dir != 0:
			f.x += dir * character(chars[i]).walk * SUB
			_change_act(f, "walk")
		else:
			_change_act(f, "idle")
	if not f.act in ["guard", "block", "broken"]:
		f.guard = mini(f.guard + GUARD_REGEN, GUARD_MAX)

# 受擊、出招中、空中、冷卻中、隊友已倒下時都不能換
func can_swap(i: int) -> bool:
	var f: Dictionary = fighters[i]
	return f.bench_hp > 0 and f.swap_cd == 0 and f.y == 0 and f.act in NEUTRAL

# 場上和場下的角色對調；血量、格擋耐久、遠程冷卻跟著各自的角色，怒氣整隊共用
func _change_fighter(i: int) -> void:
	var f: Dictionary = fighters[i]
	f.slot = 1 - f.slot
	chars[i] = teams[i][f.slot]
	for key in ["hp", "guard", "cd"]:
		var keep: int = f[key]
		f[key] = f["bench_" + key]
		f["bench_" + key] = keep
	f.combo = 0
	f.air_used = false
	f.recoil = false
	f.y = 0
	f.vx = 0
	f.vy = 0
	f.push = 0
	_clear_buffer(f)

# 場上那隻倒下但隊友還在：倒地一下再換下一隻
func _knock_out(f: Dictionary) -> void:
	f.down = KO_TICKS
	f.stun = KO_TICKS
	_clear_shot(f)
	_clear_buffer(f)
	_set_act(f, "knockdown")

# 推進目前動作的時間，結束就回到待機
func _advance(i: int) -> void:
	var f: Dictionary = fighters[i]
	f.t += 1
	var mv := move(i, f.act)
	if not mv.is_empty():
		if mv.speed > 0 and f.t == mv.startup:
			f.shot = mv.id
			f.shot_by = chars[i]  # 換人後飛行道具照原本的招式繼續飛
			f.shot_x = f.x
			f.shot_dir = f.face
			f.shot_t = mv.life
		if f.t >= mv.total:
			_set_act(f, "jump" if f.y < 0 else "idle")
		elif mv.dash != 0 and not f.hit and f.t < mv.startup + mv.active:
			# 衝到對手面前就停，不穿過去
			var o: Dictionary = fighters[1 - i]
			if (o.x - f.x) * f.face > BODY_W or o.y < -100 * SUB:
				f.x = clampi(f.x + f.face * mv.dash * SUB, MIN_X, MAX_X)
	elif f.act in ["hurt", "block", "broken", "swap", "enter"] or (f.act == "knockdown" and f.y == 0):
		f.stun -= 1
		if f.stun <= 0:
			if f.act == "broken":
				f.guard = GUARD_MAX
			f.combo = 0
			_set_act(f, "idle")

# 依暫存的按鍵挑招式：技能鍵優先；出招中先找目前招式能接的招
func _pick(i: int) -> String:
	var f: Dictionary = fighters[i]
	var airborne: bool = f.y < 0 or f.act == "jump"
	var stance := "air" if airborne else "stand"
	var moves: Dictionary = character(chars[i]).moves
	var cur := move(i, f.act)
	var wanted: Array = BUTTON_ORDER
	if f.buf & SPECIAL:
		wanted = [ULT, SK2, SK1]
	for button in wanted:
		if f.buf & button != button:
			continue
		for id in cur.get("cancel_into", []):
			if moves[id].button == button and _ready_to_use(f, moves[id]):
				return id
		for mv in moves.values():
			if mv.button == button and mv.stance == stance and not mv.chain and _ready_to_use(f, mv):
				return mv.id
	return ""

# 怒氣、冷卻、飛行道具（同時只能有一顆）
func _ready_to_use(f: Dictionary, mv: Dictionary) -> bool:
	if f.meter < mv.cost or (mv.cooldown > 0 and f.cd > 0):
		return false
	return mv.speed == 0 or f.shot_t == 0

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
		if over != 0 and f.recoil:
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
	if f.act in ["knockdown", "enter"]:
		return Rect2i()
	var body: Array = BODY[chars[i]]
	var w: int = body[0]
	var h: int = body[1]
	if f.y < 0:
		h = h * 3 / 4
	return _rect(f, [-w / 2, -h, w, h])

# 目前的打擊框；不在判定時間、已經打中過、或是飛行道具招則為空
func hitbox(i: int) -> Rect2i:
	var f: Dictionary = fighters[i]
	var mv := move(i, f.act)
	if mv.is_empty() or mv.speed > 0 or f.hit or f.t < mv.startup or f.t >= mv.startup + mv.active:
		return Rect2i()
	return _rect(f, mv.hitbox)

# i 放出去的飛行道具；沒有則為空
func shotbox(i: int) -> Rect2i:
	var f: Dictionary = fighters[i]
	if f.shot_t <= 0:
		return Rect2i()
	return _rect({"x": f.shot_x, "y": 0, "face": f.shot_dir}, _shot_move(f).hitbox)

func _shot_move(f: Dictionary) -> Dictionary:
	return character(f.shot_by).moves.get(f.shot, {})

func _clear_shot(f: Dictionary) -> void:
	f.shot = ""
	f.shot_by = ""
	f.shot_x = 0
	f.shot_t = 0
	f.shot_dir = 1

func _fly(i: int) -> void:
	var f: Dictionary = fighters[i]
	if f.shot_t <= 0:
		return
	f.shot_x += f.shot_dir * _shot_move(f).speed * SUB
	f.shot_t -= 1
	if f.shot_t <= 0 or f.shot_x < 0 or f.shot_x > MAX_X + MIN_X:
		_clear_shot(f)

# 兩顆飛行道具相撞就一起消失
func _clash() -> void:
	var a := shotbox(0)
	var b := shotbox(1)
	if a.has_area() and b.has_area() and a.intersects(b):
		_clear_shot(fighters[0])
		_clear_shot(fighters[1])

func _contact(i: int) -> Dictionary:
	var box := hitbox(i)
	var target := hurtbox(1 - i)
	if not box.has_area() or not target.has_area() or not box.intersects(target):
		return {}
	return move(i, fighters[i].act)

func _shot_contact(i: int) -> Dictionary:
	var box := shotbox(i)
	var target := hurtbox(1 - i)
	if not box.has_area() or not target.has_area() or not box.intersects(target):
		return {}
	return _shot_move(fighters[i])

func _guards(f: Dictionary) -> bool:
	return f.y == 0 and f.act in GUARDABLE and f.prev & DOWN != 0

# i 打中對手。dir：攻擊的方向；melee：對手在牆邊時攻擊方要後退
func _apply_hit(i: int, mv: Dictionary, dir: int, melee: bool) -> void:
	var f: Dictionary = fighters[i]
	var o: Dictionary = fighters[1 - i]
	if dir == 0:
		dir = f.face
	o.push = dir * mv.push * SUB
	o.recoil = melee
	if _guards(o):
		o.hp = maxi(o.hp - mv.chip, 0)
		if mv.cost == 0:  # 必殺不論打中或被擋都不回氣，剛好耗一格
			_gain(f, mv.damage / 2)
		_gain(o, mv.damage / 2)
		o.guard = maxi(o.guard - mv.guard, 0)
		o.stun = mv.blockstun
		_set_act(o, "block")
		if o.guard == 0:
			o.stun = BREAK_TICKS
			_set_act(o, "broken")
		return
	o.combo = o.combo + 1 if o.act in ["hurt", "knockdown"] else 1
	var damage: int = scaled(mv.damage, o.combo)
	o.hp = maxi(o.hp - damage, 0)
	if mv.cost == 0:
		_gain(f, mv.damage)
	_gain(o, mv.damage * 3 / 4)
	o.vx = 0
	if o.y < 0 or mv.knockdown or o.combo >= MAX_COMBO:
		if o.y < 0:
			o.vy = AIR_POP
		o.stun = KNOCKDOWN_TICKS
		_set_act(o, "knockdown")
	else:
		# 超過 4 段後硬直逐下遞減
		o.stun = maxi(mv.hitstun - maxi(o.combo - 4, 0) * 2, 1)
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
	f.age = 0

# ---- 狀態 ----

func save_state() -> Dictionary:
	return {"chars": chars.duplicate(), "teams": teams.duplicate(true), "f": fighters.duplicate(true), "time": time_left, "winner": winner,
		"round": round_no, "freeze": freeze, "pause": pause, "need": rounds_to_win}

func load_state(d: Dictionary) -> void:
	chars = d.chars.duplicate()
	teams = d.teams.duplicate(true)
	fighters = d.f.duplicate(true)
	time_left = d.time
	winner = d.winner
	round_no = d.round
	freeze = d.freeze
	pause = d.pause
	rounds_to_win = d.need

# 32 位元 FNV-1a；欄位順序固定，不受 Dictionary 的插入順序影響
func checksum() -> int:
	var values: Array = [chars, teams, time_left, winner, round_no, freeze, pause, rounds_to_win]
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
		f.shot_x /= SUB
		f.y /= SUB
		var mv := move(i, f.act)
		f["move"] = mv.get("id", "")
		f["move_t"] = f.t if not mv.is_empty() else 0
	out["chars"] = chars.duplicate()
	return out
