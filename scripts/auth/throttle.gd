# 伺服器：限制猜密碼。同一來源連續輸錯 FREE 次後要等，之後每錯一次等待加倍。
extends RefCounted

const FREE := 5                  # 第幾次輸錯開始要等
const FIRST_WAIT_MS := 30000
const MAX_WAIT_MS := 900000
const FORGET_MS := 3600000       # 等待結束後這麼久沒再輸錯就忘記
const MAX_SOURCES := 4096        # 記憶體上限

var free := FREE
var first_wait_ms := FIRST_WAIT_MS  # 測試時可以縮短
var _wrong := {}                 # 來源 -> {"count", "until"}

func _init(tries := FREE) -> void:
	free = tries

# IPv6 一個用戶通常拿到整個 /64，所以只看前半段
static func source(address: String) -> String:
	if not address.contains(":"):
		return address
	if address.contains("."):  # ::ffff:203.0.113.5
		return address.get_slice(":", address.get_slice_count(":") - 1)
	var halves := address.to_lower().split("::")
	var groups := halves[0].split(":", false)
	if halves.size() == 2:
		var tail := halves[1].split(":", false)
		while groups.size() + tail.size() < 8:
			groups.append("0")
		groups.append_array(tail)
	var out := PackedStringArray()
	for g in groups.slice(0, 4):
		out.append("%x" % g.hex_to_int())
	return ":".join(out) + "::/64"

# 還要等多久；0 = 可以試
func wait_ms(from: String) -> int:
	return maxi(0, _wrong[from].until - Time.get_ticks_msec()) if _wrong.has(from) else 0

# 記一次輸錯，回傳要等多久
func fail(from: String) -> int:
	var now := Time.get_ticks_msec()
	if _wrong.has(from) and now - _wrong[from].until > FORGET_MS:
		_wrong.erase(from)
	if not _wrong.has(from):
		_make_room(now)
		_wrong[from] = {"count": 0, "until": now}
	var entry: Dictionary = _wrong[from]
	entry.count += 1
	var wait := 0
	if entry.count >= free:
		wait = mini(first_wait_ms << mini(entry.count - free, 10), MAX_WAIT_MS)
	entry.until = now + wait
	return wait

func clear(from: String) -> void:
	_wrong.erase(from)

func _make_room(now: int) -> void:
	if _wrong.size() < MAX_SOURCES:
		return
	for key in _wrong.keys():
		if now - _wrong[key].until > FORGET_MS:
			_wrong.erase(key)
	if _wrong.size() >= MAX_SOURCES:  # 還是滿的：丟最早到期的
		var oldest: String = _wrong.keys()[0]
		for key in _wrong:
			if _wrong[key].until < _wrong[oldest].until:
				oldest = key
		_wrong.erase(oldest)
