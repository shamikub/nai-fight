# 伺服器：帳號 -> {"user", "id", "salt", "hash", "devices"}，存成 accounts.json。
# id 是玩家 ID（暱稱和戰績都認它），devices 是登入過的裝置金鑰，之後連線不用再送密碼。
extends RefCounted

const MAX_DEVICES := 10  # 超過就忘記最久沒登入的那一台

var _table := {}
var _by_device := {}     # 裝置金鑰 -> 帳號（小寫）
var _owners := {}        # 玩家 ID -> 帳號
var _path := ""

# 檔案存在但讀不懂時回傳 false，避免把舊資料蓋掉
func open(path: String) -> bool:
	_path = path
	if not FileAccess.file_exists(path):
		return _save()
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return false
	_table = json.data
	for name in _table:
		var row: Variant = _table[name]
		if not row is Dictionary or not row.has_all(["user", "id", "salt", "hash", "devices"]):
			return false
		_owners[row.id] = name
		for device in row.devices:
			_by_device[device] = name
	return true

func size() -> int:
	return _table.size()

func has(user: String) -> bool:
	return _table.has(user.to_lower())

func owns(id: String) -> bool:
	return _owners.has(id)

# 這台裝置登入的帳號，沒有就是空字典
func of_device(device: String) -> Dictionary:
	return _table[_by_device[device]] if _by_device.has(device) else {}

# 帳號和密碼都對才回傳帳號資料
func check(user: String, secret: PackedByteArray) -> Dictionary:
	var row: Dictionary = _table.get(user.to_lower(), {})
	if row.is_empty() or not Crypto.new().constant_time_compare(_hash(row.salt, secret).to_ascii_buffer(), str(row.hash).to_ascii_buffer()):
		return {}
	return row

func create(user: String, id: String, secret: PackedByteArray, device: String) -> Dictionary:
	var salt := Crypto.new().generate_random_bytes(16).hex_encode()
	var row := {"user": user, "id": id, "salt": salt, "hash": _hash(salt, secret), "devices": []}
	_table[user.to_lower()] = row
	_owners[id] = user.to_lower()
	bind(user, device)
	return row

# 記住這台裝置；它原本登入別的帳號就換過來
func bind(user: String, device: String) -> void:
	var before := of_device(device)
	if not before.is_empty():
		before.devices.erase(device)
	var devices: Array = _table[user.to_lower()].devices
	devices.append(device)
	_by_device[device] = user.to_lower()
	while devices.size() > MAX_DEVICES:
		_by_device.erase(devices.pop_front())
	if not _save():
		printerr("accounts: 寫入 %s 失敗" % _path)

# 收到的 secret 已經在手機端用 PBKDF2 拉長過（identity.gd），這裡加鹽雜湊一次就好
static func _hash(salt: String, secret: PackedByteArray) -> String:
	var data := salt.hex_decode()
	data.append_array(secret)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish().hex_encode()

# 先寫暫存檔再改名，寫到一半停機不會弄壞原檔
func _save() -> bool:
	var file := FileAccess.open(_path + ".tmp", FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(_table))
	file.close()
	return DirAccess.rename_absolute(_path + ".tmp", _path) == OK
