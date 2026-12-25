# 精彩重播畫面：場地和血條沿用 arena、hud，這裡只放標題和按鈕，並照 playback 餵畫面。
extends Control

signal leave

const Kit := preload("res://scripts/ui/kit.gd")
const Sim := preload("res://scripts/sim.gd")
const FancyButton := preload("res://scripts/ui/fancy_button.gd")
const Playback := preload("res://scripts/replay/playback.gd")

var arena: Node2D
var hud: Control
var index := 0
var clips: Array = []
var _recorder: RefCounted
var _names: Array = []
var _play: RefCounted       # null = 播完了
var _again: Button
var _skip: Button
var _exit: Button
var _t := 0.0

func _init(new_arena: Node2D, new_hud: Control) -> void:
	arena = new_arena
	hud = new_hud
	size = Vector2(Kit.W, Kit.H)
	mouse_filter = MOUSE_FILTER_IGNORE
	visible = false
	theme = Kit.theme()

func _ready() -> void:
	_again = _button("再看一次", "ghost", Rect2(40, 636, 200, 64))
	_again.pressed.connect(func(): _start(index if _play != null else 0))
	_skip = _button("跳過", "ghost", Rect2(1040, 636, 200, 64))
	_skip.pressed.connect(func(): _start(index + 1))
	_exit = _button("返回", "solid", Rect2(520, 420, 240, 72))
	_exit.pressed.connect(func(): leave.emit())

func _button(label: String, look: String, r: Rect2) -> Button:
	var b := FancyButton.new(label, look, Kit.CYAN, "", 26)
	b.position = r.position
	b.size = r.size
	add_child(b)
	return b

func open(recorder: RefCounted, list: Array, names: Array) -> void:
	_recorder = recorder
	clips = list
	_names = names.duplicate()
	visible = true
	_start(0)

func close() -> void:
	visible = false
	_play = null
	_recorder = null
	clips = []

func playing() -> bool:
	return visible and _play != null

func _start(i: int) -> void:
	index = i
	_play = null
	if i < clips.size():
		var clip: Dictionary = clips[i]
		_play = Playback.new(_recorder.segments[clip.seg], clip)
		arena.reset()
		hud.reset()
		hud.names = _names
		arena.names = _names
		var shot: Dictionary = _play.sim.snapshot()
		for k in shot.f.size():  # 血條直接從當時的血量開始，不要從滿血扣下來
			hud._shown[k] = float(shot.f[k].hp) / Sim.MAX_HP
			hud._ghost[k] = hud._shown[k]
		_show(shot)
	_again.position = Vector2(40, 636) if _play != null else Vector2(520, 320)
	_again.size = Vector2(200, 64) if _play != null else Vector2(240, 72)
	_skip.visible = _play != null
	_exit.position = Vector2(1040, 560) if _play != null else Vector2(520, 420)
	_exit.size = Vector2(200, 64) if _play != null else Vector2(240, 72)
	queue_redraw()

func _show(shot: Dictionary) -> void:
	arena.show_state(shot)
	hud.show_state(shot)

func _physics_process(_delta: float) -> void:
	if not playing():
		return
	if _play.tick():
		_show(_play.sim.snapshot())
	if _play.done:
		_start(index + 1)

func _process(delta: float) -> void:
	if visible:
		_t += delta
		queue_redraw()

func _draw() -> void:
	if not visible:
		return
	if _play == null:
		var wide := maxf(get_viewport_rect().size.x, Kit.W) + 4.0
		draw_rect(Rect2(640 - wide / 2, 0, wide, Kit.H), Color(0.0, 0.01, 0.05, 0.66))
		Kit.text(self, "精彩重播播完了", Vector2(240, 250), 44, Kit.TEXT, 800, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 8)
		return
	var title: String = clips[index].title
	var r := Rect2(360, 630, 560, 76)
	draw_colored_polygon(Kit.slant(r, 18), Color(0, 0.01, 0.05, 0.82))
	Kit.outline(self, Kit.slant(r, 18), Color(Kit.GOLD, 0.8), 2.0)
	Kit.text(self, "精彩重播 %d/%d%s" % [index + 1, clips.size(), "　慢動作" if _play.slow() else ""], Vector2(360, 654), 18, Kit.DIM, 560, HORIZONTAL_ALIGNMENT_CENTER, 700)
	Kit.text(self, title, Vector2(360, 692), 32, Kit.GOLD, 560, HORIZONTAL_ALIGNMENT_CENTER, 900, true, 6)
