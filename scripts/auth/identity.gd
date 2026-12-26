# 手機端身分：登入的帳號、暱稱、這台裝置的 RSA 金鑰。
# 登入或註冊成功後，伺服器把裝置金鑰綁到帳號，之後連線只用金鑰簽章，密碼不存檔。
# 私鑰只存在 App 私有空間（user://），只送出公鑰和簽章。
extends RefCounted

const Nickname := preload("res://scripts/auth/nickname.gd")
const KEY_BITS := 2048
const DOMAIN := "naijia-auth-v2"
const PASSWORD_DOMAIN := "naijia-password-v1"
const ACCOUNT_DOMAIN := "naijia-account-v1"
const STRETCH := 20000        # PBKDF2 次數；舊手機和瀏覽器也要一秒內算完
const MIN_PASSWORD := 6
const MAX_PASSWORD := 64

var user := ""            # 登入中的帳號；空字串 = 還沒登入
var nickname := ""
var password := ""        # 伺服器的註冊密碼，只留在記憶體
var _op := "key"          # 下次連線做什麼：key 用裝置金鑰、login、register
var _account := ""        # login、register 用的帳號和密碼，成功後清掉
var _secret := ""
var _rename := ""         # 要換的暱稱；空字串 = 沿用伺服器上的
var _dir := ""            # 空字串 = 不存檔（自動化測試用）
var _key: CryptoKey

static func open(dir := "user://") -> RefCounted:
	var me = new()
	me._dir = dir
	if not dir.is_empty():
		var cfg := ConfigFile.new()
		if cfg.load(dir.path_join("profile.cfg")) == OK:
			me.nickname = Nickname.clean(str(cfg.get_value("player", "nickname", "")))
			me.user = Nickname.clean(str(cfg.get_value("player", "user", "")))
	return me

# 測試用：第一次連線時自動註冊一個拋棄式帳號
static func guest(name: String, server_password := "") -> RefCounted:
	var me = open("")
	me.register("t" + Crypto.new().generate_random_bytes(5).hex_encode(), "test-password", server_password)
	me.set_nickname(name)
	return me

func login(account: String, secret: String) -> void:
	_op = "login"
	_account = account
	_secret = secret
	password = ""
	_rename = ""

func register(account: String, secret: String, server_password: String) -> void:
	login(account, secret)
	_op = "register"
	password = server_password

# 還沒成功的登入或註冊不要再送
func forget_attempt() -> void:
	_op = "key"
	_account = ""
	_secret = ""
	password = ""

# 伺服器放行了：記住帳號和它那邊的暱稱
func accepted(account: String, name: String) -> void:
	forget_attempt()
	_rename = ""
	user = account
	nickname = name
	_store()

# 登出：換一把新金鑰，這台裝置就不能再自動登入
func logout() -> void:
	forget_attempt()
	user = ""
	nickname = ""
	_rename = ""
	_key = null
	if not _dir.is_empty():
		DirAccess.remove_absolute(_dir.path_join("identity.key"))
	_store()

# 暱稱不合格回傳 false。下次連線時送給伺服器
func set_nickname(text: String) -> bool:
	var name := Nickname.clean(text)
	if name.is_empty():
		return false
	if name != nickname:
		_rename = name
	nickname = name
	return true

func _store() -> void:
	if _dir.is_empty():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("player", "nickname", nickname)
	cfg.set_value("player", "user", user)
	cfg.save(_dir.path_join("profile.cfg"))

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
		printerr("identity: 無法保存金鑰，下次開啟要重新登入")
	return _key

static func _sha256(data: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish()

# 要簽的內容：固定前綴 + 伺服器這次的挑戰 + 回覆裡的每一欄
static func digest(challenge: PackedByteArray, reply: Dictionary) -> PackedByteArray:
	var data := DOMAIN.to_utf8_buffer()
	data.append_array(challenge)
	data.append_array(JSON.stringify([reply.op, reply.user, reply.name, reply.secret, reply.proof]).to_utf8_buffer())
	return _sha256(data)

# 裝置 ID。用重新輸出的 PEM 算，同一把公鑰換個排版不會變成別人
static func player_id(public: CryptoKey) -> String:
	return public.save_to_string(true).sha256_text()

# 證明知道伺服器密碼，又不把密碼送出去。綁這次的挑戰（錄下來不能重放）和裝置 ID（不能拿去註冊別的金鑰）
static func proof(secret: String, challenge: PackedByteArray, id: String) -> PackedByteArray:
	var data := PASSWORD_DOMAIN.to_utf8_buffer()
	data.append_array(challenge)
	data.append_array(id.to_utf8_buffer())
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, secret.to_utf8_buffer(), data)

# 帳號密碼拉長成 32 bytes（PBKDF2-HMAC-SHA256）。鹽含伺服器的公鑰：
# 冒充的伺服器拿到的結果，不能用在真的伺服器，也猜不出別處的密碼
static func stretch(secret: String, account: String, server_key: CryptoKey) -> PackedByteArray:
	var crypto := Crypto.new()
	var word := secret.to_utf8_buffer()
	var block := (ACCOUNT_DOMAIN + player_id(server_key) + account.to_lower()).to_utf8_buffer()
	block.append_array([0, 0, 0, 1])
	block = crypto.hmac_digest(HashingContext.HASH_SHA256, word, block)
	var a := block.decode_s64(0)
	var b := block.decode_s64(8)
	var c := block.decode_s64(16)
	var d := block.decode_s64(24)
	for i in STRETCH - 1:
		block = crypto.hmac_digest(HashingContext.HASH_SHA256, word, block)
		a ^= block.decode_s64(0)
		b ^= block.decode_s64(8)
		c ^= block.decode_s64(16)
		d ^= block.decode_s64(24)
	block.encode_s64(0, a)
	block.encode_s64(8, b)
	block.encode_s64(16, c)
	block.encode_s64(24, d)
	return block

# 用伺服器公鑰加密：挑戰 + 裝置 ID + 拉長後的密碼。前兩項讓錄下來的密文不能重放、不能換人用
static func seal(challenge: PackedByteArray, id: String, stretched: PackedByteArray, server_key: CryptoKey) -> String:
	var data := challenge.duplicate()
	data.append_array(id.hex_decode())
	data.append_array(stretched)
	return Marshalls.raw_to_base64(Crypto.new().encrypt(server_key, data))

func respond(challenge: PackedByteArray, server_key: CryptoKey) -> PackedByteArray:
	var k := key()
	var id := player_id(k)
	var reply := {"key": k.save_to_string(true), "op": _op, "user": _account, "name": _rename, "secret": "", "proof": ""}
	if _op != "key":
		reply.secret = seal(challenge, id, stretch(_secret, _account, server_key), server_key)
	if _op == "register" and not password.is_empty():
		reply.proof = Marshalls.raw_to_base64(proof(password, challenge, id))
	reply.sig = Marshalls.raw_to_base64(Crypto.new().sign(HashingContext.HASH_SHA256, digest(challenge, reply), k))
	return JSON.stringify(reply).to_utf8_buffer()
