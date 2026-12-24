# 對戰規則。伺服器和手機端都執行 step()（rollback netcode），同樣的狀態加輸入必須算出同樣的結果。
extends RefCounted

enum { LEFT = 1, RIGHT = 2, JUMP = 4, PUNCH = 8, KICK = 16, BLOCK = 32, SPECIAL = 64 }
const INPUT_MASK := 127

const TICKS := 60
const ROUND_TICKS := 99 * TICKS
const MAX_HP := 100
const MIN_X := 80.0
const MAX_X := 1200.0
const BODY_W := 110.0
const WALK := 5.0
const JUMP_V := -17.0
const GRAVITY := 0.9
const SPECIAL_COOLDOWN := 3 * TICKS
const HITSTUN := 18

# total：整個動作的 tick 數；from/to：有攻擊判定的區間
const ATTACKS := {
	"punch": {"total": 18, "from": 5, "to": 9, "range": 150.0, "damage": 6, "push": 18.0},
	"kick": {"total": 28, "from": 10, "to": 15, "range": 185.0, "damage": 10, "push": 32.0},
	"special": {"total": 45, "from": 18, "to": 30, "range": 260.0, "damage": 20, "push": 60.0},
}

var fighters: Array = []
var time_left := ROUND_TICKS
var winner := -2  # -2 進行中，-1 平手，0/1 勝方
var _prev := [0, 0]

func _init() -> void:
	for x in [360.0, 920.0]:
		fighters.append({"x": x, "y": 0.0, "vy": 0.0, "hp": MAX_HP, "face": 1 if x < 640.0 else -1,
			"act": "idle", "t": 0, "hit": false, "cd": 0})

func step(inputs: Array) -> void:
	if winner != -2:
		return
	for i in 2:
		_control(i, inputs[i])
	_separate()
	# 先記下雙方打中的招式再一起套用，同一 tick 對打才公平
	var hits := [_hit(0), _hit(1)]
	for i in 2:
		if not hits[i].is_empty():
			_apply_hit(i, hits[i])
	_prev = [inputs[0], inputs[1]]
	time_left -= 1
	var a: int = fighters[0].hp
	var b: int = fighters[1].hp
	if a <= 0 or b <= 0 or time_left <= 0:
		winner = -1 if a == b else (0 if a > b else 1)

func _control(i: int, input: int) -> void:
	var f: Dictionary = fighters[i]
	var pressed: int = input & ~_prev[i]
	f.cd = maxi(f.cd - 1, 0)
	f.t += 1
	if (ATTACKS.has(f.act) and f.t >= ATTACKS[f.act].total) or (f.act == "hurt" and f.t >= HITSTUN):
		_set_act(f, "idle")
	var free: bool = f.act in ["idle", "walk", "block", "jump"]
	if free:
		if f.y == 0.0:
			f.face = 1 if fighters[1 - i].x >= f.x else -1
		if pressed & SPECIAL and f.cd == 0:
			_set_act(f, "special")
			f.cd = SPECIAL_COOLDOWN
		elif pressed & KICK:
			_set_act(f, "kick")
		elif pressed & PUNCH:
			_set_act(f, "punch")
		elif f.y == 0.0 and input & BLOCK:
			_set_act(f, "block")
		else:
			var dir := int(input & RIGHT != 0) - int(input & LEFT != 0)
			f.x += dir * WALK
			if f.y == 0.0 and pressed & JUMP:
				f.vy = JUMP_V
				f.y = -0.01
			var next := "jump" if f.y < 0.0 else ("walk" if dir != 0 else "idle")
			if next != f.act:
				_set_act(f, next)
	if f.y < 0.0:
		f.vy += GRAVITY
		f.y = minf(f.y + f.vy, 0.0)
		if f.y == 0.0:
			f.vy = 0.0
	f.x = clampf(f.x, MIN_X, MAX_X)

func _set_act(f: Dictionary, act: String) -> void:
	f.act = act
	f.t = 0
	f.hit = false

func _separate() -> void:
	var a: Dictionary = fighters[0]
	var b: Dictionary = fighters[1]
	var overlap: float = BODY_W - absf(a.x - b.x)
	if overlap <= 0.0 or absf(a.y - b.y) > 100.0:
		return
	var s := 1.0 if a.x <= b.x else -1.0
	a.x = clampf(a.x - s * overlap / 2.0, MIN_X, MAX_X)
	b.x = clampf(b.x + s * overlap / 2.0, MIN_X, MAX_X)

func _hit(i: int) -> Dictionary:
	var f: Dictionary = fighters[i]
	var o: Dictionary = fighters[1 - i]
	if not ATTACKS.has(f.act) or f.hit:
		return {}
	var atk: Dictionary = ATTACKS[f.act]
	if f.t < atk.from or f.t > atk.to:
		return {}
	var dist: float = (o.x - f.x) * f.face
	if dist < 0.0 or dist > atk.range or absf(o.y - f.y) >= 110.0:
		return {}
	return atk

func _apply_hit(i: int, atk: Dictionary) -> void:
	var f: Dictionary = fighters[i]
	var o: Dictionary = fighters[1 - i]
	f.hit = true
	o.x = clampf(o.x + f.face * atk.push, MIN_X, MAX_X)
	if o.act == "block" and o.face == -f.face:
		o.hp = maxi(o.hp - int(atk.damage / 5), 0)
	else:
		o.hp = maxi(o.hp - atk.damage, 0)
		_set_act(o, "hurt")

func snapshot() -> Dictionary:
	return {"f": fighters.duplicate(true), "time": time_left, "winner": winner}

# ---- 連線用介面（見「遊戲規格與架構」）。整合時以戰鬥系統版本為準。 ----

func save_state() -> Dictionary:
	var d := snapshot()
	d.prev = _prev.duplicate()
	return d

func load_state(d: Dictionary) -> void:
	fighters = d.f.duplicate(true)
	time_left = d.time
	winner = d.winner
	_prev = d.prev.duplicate()

func checksum() -> int:
	return hash(var_to_bytes(save_state()))
