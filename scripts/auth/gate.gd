# 連線時的身分驗證，使用 SceneMultiplayer 內建的 auth 階段：
# 驗證通過前，peer 的 RPC 一律不處理，也不會觸發 peer_connected / connected_to_server。
#
# 伺服器 -> "C" + 32 bytes 隨機挑戰
# 手機   -> {"key": 公鑰 PEM, "name": 暱稱, "sig": 簽章, "proof": 密碼證明，沒有密碼是空字串}
# 伺服器 -> 通過就完成 auth；否則 "NO" + 原因，或 "PW" + {"why", "wait"}：要輸入註冊密碼
#
# 註冊密碼（NAIJIA_PASSWORD）只管新玩家：玩家資料裡已經有這把金鑰就不看密碼。
#
# 手機連上的當下，伺服器可能還沒收到手機的「完成」。unreliable 封包走另一個 ENet channel，
# 掉包時會超車，被伺服器丟掉並印錯誤；所以要等伺服器的 admitted 通知才能送。
extends Node

const Identity := preload("res://scripts/auth/identity.gd")
const Nickname := preload("res://scripts/auth/nickname.gd")
const Store := preload("res://scripts/auth/store.gd")
const Throttle := preload("res://scripts/auth/throttle.gd")
const TIMEOUT := 10.0
const CHALLENGE_BYTES := 32
const MAX_REPLY_BYTES := 4096

const OUTDATED := "版本不符，請更新 App；網頁版請重新整理"

signal players_announced(names: Array)
# 手機端：伺服器要密碼。why：need 還沒輸入、wrong 輸錯、wait 輸錯太多次；wait 是還要等幾秒
signal password_needed(why: String, wait: int)

var players := {}            # 伺服器：peer id -> {"id", "name"}（已通過驗證）
var admitted := false        # 手機端：伺服器已放行，可以送 unreliable 封包
var store := Store.new()
var password := ""           # 伺服器：註冊密碼；空字串 = 誰都能註冊
var throttle := Throttle.new()  # 伺服器：限制猜密碼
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
	_mp.peer_connected.connect(func(id): _admit.rpc_id(id))  # 此時雙方都完成了
	return true

func _challenge(id: int) -> void:
	_challenges[id] = Crypto.new().generate_random_bytes(CHALLENGE_BYTES)
	var packet := "C".to_ascii_buffer()
	packet.append_array(_challenges[id])
	_mp.send_auth(id, packet)

func _server_receive(id: int, data: PackedByteArray) -> void:
	if not _challenges.has(id):
		return  # 每個挑戰只能回答一次
	var challenge: PackedByteArray = _challenges[id]
	_challenges.erase(id)
	var player := verify(challenge, data)
	if player.is_empty():
		# 由手機端收到後自行斷線；不走的話 auth_timeout 會踢掉
		_mp.send_auth(id, "NO身分驗證失敗".to_utf8_buffer())
		print("identity: peer %d rejected" % id)
		return
	var block := _password_block(id, challenge, player)
	if not block.is_empty():
		_mp.send_auth(id, block)
		return
	players[id] = player
	store.remember(player.id, player.name)
	_mp.complete_auth(id)
	print("identity: peer %d = %s %s" % [id, player.id.left(12), player.name])

# 這個人能不能不經密碼（或密碼正確）進來：可以就回傳空的，否則是要回給他的訊息
func _password_block(id: int, challenge: PackedByteArray, player: Dictionary) -> PackedByteArray:
	# 只認存檔裡有的金鑰。資料滿了存不進去的人不在裡面，每次連線都要證明密碼
	if password.is_empty() or store.names.has(player.id):
		return PackedByteArray()
	if player.proof == null:  # 舊版 App 不會問密碼，直接請他更新
		return ("NO" + OUTDATED).to_utf8_buffer()
	var from := _address_of(id)
	var why := "need"
	var wait := throttle.wait_ms(from)
	if wait > 0:  # 等待中連對的密碼也不看，不然可以繼續猜
		why = "wait"
	elif not player.proof.is_empty():
		if Crypto.new().constant_time_compare(Identity.proof(password, challenge, player.id), player.proof):
			throttle.clear(from)
			return PackedByteArray()
		wait = throttle.fail(from)
		why = "wait" if wait > 0 else "wrong"
		print("identity: wrong password from %s" % from)
	return ("PW" + JSON.stringify({"why": why, "wait": ceili(wait / 1000.0)})).to_utf8_buffer()

func _address_of(id: int) -> String:
	var peer := _mp.multiplayer_peer
	if peer is ENetMultiplayerPeer:
		return Throttle.source(peer.get_peer(id).get_remote_address())
	return Throttle.source(peer.address_of(id))  # server_peer.gd

# 通過回傳 {"id", "name", "proof"（舊版沒有這一欄，是 null）}，否則空字典
static func verify(challenge: PackedByteArray, data: PackedByteArray) -> Dictionary:
	if data.size() > MAX_REPLY_BYTES:
		return {}
	var json := JSON.new()
	if json.parse(data.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return {}
	var pem: Variant = json.data.get("key")
	var name: Variant = json.data.get("name")
	var sig: Variant = json.data.get("sig")
	var proof: Variant = json.data.get("proof")
	if not (pem is String and name is String and sig is String and (proof == null or proof is String)):
		return {}
	if not pem.begins_with("-----BEGIN PUBLIC KEY-----") or Nickname.clean(name) != name or name.is_empty():
		return {}
	var signature := Marshalls.base64_to_raw(sig)
	if signature.size() * 8 != Identity.KEY_BITS:
		return {}
	var key := CryptoKey.new()
	if key.load_from_string(pem, true) != OK:
		return {}
	if not Crypto.new().verify(HashingContext.HASH_SHA256, Identity.digest(challenge, name), signature, key):
		return {}
	return {"id": Identity.player_id(key), "name": name,
		"proof": null if proof == null else Marshalls.base64_to_raw(proof)}

# 配對成功時把雙方暱稱告訴兩支手機（依 side 順序）
func announce(peers: Array) -> void:
	var names := []
	for id in peers:
		names.append(players[id].name if players.has(id) else "")
	for id in peers:
		_receive_names.rpc_id(id, names)

@rpc("authority", "call_remote", "reliable")
func _receive_names(names: Array) -> void:
	players_announced.emit(names)

# ---- 手機端 ----

@rpc("authority", "call_remote", "reliable")
func _admit() -> void:
	admitted = true

func attach_client(mp: MultiplayerAPI, identity: RefCounted, on_rejected: Callable) -> void:
	_mp = mp
	admitted = false
	_identity = identity
	_on_rejected = on_rejected
	_mp.auth_timeout = TIMEOUT
	_mp.auth_callback = _client_receive

func _client_receive(id: int, data: PackedByteArray) -> void:
	if data.size() == CHALLENGE_BYTES + 1 and data[0] == "C".unicode_at(0):
		_mp.send_auth(id, _identity.respond(data.slice(1)))
		_mp.complete_auth(id)  # 連上與否仍由伺服器決定
	elif data.slice(0, 2).get_string_from_ascii() == "NO":
		# 不能在 multiplayer poll 途中關閉連線
		_on_rejected.call_deferred(data.slice(2).get_string_from_utf8())
	elif data.slice(0, 2).get_string_from_ascii() == "PW":
		var info: Variant = JSON.parse_string(data.slice(2).get_string_from_utf8())
		if info is Dictionary:
			_ask_password.call_deferred(str(info.get("why")), int(info.get("wait", 0)))

func _ask_password(why: String, wait: int) -> void:
	password_needed.emit(why, wait)
