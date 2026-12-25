# 伺服器端的對戰房間：誰在裡面、準備了沒、補不補電腦。不碰網路，也不開打（那是 net.gd 的事）。
# 成員用玩家 ID（金鑰）記，斷線重連換了連線也認得。members[0] 是房主。
extends RefCounted

const Sim := preload("res://scripts/sim.gd")
const SEATS := {"solo": 2, "melee": 3}
const LEVELS := ["easy", "hard"]

var rooms := {}  # 編號 -> {"id", "mode", "items": 有沒有道具, "members": [玩家 ID], "ready": {玩家 ID: true}（房主不用按）,
                 #          "cpu": {} 或 {"level", "char"（空字串 = 隨機）}, "match": 進行中的場編號或 0}
var _serial := 0

# 這個玩家在哪間房；沒有回傳 {}
func of(player: String) -> Dictionary:
	for room in rooms.values():
		if player in room.members:
			return room
	return {}

func open(player: String, mode: String, items: bool) -> Dictionary:
	if not SEATS.has(mode) or not of(player).is_empty():
		return {}
	_serial += 1
	rooms[_serial] = {"id": _serial, "mode": mode, "items": items, "members": [player], "ready": {}, "cpu": {}, "match": 0}
	return rooms[_serial]

# 以下的動作回傳空字串代表成功，否則是原因
func join(id: int, player: String) -> String:
	if not rooms.has(id):
		return "這間房已經關了"
	if not of(player).is_empty():
		return "你已經在房間裡了"
	var room: Dictionary = rooms[id]
	if room.match != 0:
		return "這間房正在對戰，打完才能進去"
	var seats: int = SEATS[room.mode]
	if room.members.size() >= seats:
		return "這間房滿了（%d 人）" % seats
	room.members.append(player)
	if room.members.size() == seats:  # 真人來了，電腦讓位
		room.cpu = {}
	return ""

# 離開；房主走了由下一位接手，沒人就關房
func leave(player: String) -> bool:
	var room := of(player)
	if room.is_empty():
		return false
	room.members.erase(player)
	room.ready.erase(player)
	if room.members.is_empty():
		rooms.erase(room.id)
	else:
		room.ready.erase(room.members[0])
	return true

func set_ready(player: String, on: bool) -> bool:
	var room := of(player)
	if room.is_empty() or room.match != 0 or room.members[0] == player:
		return false
	if on:
		room.ready[player] = true
	else:
		room.ready.erase(player)
	return true

func _hosted(player: String) -> Dictionary:
	var room := of(player)
	return room if not room.is_empty() and room.match == 0 and room.members[0] == player else {}

# 房主改道具：大家要重新準備
func set_items(player: String, on: bool) -> bool:
	var room := _hosted(player)
	if room.is_empty() or room.items == on:
		return false
	room.items = on
	room.ready.clear()
	return true

# 房主補電腦；level 空字串 = 不要電腦。大亂鬥最多一台（兩個真人就能開）
func set_cpu(player: String, level: String, code: String) -> bool:
	var room := _hosted(player)
	if room.is_empty():
		return false
	if level.is_empty():
		room.cpu = {}
		return true
	if room.mode != "melee" or room.members.size() >= SEATS.melee or not level in LEVELS or not (code.is_empty() or code in Sim.CHARS):
		return false
	room.cpu = {"level": level, "char": code}
	return true

# 還不能開打的原因；空字串 = 可以
func problem(room: Dictionary) -> String:
	if room.match != 0:
		return "正在對戰"
	if room.members.size() < 2:
		return "至少要有兩個人"
	if room.members.size() + int(not room.cpu.is_empty()) < SEATS[room.mode]:
		return "還差一個人，也可以補電腦"
	if room.members.size() - 1 > room.ready.size():
		return "還有人沒準備好"
	return ""

# 房主按開始。回傳可以開打的房，或 {}
func start(player: String) -> Dictionary:
	var room := _hosted(player)
	return room if not room.is_empty() and problem(room).is_empty() else {}

# 打完：回到房間重新準備；gone 是已經不在線上的人
func result(id: int, gone: Array) -> void:
	if not rooms.has(id):
		return
	var room: Dictionary = rooms[id]
	room.match = 0
	room.ready.clear()
	for player in gone:
		leave(player)
