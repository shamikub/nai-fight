# 排隊中看擂台時，蓋在對戰畫面下方的一條：自己的順位、擂主連勝、接下來是誰、離開擂台。
extends Control

const Kit := preload("res://scripts/ui/kit.gd")
const FancyButton := preload("res://scripts/ui/fancy_button.gd")
const RingPage := preload("res://scripts/ui/ring.gd")

signal leave

var ring := {}
var hold := []  # ring_watch.gd 的暫停狀態

func _init() -> void:
	size = Vector2(Kit.W, Kit.H)
	theme = Kit.theme()
	mouse_filter = MOUSE_FILTER_IGNORE
	visible = false
	z_index = 5

func _ready() -> void:
	var b := FancyButton.new("離開擂台", "ghost", Kit.CYAN, "", 24)
	b.position = Vector2(1052, 634)
	b.size = Vector2(196, 66)
	b.pressed.connect(func(): leave.emit())
	add_child(b)

func _process(_delta: float) -> void:
	if visible:
		queue_redraw()

func _draw() -> void:
	if ring.is_empty():
		return
	var r := Rect2(32, 632, 1000, 70)
	Kit.gradient(self, Kit.cut(r, 14), Color(0.07, 0.14, 0.25, 0.9), Color(0.015, 0.035, 0.08, 0.93))
	Kit.outline(self, Kit.cut(r, 14), Color(Kit.CYAN, 0.5), 1.5)
	var mine := RingPage.position_of(ring)
	Kit.text(self, "觀戰中・你" + (RingPage.turn_label(mine, ring.fighting) if mine >= 0 else ""), Vector2(54, 663), 24, Kit.GOLD, -1, HORIZONTAL_ALIGNMENT_LEFT, 900)
	var queue: Array = ring.queue
	var champ: String = "擂主 %s　%d 連勝" % [queue[0].name, ring.streak] if queue[0].champ else "還沒有擂主"
	Kit.text(self, champ, Vector2(54, 691), 18, Kit.TEXT, 340, HORIZONTAL_ALIGNMENT_LEFT, 700)
	var waiting := PackedStringArray()
	for i in range(2, queue.size()):
		waiting.append("%d.%s" % [i - 1, queue[i].name])
	Kit.text(self, "排隊：" + "　".join(waiting), Vector2(420, 677), 19, Kit.DIM, 592, HORIZONTAL_ALIGNMENT_LEFT, 500)
	if hold.size() == 2:
		var line := "準備繼續…" if hold[0] == 0 else "有人斷線，暫停中（%d）" % ceili(hold[1] / 1000.0)
		Kit.text(self, line, Vector2(340, 330), 40, Kit.GOLD, 600, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 10)
