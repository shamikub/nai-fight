# 伺服器：玩家 ID -> 暱稱，存成 JSON。
extends RefCounted

const MAX_PLAYERS := 10000  # 任何人都能產生新金鑰，避免檔案無限長大

var names := {}
var _path := ""

# 檔案存在但讀不懂時回傳 false，避免把舊資料蓋掉
func open(path: String) -> bool:
	_path = path
	if not FileAccess.file_exists(path):
		return _save()  # 啟動時就確認寫得進去
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return false
	names = json.data
	return true

func path() -> String:
	return _path

func remember(id: String, name: String) -> void:
	if names.get(id) == name or (not names.has(id) and names.size() >= MAX_PLAYERS):
		return
	names[id] = name
	if not _save():
		printerr("identity: 寫入 %s 失敗" % _path)

# 先寫暫存檔再改名，寫到一半停機不會弄壞原檔
func _save() -> bool:
	var file := FileAccess.open(_path + ".tmp", FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(names))
	file.close()
	return DirAccess.rename_absolute(_path + ".tmp", _path) == OK
