# 音效在啟動時用程式合成，不需要音檔。
extends Node

const RATE := 22050
var _sounds := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0

func _ready() -> void:
	# 名稱: [長度秒, 起始頻率, 結束頻率, 雜訊比例, 音量]
	var table := {"hit": [0.12, 220.0, 60.0, 0.6, 0.7], "heavy": [0.28, 160.0, 35.0, 0.55, 0.9],
		"block": [0.1, 900.0, 700.0, 0.15, 0.5], "swing": [0.09, 500.0, 200.0, 0.85, 0.25],
		"jump": [0.14, 250.0, 600.0, 0.05, 0.35], "special": [0.45, 180.0, 900.0, 0.3, 0.55],
		"ult": [1.1, 60.0, 1200.0, 0.45, 0.8], "ko": [1.0, 300.0, 30.0, 0.4, 0.9],
		"go": [0.35, 660.0, 990.0, 0.0, 0.5], "select": [0.07, 700.0, 900.0, 0.0, 0.35]}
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
	_sounds["win"] = _tune([[523.0, 0.13], [659.0, 0.13], [784.0, 0.13], [1047.0, 0.24], [784.0, 0.12], [1047.0, 0.6]], 0.0)
	_sounds["lose"] = _tune([[392.0, 0.32], [370.0, 0.32], [349.0, 0.32], [330.0, 0.95]], 0.035)
	for i in 8:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)

# 短旋律：每個音 [頻率, 秒數]；bend 是往下滑和抖音的幅度
func _tune(notes: Array, bend: float) -> AudioStreamWAV:
	var data := PackedByteArray()
	var phase := 0.0
	for note in notes:
		var count := int(note[1] * RATE)
		var from := data.size()
		data.resize(from + count * 2)
		for i in count:
			var k := float(i) / count
			phase += TAU * note[0] * (1.0 - bend * k + bend * 0.5 * sin(i * 0.0017)) / RATE
			var v := (sin(phase) + 0.4 * sin(phase * 2.0) + 0.22 * sin(phase * 3.0)) / 1.62
			v *= 0.6 * pow(1.0 - k, 0.7) * minf(1.0, i / 120.0)
			data.encode_s16(from + i * 2, int(v * 32000))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	return wav

func play(key: String) -> void:
	if _players.is_empty():
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _sounds[key]
	p.play()

# 播到一半就關程式時，先放掉聲音，引擎才不會回報資源沒釋放
func _exit_tree() -> void:
	for p in _players:
		p.stop()
		p.stream = null
