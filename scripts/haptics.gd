# 對戰震動。強度 0 關、1 弱、2 強；電腦和沒有震動馬達的裝置沒有作用。
extends RefCounted

const LEVELS := ["關", "弱", "強"]
const POWER := [0.0, 0.45, 1.0]
# 種類: [自己打中對手的毫秒數, 自己被打的毫秒數]
const TIMES := {"hit": [20, 32], "heavy": [32, 60], "block": [20, 24], "broken": [80, 140], "ko": [220, 220]}

# 回傳 [毫秒, 強度]，關閉時是空陣列
static func pulse(level: int, kind: String, mine: bool) -> Array:
	if level <= 0:
		return []
	var ms: int = TIMES[kind][int(mine)]
	# 不支援調強弱的手機會忽略強度，所以「強」同時也震久一點
	return [ms if level == 1 else roundi(ms * 1.4), POWER[level] * (1.0 if mine else 0.7)]

static func play(level: int, kind: String, mine: bool) -> void:
	var p := pulse(level, kind, mine)
	if not p.is_empty():
		Input.vibrate_handheld(p[0], p[1])
