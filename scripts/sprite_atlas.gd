# 逐動作圖：一隻角色一張圖集。圖集由 tools/sprites 產生，格名是「動作_編號」。
# 只載入場上用得到的角色，貼圖在背景讀，離開對戰就釋放。匯入設定是高品質貼圖壓縮（手機為 ASTC），佔用記憶體是未壓縮的 1/4。
extends RefCounted

const DIR := "res://assets/chars/"
const SCALE := 2.0 / 3.0  # 素材是遊戲內的 1.5 倍

# 還沒有圖集時，單張圖要當成哪些動作（招式沒有自己的圖，畫面會改用傾斜代替）
const STILL := {"idle": 4, "walk": 8, "jump": 3, "fall": 1, "flip": 4, "crouch": 1, "turn": 2, "guard": 1, "block": 1,
	"broken": 4, "hurt": 2, "knockdown": 2, "lie": 1, "rise": 1, "win": 3}

static var _cache := {}

var texture: Texture2D:
	get:  # 還沒讀完就要用的話，在這裡等它
		if texture == null:
			texture = ResourceLoader.load_threaded_get(_path)
		return texture
var _path: String
var frames := {}  # 格名 -> [圖集範圍, 相對腳底的範圍, 嘴巴相對腳底的位置]
var counts := {}  # 動作 -> 格數
var still := false  # 只有單張圖

static func of(code: String) -> RefCounted:
	if not _cache.has(code):
		_cache[code] = new(code)
	return _cache[code]

# 只留這些角色，其他的釋放
static func keep(codes: Array) -> void:
	for code in _cache.keys():
		if not code in codes and _cache[code].loaded():  # 還在讀的留到下次，不在這裡卡住等
			_cache[code].texture  # 背景讀圖一定要取回，否則會一直留在記憶體
			_cache.erase(code)

func _init(code: String) -> void:
	if not FileAccess.file_exists(DIR + code + ".json"):
		still = true
		_path = DIR + code + "_side.png"
		ResourceLoader.load_threaded_request(_path)
		var part := [Rect2(0, 0, 768, 768), Rect2(Vector2(-384, -720) * SCALE, Vector2(768, 768) * SCALE), Vector2(0, -100)]
		for act in STILL:
			counts[act] = STILL[act]
			for k in STILL[act]:
				frames["%s_%d" % [act, k]] = part
		return
	_path = DIR + code + ".webp"
	ResourceLoader.load_threaded_request(_path)
	var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + code + ".json"))
	for name in table:
		var v: Array = table[name]
		frames[name] = [Rect2(v[0], v[1], v[2], v[3]), Rect2(Vector2(v[4], v[5]) * SCALE, Vector2(v[2], v[3]) * SCALE), Vector2(v[6], v[7]) * SCALE]
		var act: String = name.substr(0, name.rfind("_"))
		counts[act] = counts.get(act, 0) + 1

# 貼圖讀好了沒（不會等）
func loaded() -> bool:
	return ResourceLoader.load_threaded_get_status(_path) != ResourceLoader.THREAD_LOAD_IN_PROGRESS

func has(act: String) -> bool:
	return counts.has(act)

# 依進度 0～1 取格名
func at(act: String, u: float) -> String:
	return "%s_%d" % [act, clampi(int(u * counts[act]), 0, counts[act] - 1)]

# 循環播放：t 是已經播了幾格
func loop(act: String, t: float) -> String:
	return "%s_%d" % [act, posmod(int(floor(t)), counts[act])]
