# 角色音效是 assets/audio/sfx 的檔案（tools/audio/make_audio.py 合成）；
# 格擋、跳躍、K.O. 這些共通音效在啟動時用程式合成。
extends Node

const Audio := preload("res://scripts/audio.gd")
const Sim := preload("res://scripts/sim.gd")
const RATE := 22050
const PATH := "res://assets/audio/sfx/%s_%s.wav"
const KINDS := ["swing_l", "swing_h", "hit_l", "hit_h", "hurt", "cast", "ult", "win", "lose"]
const VOICES := 16    # 同時最多幾個聲音，超過就蓋掉最早的
const REPEAT_MS := 40 # 同一個聲音這麼短的時間內不重疊播，避免加倍變大聲
var _sounds := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _last := {}  # 聲音名稱 -> 上次播的時間

signal played(key: String)

func _ready() -> void:
	# 名稱: [長度秒, 起始頻率, 結束頻率, 雜訊比例, 音量]
	Audio.setup()
	var table := {"block": [0.1, 900.0, 700.0, 0.15, 0.5], "jump": [0.14, 250.0, 600.0, 0.05, 0.35],
		"charge": [0.16, 200.0, 800.0, 0.2, 0.4], "ko": [1.0, 300.0, 30.0, 0.4, 0.9],
		"go": [0.35, 660.0, 990.0, 0.0, 0.5], "select": [0.07, 700.0, 900.0, 0.0, 0.35],
		"item": [0.5, 520.0, 1040.0, 0.0, 0.4], "pickup": [0.3, 780.0, 1560.0, 0.0, 0.5]}
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for key in table:
		var d: Array = table[key]
		var count := int(d[0] * RATE)
		var data := PackedByteArray()
		data.resize(count * 2)
		var phase := 0.0
		for i in count:
			var k := float(i) / count
			phase += TAU * lerpf(d[1], d[2], k) / RATE
			var tone := sin(phase) + 0.35 * signf(sin(phase * 0.5))
			var v: float = lerpf(tone / 1.35, rng.randf_range(-1.0, 1.0), d[3]) * d[4] * pow(1.0 - k, 1.6) * minf(1.0, i / 60.0)
			data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000))
		var wav := AudioStreamWAV.new()
		wav.format = AudioStreamWAV.FORMAT_16_BITS
		wav.mix_rate = RATE
		wav.data = data
		_sounds[key] = wav
	for code in Sim.CHARS:
		for kind in KINDS:
			_sounds[code + "_" + kind] = load(PATH % [code, kind])
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = Audio.SFX
		p.add_to_group(Audio.GROUP)
		add_child(p)
		_players.append(p)

func play(key: String, gap_ms := REPEAT_MS) -> void:
	if _players.is_empty() or Audio.background:
		return
	var now := Time.get_ticks_msec()
	if now - int(_last.get(key, -10000)) < gap_ms:
		return
	_last[key] = now
	played.emit(key)
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _sounds[key]
	p.play()

# code 角色的聲音
func voice(code: String, kind: String) -> void:
	play(code + "_" + kind, 150 if kind == "hurt" else REPEAT_MS)

# 播到一半就關程式時，先放掉聲音，引擎才不會回報資源沒釋放
func _exit_tree() -> void:
	for p in _players:
		p.stop()
		p.stream = null
