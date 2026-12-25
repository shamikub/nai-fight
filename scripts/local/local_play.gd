# 單機對戰的流程：選擇頁、開打、暫停、結算。main.gd 只負責掛上來和切頁面。
extends Node

const Sim := preload("res://scripts/sim.gd")
const Kit := preload("res://scripts/ui/kit.gd")
const Session := preload("res://scripts/local/session.gd")
const Bot := preload("res://scripts/local/bot.gd")
const Setup := preload("res://scripts/local/setup.gd")
const Overlay := preload("res://scripts/local/overlay.gd")
const Result := preload("res://scripts/ui/result.gd")
const Music := preload("res://scripts/music.gd")
const Recorder := preload("res://scripts/replay/recorder.gd")
const END_TICKS := 100   # 分出勝負後先看完 K.O. 再進結算

var app: Node2D          # main.gd
var page: Control
var overlay: Control
var session: RefCounted  # null = 沒在單機對戰
var recorder: RefCounted # 電腦對戰的精彩重播紀錄；練習不錄
var paused := false
var _stage := 0
var _end := 0            # 分出勝負後經過幾 tick
var _done := false       # 結算演出中
var _mode := "training"
var _seed := -1          # 啟動時加 -- --seed N 可以讓電腦每場走一樣的招，重現問題用

func _init(main: Node2D) -> void:
	app = main
	var args := OS.get_cmdline_user_args()
	var at := args.find("--seed")
	if at >= 0 and at + 1 < args.size():
		_seed = int(args[at + 1])
	page = Setup.new()
	overlay = Overlay.new()
	page.start.connect(start)
	overlay.pause_pressed.connect(func(): pause(true))
	overlay.resume_pressed.connect(func(): pause(false))
	overlay.restart_pressed.connect(_restart)
	overlay.reset_pressed.connect(_restart)
	overlay.setup_pressed.connect(func(): app._open("local_setup"))
	overlay.item_pressed.connect(func(kind): session.sim.drop_item(kind))
	page.items_picked.connect(func(on):
		app.set_items(on)
		page.set_items(on))
	overlay.home_pressed.connect(func(): app._open("home"))

# 從首頁進來
func open(mode: String) -> void:
	page.me = app.character
	page.choose(mode)
	page.set_items(app.items_on)
	app._open("local_setup")

func start(mode: String, chars: Array) -> void:
	app._open("local")
	app.arena.sfx.play("go")
	_stage = (_stage + 1) % app.arena.STAGE_FILES.size()
	_mode = mode
	session = Session.new(chars, mode == "training", 0 if mode == "training" or not app.items_on else (_seed if _seed > 0 else randi_range(1, 0x7fffffff)))
	_new_bot()
	Kit.keep_portraits(chars)
	overlay.pad = app.pad
	overlay.open(session)
	app.arena.side = 0
	app.arena.stage = _stage
	app.arena.visible = true
	app.music.play(Music.STAGES[_stage % Music.STAGES.size()])
	app.pad.duo = false
	app.side = 0  # 震動用它分「打人」和「被打」（main.gd）
	app.hud.side = 0
	app.hud.endless = session.training
	app.hud.ping_ms = -1
	_fresh()

# 畫面從頭接手現在這個 sim
func _fresh() -> void:
	paused = false
	_end = 0
	_done = false
	app.arena.reset()
	app.hud.reset()
	recorder = null if session.training else Recorder.new(session.sim.save_state())
	var other: String = {"training": "木樁", "easy": "電腦（簡單）", "hard": "電腦（困難）"}[_mode]
	app.hud.names = ["", other]  # 自己那邊 HUD 會顯示角色名加「你」
	app.arena.show_marker = not session.training  # 練習時不需要，免得和連招提示疊在一起
	app.hud.visible = true
	app.pad.visible = true
	app.pad.clear()
	_show()

func _restart() -> void:
	session.restart()
	_new_bot()
	overlay.menu(false)
	_fresh()

func _new_bot() -> void:
	if _mode != "training":
		session.bot = Bot.new(_mode, _seed if _seed >= 0 else randi())

func stop() -> void:
	if app.result.finished.is_connected(_after_result):
		app.result.finished.disconnect(_after_result)
	session = null
	recorder = null
	paused = false
	overlay.close()
	app.hud.endless = false
	app.arena.show_marker = true

func pause(on: bool) -> void:
	if session == null or _done:
		return
	paused = on
	overlay.menu(on)
	app.pad.clear()
	app.pad.visible = not on

# Android 返回鍵、Esc
func back() -> void:
	if app.screen == "replay":
		app._leave_replay()
	else:
		pause(not paused)

func _unhandled_key_input(event: InputEvent) -> void:
	if session == null or not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_ESCAPE:
		back()
	elif event.physical_keycode == KEY_R and session.training and not paused:
		_restart()

# 切到背景就暫停
func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		pause(true)

func _physics_process(_delta: float) -> void:
	if session == null or _done or paused:
		return
	if app.popup.visible:  # 線上有人邀請：停住，接受就換成線上對戰，拒絕或逾時就繼續
		app.pad.clear()
		return
	session.tick(app.pad.bits())
	if recorder != null:
		recorder.add(session.inputs)
	app.pad.queue_redraw()
	_show()
	if session.sim.winner != -2:
		if _end == 0:
			app.pad.visible = false
			app.pad.clear()
			app.music.play("")
			for i in 2:
				Result.warm(session.sim.chars[i], "win" if i == session.sim.winner else "lose")
		_end += 1
		if _end >= END_TICKS:
			_finish()

func _show() -> void:
	var shot: Dictionary = session.sim.snapshot()
	app.arena.show_state(shot)
	app.hud.show_state(shot)
	app.pad.stocks = Sim.stocks(shot.f[0].meter)
	var cd: int = Sim.character(shot.chars[0]).moves.shot.cooldown
	app.pad.cooldown = float(shot.f[0].cd) / cd

func _finish() -> void:
	_done = true
	overlay.hide_all()
	var shot: Dictionary = app.hud.snap
	var winner: int = session.sim.winner
	var outcome := "draw" if winner == -1 else ("win" if winner == 0 else "lose")
	var who := func(i: int) -> Dictionary:
		var code: String = shot.chars[i]
		return {"code": code, "name": app.hud.names[i] if i == 1 else "你"}
	app.result.finished.connect(_after_result, CONNECT_ONE_SHOT)
	app.result.play(outcome, who.call(0), who.call(1), "%d : %d" % [shot.f[0].wins, shot.f[1].wins], app.arena.stage, 6.5)
	var clips: Array = [] if recorder == null else recorder.clips()
	if not clips.is_empty():
		app.result.offer_replay(_watch.bind(clips), true)
	app.arena.sfx.voice(shot.chars[0], "win" if outcome == "win" else "lose")
	app.arena.visible = false
	app.hud.visible = false

func _after_result() -> void:
	app._open("local_setup")

# 結算畫面按「精彩重播」；看完由 main._leave_replay 回選角頁
func _watch(clips: Array) -> void:
	if app.screen != "local" or not _done:
		return
	app.result.finished.disconnect(_after_result)
	app.result.skip()
	app.result.visible = false
	app.screen = "replay"
	app.arena.visible = true
	app.hud.visible = true
	app.music.play(Music.STAGES[_stage % Music.STAGES.size()])
	app.replay.open(recorder, clips, app.hud.names.duplicate())
