# 流暢度顯示：最近一秒的每秒格數，和其中最慢一格花的時間。用實際時鐘量，卡頓不會被引擎的 delta 上限蓋掉。
extends Control

const Kit := preload("res://scripts/ui/kit.gd")
const WINDOW_US := 1000000

var fps := 0.0
var worst_ms := 0.0
var _last := 0
var _since := 0
var _count := 0
var _max := 0

func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	visibility_changed.connect(func(): _last = 0)

func _process(_delta: float) -> void:
	if visible:
		sample(Time.get_ticks_usec())

func sample(now: int) -> void:
	if _last == 0:  # 剛打開：重新開始量
		_last = now
		_since = now
		_count = 0
		_max = 0
		return
	_count += 1
	_max = maxi(_max, now - _last)
	_last = now
	if now - _since >= WINDOW_US:
		fps = _count * 1000000.0 / (now - _since)
		worst_ms = _max / 1000.0
		_since = now
		_count = 0
		_max = 0
		queue_redraw()

func _draw() -> void:
	if fps <= 0.0:
		return
	var line := "每秒 %d 格　最慢 %d ms" % [roundi(fps), roundi(worst_ms)]
	draw_rect(Rect2(525, 690, 230, 28), Color(0, 0.01, 0.04, 0.75))
	Kit.text(self, line, Vector2(525, 710), 18, Kit.GREEN if worst_ms < 34.0 else Color(1.0, 0.62, 0.5), 230, HORIZONTAL_ALIGNMENT_CENTER, 700)
