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

const CHARS := ["xiao", "wa", "dan", "shu", "ba", "shi", "gema", "dou"]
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
const BOUNCE_PUSH := 120 * SUB   # 撞牆後往回彈多遠
const BOUNCE_VY := -600
const VINE_VY := -1300           # 藤蔓挑空
const DUCK_H := 60               # 滑鏟時的受擊框高度
# 道具：每回合最多三個、三種各一次。落地前有光柱預告；站著不動才撿得到；一人同時只帶一個
const ITEMS := ["range", "power", "invincible"]
const ITEM_FIRST := 15 * TICKS   # 開打後多久落下第一個
const ITEM_GAP := 18 * TICKS     # 上一個被撿走或消失後多久落下一個
const ITEM_BEAM := 3 * TICKS     # 光柱預告
const ITEM_STAY := 10 * TICKS    # 落地後留多久
const ITEM_LAST := 10 * TICKS    # 剩這麼多時間就不再出現
const ITEM_MIN_X := 300 * SUB
const ITEM_MAX_X := 980 * SUB
const ITEM_R := 80 * SUB         # 圈的半徑
const ITEM_PICK := 30            # 站多久撿到
const ITEM_TICKS := {"range": 10 * TICKS, "power": 8 * TICKS, "invincible": 78}
const REACH_PERCENT := 50        # 範圍：打擊框往前加長幾成，最多 REACH_MAX 像素
const REACH_MAX := 90
const POWER_PERCENT := 15        # 攻擊：傷害加幾成；必殺另計；整個道具最多多打 POWER_MAX
const POWER_ULT_PERCENT := 15
const POWER_MAX := 30
const ITEM_KEYS := ["seed", "n", "wait", "kind", "phase", "x", "t"]
const BUTTON_ORDER := [SHOT, KICK, PUNCH]
# 招式資料的 command -> 按鍵位元
const COMMANDS := {"P": PUNCH, "K": KICK, "S": SHOT, "SK1": SK1, "SK2": SK2, "ULT": ULT}
# 每個角色的主要連招（招式表畫面和自動測試共用；測試保證每一套都接得上）
const COMBOS := {
	"xiao": ["punch punch2 punch3 sk1", "punch punch2 kick2", "kick shot", "kick kick2", "j_kick punch punch2 sk2", "punch punch2 punch3 ult"],
	"wa": ["kick kick2", "kick shot", "kick sk1 punch punch2", "punch punch2 sk2", "j_kick kick sk1 punch", "punch punch2 ult"],
	"dan": ["punch punch2 sk1", "punch punch2 sk2", "kick kick2", "kick ult", "j_punch punch punch2 shot", "punch kick2"],
	"shu": ["punch punch2 punch3 kick kick2", "punch punch2 kick2", "kick punch punch2 sk1", "punch punch2 punch3 sk2", "j_punch punch punch2 shot", "kick punch punch2 punch3 ult"],
	"ba": ["punch punch2 shot", "punch punch2 ult", "kick kick2", "punch punch2 kick2", "j_kick punch punch2 shot", "j_punch punch punch2 ult"],
	"shi": ["punch punch2 kick2", "kick kick2", "punch punch2 sk1", "punch punch2 ult", "j_kick punch punch2 kick2", "punch punch2 shot"],
	"gema": ["punch punch2 kick2", "kick kick2", "punch punch2 ult", "kick shot", "j_punch punch punch2 shot", "j_kick punch punch2 kick2"],
	"dou": ["punch punch2 kick2", "kick kick2", "punch punch2 sk1", "punch punch2 ult", "j_kick punch punch2 shot", "punch punch2 sk2"],
}
# 受擊框寬高（像素），依角色體型
const BODY := {"xiao": [120, 170], "wa": [96, 228], "dan": [140, 190], "shu": [112, 205],
	"ba": [140, 215], "shi": [160, 160], "gema": [140, 190], "dou": [130, 155]}
const FIGHTER_KEYS := ["x", "y", "vx", "vy", "push", "recoil", "hp", "face", "act", "t", "stun", "hit",
	"air_used", "prev", "buf", "age", "combo", "meter", "wins", "guard", "cd", "shot", "shot_by", "shot_x", "shot_t", "shot_dir",
	"slot", "bench_hp", "bench_guard", "bench_cd", "swap_cd", "down",
	"shot_y", "shot_vy", "shot_phase", "shot_mask",
	"slow", "frozen", "shield", "armor", "aim", "airjump", "bounce", "rep",
	"pick", "buff", "buff_t", "bonus", "shot_buff"]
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
# 場上的道具。seed 0 = 這場不出現道具；n 這回合出現過幾個；wait 還有幾 tick 開始預告下一個；
# phase 0 沒有、1 光柱預告、2 在地上；t 這個階段還剩幾 tick。誰帶著什麼在 fighters 的 buff、buff_t
var item := _no_item(0)

# 單挑給兩個代號；雙人換角給兩隊，例如 [["xiao", "wa"], ["dan", "shu"]]（前面那隻先上場）
# item_seed：道具順序的種子，伺服器開打時給；0 = 不出現道具
func _init(characters: Array = ["xiao", "wa"], item_seed := 0) -> void:
	item = _no_item(item_seed)
	if characters[0] is Array:
		teams = characters.duplicate(true)
		chars = [teams[0][0], teams[1][0]]
		rounds_to_win = 1
		time_left = DUO_TICKS
	else:
		chars = characters.duplicate()
	for c in (teams[0] + teams[1] if duo() else chars):
		character(c)
	for i in chars.size():
		fighters.append(_fresh(i))

func duo() -> bool:
	return not teams.is_empty()

func _fresh(i: int) -> Dictionary:
	return {"x": (360 if i == 0 else 920) * SUB, "y": 0, "vx": 0, "vy": 0, "push": 0,
		"hp": MAX_HP, "face": 1 if i == 0 else -1, "act": "idle", "t": 0, "stun": 0, "hit": false,
		"air_used": false, "recoil": false, "prev": 0, "buf": 0, "age": 0, "combo": 0, "meter": 0, "wins": 0,
		"guard": GUARD_MAX, "cd": 0, "shot": "", "shot_by": "", "shot_x": 0, "shot_t": 0, "shot_dir": 1,
		"slot": 0, "bench_hp": MAX_HP if duo() else 0, "bench_guard": GUARD_MAX, "bench_cd": 0, "swap_cd": 0, "down": 0,
		"shot_y": 0, "shot_vy": 0, "shot_phase": 0, "shot_mask": 0,
		"slow": 0, "frozen": 0, "shield": 0, "armor": 0, "aim": 0, "airjump": 0, "bounce": 0, "rep": 0,
		"pick": 0, "buff": "", "buff_t": 0, "bonus": 0, "shot_buff": ""}

static func _no_item(item_seed: int) -> Dictionary:
	return {"seed": item_seed, "n": 0, "wait": ITEM_FIRST - ITEM_BEAM, "kind": "", "phase": 0, "x": 0, "t": 0}

# i 現在面對、瞄準的人
func target(i: int) -> int:
	return 1 - i

func _next_round() -> void:
	for i in fighters.size():
		var old: Dictionary = fighters[i]
		var f := _fresh(i)
		f.meter = old.meter  # 氣條和勝場帶到下一回合
		f.wins = old.wins
		f.prev = old.prev
		fighters[i] = f
	time_left = ROUND_TICKS
	item = _no_item(item.seed)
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
# 選填的效果欄位（時間是 tick，距離是像素）：
#   hits/every 多段攻擊與間隔、last_push 最後一段的擊退；hold 按住按鍵最多再打幾下
#   slow 對手減速、steal 偷怒氣、launch 浮空初速、freeze 定住對手、shield 出招後護盾
#   low 只打得到地上的人、otg 打得到倒地的人、grab 投技（擋不住）
#   counter 架式反擊、armor 霸體、duck 放低身體、invuln [從, 到) 無敵
#   ranged 遠距直接命中（不讓攻擊方後退）、erase 消掉對手飛行道具、sweep 打擊框每 tick 往前掃
#   wall_bounce 撞牆反彈、vine 挑空、at_foe 打擊框出現在對手腳下、drop 從天而降到對手位置
#   hop [vy, vx] 躍起、hopping [vy, vx] 彈跳前進並碰牆反彈、airjump 之後可在空中再跳一次
#   back/back_from 後退速度與起始 tick、pass 衝刺穿過對手、behind 瞬移到背後
#   charge 判定期間每 tick 加怒氣、free_cancel 不用打中就能取消
#   飛行道具：arc [vy, 重力] 拋物線、burst [x, y, w, h] 落地後的範圍、trap 落地後留多久
#   boomerang 飛回來再打一次、fan 三顆扇形（上下兩顆每 tick 分開幾像素）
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
	# 以下是招式效果，沒寫就是沒有；欄位說明在 _parse_move 上方
	for key in ["hits", "every", "last_push", "slow", "steal", "launch", "shield", "charge", "back", "back_from",
			"sweep", "hold", "freeze", "trap", "fan"]:
		mv[key] = int(src.get(key, 0))
	for key in ["low", "grab", "counter", "armor", "duck", "ranged", "erase", "wall_bounce", "vine", "otg",
			"behind", "drop", "at_foe", "pass", "boomerang", "free_cancel", "airjump"]:
		mv[key] = bool(src.get(key, false))
	for key in ["invuln", "hop", "hopping", "arc", "burst"]:
		var list: Array[int] = []
		for v in src.get(key, []):
			list.append(int(v))
		mv[key] = list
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
		for i in fighters.size():
			fighters[i].prev = int(inputs[i]) & INPUT_MASK
		return
	if pause > 0:
		# 回合已分勝負：只讓擊飛、倒地的動作演完
		pause -= 1
		for i in fighters.size():
			fighters[i].t += 1
			fighters[i].frozen = 0
			_physics(i)
		if pause == 0:
			_next_round()
		return
	var count := fighters.size()
	var xs := []  # 大家都依移動前的位置決定面向
	for i in count:
		xs.append(fighters[target(i)].x)
	for i in count:
		_control(i, int(inputs[i]) & INPUT_MASK, xs[i])
	for i in count:
		if fighters[i].frozen == 0:  # 被定住的人停在原地
			_physics(i)
	_separate()
	for i in count:
		_fly(i)
	_clash()
	# 先記下所有打中的招式再一起套用，同一 tick 對打才公平
	var hits := _contacts()
	var shots := _shot_contacts()
	for h in hits:
		var f: Dictionary = fighters[h.by]
		f.hit = true
		_apply_hit(h.by, h.to, h.mv, signi(fighters[h.to].x - f.x), not h.mv.ranged, h.last, f.buff)
	for h in shots:
		_spend_shot(fighters[h.by], h.mv, h.k)
	for h in shots:
		_apply_hit(h.by, h.to, h.mv, h.dir, false, true, h.buff)
	time_left -= 1
	_items()
	for f in fighters:
		if f.hp <= 0 and f.bench_hp > 0 and f.down == 0:
			_knock_out(f)
	var alive := 0
	for i in count:
		alive += int(_total(i) > 0)
	if alive <= 1 or time_left <= 0:
		_end_round(_leader())

# 全隊剩下的血
func _total(i: int) -> int:
	return fighters[i].hp + fighters[i].bench_hp

# 剩最多血的人；有人同血就是 -1
func _leader() -> int:
	var best := 0
	var tied := false
	for i in range(1, fighters.size()):
		if _total(i) > _total(best):
			best = i
			tied = false
		elif _total(i) == _total(best):
			tied = true
	return -1 if tied else best

func _end_round(who: int) -> void:
	_clear_item()
	for f in fighters:
		_clear_shot(f)
		_drop_buff(f)
	if who >= 0:
		fighters[who].wins += 1
		_set_act(fighters[who], "win")
	for i in fighters.size():
		if fighters[i].hp <= 0:
			fighters[i].stun = ROUND_PAUSE * 2
			_set_act(fighters[i], "knockdown")
	var most := _most_wins()
	if who >= 0 and fighters[who].wins >= rounds_to_win:
		winner = who
	elif round_no >= rounds_to_win * 2 + 1:  # 一直平手時不能無限打下去
		winner = most
	elif rounds_to_win == 1:
		winner = who
	else:
		pause = ROUND_PAUSE

# 勝場最多的人；有人一樣多就是 -1
func _most_wins() -> int:
	var best := 0
	var tied := false
	for i in range(1, fighters.size()):
		if fighters[i].wins > fighters[best].wins:
			best = i
			tied = false
		elif fighters[i].wins == fighters[best].wins:
			tied = true
	return -1 if tied else best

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
	var up_pressed: bool = input & ~int(f.prev) & UP != 0
	if f.frozen > 0:  # 時間被定住：不能動，硬直也不走
		f.frozen -= 1
		f.prev = input
		_clear_buffer(f)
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
	f.slow = maxi(f.slow - 1, 0)
	f.shield = maxi(f.shield - 1, 0)
	_advance(i, other_x)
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
			if f.y == 0:
				f.face = 1 if other_x >= f.x else -1
			f.aim = other_x  # 出招當下對手的位置
			if mv.cost > 0 and f.buff == "invincible":  # 無敵中自己放必殺就結束，不能無敵硬轟
				_drop_buff(f)
			f.armor = 0
			f.rep = 0
			_set_act(f, id)
			_clear_buffer(f)

	var dir := int(input & RIGHT != 0) - int(input & LEFT != 0)
	var walk: int = character(chars[i]).walk * SUB
	if f.slow > 0:
		walk /= 2
	if up_pressed and f.airjump > 0 and f.y < 0 and _can_air_jump(i):
		f.airjump = 0
		f.vy = JUMP_V
		f.vx = dir * walk * 3 / 2
		_set_act(f, "jump")
		f.air_used = false

	if f.act in NEUTRAL and f.y == 0:
		if input & UP:
			f.vy = JUMP_V
			f.vx = dir * walk * 3 / 2  # 跳躍水平速度是走路的 1.5 倍
			_set_act(f, "jump")
		elif input & DOWN:
			_change_act(f, "guard")
		elif dir != 0:
			f.x += dir * walk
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
	for key in ["slow", "frozen", "shield", "armor", "airjump", "bounce", "rep"]:
		f[key] = 0
	_drop_buff(f)
	f.shot_buff = ""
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
	_drop_buff(f)
	_clear_buffer(f)
	_set_act(f, "knockdown")

func _can_air_jump(i: int) -> bool:
	var f: Dictionary = fighters[i]
	if f.act == "jump":
		return true
	var mv := move(i, f.act)
	return not mv.is_empty() and mv.airjump and f.t >= mv.startup + mv.active

# 推進目前動作的時間，結束就回到待機
func _advance(i: int, other_x: int) -> void:
	var f: Dictionary = fighters[i]
	f.t += 1
	var mv := move(i, f.act)
	if not mv.is_empty():
		_run_move(i, mv, other_x)
	elif f.act in ["hurt", "block", "broken", "swap", "enter"] or (f.act == "knockdown" and f.y == 0):
		f.stun -= 1
		if f.stun <= 0:
			if f.act == "broken":
				f.guard = GUARD_MAX
			f.combo = 0
			f.bounce = 0
			_set_act(f, "idle")

# 出招中每 tick 的效果
func _run_move(i: int, mv: Dictionary, other_x: int) -> void:
	var f: Dictionary = fighters[i]
	var end: int = mv.startup + mv.active  # 判定結束的 tick
	if f.t == mv.startup:
		if mv.speed > 0:
			_fire(i, mv)
		if not mv.hop.is_empty():
			f.vy = mv.hop[0]
			f.vx = f.face * mv.hop[1]
			if mv.airjump:
				f.airjump = 1
		if not mv.hopping.is_empty():
			f.vy = mv.hopping[0]
			f.vx = f.face * mv.hopping[1]
		if mv.shield > 0:
			f.shield = mv.shield
		if mv.behind:
			var side := 1 if other_x > f.x else (-1 if other_x < f.x else int(f.face))
			f.x = clampi(other_x + side * BODY_W, MIN_X, MAX_X)
			f.face = -side
		if mv.drop:
			f.x = clampi(f.aim - f.face * BODY_W / 2, MIN_X, MAX_X)
	if mv.charge > 0 and f.t >= mv.startup and f.t < end:
		_gain(f, mv.charge)
	if mv.hits > 1 and f.t > mv.startup and f.t < end and (f.t - mv.startup) % mv.every == 0:
		f.hit = false  # 下一段重新判定
	if mv.hold > 0 and f.t == end and f.rep < mv.hold and f.prev & mv.button == mv.button:
		f.rep += 1  # 按住按鍵：再打一下
		f.t = mv.startup - 2
		f.hit = false
	if f.t >= mv.total:
		var airjump: int = f.airjump
		if not mv.hopping.is_empty():
			f.vx = 0
		_set_act(f, "jump" if f.y < 0 else "idle")
		if airjump > 0 and f.y < 0:
			f.air_used = false  # 還能再跳、再出空中招
		return
	if mv.back > 0 and f.t >= mv.back_from and (mv.back_from > 0 or f.t < end):
		f.x = clampi(f.x - f.face * mv.back * SUB, MIN_X, MAX_X)
	if mv.dash != 0 and f.t < end:
		# 衝到對手面前就停；pass 的招穿過去
		if mv.pass or not f.hit and _clear_ahead(i):
			f.x = clampi(f.x + f.face * mv.dash * SUB, MIN_X, MAX_X)

func _clear_ahead(i: int) -> bool:
	var f: Dictionary = fighters[i]
	var o: Dictionary = fighters[target(i)]
	return (o.x - f.x) * f.face > BODY_W or o.y < -100 * SUB

# 放出飛行道具
func _fire(i: int, mv: Dictionary) -> void:
	var f: Dictionary = fighters[i]
	_clear_shot(f)
	f.shot = mv.id
	f.shot_by = chars[i]  # 換人後飛行道具照原本的招式繼續飛
	f.shot_x = f.x
	f.shot_dir = f.face
	f.shot_t = mv.life
	f.shot_buff = f.buff  # 飛出去之後照放出當下的道具算
	if not mv.arc.is_empty():
		f.shot_vy = mv.arc[0]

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
	if cur.is_empty() or not id in cur.cancel_into:
		return false
	return f.hit or cur.free_cancel and f.t >= cur.startup + cur.active

func _physics(i: int) -> void:
	var f: Dictionary = fighters[i]
	var mv := move(i, f.act)
	var hopping: bool = not mv.is_empty() and not mv.hopping.is_empty() and f.t >= mv.startup and f.t < mv.startup + mv.active
	if f.y < 0 or f.vy < 0:
		f.vy += GRAVITY
		f.y = mini(f.y + f.vy, 0)
		f.x += f.vx
		if f.y == 0:
			f.airjump = 0
			f.air_used = false
			if hopping:  # 彈跳前進：落地再彈
				f.vy = mv.hopping[0]
			else:
				f.vy = 0
				f.vx = 0
				if f.act == "jump" or mv.get("stance", "") == "air":
					_set_act(f, "idle")
	if hopping and (f.x <= MIN_X or f.x >= MAX_X):  # 碰牆反彈
		var side := 1 if f.x <= MIN_X else -1
		f.face = side
		f.vx = side * mv.hopping[1]
	if f.push != 0:
		# 先快後慢，每 tick 至少 1 像素
		var amount: int = clampi(maxi((absi(f.push) + 4) / 5, SUB), 0, absi(f.push)) * signi(f.push)
		f.x += amount
		f.push -= amount
		var over: int = f.x - clampi(f.x, MIN_X, MAX_X)
		if over != 0 and f.bounce > 0:  # 撞牆反彈
			f.bounce = 0
			f.push = -signi(over) * BOUNCE_PUSH
			f.vy = BOUNCE_VY
		elif over != 0 and f.recoil:  # 被推到牆邊時，推不動的距離改由對手後退
			var o: Dictionary = fighters[target(i)]
			o.x = clampi(o.x - over, MIN_X, MAX_X)
	f.x = clampi(f.x, MIN_X, MAX_X)

# 衝刺穿身、彈跳中的招式不擋路
func _passing(i: int) -> bool:
	var f: Dictionary = fighters[i]
	var mv := move(i, f.act)
	return not mv.is_empty() and (mv.pass or not mv.hopping.is_empty()) and f.t < mv.startup + mv.active

func _separate() -> void:
	_push_apart(0, 1)

func _push_apart(i: int, j: int) -> void:
	var a: Dictionary = fighters[i]
	var b: Dictionary = fighters[j]
	var overlap: int = BODY_W - absi(a.x - b.x)
	if overlap <= 0 or absi(a.y - b.y) > 100 * SUB or _passing(i) or _passing(j):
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

# 目前的受擊框；倒地和招式的無敵時間沒有
func hurtbox(i: int) -> Rect2i:
	var f: Dictionary = fighters[i]
	if f.act in ["knockdown", "enter"]:
		return Rect2i()
	var mv := move(i, f.act)
	if not mv.is_empty() and not mv.invuln.is_empty() and f.t >= mv.invuln[0] and f.t < mv.invuln[1]:
		return Rect2i()
	var body: Array = BODY[chars[i]]
	var w: int = body[0]
	var h: int = body[1]
	if f.y < 0:
		h = h * 3 / 4
	if not mv.is_empty() and mv.duck and f.t < mv.startup + mv.active:
		h = DUCK_H
	return _rect(f, [-w / 2, -h, w, h])

# 目前的打擊框；不在判定時間、已經打中過、沒有傷害、架式或飛行道具招則為空
func hitbox(i: int) -> Rect2i:
	var f: Dictionary = fighters[i]
	var mv := move(i, f.act)
	if mv.is_empty() or mv.speed > 0 or mv.damage == 0 or mv.counter or f.hit or f.t < mv.startup or f.t >= mv.startup + mv.active:
		return Rect2i()
	if mv.at_foe:
		return _rect({"x": f.aim, "y": 0, "face": f.face}, reach_box(mv.hitbox, f.buff))
	var box := _rect(f, reach_box(mv.hitbox, f.buff))
	box.position.x += f.face * mv.sweep * (f.t - mv.startup) * SUB
	return box

# i 放出去的飛行道具，每顆一個框；已經打中的那顆給空框
func shot_boxes(i: int) -> Array:
	var f: Dictionary = fighters[i]
	var out := []
	if f.shot_t <= 0:
		return out
	var mv := _shot_move(f)
	var box := reach_box(mv.burst if _landed(f) else mv.hitbox, f.shot_buff)
	for k in (3 if mv.fan > 0 else 1):
		if f.shot_mask & (1 << k):
			out.append(Rect2i())
			continue
		var y: int = f.shot_y
		if mv.fan > 0:
			y += (k - 1) * mv.fan * SUB * (mv.life - f.shot_t)
		out.append(_rect({"x": f.shot_x, "y": y, "face": f.shot_dir}, box))
	return out

# 第一顆還有效的飛行道具；沒有則為空
func shotbox(i: int) -> Rect2i:
	for box: Rect2i in shot_boxes(i):
		if box.has_area():
			return box
	return Rect2i()

# 帶著範圍道具時的打擊框：只往前加長。畫面也用這個算，看到的和打得到的才一樣
static func reach_box(box: Array, buff: String) -> Array:
	if buff != "range":
		return box
	return [box[0], box[1], box[2] + mini(int(box[2]) * REACH_PERCENT / 100, REACH_MAX), box[3]]

func _shot_move(f: Dictionary) -> Dictionary:
	if f.shot_by == "":
		return {}
	return character(f.shot_by).moves.get(f.shot, {})

# 拋物線道具已經落地（爆開或變成陷阱）
func _landed(f: Dictionary) -> bool:
	return f.shot_t > 0 and f.shot_phase == 1 and not _shot_move(f).arc.is_empty()

func _clear_shot(f: Dictionary) -> void:
	f.shot = ""
	f.shot_by = ""
	f.shot_x = 0
	f.shot_t = 0
	f.shot_dir = 1
	f.shot_y = 0
	f.shot_vy = 0
	f.shot_phase = 0
	f.shot_mask = 0
	f.shot_buff = ""

# 第 k 顆打中了
func _spend_shot(f: Dictionary, mv: Dictionary, k: int) -> void:
	f.shot_mask |= 1 << k
	if mv.boomerang and f.shot_phase == 0:
		return  # 去程打中：回程還能再打一次
	if mv.fan == 0 or f.shot_mask == 7:
		_clear_shot(f)

func _fly(i: int) -> void:
	var f: Dictionary = fighters[i]
	if f.shot_t <= 0:
		return
	var mv := _shot_move(f)
	f.shot_t -= 1
	if f.shot_t <= 0:
		_clear_shot(f)
		return
	if not mv.arc.is_empty():
		if f.shot_phase == 1:
			return  # 爆開或陷阱：留在原地
		f.shot_vy += mv.arc[1]
		f.shot_y += f.shot_vy
		if f.shot_y >= -(mv.hitbox[1] + mv.hitbox[3]) * SUB:  # 落地
			f.shot_y = 0
			f.shot_phase = 1
			f.shot_t = mv.trap
			return
	if mv.boomerang and f.shot_phase == 0:
		var next: int = f.shot_x + f.shot_dir * mv.speed * SUB
		if f.shot_t <= mv.life / 2 or next < MIN_X or next > MAX_X:
			f.shot_phase = 1
			f.shot_dir = -f.shot_dir
			f.shot_mask = 0
	f.shot_x += f.shot_dir * mv.speed * SUB
	# 回力鏢飛回丟的人身上就收起來
	if mv.boomerang and f.shot_phase == 1 and (f.x - f.shot_x) * f.shot_dir <= 0:
		_clear_shot(f)
	elif f.shot_x < 0 or f.shot_x > MAX_X + MIN_X:
		_clear_shot(f)

# 兩顆飛行中的道具相撞就一起消失（落地的不算）；聲波可以把對手的消掉
func _clash() -> void:
	var flying := []
	for i in fighters.size():
		if fighters[i].shot_t > 0:
			flying.append(i)
	if flying.is_empty():
		return
	var gone := {}
	for n in flying.size():
		for m in range(n + 1, flying.size()):
			var i: int = flying[n]
			var j: int = flying[m]
			var a := shotbox(i)
			var b := shotbox(j)
			if a.has_area() and b.has_area() and a.intersects(b) and not _landed(fighters[i]) and not _landed(fighters[j]):
				gone[i] = true
				gone[j] = true
	for i in fighters.size():
		var f: Dictionary = fighters[i]
		var mv := move(i, f.act)
		if mv.is_empty() or not mv.erase or f.t < mv.startup or f.t >= mv.startup + mv.active:
			continue
		var cone := _rect(f, reach_box(mv.hitbox, f.buff))
		for j in flying:
			if j == i or gone.has(j):
				continue
			for box: Rect2i in shot_boxes(j):
				if box.has_area() and cone.intersects(box):
					gone[j] = true
					break
	for i in gone:
		_clear_shot(fighters[i])

# 這一 tick 所有近身打中的：{by, to, mv, last}。
# last：是不是多段的最後一下，要在套用前記下來（套用後招式可能已被打斷）
func _contacts() -> Array:
	var out := []
	for i in fighters.size():
		var box := hitbox(i)
		if not box.has_area():
			continue
		var mv := move(i, fighters[i].act)
		for j in fighters.size():
			if j != i and _touches(mv, box, j):
				out.append({"by": i, "to": j, "mv": mv, "last": _last_hit(i, mv)})
	return out

func _touches(mv: Dictionary, box: Rect2i, j: int) -> bool:
	var o: Dictionary = fighters[j]
	var body := hurtbox(j)
	# 追擊倒地：只有 otg 的招打得到躺著的人
	if mv.otg and o.act == "knockdown" and o.y == 0 and o.hp > 0 and o.combo < MAX_COMBO:
		var w: int = BODY[chars[j]][0]
		body = _rect(o, [-w / 2, -DUCK_H, w, DUCK_H])
	if not body.has_area() or not box.intersects(body):
		return false
	if mv.low and o.y < 0:
		return false
	return not (mv.grab and (o.y < 0 or o.act in ["hurt", "block"]))

# 這一 tick 所有飛行道具打中的：{by, to, k（第幾顆）, mv, dir, buff}
func _shot_contacts() -> Array:
	var out := []
	for i in fighters.size():
		var f: Dictionary = fighters[i]
		if f.shot_t <= 0:
			continue
		var boxes := shot_boxes(i)
		for j in fighters.size():
			if j == i:
				continue
			var body := hurtbox(j)
			if not body.has_area():
				continue
			for k in boxes.size():
				if boxes[k].has_area() and boxes[k].intersects(body):
					out.append({"by": i, "to": j, "k": k, "mv": _shot_move(f), "dir": f.shot_dir, "buff": f.shot_buff})
					break
	return out

func _last_hit(i: int, mv: Dictionary) -> bool:
	return mv.is_empty() or mv.hits <= 1 or fighters[i].t >= mv.startup + (mv.hits - 1) * mv.every

func _guards(f: Dictionary) -> bool:
	return f.y == 0 and f.act in GUARDABLE and f.prev & DOWN != 0

# i 打中 j。dir：攻擊的方向；melee：對手在牆邊時攻擊方要後退；last：多段攻擊的最後一下；buff：這一下帶著的道具
func _apply_hit(i: int, j: int, mv: Dictionary, dir: int, melee: bool, last: bool, buff: String) -> void:
	var f: Dictionary = fighters[i]
	var o: Dictionary = fighters[j]
	if dir == 0:
		dir = f.face
	var theirs := move(j, o.act)  # 對手正在出的招
	if not mv.grab:
		# 架式：近身打過來的人被反擊，遠距攻擊只是擋掉
		if not theirs.is_empty() and theirs.counter and o.t >= theirs.startup and o.t < theirs.startup + theirs.active:
			if melee:
				_countered(j, i, theirs)
			return
		if o.shield > 0:
			return
	var push: int = mv.last_push if mv.hits > 1 and last else mv.push
	if not mv.grab and o.buff == "invincible":  # 不扣血、不硬直，只會被推開
		o.push = dir * push * SUB
		o.recoil = melee
		return
	if not mv.grab and _guards(o):
		o.push = dir * push * SUB
		o.recoil = melee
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
	# 霸體：出招中挨一下只扣血，不中斷
	if not mv.grab and not theirs.is_empty() and theirs.armor and o.armor == 0 and o.t < theirs.startup + theirs.active:
		o.armor = 1
		o.hp = maxi(o.hp - _powered(f, mv.damage, mv, buff), 0)
		_gain(o, mv.damage * 3 / 4)
		if mv.cost == 0:
			_gain(f, mv.damage)
		return
	o.combo = o.combo + 1 if o.act in ["hurt", "knockdown"] else 1
	o.hp = maxi(o.hp - _powered(f, scaled(mv.damage, o.combo), mv, buff), 0)
	if mv.cost == 0:
		_gain(f, mv.damage)
	_gain(o, mv.damage * 3 / 4)
	if mv.steal > 0:
		var taken: int = mini(mv.steal, o.meter)
		o.meter -= taken
		_gain(f, taken)
	if mv.slow > 0:
		o.slow = mv.slow
	o.push = dir * push * SUB
	o.recoil = melee
	o.vx = 0
	o.airjump = 0
	o.frozen = 0
	o.bounce = 0
	if mv.grab:  # 抓起來往身後摔
		o.push = -f.face * push * SUB
		o.recoil = false
		o.x = clampi(f.x - f.face * BODY_W, MIN_X, MAX_X)
		o.stun = KNOCKDOWN_TICKS
		_set_act(o, "knockdown")
		return
	# 浮在空中的受擊狀態（浮空、撞牆彈起）再挨打不會直接倒地
	var airborne: bool = o.y < 0 and o.act != "hurt"
	if airborne or mv.vine or (mv.knockdown and last) or o.combo >= MAX_COMBO:
		if o.y < 0:
			o.vy = AIR_POP
		if mv.vine:
			o.vy = VINE_VY
		o.stun = KNOCKDOWN_TICKS
		_set_act(o, "knockdown")
		return
	# 超過 4 段後硬直逐下遞減
	o.stun = maxi(mv.hitstun - maxi(o.combo - 4, 0) * 2, 1)
	_set_act(o, "hurt")
	if mv.launch > 0:
		o.vy = -mv.launch
	if mv.freeze > 0 and not last:
		o.frozen = mv.freeze
		o.push = 0
	if mv.wall_bounce:
		o.bounce = 1

# 第 i 位在架式中被 j 近身攻擊：立刻反擊
func _countered(i: int, j: int, stance: Dictionary) -> void:
	var f: Dictionary = fighters[i]
	var o: Dictionary = fighters[j]
	f.hit = true
	if o.buff == "invincible":
		o.push = f.face * stance.push * SUB
		o.recoil = false
		return
	o.combo = 1
	o.hp = maxi(o.hp - _powered(f, stance.damage, stance, f.buff), 0)
	_gain(f, stance.damage)
	o.push = f.face * stance.push * SUB
	o.recoil = false
	o.vx = 0
	o.stun = KNOCKDOWN_TICKS
	_set_act(o, "knockdown")

# 連段越長，每一下的傷害越低（最低五成）
static func scaled(damage: int, combo: int) -> int:
	return damage * maxi(100 - 10 * (combo - 1), 50) / 100

# 攻擊道具加成後的傷害，每一下至少多 1。f 是打人的；多打的量整個道具合計有上限
func _powered(f: Dictionary, damage: int, mv: Dictionary, buff: String) -> int:
	if buff != "power" or damage <= 0:
		return damage
	var percent := POWER_ULT_PERCENT if mv.cost > 0 else POWER_PERCENT
	var extra: int = mini(maxi((damage * percent + 50) / 100, 1), POWER_MAX - f.bonus)
	f.bonus += extra
	return damage + extra

# ---- 道具 ----

# 這回合三種道具的順序，只由種子和第幾回合決定
static func item_order(item_seed: int, round_number: int) -> Array:
	var h := (item_seed ^ round_number * 0x9e3779b1) & 0xffffffff
	h = ((h ^ h >> 16) * 0x45d9f3b) & 0xffffffff
	h = ((h ^ h >> 16) * 0x45d9f3b) & 0xffffffff
	h ^= h >> 16
	var left := ITEMS.duplicate()
	var out := []
	while not left.is_empty():
		out.append(left.pop_at(h % left.size()))
		h /= 3
	return out

# 練習模式：馬上在兩人中間放一個，不受種子和次數限制
func drop_item(kind: String) -> void:
	_announce(kind, TICKS)

func _announce(kind: String, beam: int) -> void:
	item.kind = kind
	item.phase = 1
	item.t = beam
	item.x = clampi(_middle(), ITEM_MIN_X, ITEM_MAX_X)
	for f in fighters:
		f.pick = 0

# 道具落在哪裡：兩人正中間
func _middle() -> int:
	return (fighters[0].x + fighters[1].x) / 2

func _items() -> void:
	for f in fighters:
		if f.buff_t > 0:
			f.buff_t -= 1
			if f.buff_t == 0:
				_drop_buff(f)
	if item.phase == 0:
		if item.seed == 0 or item.n >= ITEMS.size():
			return
		item.wait -= 1
		if item.wait > 0:
			return
		if time_left - ITEM_BEAM < ITEM_LAST:
			item.n = ITEMS.size()
			return
		_announce(item_order(item.seed, round_no)[item.n], ITEM_BEAM)
		item.n += 1
		return
	if item.phase == 2 and _picking():
		return
	item.t -= 1
	if item.t <= 0:
		if item.phase == 1:
			item.phase = 2
			item.t = ITEM_STAY
		else:
			_clear_item()

func in_item(f: Dictionary) -> bool:
	return f.y == 0 and f.down == 0 and absi(f.x - item.x) <= ITEM_R

# 站在圈內不動就累積；被打中或離開歸零；兩人以上在圈內誰都不累積。回傳有沒有人撿到
func _picking() -> bool:
	var inside := 0
	for f in fighters:
		inside += int(in_item(f))
	for f in fighters:
		if not in_item(f) or f.act in ["hurt", "knockdown", "broken"]:
			f.pick = 0
		elif inside == 1 and f.act == "idle":
			f.pick += 1
			if f.pick >= ITEM_PICK:
				f.buff = item.kind
				f.buff_t = ITEM_TICKS[item.kind]
				f.bonus = 0
				_clear_item()
				return true
	return false

func _clear_item() -> void:
	item.kind = ""
	item.phase = 0
	item.x = 0
	item.t = 0
	item.wait = ITEM_GAP - ITEM_BEAM
	for f in fighters:
		f.pick = 0

func _drop_buff(f: Dictionary) -> void:
	f.buff = ""
	f.buff_t = 0
	f.bonus = 0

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
		"round": round_no, "freeze": freeze, "pause": pause, "need": rounds_to_win, "item": item.duplicate()}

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
	item = d.item.duplicate()

# 32 位元 FNV-1a；欄位順序固定，不受 Dictionary 的插入順序影響
func checksum() -> int:
	var values: Array = [chars, teams, time_left, winner, round_no, freeze, pause, rounds_to_win]
	for f in fighters:
		for key in FIGHTER_KEYS:
			values.append(f[key])
	for key in ITEM_KEYS:
		values.append(item[key])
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
	for i in fighters.size():
		var f: Dictionary = out.f[i]
		f.x /= SUB
		f.shot_x /= SUB
		f.shot_y /= SUB
		f.y /= SUB
		var mv := move(i, f.act)
		f["move"] = mv.get("id", "")
		f["move_t"] = f.t if not mv.is_empty() else 0
	out.item.x /= SUB
	out["chars"] = chars.duplicate()
	return out
