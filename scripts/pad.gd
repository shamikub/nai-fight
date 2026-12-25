# 觸控按鍵（支援多指）：左邊八方向（按住下 = 格擋），右邊拳、腳、遠程、技1、技2、必殺（雙人換角多一顆換人）。電腦上也可用鍵盤。
extends Control

const Sim := preload("res://scripts/sim.gd")
const PadSkin := preload("res://scripts/ui/pad_skin.gd")
const ICONS := {Sim.SWAP: "team", Sim.PUNCH: "fist", Sim.KICK: "kick", Sim.SHOT: "shot", Sim.SK1: "sk1", Sim.SK2: "sk2", Sim.ULT: "ult"}
const STICK_ID := 0  # 搖桿在自訂配置裡的代號；其他鍵用自己的位元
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

# 自訂配置：中央留給角色、上面留給血條，按鍵只能放在左右兩塊
const MIN_SCALE := 0.7
const MAX_SCALE := 1.4
const MIN_OPACITY := 0.2
const SIDE_W := 400.0
const TOP := 150.0
const BOTTOM := 712.0

var spots := {}      # 改過的鍵：代號 -> Vector3(x, y, 大小倍率)；沒改過的用預設
var opacity := 1.0
var stocks := 0      # 可用的怒氣格數
var cooldowns := {}  # 鍵 -> 剩下的冷卻比例（0 = 可用），只有遠程和技能
var margin := 0.0    # 寬螢幕時左半邊的鍵往左、右半邊的鍵往右移多少
var duo := false     # 雙人換角才有換人鍵
var swap_ready := 1.0  # 換人冷卻進度（1 = 可用，隊友倒下後是 0）
var _touches := {}       # 手指 -> 螢幕位置
var _tapped := []        # 上次 take() 之後新按下的鍵
var _drawn := []         # 畫面上目前的樣子
var keyboard := not DisplayServer.is_touchscreen_available()  # 在按鍵上標出鍵盤鍵位
var _stick_finger := -1  # 控制方向的手指，滑出圓圈仍然算方向

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(1280, 720)

# ---- 自訂配置 ----

static func _default(id: int) -> Vector3:
	if id == STICK_ID:
		return Vector3(STICK.x, STICK.y, 1.0)
	for btn in BUTTONS:
		if btn[0] == id:
			return Vector3(btn[2].x, btn[2].y, 1.0)
	return Vector3.ZERO

static func ids() -> Array:
	return [STICK_ID] + BUTTONS.map(func(b): return b[0])

func _spot(id: int) -> Vector3:
	return spots.get(id, _default(id))

func scale_of(id: int) -> float:
	return _spot(id).z

func radius(id: int) -> float:
	if id == STICK_ID:
		return STICK_R * scale_of(id)
	for btn in BUTTONS:
		if btn[0] == id:
			return btn[3] * scale_of(id)
	return 0.0

# 在 1280 寬配置裡的中心
func center(id: int) -> Vector2:
	var s := _spot(id)
	return Vector2(s.x, s.y)

# 實際畫在哪裡：寬螢幕往兩側靠
func on_screen(id: int) -> Vector2:
	return center(id) + Vector2(_shift(center(id).x), 0)

func _shift(x: float) -> float:
	return -margin if x < 640.0 else margin

# at 是 1280 寬配置裡的位置；超出可放的範圍就拉回來
func place(id: int, at: Vector2, zoom: float) -> void:
	zoom = clampf(zoom, MIN_SCALE, MAX_SCALE)
	spots[id] = Vector3(at.x, at.y, zoom)
	var r := radius(id)
	at.x = clampf(at.x, r, SIDE_W - r) if at.x < 640.0 else clampf(at.x, 1280.0 - SIDE_W + r, 1280.0 - r)
	spots[id] = Vector3(at.x, clampf(at.y, TOP + r, BOTTOM - r), zoom)

# 拖曳用：螢幕位置
func place_on_screen(id: int, at: Vector2, zoom: float) -> void:
	place(id, at - Vector2(_shift(at.x), 0), zoom)

# 和別的鍵疊在一起的鍵
func overlapping() -> Array:
	var out := []
	for a in ids():
		for b in ids():
			if a != b and center(a).distance_to(center(b)) < radius(a) + radius(b) - 0.5 and not a in out:
				out.append(a)
	return out

func reset_layout() -> void:
	spots.clear()
	opacity = 1.0

func save_layout(cfg: ConfigFile) -> void:
	if cfg.has_section("pad"):
		cfg.erase_section("pad")
	for id in spots:
		cfg.set_value("pad", "key_%d" % id, spots[id])
	cfg.set_value("pad", "opacity", opacity)

# 存檔可能壞掉或來自別的版本：看不懂的就用預設
func load_layout(cfg: ConfigFile) -> void:
	reset_layout()
	for id in ids():
		var v: Variant = cfg.get_value("pad", "key_%d" % id, false)  # 給 null 當預設，引擎會回報錯誤
		if v is Vector3 and v.is_finite():
			place(id, Vector2(v.x, v.y), v.z)
	var seen: Variant = cfg.get_value("pad", "opacity", 1.0)
	if seen is float and is_finite(seen):
		opacity = clampf(seen, MIN_OPACITY, 1.0)

# ---- 判定 ----

static func stick_bits(offset: Vector2) -> int:
	if offset.length() < DEAD_ZONE:
		return 0
	return SECTORS[posmod(roundi(offset.angle() / (PI / 4)), 8)]

# 一根手指只按最近的那顆鍵，避免一次壓到兩顆
func button_at(pos: Vector2) -> int:
	var best := 0
	var score := 1.2
	for btn in BUTTONS:
		if btn[0] == Sim.SWAP and not duo:
			continue  # 看不到的鍵不能搶走旁邊的觸控
		var s: float = pos.distance_to(on_screen(btn[0])) / radius(btn[0])
		if s <= score:
			score = s
			best = btn[0]
	return best

# 每個 tick 呼叫一次：現在按著的，加上這段時間按過又放開的（畫面慢時，快速點一下也不會漏掉）
func take() -> int:
	var out := bits(_tapped)
	_tapped.clear()
	return out

# 冷卻、怒氣、按下的鍵有變才重畫
func refresh() -> void:
	var now := [bits(), cooldowns.values(), stocks, swap_ready, keyboard, _touches.values(), duo, margin, opacity, spots]
	if now != _drawn:
		_drawn = now
		queue_redraw()

func show_cooldowns(code: String, f: Dictionary) -> void:
	cooldowns = {Sim.SHOT: Sim.cooldown_left(code, f, "shot"), Sim.SK1: Sim.cooldown_left(code, f, "sk1"), Sim.SK2: Sim.cooldown_left(code, f, "sk2")}

func bits(tapped := []) -> int:
	var held := tapped.duplicate()
	for finger in _touches:
		var pos: Vector2 = _touches[finger]
		held.append(_stick_at(pos) if finger == _stick_finger else button_at(pos))
	for key in KEYS:
		if Input.is_physical_key_pressed(key):
			held.append(KEYS[key])
	return combine(held)

func _stick_at(pos: Vector2) -> int:
	return stick_bits((pos - on_screen(STICK_ID)) / scale_of(STICK_ID))

# 搖桿外圍也算搖桿，但不能搶走移到旁邊的按鍵
func _grabs_stick(pos: Vector2) -> bool:
	var away := pos.distance_to(on_screen(STICK_ID)) / radius(STICK_ID)
	return away <= 1.0 or away <= 1.5 and button_at(pos) == 0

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
	if event is InputEventKey and event.pressed and not event.echo and visible and KEYS.has(event.physical_keycode):
		_tapped.append(KEYS[event.physical_keycode])
	if event is InputEventScreenTouch:
		if event.pressed and visible:
			var pos: Vector2 = make_input_local(event).position
			_touches[event.index] = pos
			if _stick_finger == -1 and _grabs_stick(pos):
				_stick_finger = event.index
			_tapped.append(_stick_at(pos) if _stick_finger == event.index else button_at(pos))
		else:
			_touches.erase(event.index)
			if event.index == _stick_finger:
				_stick_finger = -1
		queue_redraw()
	elif event is InputEventScreenDrag and _touches.has(event.index):
		_touches[event.index] = make_input_local(event).position
		queue_redraw()

func clear() -> void:
	_touches.clear()
	_tapped.clear()
	_stick_finger = -1

func _draw() -> void:
	self_modulate.a = opacity  # 圖示和文字；底是子節點，另外傳
	modulate.a = 0.6 if keyboard else 1.0  # 用鍵盤時只當提示，不要擋住角色
	PadSkin.stick(self, on_screen(STICK_ID), radius(STICK_ID), bits() & 15, opacity)
	if keyboard:
		var held := bits()
		for cap in STICK_CAPS:
			var bit: int = {"W": Sim.UP, "A": Sim.LEFT, "S": Sim.DOWN, "D": Sim.RIGHT}[cap]
			PadSkin.keycap(self, cap, on_screen(STICK_ID) + STICK_CAPS[cap] * (radius(STICK_ID) + 6), held & bit != 0)
	var pressed := {}
	for finger in _touches:
		if finger != _stick_finger:
			pressed[button_at(_touches[finger])] = true
	var keys := combine(KEYS.keys().filter(func(k): return Input.is_physical_key_pressed(k)).map(func(k): return KEYS[k])) & Sim.BUTTON_MASK
	if keys:
		pressed[keys] = true
	for btn in BUTTONS:
		var at := on_screen(btn[0])
		var r := radius(btn[0])
		if btn[0] == Sim.SWAP:
			if duo:
				PadSkin.button(self, at, r, btn[1], ICONS[btn[0]], btn[4], pressed.has(btn[0]), swap_ready, -1, opacity)
				_cap(btn[0], pressed)
			PadSkin.shown(self, ICONS[btn[0]], duo)
			continue
		var ult: bool = btn[0] == Sim.ULT
		var ready_part := (1.0 if stocks > 0 else 0.0) if ult else 1.0 - float(cooldowns.get(btn[0], 0.0))
		PadSkin.button(self, at, r, btn[1], ICONS[btn[0]], btn[4], pressed.has(btn[0]), ready_part, stocks if ult else -1, opacity)
		_cap(btn[0], pressed)

func _cap(id: int, pressed: Dictionary) -> void:
	if keyboard:
		PadSkin.keycap(self, CAPS[id], on_screen(id) + Vector2(-0.72, -0.72) * radius(id), pressed.has(id))
