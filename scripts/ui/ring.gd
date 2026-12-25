# 擂台頁：擂主與連勝、下一場倒數、排隊名單和順位。只負責畫面，規則在伺服器（rings.gd）。
# 返回鍵和「離開擂台」一樣：人在擂台裡就一直停在這一頁（或觀看畫面）。
extends "res://scripts/ui/screen.gd"

var ring := {}         # 伺服器的 me.ring
var _deadline := 0
var _front: Control

func _init() -> void:
	super("擂台", "bg_hangar")

func _ready() -> void:
	super()
	_front = Control.new()
	_front.mouse_filter = MOUSE_FILTER_IGNORE
	_front.draw.connect(_draw_front)
	add_child(_front)
	var b := button("離開擂台", "ghost", Rect2(36, 596, 400, 88), Kit.CYAN, "", 32)
	b.pressed.connect(func(): back.emit())

func update(info: Dictionary) -> void:
	ring = info
	_deadline = Time.get_ticks_msec() + int(info.get("next_ms", 0))

func _process(delta: float) -> void:
	super(delta)
	if visible:
		_front.queue_redraw()

# 自己排第幾（0 起算）；不在名單裡回傳 -1
static func position_of(info: Dictionary) -> int:
	var queue: Array = info.get("queue", [])
	for i in queue.size():
		if queue[i].me:
			return i
	return -1

static func turn_label(i: int, fighting: bool) -> String:
	if i < 2:
		return "上場中" if fighting else "下一場"
	return "排第 %d" % (i - 1)

func _draw_front() -> void:
	if ring.is_empty():
		return
	var c := _front
	var queue: Array = ring.queue
	Kit.panel(c, Rect2(36, 136, 400, 444), Kit.GOLD, true)
	var champ: Dictionary = queue[0] if queue[0].champ else {}
	Kit.heading(c, "擂主", Vector2(58, 182), Kit.GOLD, 26)
	if champ.is_empty():
		Kit.icon(c, "swords", Vector2(236, 280), 40, Kit.DIM)
		Kit.text(c, "還沒有擂主", Vector2(36, 380), 30, Kit.DIM, 400, HORIZONTAL_ALIGNMENT_CENTER, 900)
	else:
		_face(c, champ, Vector2(236, 270), 66)
		Kit.text(c, champ.name, Vector2(56, 376), 32, Kit.TEXT, 360, HORIZONTAL_ALIGNMENT_CENTER, 900)
		Kit.text(c, "%d 連勝" % ring.streak, Vector2(36, 440), 54, Kit.GOLD, 400, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 8)
	var line := "等其他人加入…"
	if ring.fighting:
		line = "對戰中"
	elif queue.size() >= 2:
		line = "下一場 %d 秒後開打" % ceili(maxi(_deadline - Time.get_ticks_msec(), 0) / 1000.0)
	Kit.text(c, line, Vector2(36, 510), 28, Kit.CYAN, 400, HORIZONTAL_ALIGNMENT_CENTER, 700)
	var mine := position_of(ring)
	if mine >= 0:
		var note := "你：" + turn_label(mine, ring.fighting)
		Kit.text(c, note, Vector2(36, 552), 24, Kit.TEXT, 400, HORIZONTAL_ALIGNMENT_CENTER, 700)

	Kit.panel(c, Rect2(460, 136, 784, 548), Kit.CYAN)
	Kit.heading(c, "排隊名單", Vector2(486, 184), Kit.CYAN, 26)
	Kit.chip(c, "%d 人" % queue.size(), Vector2(650, 160), Kit.GREEN, 17)
	Kit.chip(c, "有道具" if ring.items else "無道具", Vector2(730, 160), Kit.GREEN if ring.items else Kit.DIM, 17)
	Kit.text(c, "贏的留下，輸的回隊尾", Vector2(900, 182), 18, Kit.DIM, 320, HORIZONTAL_ALIGNMENT_RIGHT)
	for i in queue.size():  # 兩欄，一欄六位
		var p: Dictionary = queue[i]
		var at := Vector2(480 + (i / 6) * 376, 204 + (i % 6) * 78)
		var col := Kit.GOLD if p.me else (Kit.HOT if i < 2 else Kit.CYAN)
		var r := Rect2(at, Vector2(368, 70))
		Kit.gradient(c, Kit.cut(r, 12), Color(0.1, 0.18, 0.3, 0.92), Color(0.03, 0.06, 0.12, 0.94))
		Kit.outline(c, Kit.cut(r, 12), Color(col, 0.9 if p.me else 0.4), 2.5 if p.me else 1.5)
		_face(c, p, at + Vector2(42, 35), 25)
		Kit.text(c, p.name + ("（你）" if p.me else ""), at + Vector2(80, 33), 22, Kit.TEXT, 278, HORIZONTAL_ALIGNMENT_LEFT, 900)
		Kit.text(c, turn_label(i, ring.fighting), at + Vector2(80, 60), 17, col.lerp(Color.WHITE, 0.3), -1, HORIZONTAL_ALIGNMENT_LEFT, 700)
		Kit.text(c, "#" + p.tag, at + Vector2(180, 60), 16, Kit.DIM)

# 斷線中的人沒有頭貼，用暱稱第一個字
func _face(c: CanvasItem, p: Dictionary, at: Vector2, r: float) -> void:
	if p.avatar in Kit.NAMES:
		Kit.avatar(c, p.avatar, at, r, Kit.COLORS[p.avatar])
	else:
		Kit.outline(c, Kit.hexagon(at, r, PI / 6), Kit.CYAN, 2.5)
		Kit.text(c, p.name.left(1), at + Vector2(-r, r * 0.35), int(r), Color.WHITE, r * 2, HORIZONTAL_ALIGNMENT_CENTER, 900)
