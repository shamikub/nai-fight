# 主選單：選角色、暱稱、伺服器位址、招式表。
extends Control

const Sim := preload("res://scripts/sim.gd")
const Arena := preload("res://scripts/arena.gd")
const INFO := {"long": "均衡型・升龍與衝拳", "wa": "長距離・鋼索舌拉人", "dan": "重型・傷害高動作慢", "shu": "速攻型・移動快連段長"}
const INPUT_NAMES := {"lp": "輕拳", "hp": "重拳", "lk": "輕腳", "hk": "重腳", "c_lp": "↓輕拳", "c_hp": "↓重拳",
	"c_lk": "↓輕腳", "c_hk": "↓重腳", "j_lp": "跳輕拳", "j_hp": "跳重拳", "j_lk": "跳輕腳", "j_hk": "跳重腳",
	"sp1": "技1", "sp2": "技2", "sp3": "技3", "ult": "必殺"}

signal picked(code: String)

var chosen := "long"
var side_box: VBoxContainer  # 右半邊的輸入欄位由 main.gd 放進來
var _cards := {}
var _help: Control
var _help_text: Label

func _ready() -> void:
	size = Vector2(1280, 720)
	var title := Label.new()
	title.text = "奶 家 大 戰"
	title.add_theme_font_size_override("font_size", 68)
	title.add_theme_color_override("font_color", Color(0.55, 0.95, 1.0))
	title.add_theme_constant_override("outline_size", 14)
	title.add_theme_color_override("font_outline_color", Color(0.02, 0.1, 0.22))
	title.position = Vector2(0, 14)
	title.size = Vector2(1280, 90)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(title)
	for k in Sim.CHARS.size():
		var code: String = Sim.CHARS[k]
		var card := Button.new()
		card.position = Vector2(60 + (k % 2) * 300, 120 + (k / 2) * 290)
		card.size = Vector2(280, 270)
		card.pressed.connect(select.bind(code))
		card.draw.connect(_draw_card.bind(card, code))
		add_child(card)
		_cards[code] = card
	side_box = VBoxContainer.new()
	side_box.position = Vector2(700, 130)
	side_box.custom_minimum_size = Vector2(520, 0)
	side_box.size = Vector2(520, 0)
	side_box.add_theme_constant_override("separation", 14)
	add_child(side_box)
	var help := Button.new()
	help.text = "招式表"
	help.position = Vector2(1080, 30)
	help.size = Vector2(150, 56)
	help.pressed.connect(_show_help)
	add_child(help)
	_build_help()
	select(chosen)

func select(code: String) -> void:
	chosen = code
	for c in _cards:
		_cards[c].queue_redraw()
	picked.emit(code)

func _draw_card(card: Button, code: String) -> void:
	var colour: Color = Arena.COLORS[code]
	var on := code == chosen
	card.draw_rect(Rect2(Vector2.ZERO, card.size), Color(0.02, 0.07, 0.14, 0.86))
	if on:
		card.draw_rect(Rect2(Vector2.ZERO, card.size), Color(colour, 0.22))
	card.draw_rect(Rect2(Vector2.ZERO, card.size), colour if on else Color(colour, 0.35), false, 5 if on else 2)
	var tex: Texture2D = load("res://assets/chars/%s_front.png" % code)
	card.draw_texture_rect(tex, Rect2(-40, -108, 360, 360), false)
	var font := ThemeDB.fallback_font
	card.draw_string(font, Vector2(14, 36), Arena.CHAR_NAMES[code], HORIZONTAL_ALIGNMENT_LEFT, -1, 32, colour)
	card.draw_string(font, Vector2(0, 256), INFO[code], HORIZONTAL_ALIGNMENT_CENTER, 280, 19, Color(0.85, 0.95, 1.0))

func _build_help() -> void:
	_help = ColorRect.new()
	_help.color = Color(0.01, 0.04, 0.09, 0.97)
	_help.size = Vector2(1280, 720)
	_help.visible = false
	add_child(_help)
	_help_text = Label.new()
	_help_text.position = Vector2(80, 40)
	_help_text.add_theme_font_size_override("font_size", 26)
	_help.add_child(_help_text)
	var close := Button.new()
	close.text = "返回"
	close.position = Vector2(1080, 620)
	close.size = Vector2(150, 64)
	close.pressed.connect(func(): _help.visible = false)
	_help.add_child(close)

func combo_text(code: String) -> String:
	var lines := ["%s 的連招（打中後接著按下一招）" % Arena.CHAR_NAMES[code], ""]
	var n := 0
	for route: String in Sim.COMBOS[code]:
		n += 1
		var names := Array(route.split(" ")).map(func(id): return INPUT_NAMES[id])
		lines.append("%d.  %s" % [n, "  →  ".join(PackedStringArray(names))])
	lines.append_array(["", "後退＝防禦；下＋後退＝蹲防（擋下段）。跳攻擊要站著擋。",
		"技1／2／3 也可以用搖桿指令：↓↘→＋輕拳、→↓↘＋重拳、↓↙←＋輕腳。",
		"氣條滿了按「必殺」。三戰兩勝。"])
	return "\n".join(PackedStringArray(lines))

func _show_help() -> void:
	_help_text.text = combo_text(chosen)
	_help.visible = true
