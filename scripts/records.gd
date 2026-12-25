# 伺服器：玩家 ID -> [勝, 敗, 平]，存成 JSON。
extends RefCounted

const MAX_PLAYERS := 10000  # 任何人都能產生新金鑰，避免檔案無限長大

var _table := {}
var _path := ""

# 檔案存在但讀不懂時回傳 false，避免把舊戰績蓋掉
func open(path: String) -> bool:
	_path = path
	if not FileAccess.file_exists(path):
		return _save()  # 啟動時就確認寫得進去
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return false
	for id in json.data:
		var row: Variant = json.data[id]
		if not row is Array or row.size() != 3:
			return false
		_table[id] = [int(row[0]), int(row[1]), int(row[2])]
	return true

func of(id: String) -> Array:
	return _table.get(id, [0, 0, 0]).duplicate()

# 一場比賽的結果。ids 依 side 順序；winner 是贏的座位或 -1（平手）；大亂鬥沒贏的都算敗
func add(ids: Array, winner: int) -> void:
	for side in ids.size():
		if not _table.has(ids[side]) and _table.size() >= MAX_PLAYERS:
			continue
		var row := of(ids[side])
		row[2 if winner < 0 else (0 if winner == side else 1)] += 1
		_table[ids[side]] = row
	if not _save():
		printerr("records: 寫入 %s 失敗" % _path)

# 先寫暫存檔再改名，寫到一半停機不會弄壞原檔
func _save() -> bool:
	var file := FileAccess.open(_path + ".tmp", FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(_table))
	file.close()
	return DirAccess.rename_absolute(_path + ".tmp", _path) == OK
