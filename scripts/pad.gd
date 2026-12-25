# 觸控按鍵（支援多指）：左邊八方向（按住下 = 格擋），右邊拳、腳、遠程、技1、技2、必殺（雙人換角多一顆換人）。電腦上也可用鍵盤。
extends Control

const Sim := preload("res://scripts/sim.gd")
const PadSkin := preload("res://scripts/ui/pad_skin.gd")
const ICONS := {Sim.SWAP: "team", Sim.PUNCH: "fist", Sim.KICK: "kick", Sim.SHOT: "shot", Sim.SK1: "sk1", Sim.SK2: "sk2", Sim.ULT: "ult"}
const STICK := Vector2(180, 540)
const STICK_R := 130.0
const DEAD_ZONE := 32.0
# [位元, 名稱, 中心, 半徑, 顏色]
const BUTTONS := [
	[Sim.PUNCH, "拳", Vector2(1066, 640), 62.0, Color(0.25, 0.9, 1.0)],
	[Sim.KICK, "腳", Vector2(1204, 604), 62.0, Color(0.25, 0.9, 1.0)],
	[Sim.SHOT, "遠程", Vector2(1190, 476), 54.0, Color(0.3, 1.0, 0.6)],
	[Sim.SK1, "技1", Vector2(930, 640), 50.0, Color(1.0, 0.75, 0.2)],
	[Sim.SK2, "技2", Vector2(980, 522), 50.0, Color(1.0, 0.75, 0.2)],
	[Sim.ULT, "必殺", Vector2(1082, 428), 56.0, Color(1.0, 0.3, 0.55)],
	[Sim.SWAP, "換人", Vector2(1210, 348), 48.0, Color(0.72, 0.55, 1.0)],  # 只有雙人換角顯示
]
const KEYS := {KEY_A: Sim.LEFT, KEY_D: Sim.RIGHT, KEY_W: Sim.UP, KEY_S: Sim.DOWN,
	KEY_J: Sim.PUNCH, KEY_K: Sim.KICK, KEY_L: Sim.SHOT,
	KEY_H: Sim.SWAP, KEY_U: Sim.SK1, KEY_I: Sim.SK2, KEY_O: Sim.ULT, KEY_SPACE: Sim.ULT}
# 鍵位說明（設定頁用）
const KEY_HELP := [["W", "跳"], ["A", "左"], ["S", "格擋"], ["D", "右"], ["J", "拳"], ["K", "腳"], ["L", "遠程"],
	["H", "換人"], ["U", "技1"], ["I", "技2"], ["O", "必殺"]]
const CAPS := {Sim.PUNCH: "J", Sim.KICK: "K", Sim.SHOT: "L", Sim.SK1: "U", Sim.SK2: "I", Sim.ULT: "O", Sim.SWAP: "H"}
const STICK_CAPS := {"W": Vector2.UP, "A": Vector2.LEFT, "S": Vector2.DOWN, "D": Vector2.RIGHT}
# 從正右方起順時針每 45 度一格
const SECTORS := [Sim.RIGHT, Sim.RIGHT | Sim.DOWN, Sim.DOWN, Sim.LEFT | Sim.DOWN,
	Sim.LEFT, Sim.LEFT | Sim.UP, Sim.UP, Sim.RIGHT | Sim.UP]

var stocks := 0      # 可用的怒氣格數
var cooldown := 0.0  # 遠程剩下的冷卻比例（0 = 可用）
var margin := 0.0    # 寬螢幕時搖桿往左、按鍵往右移多少
var duo := false     # 雙人換角才有換人鍵
var swap_ready := 1.0  # 換人冷卻進度（1 = 可用，隊友倒下後是 0）
var _touches := {}
var keyboard := not DisplayServer.is_touchscreen_available()  # 在按鍵上標出鍵盤鍵位
var _stick_finger := -1  # 控制方向的手指，滑出圓圈仍然算方向

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(1280, 720)

static func stick_bits(offset: Vector2) -> int:
	if offset.length() < DEAD_ZONE:
		return 0
	return SECTORS[posmod(roundi(offset.angle() / (PI / 4)), 8)]

# 一根手指只按最近的那顆鍵，避免一次壓到兩顆
static func button_at(pos: Vector2) -> int:
	var best := 0
	var score := 1.2
	for btn in BUTTONS:
		var s: float = pos.distance_to(btn[2]) / btn[3]
		if s <= score:
			score = s
			best = btn[0]
	return best

func bits() -> int:
	var held := []
	for finger in _touches:
		var pos: Vector2 = _touches[finger]
		held.append(stick_bits(pos - STICK) if finger == _stick_finger else button_at(pos))
	for key in KEYS:
		if Input.is_physical_key_pressed(key):
			held.append(KEYS[key])
	return combine(held)

# 技能鍵和必殺是兩個位元的組合：按到時不混入其他攻擊鍵，才分得出按的是哪一顆
static func combine(held: Array) -> int:
	var all := 0
	for b in held:
		all |= b
	if held.has(Sim.SWAP) and all & (Sim.PUNCH | Sim.KICK | Sim.SHOT):
		all &= ~Sim.SPECIAL  # 換人和攻擊鍵一起按：只出招，不能湊成技能
	for skill in [Sim.ULT, Sim.SK2, Sim.SK1]:
		if held.has(skill):
			return (all & ~Sim.BUTTON_MASK) | skill
	return all

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventKey:  # 有觸控又有鍵盤的電腦：跟著最後用的那個
		keyboard = event is InputEventKey
	if event is InputEventScreenTouch:
		if event.pressed and visible:
			var pos := _place(make_input_local(event).position, false)
			_touches[event.index] = pos
			if _stick_finger == -1 and pos.distance_to(STICK) <= STICK_R * 1.5:
				_stick_finger = event.index
		else:
			_touches.erase(event.index)
			if event.index == _stick_finger:
				_stick_finger = -1
		queue_redraw()
	elif event is InputEventScreenDrag and _touches.has(event.index):
		_touches[event.index] = _place(make_input_local(event).position, event.index == _stick_finger)
		queue_redraw()

# 螢幕位置換回 1280 寬的配置：左半邊跟著搖桿移，右半邊跟著按鍵移
func _place(pos: Vector2, stick: bool) -> Vector2:
	return pos + Vector2(margin if stick or pos.x < 640.0 else -margin, 0)

func clear() -> void:
	_touches.clear()
	_stick_finger = -1

func _draw() -> void:
	draw_set_transform(Vector2(-margin, 0))
	PadSkin.stick(self, STICK, STICK_R, bits() & 15, -margin)
	modulate.a = 0.6 if keyboard else 1.0  # 用鍵盤時只當提示，不要擋住角色
	if keyboard:
		var held := bits()
		for cap in STICK_CAPS:
			var bit: int = {"W": Sim.UP, "A": Sim.LEFT, "S": Sim.DOWN, "D": Sim.RIGHT}[cap]
			PadSkin.keycap(self, cap, STICK + STICK_CAPS[cap] * (STICK_R + 6), held & bit != 0)
	draw_set_transform(Vector2(margin, 0))
	var pressed := {}
	for finger in _touches:
		if finger != _stick_finger:
			pressed[button_at(_touches[finger])] = true
	var keys := combine(KEYS.keys().filter(func(k): return Input.is_physical_key_pressed(k)).map(func(k): return KEYS[k])) & Sim.BUTTON_MASK
	if keys:
		pressed[keys] = true
	for btn in BUTTONS:
		if btn[0] == Sim.SWAP:
			if duo:
				PadSkin.button(self, btn[2], btn[3], btn[1], ICONS[btn[0]], btn[4], pressed.has(btn[0]), swap_ready, -1, margin)
				_cap(btn, pressed)
			PadSkin.shown(self, ICONS[btn[0]], duo)
			continue
		var ult: bool = btn[0] == Sim.ULT
		var ready_part := 1.0 - cooldown if btn[0] == Sim.SHOT else (1.0 if not ult or stocks > 0 else 0.0)
		PadSkin.button(self, btn[2], btn[3], btn[1], ICONS[btn[0]], btn[4], pressed.has(btn[0]), ready_part, stocks if ult else -1, margin)
		_cap(btn, pressed)

func _cap(btn: Array, pressed: Dictionary) -> void:
	if keyboard:
		PadSkin.keycap(self, CAPS[btn[0]], btn[2] + Vector2(-0.72, -0.72) * btn[3], pressed.has(btn[0]))
