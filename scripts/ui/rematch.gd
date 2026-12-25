# 打完的結算面板：雙方戰績、再戰一場、回大廳。只負責畫面，規則在伺服器（net.gd）。
extends Control

const Kit := preload("res://scripts/ui/kit.gd")
const FancyButton := preload("res://scripts/ui/fancy_button.gd")

signal again(serial: int)
signal leave
signal watch  # 看精彩重播

var replay_button: Button  # 有精彩片段才顯示，由 main.gd 決定

var _info := {}
var _title := ""
var _won := false
var _chars := []
var _names := []
var _side := 0
var _deadline := 0
var _t := 0.0
var _yes: Button
var _no: Button

func _init() -> void:
	size = Vector2(Kit.W, Kit.H)
	theme = Kit.theme()
	visible = false
	mouse_filter = MOUSE_FILTER_STOP

func _ready() -> void:
	replay_button = FancyButton.new("精彩重播", "ghost", Kit.GOLD, "", 24)
	replay_button.position = Vector2(790, 114)
	replay_button.size = Vector2(176, 60)
	replay_button.visible = false
	replay_button.pressed.connect(func(): watch.emit())
	add_child(replay_button)
	_yes = FancyButton.new("再戰一場", "solid", Kit.HOT, "swords", 30)
	_no = FancyButton.new("回大廳", "ghost", Kit.CYAN, "", 30)
	for b in [_yes, _no]:
		b.size = Vector2(280, 86)
		add_child(b)
	_yes.position = Vector2(656, 554)
	_no.position = Vector2(344, 554)
	_yes.pressed.connect(func():
		_yes.disabled = true  # 回覆到之前不重複送
		again.emit(_info.serial))
	_no.pressed.connect(func(): leave.emit())

# winner 是 0、1 或 -1；chars、names 依 side 順序
func open(winner: int, side: int, chars: Array, names: Array, info: Dictionary) -> void:
	_side = side
	_won = winner == side
	_title = "平手" if winner < 0 else ("你贏了" if _won else "你輸了")
	_chars = chars
	_names = names
	_t = 0.0
	_info = {}
	visible = true
	update(info)

# info：{"serial", "mine", "theirs", "left_ms", "records": [自己, 對手]} 或 {"closed": 原因}
func update(info: Dictionary) -> void:
	if info.has("closed"):
		_info.closed = info.closed
	else:
		_info = info.duplicate()
		_deadline = Time.get_ticks_msec() + int(info.left_ms)
	_yes.disabled = _info.has("closed") or _info.get("mine", false)
	_yes.label = "等對手中…" if _info.get("mine", false) and not _info.has("closed") else "再戰一場"
	queue_redraw()

func _process(delta: float) -> void:
	if visible:
		_t += delta
		queue_redraw()

func _draw() -> void:
	if _info.is_empty():
		return
	var wide := get_viewport_rect().size.x
	draw_rect(Rect2(Kit.W / 2 - wide / 2, 0, wide, Kit.H), Color(0.0, 0.01, 0.04, 0.7))
	var col := Kit.GOLD if _won else Kit.CYAN
	var pop := 1.0 - pow(1.0 - minf(_t * 4.0, 1.0), 3.0)
	Kit.glow(self, Vector2(640, 380), Vector2(640, 380), Color(col, 0.26 * pop))
	Kit.panel(self, Rect2(290, 92, 700, 580), col, true)
	Kit.text(self, _title, Vector2(290, 176), 64, col.lerp(Color.WHITE, 0.4), 700, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 10)
	var records: Array = _info.get("records", [])
	_fighter(_side, Vector2(440, 300), "你", records[0] if records.size() == 2 else [])
	_fighter(1 - _side, Vector2(840, 300), str(_names[1 - _side]) if _names.size() == 2 else "對手", records[1] if records.size() == 2 else [])
	Kit.text(self, "VS", Vector2(580, 318), 48, Color(1, 1, 1, 0.75), 120, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 6)
	var line := "要再打一場嗎？"
	var tint := Kit.TEXT
	if _info.has("closed"):
		line = _info.closed
		tint = Kit.DIM
	else:
		var left := ceili(maxf(_deadline - Time.get_ticks_msec(), 0) / 1000.0)
		if _info.theirs:
			line = "對手想再戰！"
			tint = Kit.GOLD
		elif _info.mine:
			line = "等對手回覆…"
		line += "（%d）" % left
	Kit.text(self, line, Vector2(290, 522), 28, tint, 700, HORIZONTAL_ALIGNMENT_CENTER, 700)

func _fighter(side: int, at: Vector2, who: String, record: Array) -> void:
	var code: String = _chars[side] if side < _chars.size() else ""
	if code in Kit.NAMES:
		Kit.avatar(self, code, at, 60, Kit.COLORS[code])
	Kit.text(self, who, at + Vector2(-140, 100), 26, Kit.TEXT, 280, HORIZONTAL_ALIGNMENT_CENTER, 900)
	if record.size() == 3:
		Kit.text(self, Kit.record_text(record), at + Vector2(-140, 134), 22, Kit.DIM, 280, HORIZONTAL_ALIGNMENT_CENTER, 700)
