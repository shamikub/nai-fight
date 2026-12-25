# 聲音：檔案齊全、輕重分得出來、出招聲對齊命中格、疊播不爆音、音樂接點、切背景、音量存檔。
extends SceneTree

const Sim := preload("res://scripts/sim.gd")
const Arena := preload("res://scripts/arena.gd")
const Sfx := preload("res://scripts/sfx.gd")
const Music := preload("res://scripts/music.gd")
const Audio := preload("res://scripts/audio.gd")
const Main := preload("res://scripts/main.gd")

var bad := 0
var tick := 0
var heard := []  # [tick, 聲音名稱]

func check(ok: bool, text: String) -> void:
	if not ok:
		bad += 1
		printerr("FAIL ", text)

# 原始 wav 的取樣（-1～1）
func _wave(name: String) -> PackedFloat32Array:
	var bytes := FileAccess.get_file_as_bytes("res://assets/audio/sfx/%s.wav" % name)
	var out := PackedFloat32Array()
	for i in range(44, bytes.size() - 1, 2):
		out.append(bytes.decode_s16(i) / 32768.0)
	return out

func _peak(x: PackedFloat32Array) -> float:
	var top := 0.0
	for v in x:
		top = maxf(top, absf(v))
	return top

func _files() -> void:
	for code in Sim.CHARS:
		for kind in Sfx.KINDS:
			var name: String = code + "_" + kind
			var wav: AudioStreamWAV = load(Sfx.PATH % [code, kind])
			check(wav != null and wav.format == AudioStreamWAV.FORMAT_QOA, "%s 沒有匯入成 QOA" % name)
		for kind in ["swing_l", "swing_h", "hit_l", "hit_h"]:  # 一開始就要聽得到，才對得上命中格
			var x := _wave(code + "_" + kind)
			var top := _peak(x)
			var onset := 0
			while onset < x.size() and absf(x[onset]) < top * 0.25:
				onset += 1
			check(onset < 32000 * 0.02, "%s_%s 起音太慢：%d ms" % [code, kind, onset / 32])
		for kind in ["swing", "hit"]:
			var light := _wave(code + "_" + kind + "_l")
			var heavy := _wave(code + "_" + kind + "_h")
			check(_peak(heavy) > _peak(light) * 1.4 and heavy.size() > light.size() * 1.4, "%s %s 輕重分不出來" % [code, kind])

# 網頁觀戰的共通音效要和啟動時合成的一樣；不一樣就重跑 tools/audio/export_common.gd
func _web(sfx: Node) -> void:
	for key in ["block", "jump", "charge", "ko", "go"]:
		var file := FileAccess.get_file_as_bytes("res://web/sfx/common_%s.wav" % key)
		check(file.size() > 44 and file.slice(44, 44 + sfx._sounds[key].data.size()) == sfx._sounds[key].data, "web/sfx/common_%s.wav 和 sfx.gd 合成的不同" % key)

func _step(sim: RefCounted, arena: Node2D, input: int) -> void:
	tick += 1
	arena.sfx._last.clear()  # 測試跑得比實際快，不套用重複播放的間隔
	sim.step([input, 0])
	arena.show_state(sim.snapshot())

# 每個角色的每一招照實際規則打一次
func _timing(arena: Node2D) -> void:
	var casts := 0
	var hits := 0
	for code in Sim.CHARS:
		var foe: String = "dan" if code != "dan" else "wa"
		for id in Sim.character(code).moves:
			var mv: Dictionary = Sim.character(code).moves[id]
			if mv.chain:
				continue
			var sim := Sim.new([code, foe])
			sim.fighters[0].x = 560 * Sim.SUB
			sim.fighters[1].x = 700 * Sim.SUB
			sim.fighters[0].meter = Sim.METER_STOCK
			arena.reset()
			arena.show_state(sim.snapshot())
			if mv.stance == "air":
				_step(sim, arena, Sim.UP)
				for i in 8:
					_step(sim, arena, 0)
			heard.clear()
			var cast_at := -1
			var hurt_at := -1
			var hp: int = sim.fighters[1].hp
			for i in 200:
				_step(sim, arena, mv.button if i == 0 else 0)
				var f: Dictionary = sim.fighters[0]
				if cast_at < 0 and f.act == id and f.t >= mv.startup:
					cast_at = tick
				if hurt_at < 0 and sim.fighters[1].hp < hp:
					hurt_at = tick
			var want: String = code + "_" + ("ult" if id == "ult" else ("cast" if id in ["sk1", "sk2", "shot"] else ("swing_h" if Arena.heavy_hit(mv, mv.startup) else "swing_l")))
			var got := heard.filter(func(e): return e[1] == want)
			check(cast_at >= 0 and got.size() == 1 and got[0][0] == cast_at,
				"%s %s 出招聲沒有落在第一個命中格（應在 %d，實際 %s）" % [code, id, cast_at, got])
			casts += 1
			if hurt_at >= 0:
				var on := heard.filter(func(e): return e[0] == hurt_at).map(func(e): return e[1])
				check(on.has(foe + "_hurt") and (on.has(code + "_hit_l") or on.has(code + "_hit_h")),
					"%s %s 扣血那一格沒有命中／受擊聲：%s" % [code, id, on])
				hits += 1
	print("出招聲 %d 招、命中聲 %d 招對齊" % [casts, hits])
	check(hits > 40, "打中的招式太少，測試沒測到")

# 全部音效和音樂同一刻播出，總輸出不能超過限幅
func _stacking(arena: Node2D, music: Node) -> void:
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 4.0
	AudioServer.add_bus_effect(0, capture)
	Audio.set_volume(Audio.MUSIC, 1.0)
	Audio.set_volume(Audio.SFX, 1.0)
	music.play("hangar")
	await create_timer(0.6).timeout
	capture.clear_buffer()
	arena.sfx._last.clear()
	for code in Sim.CHARS:
		for kind in ["hit_h", "ult"]:
			arena.sfx.voice(code, kind)
	await create_timer(1.0).timeout
	var frames := capture.get_buffer(capture.get_frames_available())
	var top := 0.0
	for v in frames:
		top = maxf(top, maxf(absf(v.x), absf(v.y)))
	print("16 個大音效＋音樂疊播：峰值 %.3f（%d 取樣）" % [top, frames.size()])
	check(frames.size() > 20000 and top > 0.3 and top <= 0.9, "疊播峰值不對：%f" % top)
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)

# 實際播過循環接點，接點附近不能有突跳或空白
func _seam(music: Node) -> void:
	var bus := AudioServer.get_bus_index(Audio.MUSIC)
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 4.0
	AudioServer.add_bus_effect(bus, capture)
	for name in Music.TRACKS:
		music.play("")
		await create_timer(0.6).timeout
		music.play(name)
		await create_timer(0.6).timeout
		var p: AudioStreamPlayer = music._players[music._on]
		var length: float = p.stream.get_length()
		p.seek(length - 0.5)
		await create_timer(0.15).timeout
		capture.clear_buffer()
		await create_timer(0.8).timeout
		var frames := capture.get_buffer(capture.get_frames_available())
		var step := 0.0
		var quiet := 0
		var longest := 0
		for i in range(1, frames.size()):
			step = maxf(step, absf(frames[i].x - frames[i - 1].x))
			quiet = quiet + 1 if absf(frames[i].x) < 0.0005 else 0
			longest = maxi(longest, quiet)
		var wrapped := p.get_playback_position() < length / 2.0
		print("%-8s 跨接點：最大取樣落差 %.3f、最長靜音 %.1f ms" % [name, step, longest * 1000.0 / AudioServer.get_mix_rate()])
		check(p.playing and wrapped and frames.size() > 20000, "%s 沒有循環" % name)
		check(step < 0.25 and longest < AudioServer.get_mix_rate() * 0.005, "%s 接點有斷點" % name)
	AudioServer.remove_bus_effect(bus, AudioServer.get_bus_effect_count(bus) - 1)

func _background(arena: Node2D, music: Node) -> void:
	var p: AudioStreamPlayer = music._players[music._on]
	Audio.set_background(self, true)
	await create_timer(0.1).timeout
	var at := p.get_playback_position()
	await create_timer(0.4).timeout
	check(p.stream_paused and absf(p.get_playback_position() - at) < 0.01, "切到背景音樂沒停")
	heard.clear()
	arena.sfx.play("go")
	check(heard.is_empty(), "背景中不該播音效")
	Audio.set_background(self, false)
	await create_timer(0.4).timeout
	check(not p.stream_paused and p.get_playback_position() > at + 0.2, "回來音樂沒接著播")

# 兩條音量分開存；舊版的單一音量兩邊都沿用
func _settings() -> void:
	var path: String = Main.SETTINGS
	var keep := FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()
	var cfg := ConfigFile.new()
	cfg.set_value("ui", "volume", 0.3)
	cfg.save(path)
	var main := Main.new()
	main._load_settings()
	check(is_equal_approx(main.music_volume, 0.3) and is_equal_approx(main.sfx_volume, 0.3), "舊音量沒沿用")
	main._set_volume(Audio.MUSIC, 0.0)
	main._set_volume(Audio.SFX, 0.55)
	main._store()
	main.free()
	var again := Main.new()
	again._load_settings()
	check(again.music_volume == 0.0 and is_equal_approx(again.sfx_volume, 0.55), "音量沒存起來")
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index(Audio.MUSIC)) and not AudioServer.is_bus_mute(AudioServer.get_bus_index(Audio.SFX)), "靜音音樂時音效要照常")
	again.free()
	if keep.is_empty():
		DirAccess.remove_absolute(path)
	else:
		FileAccess.open(path, FileAccess.WRITE).store_buffer(keep)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var arena := Arena.new()
	root.add_child(arena)
	var music := Music.new()
	root.add_child(music)
	await process_frame
	arena.sfx.played.connect(func(key): heard.append([tick, key]))
	_files()
	_web(arena.sfx)
	_timing(arena)
	await _stacking(arena, music)
	await _seam(music)
	await _background(arena, music)
	_settings()
	arena.queue_free()
	music.queue_free()
	await create_timer(0.2).timeout  # 讓音訊執行緒放掉剛播過的聲音
	print("audio test OK" if bad == 0 else "audio test FAILED: %d" % bad)
	quit(1 if bad > 0 else 0)
