# 觀戰推送（伺服器端）：把權威模擬的快照用 UDP 單向送給 web/spectate.py。
# 這個 socket 只送不收，所以網頁那邊沒有任何管道能影響對戰；送出不會阻塞，對方沒開就丟掉。
# 環境變數 NAIJIA_SPECTATE="主機:埠"（預設 127.0.0.1:7779），設成 off 停用。
extends RefCounted

const DEFAULT_TARGET := "127.0.0.1:7779"
const RESOLVE_EVERY_MS := 10000
# 只送畫面用得到的欄位；按鍵暫存之類的內部狀態不外流
const INTS := ["hp", "face", "t", "meter", "wins", "guard", "combo", "cd", "shot_t", "shot_dir",
	"slot", "bench_hp", "swap_cd", "down", "shot_phase", "shot_mask", "aim", "slow", "frozen", "shield",
	"vx", "vy", "stun",  # 這三個用來選動作圖和格擋聲
	"pick", "buff_t",
	"foe", "by", "out", "gone", "safe"]  # 大亂鬥：對著誰、被誰打中、倒下、離開、起身保護
const PIXELS := ["x", "y", "shot_x", "shot_y"]  # 換成像素，和 sim.snapshot() 一樣
const CODES := ["act", "shot", "shot_by", "buff", "shot_buff", "move"]  # 角色、招式、動作代號，只有英數和底線，不用跳脫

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

# hold：暫停中是 [斷線的人, 剩幾毫秒]，倒數恢復中是 [0, 剩幾毫秒]，平常是 []
func state(id: int, names: Array, stage: int, sim: RefCounted, hold := []) -> void:
	if _ready_to_send:
		_udp.put_packet(message(id, names, stage, sim, sim.winner, null, hold).to_utf8_buffer())

# winner 另外給，因為離線判勝時模擬裡還沒有勝方
func end(id: int, names: Array, stage: int, sim: RefCounted, winner: int, reason: String) -> void:
	if _ready_to_send:
		_udp.put_packet(message(id, names, stage, sim, winner, reason).to_utf8_buffer())

# 內容等於 sim.snapshot() 去掉用不到的欄位（tests/test_net.gd 檢查）。
# 每場每秒要做 30 次；JSON.stringify 整包很慢，所以欄位固定的部分直接填進範本。
static func message(id: int, names: Array, stage: int, sim: RefCounted, winner: int, reason: Variant = null, hold := []) -> String:
	var fighters := []
	for i in sim.fighters.size():
		var f: Dictionary = sim.fighters[i]
		var mv: Dictionary = sim.move(i, f.act)
		var values := []
		for key in INTS:
			values.append(f[key])
		for key in PIXELS:
			values.append(f[key] / sim.SUB)
		values.append_array([0 if mv.is_empty() else f.t, f.act, f.shot, f.shot_by, f.buff, f.shot_buff, mv.get("id", "")])
		fighters.append(_template % values)
	return '{"m":%d,"names":%s,"stage":%d,"s":{"chars":%s,"teams":%s,"f":[%s],"time":%d,"winner":%d,"round":%d,"freeze":%d,"pause":%d,"need":%d,"item":{"kind":"%s","phase":%d,"x":%d,"t":%d}}%s}' % [
		id, JSON.stringify(names), stage, JSON.stringify(sim.chars), JSON.stringify(sim.teams), ",".join(fighters),
		sim.time_left, winner, sim.round_no, sim.freeze, sim.pause, sim.rounds_to_win,
		sim.item.kind, sim.item.phase, sim.item.x / sim.SUB, sim.item.t,
		("" if hold.is_empty() else ',"hold":[%d,%d]' % hold) + ("" if reason == null else ',"end":' + JSON.stringify(reason))]

static var _template := _make_template()

static func _make_template() -> String:
	var parts := []
	for key in INTS + PIXELS + ["move_t"]:
		parts.append('"%s":%%d' % key)
	for key in CODES:
		parts.append('"%s":"%%s"' % key)
	return "{" + ",".join(parts) + "}"
