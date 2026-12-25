# 設定：暱稱、頭貼、音量、伺服器位址、流暢度顯示。
extends "res://scripts/ui/screen.gd"

const Sim := preload("res://scripts/sim.gd")
const Audio := preload("res://scripts/audio.gd")
const Pad := preload("res://scripts/pad.gd")
const PadSkin := preload("res://scripts/ui/pad_skin.gd")
const WebInput := preload("res://scripts/ui/web_input.gd")

signal saved(nickname: String, avatar: String, address: String)
signal volume_changed(bus: String, value: float)
signal fps_toggled(on: bool)
signal open_controls

var avatar_code := "wa"
var show_fps := false
var name_field := LineEdit.new()
var address_field := LineEdit.new()
var music := HSlider.new()
var sfx := HSlider.new()
var _panel: Control
var _save: Button
var _note := ""
var _good := true
var _web := OS.has_feature("web")  # 網頁版不用填伺服器位址，那一格改放鍵位說明

func _init() -> void:
	super("設定", "bg_hangar")

func _ready() -> void:
	super()
	_panel = Control.new()
	_panel.mouse_filter = MOUSE_FILTER_IGNORE
	_panel.draw.connect(_draw_panel)
	add_child(_panel)
	name_field.placeholder_text = "最多 12 個字"
	name_field.max_length = 12
	_place(name_field, Rect2(76, 232, 500, 64))
	WebInput.attach(name_field, "暱稱")
	address_field.placeholder_text = "IP 或網域，例如 203.0.113.5"
	address_field.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	_place(address_field, Rect2(704, 232, 500, 64))
	address_field.visible = not _web
	for row in [[music, Audio.MUSIC, 390], [sfx, Audio.SFX, 446]]:
		var slider: HSlider = row[0]
		var bus: String = row[1]
		slider.max_value = 1.0
		slider.step = 0.05
		slider.value_changed.connect(func(v): volume_changed.emit(bus, v))
		_place(slider, Rect2(792, row[2], 330, 48))
	for k in Sim.CHARS.size():
		var code: String = Sim.CHARS[k]
		var b := Button.new()
		b.focus_mode = FOCUS_NONE
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		b.pressed.connect(func(): avatar_code = code)
		_place(b, Rect2(76 + (k % 4) * 126, 378 + (k / 4) * 96, 122, 94))
	button("按鍵與震動", "ghost", Rect2(704, 510, 244, 54), Kit.CYAN, "", 22).pressed.connect(func(): open_controls.emit())
	var fps := button("", "tab", Rect2(960, 510, 244, 54), Kit.CYAN, "", 22)
	var show_state := func():
		fps.on = show_fps
		fps.label = "流暢度顯示：" + ("開" if show_fps else "關")
	fps.pressed.connect(func():
		show_fps = not show_fps
		show_state.call()
		fps_toggled.emit(show_fps))
	show_state.call()
	_save = button("儲存", "solid", Rect2(470, 604, 340, 80), Kit.CYAN, "", 32)
	_save.pressed.connect(_submit)

func _place(c: Control, r: Rect2) -> void:
	c.position = r.position
	c.size = r.size
	add_child(c)

func open(nickname: String, avatar: String, address: String, music_volume: float, sfx_volume: float, hint := "") -> void:
	name_field.text = nickname
	avatar_code = avatar
	address_field.text = address
	music.set_value_no_signal(music_volume)
	sfx.set_value_no_signal(sfx_volume)
	note(hint, hint == "")

func note(text: String, good: bool) -> void:
	_note = text
	_good = good

func _submit() -> void:
	saved.emit(name_field.text, avatar_code, address_field.text.strip_edges())

func set_busy(on: bool) -> void:
	_save.disabled = on
	_save.label = "準備中…" if on else "儲存"

func _process(delta: float) -> void:
	super(delta)
	if visible:
		_panel.queue_redraw()

func _draw_panel() -> void:
	var c := _panel
	Kit.panel(c, Rect2(36, 136, 588, 440), Kit.CYAN)
	Kit.panel(c, Rect2(656, 136, 588, 440), Kit.CYAN)
	Kit.heading(c, "暱稱", Vector2(76, 204))
	Kit.heading(c, "頭貼", Vector2(76, 362))
	if _web:
		Kit.heading(c, "鍵盤操作", Vector2(704, 204))
		for k in Pad.KEY_HELP.size():
			var at := Vector2(722 + k % 4 * 124, 242 + k / 4 * 44)
			PadSkin.keycap(c, Pad.KEY_HELP[k][0], at)
			Kit.text(c, Pad.KEY_HELP[k][1], at + Vector2(24, 7), 20, Kit.TEXT, -1, HORIZONTAL_ALIGNMENT_LEFT, 700)
	else:
		Kit.heading(c, "伺服器位址", Vector2(704, 204))
		Kit.text(c, "和朋友填同一個位址，才會在同一個大廳。", Vector2(704, 334), 18, Kit.DIM)
	Kit.heading(c, "音量", Vector2(704, 376))
	for row in [[music, "音樂", 414], [sfx, "音效", 470]]:
		var y: int = row[2]
		Kit.text(c, row[1], Vector2(704, y + 8), 22, Kit.TEXT, -1, HORIZONTAL_ALIGNMENT_LEFT, 700)
		Kit.text(c, "%d%%" % roundi(row[0].value * 100), Vector2(1130, y + 9), 26, Kit.TEXT, 74, HORIZONTAL_ALIGNMENT_RIGHT, 900, true)
	for k in Sim.CHARS.size():
		var code: String = Sim.CHARS[k]
		var on := code == avatar_code
		var col: Color = Kit.COLORS[code]
		var at := Vector2(137 + (k % 4) * 126, 410 + (k / 4) * 96)
		Kit.avatar(c, code, at, 31 if on else 27, col if on else Color(0.32, 0.42, 0.58))
		Kit.text(c, Kit.NAMES[code], Vector2(at.x - 61, at.y + 55), 17, col if on else Kit.DIM, 122, HORIZONTAL_ALIGNMENT_CENTER, 700)
	if _note != "":
		Kit.text(c, _note, Vector2(830, 652), 21, Kit.GREEN if _good else Color(1.0, 0.62, 0.5), 410, HORIZONTAL_ALIGNMENT_LEFT, 700)
