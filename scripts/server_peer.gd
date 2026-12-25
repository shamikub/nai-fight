# 伺服器端的多工連線：手機走 ENet（UDP）、瀏覽器走 WebSocket（TCP），對上層是同一個 MultiplayerPeer，
# 所以大廳、驗證、對戰完全共用同一套程式。
#
# 兩邊的 peer id 由不同來源產生（ENet 由客戶端自選，WebSocket 由伺服器給），而且大廳名單看得到 id，
# 所以撞號時一律拒絕後來的那個，它送來的封包也丟掉，不能冒用已在線上的人。
extends MultiplayerPeerExtension

const HEARTBEAT := 3.0         # 秒。瀏覽器會自動回 pong；下一次還沒回就斷線，和 ENet 一樣幾秒內發現
const MAX_BACKLOG := 4096      # bytes。瀏覽器收得太慢時，unreliable 封包直接丟掉，不要越積越多

var enet := ENetMultiplayerPeer.new()
var ws := WebSocketMultiplayerPeer.new()
const WS_POLL_USEC := 2000     # 多久收一次 WebSocket
var max_peers := 256           # 每種傳輸的連線上限（防灌爆）；玩家人數上限在 net.gd

# 統計（server_stats.gd）：WebSocket 收送的訊息數與位元組
var ws_rx := 0
var ws_tx := 0
var ws_rx_bytes := 0
var ws_tx_bytes := 0

var _enet_ids := {}
var _ws_ids := {}
var _enet_refused := {}        # 被拒絕、還沒斷乾淨的 id
var _ws_refused := {}
var _open := false
var _next_ws := 0
var _target := 0
var _mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _channel := 0

func listen(udp_port: int, ws_port: int, ws_bind: String) -> Error:
	var err := enet.create_server(udp_port, max_peers)
	if err != OK:
		return err
	err = ws.create_server(ws_port, ws_bind)
	if err != OK:
		enet.close()
		return err
	enet.peer_connected.connect(_on_enet_connected)
	enet.peer_disconnected.connect(_on_gone.bind(_enet_ids, _enet_refused))
	ws.peer_connected.connect(_on_ws_connected)
	ws.peer_disconnected.connect(_on_gone.bind(_ws_ids, _ws_refused))
	_open = true
	return OK

func _on_enet_connected(id: int) -> void:
	if _ws_ids.has(id):
		_enet_refused[id] = true
		enet.disconnect_peer(id)
		return
	_enet_ids[id] = true
	peer_connected.emit(id)

func _on_ws_connected(id: int) -> void:
	if _enet_ids.has(id) or _ws_ids.size() >= max_peers:
		_ws_refused[id] = true
		ws.disconnect_peer(id)
		return
	var link := ws.get_peer(id)
	link.set_no_delay(true)
	link.heartbeat_interval = HEARTBEAT
	_ws_ids[id] = true
	peer_connected.emit(id)

func _on_gone(id: int, ids: Dictionary, refused: Dictionary) -> void:
	refused.erase(id)
	if ids.erase(id):
		peer_disconnected.emit(id)

func is_enet(id: int) -> bool:
	return _enet_ids.has(id)

# 連線的來源 IP。瀏覽器都經過 play/ 的代理，真正的來源由代理寫在網址的 ip 參數；
# 沒有就用連線本身的位址（7780 不對外開，參數只會來自代理）
func address_of(id: int) -> String:
	if _enet_ids.has(id):
		return enet.get_peer(id).get_remote_address()
	if not _ws_ids.has(id):
		return ""
	for pair in ws.get_peer(id).get_requested_url().get_slice("?", 1).split("&"):
		if pair.begins_with("ip=") and pair.trim_prefix("ip=").uri_decode().is_valid_ip_address():
			return pair.trim_prefix("ip=").uri_decode()
	return ws.get_peer_address(id)

func reachable(id: int) -> bool:
	if _enet_ids.has(id):
		return enet.get_peer(id).get_state() == ENetPacketPeer.STATE_CONNECTED
	return _ws_ids.has(id) and ws.get_peer(id).get_ready_state() == WebSocketPeer.STATE_OPEN

# 立刻送出 ENet 排隊中的封包；WebSocket 在 put_packet 當下就寫進 socket 了
func flush() -> void:
	if enet.host != null:
		enet.host.flush()

# ---- MultiplayerPeerExtension ----

func _poll() -> void:
	enet.poll()
	# 每條 WebSocket 都要一次系統呼叫才知道有沒有資料，人多時很花 CPU，所以不跟著主迴圈每圈都問
	var now := Time.get_ticks_usec()
	if now >= _next_ws:
		_next_ws = now + WS_POLL_USEC
		ws.poll()
	_skip_refused()

func _skip_refused() -> void:
	while not _enet_refused.is_empty() and enet.get_available_packet_count() > 0 and _enet_refused.has(enet.get_packet_peer()):
		enet.get_packet()
	while not _ws_refused.is_empty() and ws.get_available_packet_count() > 0 and _ws_refused.has(ws.get_packet_peer()):
		ws.get_packet()

func _source() -> MultiplayerPeer:
	return enet if enet.get_available_packet_count() > 0 else ws

func _get_available_packet_count() -> int:
	return enet.get_available_packet_count() + ws.get_available_packet_count()

func _get_packet_script() -> PackedByteArray:
	var from := _source()
	var packet := from.get_packet()
	if from == ws:
		ws_rx += 1
		ws_rx_bytes += packet.size()
	_skip_refused()
	return packet

func _get_packet_peer() -> int:
	return _source().get_packet_peer()

func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return _source().get_packet_mode()

func _get_packet_channel() -> int:
	return _source().get_packet_channel()

func _put_packet_script(packet: PackedByteArray) -> Error:
	if _target > 0:
		if _ws_ids.has(_target):
			return _put_ws(_target, packet)
		return _put_enet(_target, packet)
	for id in _enet_ids:
		if id != -_target:
			_put_enet(id, packet)
	for id in _ws_ids:
		if id != -_target:
			_put_ws(id, packet)
	return OK

func _put_enet(id: int, packet: PackedByteArray) -> Error:
	enet.set_target_peer(id)
	enet.transfer_mode = _mode
	enet.transfer_channel = _channel
	return enet.put_packet(packet)

func _put_ws(id: int, packet: PackedByteArray) -> Error:
	var link := ws.get_peer(id)
	if link.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return OK  # 正在斷線，peer_disconnected 還沒輪到
	if _mode != MultiplayerPeer.TRANSFER_MODE_RELIABLE and link.get_current_outbound_buffered_amount() > MAX_BACKLOG:
		return OK
	ws.set_target_peer(id)
	ws_tx += 1
	ws_tx_bytes += packet.size()
	return ws.put_packet(packet)

func _disconnect_peer(id: int, force: bool) -> void:
	if _ws_ids.has(id):
		ws.disconnect_peer(id, force)
		if force:
			_ws_ids.erase(id)
	elif _enet_ids.has(id):
		enet.disconnect_peer(id, force)
		if force:
			_enet_ids.erase(id)

func _close() -> void:
	_open = false
	enet.close()
	ws.close()
	_enet_ids.clear()
	_ws_ids.clear()

func _set_target_peer(id: int) -> void:
	_target = id

func _set_transfer_mode(mode: MultiplayerPeer.TransferMode) -> void:
	_mode = mode

func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode

func _set_transfer_channel(channel: int) -> void:
	_channel = channel

func _get_transfer_channel() -> int:
	return _channel

func _set_refuse_new_connections(on: bool) -> void:
	enet.refuse_new_connections = on
	ws.refuse_new_connections = on

func _is_refusing_new_connections() -> bool:
	return enet.refuse_new_connections

func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return MultiplayerPeer.CONNECTION_CONNECTED if _open else MultiplayerPeer.CONNECTION_DISCONNECTED

func _get_unique_id() -> int:
	return MultiplayerPeer.TARGET_PEER_SERVER

func _is_server() -> bool:
	return true

func _is_server_relay_supported() -> bool:
	return false

func _get_max_packet_size() -> int:
	return 1 << 24
