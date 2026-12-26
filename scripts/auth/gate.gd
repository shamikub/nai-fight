# 連線時的身分驗證，使用 SceneMultiplayer 內建的 auth 階段：
# 驗證通過前，peer 的 RPC 一律不處理，也不會觸發 peer_connected / connected_to_server。
#
# 伺服器 -> "K" + 伺服器公鑰 PEM，再來 "C" + 32 bytes 隨機挑戰
# 手機   -> {"key": 裝置公鑰 PEM, "op", "user", "name", "secret", "proof", "sig"}（identity.gd 的 respond）
#           op：key 用登入過的裝置金鑰、login 帳號密碼、register 註冊
# 伺服器 -> 通過就完成 auth；否則 "NO" + 原因，或 "LG" + {"why", "wait"}：要登入，見 login_needed
#
# 手機連上的當下，伺服器可能還沒收到手機的「完成」。unreliable 封包走另一個 ENet channel，
# 掉包時會超車，被伺服器丟掉並印錯誤；所以要等伺服器的 admitted 通知才能送。
extends Node

const Identity := preload("res://scripts/auth/identity.gd")
const Nickname := preload("res://scripts/auth/nickname.gd")
const Accounts := preload("res://scripts/auth/accounts.gd")
const Store := preload("res://scripts/auth/store.gd")
const Throttle := preload("res://scripts/auth/throttle.gd")
const TIMEOUT := 10.0
const CHALLENGE_BYTES := 32
const MAX_REPLY_BYTES := 4096

const OUTDATED := "版本不符，請更新 App；網頁版請重新整理"

signal players_announced(names: Array)
# 手機端：沒有登入成功。wait 是還要等幾秒。why：
#   need 這台裝置沒有登入過、wrong 帳號或密碼不對、wait 輸錯太多次、
#   server 伺服器密碼不對（註冊）、taken 帳號有人用了、full 帳號數已滿
signal login_needed(why: String, wait: int)
signal accepted(user: String, nickname: String)  # 手機端：登入成功

var players := {}            # 伺服器：peer id -> {"id", "name"}（已通過驗證）
var admitted := false        # 手機端：伺服器已放行，可以送 unreliable 封包
var store := Store.new()         # 玩家 ID -> 暱稱
var accounts := Accounts.new()
var password := ""           # 伺服器：註冊密碼；空字串 = 誰都能註冊
var throttle := Throttle.new()  # 伺服器：限制猜伺服器密碼，以來源計
var login_throttle := Throttle.new()  # 猜某個帳號的密碼，以來源 + 帳號計
var spray_throttle := Throttle.new(30)  # 同一來源輪流猜很多帳號；登入成功不歸零
var server_key: CryptoKey    # 伺服器：加密帳號密碼用；手機端：這次連的伺服器的公鑰
var _challenges := {}        # 伺服器：peer id -> 這次發出的挑戰
var _mp: SceneMultiplayer
var _identity: RefCounted    # 手機端
var _on_rejected: Callable   # 手機端

# ---- 伺服器 ----

func attach_server(mp: MultiplayerAPI) -> bool:
	var path := OS.get_environment("NAIJIA_DATA")
	if path.is_empty():
		path = "user://players.json"
	if not store.open(path):
		printerr("identity: 無法讀寫玩家資料 " + path)
		return false
	var folder := path.get_base_dir()
	if not accounts.open(folder.path_join("accounts.json")):
		printerr("identity: 無法讀寫帳號資料 " + folder.path_join("accounts.json"))
		return false
	if not _load_server_key(folder.path_join("server.key")):
		return false
	password = OS.get_environment("NAIJIA_PASSWORD").strip_edges()
	if password.is_empty():
		print("identity: 沒有設定 NAIJIA_PASSWORD，連得到的人都能註冊")
	else:
		print("identity: 新玩家要輸入密碼才能註冊")
	_mp = mp
	_mp.auth_timeout = TIMEOUT
	_mp.auth_callback = _server_receive
	_mp.peer_authenticating.connect(_challenge)
	_mp.peer_authentication_failed.connect(func(id): _challenges.erase(id))
	_mp.peer_disconnected.connect(func(id): players.erase(id))
	_mp.peer_connected.connect(func(id): _admit.rpc_id(id, players[id].user, players[id].name))  # 此時雙方都完成了
	return true

# 帳號密碼的雜湊和這把金鑰綁在一起，換掉它大家的密碼都會失效；壞掉就停下來，不要自動換新的
func _load_server_key(path: String) -> bool:
	server_key = CryptoKey.new()
	if FileAccess.file_exists(path):
		if server_key.load(path) == OK and not server_key.is_public_only():
			return true
		printerr("identity: 伺服器金鑰讀不出來 " + path)
		return false
	if accounts.size() > 0:
		printerr("identity: 有帳號資料，但缺少伺服器金鑰 %s，請從備份還原" % path)
		return false
	server_key = Crypto.new().generate_rsa(Identity.KEY_BITS)
	if server_key.save(path) != OK:
		printerr("identity: 無法保存伺服器金鑰 " + path)
		return false
	return true

func _challenge(id: int) -> void:
	_mp.send_auth(id, ("K" + server_key.save_to_string(true)).to_utf8_buffer())
	_challenges[id] = Crypto.new().generate_random_bytes(CHALLENGE_BYTES)
	var packet := "C".to_ascii_buffer()
	packet.append_array(_challenges[id])
	_mp.send_auth(id, packet)

func _server_receive(id: int, data: PackedByteArray) -> void:
	if not _challenges.has(id):
		return  # 每個挑戰只能回答一次
	var challenge: PackedByteArray = _challenges[id]
	_challenges.erase(id)
	var asked := verify(challenge, data)
	if asked.has("outdated"):
		_mp.send_auth(id, ("NO" + OUTDATED).to_utf8_buffer())
		return
	if asked.is_empty():
		# 由手機端收到後自行斷線；不走的話 auth_timeout 會踢掉
		_mp.send_auth(id, "NO身分驗證失敗".to_utf8_buffer())
		print("identity: peer %d rejected" % id)
		return
	var from := _address_of(id)
	var account: Dictionary = accounts.of_device(asked.device)
	var no := {}
	if asked.op == "key":
		no = {"why": "need"} if account.is_empty() else {}
	else:
		var secret := _unseal(challenge, asked)
		if asked.op == "register":
			no = _register_block(from, challenge, asked)
			if no.is_empty() and secret.is_empty():
				no = {"why": "wrong"}
			if no.is_empty() and accounts.size() >= Store.MAX_PLAYERS and not accounts.has(asked.user):
				no = {"why": "full"}
			if no.is_empty():
				account = _register(asked, secret)
				no = {"why": "taken"} if account.is_empty() else {}
		else:
			account = {}
			no = _login_block(from, asked.user)
			if no.is_empty():
				account = accounts.check(asked.user, secret)
				if account.is_empty():
					no = _failed([[login_throttle, _login_key(from, asked.user)], [spray_throttle, from]], "wrong")
					print("identity: wrong login from %s" % from)
				else:
					login_throttle.clear(_login_key(from, asked.user))
					accounts.bind(account.user, asked.device)
	if not no.is_empty():
		_mp.send_auth(id, ("LG" + JSON.stringify({"why": no.why, "wait": ceili(no.get("wait", 0) / 1000.0)})).to_utf8_buffer())
		return
	var nickname: String = asked.name if asked.name != "" else store.names.get(account.id, account.user)
	players[id] = {"id": account.id, "name": nickname, "user": account.user}
	store.remember(account.id, nickname)
	_mp.complete_auth(id)
	print("identity: peer %d = %s %s" % [id, account.id.left(12), nickname])

static func _login_key(from: String, user: String) -> String:
	return from + "|" + user.to_lower()

# 等待中連對的密碼也不看，不然可以繼續猜
func _login_block(from: String, user: String) -> Dictionary:
	var wait := maxi(login_throttle.wait_ms(_login_key(from, user)), spray_throttle.wait_ms(from))
	return {"why": "wait", "wait": wait} if wait > 0 else {}

func _failed(books: Array, why: String) -> Dictionary:
	var wait := 0
	for book in books:
		wait = maxi(wait, book[0].fail(book[1]))
	return {"why": "wait" if wait > 0 else why, "wait": wait}

# 註冊要先證明知道伺服器密碼，之後才說帳號有沒有人用
func _register_block(from: String, challenge: PackedByteArray, asked: Dictionary) -> Dictionary:
	if password.is_empty():
		return {}
	var wait := throttle.wait_ms(from)
	if wait > 0:
		return {"why": "wait", "wait": wait}
	if asked.proof.is_empty() or not Crypto.new().constant_time_compare(Identity.proof(password, challenge, asked.device), asked.proof):
		print("identity: wrong server password from %s" % from)
		return _failed([[throttle, from]], "server")
	throttle.clear(from)
	return {}

# 帳號有人用了回傳空的
func _register(asked: Dictionary, secret: PackedByteArray) -> Dictionary:
	if accounts.has(asked.user):
		# 上次其實註冊成功、只是手機沒收到回覆：同一台裝置、同一個密碼就當作登入
		var mine: Dictionary = accounts.of_device(asked.device)
		return mine if not mine.is_empty() and mine == accounts.check(asked.user, secret) else {}
	# 有帳號以前就在玩的人，玩家 ID 就是裝置 ID：接著用，暱稱和戰績都在
	var id: String = asked.device
	if accounts.owns(id):
		id = Crypto.new().generate_random_bytes(32).hex_encode()
	return accounts.create(asked.user, id, secret, asked.device)

# 解開帳號密碼；不是這次挑戰、這台裝置的就回傳空的（之後一律當作密碼不對）
func _unseal(challenge: PackedByteArray, asked: Dictionary) -> PackedByteArray:
	if asked.secret.size() * 8 != Identity.KEY_BITS:
		return PackedByteArray()
	var data := Crypto.new().decrypt(server_key, asked.secret)
	if data.size() != 96 or data.slice(0, 32) != challenge or data.slice(32, 64).hex_encode() != asked.device:
		return PackedByteArray()
	return data.slice(64)

func _address_of(id: int) -> String:
	var peer := _mp.multiplayer_peer
	if peer is ENetMultiplayerPeer:
		return Throttle.source(peer.get_peer(id).get_remote_address())
	return Throttle.source(peer.address_of(id))  # server_peer.gd

# 通過回傳 {"device", "op", "user", "name", "secret", "proof"}；舊版 App 回傳 {"outdated"}；否則空字典
static func verify(challenge: PackedByteArray, data: PackedByteArray) -> Dictionary:
	if data.size() > MAX_REPLY_BYTES:
		return {}
	var json := JSON.new()
	if json.parse(data.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return {}
	var reply: Dictionary = json.data
	if reply.has("sig") and not reply.has("op"):
		return {"outdated": true}
	for field in ["key", "op", "user", "name", "secret", "proof", "sig"]:
		if not reply.get(field) is String:
			return {}
	if not reply.op in ["key", "login", "register"] or not reply.key.begins_with("-----BEGIN PUBLIC KEY-----"):
		return {}
	if reply.name != "" and Nickname.clean(reply.name) != reply.name:
		return {}
	if reply.op != "key" and (reply.user == "" or Nickname.clean(reply.user) != reply.user):
		return {}
	var signature := Marshalls.base64_to_raw(reply.sig)
	if signature.size() * 8 != Identity.KEY_BITS:
		return {}
	var key := CryptoKey.new()
	if key.load_from_string(reply.key, true) != OK:
		return {}
	if not Crypto.new().verify(HashingContext.HASH_SHA256, Identity.digest(challenge, reply), signature, key):
		return {}
	return {"device": Identity.player_id(key), "op": reply.op, "user": reply.user, "name": reply.name,
		"secret": Marshalls.base64_to_raw(reply.secret), "proof": Marshalls.base64_to_raw(reply.proof)}

# 開打時把大家的名字告訴每支手機（依座位順序）；peer 是 0 的座位是電腦，不用送
func announce(peers: Array, names: Array) -> void:
	for id in peers:
		if id != 0:
			_receive_names.rpc_id(id, names)

@rpc("authority", "call_remote", "reliable")
func _receive_names(names: Array) -> void:
	players_announced.emit(names)

# ---- 手機端 ----

@rpc("authority", "call_remote", "reliable")
func _admit(user: String, nickname: String) -> void:
	admitted = true
	_identity.accepted(user, nickname)
	accepted.emit(user, nickname)

func attach_client(mp: MultiplayerAPI, identity: RefCounted, on_rejected: Callable) -> void:
	_mp = mp
	admitted = false
	server_key = null
	_identity = identity
	_on_rejected = on_rejected
	_mp.auth_timeout = TIMEOUT
	_mp.auth_callback = _client_receive

func _client_receive(id: int, data: PackedByteArray) -> void:
	if data.size() > 1 and data[0] == "K".unicode_at(0):
		server_key = CryptoKey.new()
		if server_key.load_from_string(data.slice(1).get_string_from_utf8(), true) != OK:
			server_key = null
	elif data.size() == CHALLENGE_BYTES + 1 and data[0] == "C".unicode_at(0):
		if server_key == null:  # 還沒更新的伺服器不會送公鑰
			_on_rejected.call_deferred("伺服器版本不符，請等伺服器更新")
			return
		_mp.send_auth(id, _identity.respond(data.slice(1), server_key))
		_mp.complete_auth(id)  # 連上與否仍由伺服器決定
	elif data.slice(0, 2).get_string_from_ascii() == "NO":
		# 不能在 multiplayer poll 途中關閉連線
		_on_rejected.call_deferred(data.slice(2).get_string_from_utf8())
	elif data.slice(0, 2).get_string_from_ascii() == "LG":
		var info: Variant = JSON.parse_string(data.slice(2).get_string_from_utf8())
		if info is Dictionary:
			_ask_login.call_deferred(str(info.get("why")), int(info.get("wait", 0)))

func _ask_login(why: String, wait: int) -> void:
	login_needed.emit(why, wait)
