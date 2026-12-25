# 聲音的共用部分：音樂／音效兩條匯流排、總輸出限幅、切到背景時暫停。
extends RefCounted

const MUSIC := "Music"
const SFX := "SFX"
const GROUP := "audio_players"  # 切背景時要暫停的播放器
const CEILING_DB := -1.0        # 很多聲音疊在一起也不超過這個音量

static var background := false

static func setup() -> void:
	if AudioServer.get_bus_index(SFX) >= 0:
		return
	for bus in [MUSIC, SFX]:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
		AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = CEILING_DB
	AudioServer.add_bus_effect(0, limiter)

# value：0～1
static func set_volume(bus: String, value: float) -> void:
	setup()
	var i := AudioServer.get_bus_index(bus)
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(value, 0.0001)))
	AudioServer.set_bus_mute(i, value <= 0.0)

static func set_background(tree: SceneTree, on: bool) -> void:
	background = on
	tree.call_group(GROUP, "set_stream_paused", on)
