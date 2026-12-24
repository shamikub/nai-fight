# 觀戰推送（伺服器端）：把權威模擬的快照用 UDP 單向送給 web/spectate.py。
# 這個 socket 只送不收，所以網頁那邊沒有任何管道能影響對戰；送出不會阻塞，對方沒開就丟掉。
# 環境變數 NAIJIA_SPECTATE="主機:埠"（預設 127.0.0.1:7779），設成 off 停用。
extends RefCounted

const DEFAULT_TARGET := "127.0.0.1:7779"
const RESOLVE_EVERY_MS := 10000
# 只送畫面用得到的欄位；按鍵暫存之類的內部狀態不外流
const KEYS := ["x", "y", "hp", "face", "act", "t", "meter", "wins", "guard", "combo", "cd",
	"shot", "shot_by", "shot_x", "shot_t", "shot_dir", "move", "move_t",
	"slot", "bench_hp", "swap_cd", "down",
	"shot_y", "shot_phase", "shot_mask", "aim", "slow", "frozen", "shield"]

var _udp := PacketPeerUDP.new()
var _host := ""
var _port := 0
var _ready_to_send := false
var _query := IP.RESOLVER_INVALID_ID
var _next_resolve := 0

func _init() -> void:
	var target := OS.get_environment("NAIJIA_SPECTATE")
	if target.is_empty():
		target = DEFAULT_TARGET
	var parts := target.rsplit(":", true, 1)
	if parts.size() == 2 and parts[1].is_valid_int():
		_host = parts[0]
		_port = int(parts[1])

# 主機名稱（docker 的服務名稱）可能晚一點才查得到、重建容器後 IP 也會變：
# 用非同步查詢定期更新，不讓對戰迴圈等 DNS
func _resolve() -> void:
	if _query != IP.RESOLVER_INVALID_ID:
		var state := IP.get_resolve_item_status(_query)
		if state == IP.RESOLVER_STATUS_WAITING:
			return
		if state == IP.RESOLVER_STATUS_DONE:
			_aim(IP.get_resolve_item_address(_query))
		IP.erase_resolve_item(_query)
		_query = IP.RESOLVER_INVALID_ID
	var now := Time.get_ticks_msec()
	if now < _next_resolve:
		return
	_next_resolve = now + (RESOLVE_EVERY_MS if _ready_to_send else 1000)
	if _host.is_valid_ip_address():
		_aim(_host)
	else:
		_query = IP.resolve_hostname_queue_item(_host, IP.TYPE_IPV4)

func _aim(address: String) -> void:
	_ready_to_send = address.is_valid_ip_address() and _udp.set_dest_address(address, _port) == OK

func poll() -> void:
	if _port > 0:
		_resolve()

func state(id: int, names: Array, stage: int, sim: RefCounted) -> void:
	_send({"m": id, "names": names, "stage": stage, "s": _trim(sim.snapshot())})

# final 是權威模擬的 snapshot；winner 另外給，因為離線判勝時模擬裡還沒有勝方
func end(id: int, names: Array, stage: int, sim: RefCounted, winner: int, reason: String) -> void:
	var shot := _trim(sim.snapshot())
	shot.winner = winner
	_send({"m": id, "names": names, "stage": stage, "s": shot, "end": reason})

func _trim(shot: Dictionary) -> Dictionary:
	var fighters := []
	for f in shot.f:
		var out := {}
		for key in KEYS:
			out[key] = f[key]
		fighters.append(out)
	shot.f = fighters
	return shot

func _send(message: Dictionary) -> void:
	if _ready_to_send:
		_udp.put_packet(JSON.stringify(message).to_utf8_buffer())
