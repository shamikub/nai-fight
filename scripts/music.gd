# 背景音樂：同一首不重播，換曲時淡出淡入。曲子由 tools/audio/make_audio.py 合成，首尾相接。
extends Node

const Audio := preload("res://scripts/audio.gd")
const PATH := "res://assets/audio/music/%s.ogg"
const TRACKS := ["home", "lobby", "hangar", "reactor", "rooftop"]
const STAGES := ["hangar", "reactor", "rooftop"]  # 和 arena.gd 的 STAGE_FILES 同順序
const LEVEL_DB := -6.0  # 音樂墊在音效下面
const FADE := 0.4

var current := ""
var _players: Array[AudioStreamPlayer] = []
var _fades: Array[Tween] = [null, null]
var _on := 0

func _ready() -> void:
	Audio.setup()
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.bus = Audio.MUSIC
		p.add_to_group(Audio.GROUP)
		add_child(p)
		_players.append(p)

# name 空字串 = 淡出到沒有音樂
func play(name: String) -> void:
	if name == current:
		return
	current = name
	_fade(_on, -60.0, true)
	if name == "":
		return
	_on = 1 - _on
	var p := _players[_on]
	var stream: AudioStreamOggVorbis = load(PATH % name)
	stream.loop = true
	p.stream = stream
	p.volume_db = -30.0
	p.play()
	p.stream_paused = Audio.background
	_fade(_on, LEVEL_DB, false)

func _fade(i: int, to: float, stop: bool) -> void:
	if _fades[i] != null:
		_fades[i].kill()
	if not _players[i].playing:
		return
	_fades[i] = create_tween()
	_fades[i].tween_property(_players[i], "volume_db", to, FADE)
	if stop:
		_fades[i].tween_callback(_players[i].stop)

# 播到一半就關程式時，先放掉聲音，引擎才不會回報資源沒釋放
func _exit_tree() -> void:
	for p in _players:
		p.stop()
		p.stream = null
