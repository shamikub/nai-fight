# 對戰畫面血條下方的雙方暱稱。
extends Node2D

var names: Array = []

func show_names(list: Array) -> void:
	names = list
	queue_redraw()

func clear() -> void:
	show_names([])

func _draw() -> void:
	if names.size() != 2:
		return
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(126, 108), str(names[0]), HORIZONTAL_ALIGNMENT_LEFT, 500, 28)
	draw_string(font, Vector2(654, 108), str(names[1]), HORIZONTAL_ALIGNMENT_RIGHT, 500, 28)
