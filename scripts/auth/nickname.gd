# 暱稱規則，手機和伺服器共用。
extends RefCounted

const MAX_LENGTH := 12
# 各國文字、數字、半形空格和 _ - . ；控制字元、零寬字元、方向控制符、表情符號都不收
const ALLOWED := "^[\\p{L}\\p{N} _.\\-]+$"
const BLANK_LETTERS := [0x115F, 0x1160, 0x3164, 0xFFA0]  # 分類是字母但顯示成空白

# 合格回傳去掉頭尾空白的暱稱，否則回傳空字串
static func clean(text: String) -> String:
	var name := text.strip_edges()
	if name.is_empty() or name.length() > MAX_LENGTH:
		return ""
	for i in name.length():
		if name.unicode_at(i) in BLANK_LETTERS:
			return ""
	if RegEx.create_from_string(ALLOWED).search(name) == null:
		return ""
	if RegEx.create_from_string("[\\p{L}\\p{N}]").search(name) == null:
		return ""
	return name
