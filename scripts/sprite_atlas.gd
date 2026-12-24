# 逐動作圖：一隻角色一張圖集。圖集由 tools/sprites 產生，格名是「動作_編號」。
# 只載入場上用得到的角色。匯入設定是高品質貼圖壓縮（手機為 ASTC），佔用記憶體是未壓縮的 1/4。
extends RefCounted

const DIR := "res://assets/chars/"
const SCALE := 2.0 / 3.0  # 素材是遊戲內的 1.5 倍

static var _cache := {}

var texture: Texture2D
var frames := {}  # 格名 -> [圖集範圍, 相對腳底的範圍, 嘴巴相對腳底的位置]
var counts := {}  # 動作 -> 格數

static func of(code: String) -> RefCounted:
	if not _cache.has(code):
		_cache[code] = new(code)
	return _cache[code]

# 只留這些角色，其他的釋放
static func keep(codes: Array) -> void:
	for code in _cache.keys():
		if not code in codes:
			_cache.erase(code)

func _init(code: String) -> void:
	texture = load(DIR + code + ".webp")
	var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + code + ".json"))
	for name in table:
		var v: Array = table[name]
		frames[name] = [Rect2(v[0], v[1], v[2], v[3]), Rect2(Vector2(v[4], v[5]) * SCALE, Vector2(v[2], v[3]) * SCALE), Vector2(v[6], v[7]) * SCALE]
		var act: String = name.substr(0, name.rfind("_"))
		counts[act] = counts.get(act, 0) + 1

func has(act: String) -> bool:
	return counts.has(act)

# 依進度 0～1 取格名
func at(act: String, u: float) -> String:
	return "%s_%d" % [act, clampi(int(u * counts[act]), 0, counts[act] - 1)]

# 循環播放：t 是已經播了幾格
func loop(act: String, t: float) -> String:
	return "%s_%d" % [act, posmod(int(floor(t)), counts[act])]
