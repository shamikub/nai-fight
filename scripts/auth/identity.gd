# 手機端身分：暱稱 + RSA 金鑰。私鑰只存在 App 私有空間（user://），只送出公鑰和簽章。
extends RefCounted

const Nickname := preload("res://scripts/auth/nickname.gd")
const KEY_BITS := 2048
const DOMAIN := "naijia-auth-v1"

var nickname := ""
var _dir := ""          # 空字串 = 不存檔（自動化測試用）
var _key: CryptoKey

static func open(dir := "user://") -> RefCounted:
	var me = new()
	me._dir = dir
	if not dir.is_empty():
		var cfg := ConfigFile.new()
		if cfg.load(dir.path_join("profile.cfg")) == OK:
			me.nickname = Nickname.clean(str(cfg.get_value("player", "nickname", "")))
	return me

# 暱稱不合格回傳 false
func set_nickname(text: String) -> bool:
	var name := Nickname.clean(text)
	if name.is_empty():
		return false
	nickname = name
	if not _dir.is_empty():
		var cfg := ConfigFile.new()
		cfg.set_value("player", "nickname", name)
		cfg.save(_dir.path_join("profile.cfg"))
	return true

# 第一次呼叫時載入或產生金鑰（產生要花一點時間）
func key() -> CryptoKey:
	if _key:
		return _key
	var path := "" if _dir.is_empty() else _dir.path_join("identity.key")
	if not path.is_empty() and FileAccess.file_exists(path):
		var loaded := CryptoKey.new()
		if loaded.load(path) == OK and not loaded.is_public_only():
			_key = loaded
			return _key
		DirAccess.rename_absolute(path, path + ".bad")  # 壞掉的檔案留著，不直接蓋掉
	_key = Crypto.new().generate_rsa(KEY_BITS)
	if not path.is_empty() and _key.save(path) != OK:
		printerr("identity: 無法保存金鑰，下次開啟會換新身分")
	return _key

# 要簽的內容：固定前綴 + 伺服器這次的挑戰 + 暱稱
static func digest(challenge: PackedByteArray, name: String) -> PackedByteArray:
	var data := DOMAIN.to_utf8_buffer()
	data.append_array(challenge)
	data.append_array(name.to_utf8_buffer())
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish()

func respond(challenge: PackedByteArray) -> PackedByteArray:
	var k := key()
	var signature := Crypto.new().sign(HashingContext.HASH_SHA256, digest(challenge, nickname), k)
	return JSON.stringify({"key": k.save_to_string(true), "name": nickname,
		"sig": Marshalls.raw_to_base64(signature)}).to_utf8_buffer()
