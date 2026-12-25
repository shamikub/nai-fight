# 伺服器端的擂台排隊規則：贏的留在最前面，輸的回隊尾。不碰網路，也不開打（那是 net.gd 的事）。
# 成員用玩家 ID（金鑰）記，斷線重連換了連線也認得。
extends RefCounted

const MAX_MEMBERS := 12
const GAP_MS := 12000   # 打完到下一場：要看完 K.O. 和勝負演出，還要來得及離開
const FIRST_MS := 3000  # 湊到兩個人之後的倒數

var rings := {}  # 編號 -> {"id", "queue": [玩家 ID]，前兩位是下一場（或這一場）的人,
                 #          "champ": 玩家 ID 或 "", "streak", "match": 進行中的場編號或 0, "next_at",
                 #          "items": 有沒有道具，照開的人選的}
var gap_ms := GAP_MS
var first_ms := FIRST_MS
var _serial := 0

# 這個玩家在哪個擂台；沒有回傳 {}
func of(player: String) -> Dictionary:
	for ring in rings.values():
		if player in ring.queue:
			return ring
	return {}

func open(player: String, items := true) -> Dictionary:
	if not of(player).is_empty():
		return {}
	_serial += 1
	var ring := {"id": _serial, "queue": [player], "champ": "", "streak": 0, "match": 0, "next_at": 0, "items": items}
	rings[_serial] = ring
	return ring

# 回傳空字串代表加入成功，否則是原因
func join(id: int, player: String, now: int) -> String:
	if not rings.has(id):
		return "這個擂台已經收了"
	if not of(player).is_empty():
		return "你已經在擂台裡了"
	var ring: Dictionary = rings[id]
	if ring.queue.size() >= MAX_MEMBERS:
		return "這個擂台滿了（%d 人）" % MAX_MEMBERS
	ring.queue.append(player)
	if ring.queue.size() == 2 and ring.match == 0:
		ring.next_at = maxi(ring.next_at, now + first_ms)
	return ""

# 離開隊伍。正在打的人不能這樣走（斷線判決之後由 result() 處理）
func leave(player: String) -> bool:
	var ring := of(player)
	if ring.is_empty():
		return false
	if ring.match != 0 and ring.queue.find(player) < 2:
		return false
	ring.queue.erase(player)
	if ring.champ == player:
		ring.champ = ""
		ring.streak = 0
	if ring.queue.is_empty():
		rings.erase(ring.id)
	return true

# 時間到、可以開下一場的擂台
func ready(now: int) -> Array:
	return rings.values().filter(func(r): return r.match == 0 and r.queue.size() >= 2 and now >= r.next_at)

# 打完：winner 是 0、1 或 -1，對應 queue[0]、queue[1]；gone 是已經不在線上的人
func result(id: int, winner: int, gone: Array, now: int) -> void:
	if not rings.has(id):
		return
	var ring: Dictionary = rings[id]
	var fought: Array = ring.queue.slice(0, 2)
	ring.queue = ring.queue.slice(2)
	ring.match = 0
	ring.next_at = now + gap_ms
	if winner < 0:  # 平手：兩人都回隊尾，換下兩位
		ring.champ = ""
		ring.streak = 0
		ring.queue.append_array(fought)
	else:
		var champ: String = fought[winner]
		ring.streak = ring.streak + 1 if ring.champ == champ else 1
		ring.champ = champ
		ring.queue.push_front(champ)
		ring.queue.append(fought[1 - winner])
	for player in gone:
		ring.queue.erase(player)
		if ring.champ == player:
			ring.champ = ""
			ring.streak = 0
	if ring.queue.is_empty():
		rings.erase(id)
