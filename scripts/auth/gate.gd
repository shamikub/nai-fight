# 連線時的身分驗證，使用 SceneMultiplayer 內建的 auth 階段：
# 驗證通過前，peer 的 RPC 一律不處理，也不會觸發 peer_connected / connected_to_server。
#
# 伺服器 -> "C" + 32 bytes 隨機挑戰
# 手機   -> {"key": 公鑰 PEM, "name": 暱稱, "sig": 簽章}
# 伺服器 -> 通過就完成 auth；否則 "NO" + 原因
#
# 手機連上的當下，伺服器可能還沒收到手機的「完成」。unreliable 封包走另一個 ENet channel，
# 掉包時會超車，被伺服器丟掉並印錯誤；所以要等伺服器的 admitted 通知才能送。
extends Node

const Identity := preload("res://scripts/auth/identity.gd")
const Nickname := preload("res://scripts/auth/nickname.gd")
const Store := preload("res://scripts/auth/store.gd")
const TIMEOUT := 10.0
const CHALLENGE_BYTES := 32
const MAX_REPLY_BYTES := 4096

signal players_announced(names: Array)

var players := {}            # 伺服器：peer id -> {"id", "name"}（已通過驗證）
var admitted := false        # 手機端：伺服器已放行，可以送 unreliable 封包
var store := Store.new()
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
	players[id] = player
	store.remember(player.id, player.name)
	_mp.complete_auth(id)
	print("identity: peer %d = %s %s" % [id, player.id.left(12), player.name])

# 通過回傳 {"id", "name"}，否則空字典
static func verify(challenge: PackedByteArray, data: PackedByteArray) -> Dictionary:
	if data.size() > MAX_REPLY_BYTES:
		return {}
	var json := JSON.new()
	if json.parse(data.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return {}
	var pem: Variant = json.data.get("key")
	var name: Variant = json.data.get("name")
	var sig: Variant = json.data.get("sig")
	if not (pem is String and name is String and sig is String):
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
	# 用重新輸出的 PEM 算 ID，同一把公鑰換個排版不會變成別人
	return {"id": key.save_to_string(true).sha256_text(), "name": name}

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
