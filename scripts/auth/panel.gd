# 主選單上的暱稱區塊。還沒有暱稱時把配對相關的控制項藏起來。
extends VBoxContainer

const Identity := preload("res://scripts/auth/identity.gd")
const Nickname := preload("res://scripts/auth/nickname.gd")

var identity: RefCounted
var field := LineEdit.new()
var button := Button.new()
var note := Label.new()
var _gated: Array[Control] = []

func setup(who: RefCounted, gated: Array[Control]) -> void:
	identity = who
	_gated = gated

func _ready() -> void:
	add_theme_constant_override("separation", 12)
	field.placeholder_text = "輸入暱稱（最多 %d 字）" % Nickname.MAX_LENGTH
	field.max_length = Nickname.MAX_LENGTH
	field.text = identity.nickname
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for child in [field, button, note]:
		add_child(child)
	button.pressed.connect(save)
	field.text_submitted.connect(func(_t): save())
	_refresh()

func save() -> void:
	if not identity.set_nickname(field.text):
		note.text = "暱稱只能用文字、數字、空格和 _ - ."
		return
	field.text = identity.nickname
	button.disabled = true
	note.text = "準備中…"
	await get_tree().process_frame
	await get_tree().process_frame  # 讓字先畫出來，產生金鑰會卡一下
	identity.key()
	button.disabled = false
	note.text = "暱稱已儲存"
	_refresh()

func _refresh() -> void:
	var ready_to_play: bool = not identity.nickname.is_empty()
	button.text = "改暱稱" if ready_to_play else "確定"
	for c in _gated:
		c.visible = ready_to_play
