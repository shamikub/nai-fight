# 伺服器上的一場比賽：收輸入、轉給其他人、跑權威模擬。不碰網路，方便測試。
# 以座位（side）當索引；兩人或三人都用這一份。
extends RefCounted

const Rollback := preload("res://scripts/rollback.gd")
const MAX_AHEAD := 600  # 不接受超前模擬太多的輸入，避免被塞爆記憶體

var sim: RefCounted
var frame := 0
var inputs := []            # 各座位的輸入（PackedByteArray）
var resyncs := 0
var silent := []            # 不會再有輸入的座位（中途淘汰），輸入一律當 0
var bots := {}              # 電腦的座位 -> Bot；伺服器每算一個 frame 就問它要按什麼

var _acked := []            # [收的人][送的人] 已收到幾個 frame
var _sums := {}             # frame -> 權威 checksum
var _reports := []          # 還沒比對的 [side] frame -> checksum
var _resynced := []         # 各方最後一次重送狀態的 frame

func _init(new_sim: RefCounted, seats := 2, computers := {}) -> void:
	sim = new_sim
	bots = computers
	for side in seats:
		var blank := PackedByteArray()
		blank.resize(Rollback.INPUT_DELAY)
		inputs.append(blank)
		var none := []
		none.resize(seats)
		none.fill(0)
		_acked.append(none)
		_reports.append({})
		_resynced.append(0)

# 斷線暫停後接回：丟掉權威模擬還沒用到的輸入，大家從同一個 frame 重新開始
func restart() -> void:
	for side in inputs.size():
		var kept: PackedByteArray = inputs[side].slice(0, frame)
		for i in Rollback.INPUT_DELAY:
			kept.append(0)
		inputs[side] = kept
		_reports[side].clear()
		_acked[side].fill(frame + Rollback.INPUT_DELAY)
		_resynced[side] = frame  # 暫停前送出、晚到的 checksum 不再比對

# 收到 side 的輸入封包，之後用 packet() 取得要立刻轉給每個人的內容。
# 這裡不跑模擬：先把大家的輸入都轉出去，再由 advance() 補算，轉發才不用排在模擬後面。
func receive(side: int, first: int, bits: PackedByteArray, acks: PackedInt32Array) -> void:
	var mine: PackedByteArray = inputs[side]
	var old := mine.size()
	if bits.size() <= Rollback.MAX_PACKET_INPUTS and first >= 0 and first <= old and first + bits.size() > old:
		mine.append_array(bits.slice(old - first))  # 已收過的 frame 不能改
		if mine.size() > frame + MAX_AHEAD:
			mine.resize(frame + MAX_AHEAD)
		inputs[side] = mine
	for other in mini(acks.size(), inputs.size()):
		_acked[side][other] = clampi(acks[other], _acked[side][other], maxi(inputs[other].size(), _acked[side][other]))

# 要轉給 to 的、from 的輸入：[first, inputs, 伺服器已收到 to 幾個 frame]
func packet(from: int, to: int) -> Array:
	var source: PackedByteArray = inputs[from]
	var first := maxi(0, mini(_acked[to][from], source.size() - Rollback.MIN_REDUNDANCY))
	return [first, source.slice(first, first + Rollback.MAX_PACKET_INPUTS), inputs[to].size()]

# 客戶端回報的 checksum
func report(side: int, at: int, sum: int) -> void:
	if at % Rollback.CHECK_EVERY == 0 and at > _resynced[side] and at <= frame + MAX_AHEAD:
		_reports[side][at] = sum

# side 和權威模擬不一致時回傳 [frame, 完整狀態]，否則空陣列。
func correction(side: int) -> Array:
	if _reports[side].is_empty():
		return []
	var bad := false
	for at in _reports[side].keys():
		if _sums.has(at):
			bad = bad or _sums[at] != _reports[side][at]
			_reports[side].erase(at)
		elif at <= frame:
			_reports[side].erase(at)
	if not bad:
		return []
	resyncs += 1
	_resynced[side] = frame
	_reports[side].clear()
	return [frame, sim.save_state()]

# 把所有人的輸入都到齊的 frame 算完
func advance() -> void:
	while sim.winner == -2 and _complete():
		for side in bots:
			_press(side, bots[side].bits(sim))  # 電腦和人一樣，按下去 INPUT_DELAY 個 frame 後才生效
		for side in silent:
			_press(side, 0)
		var now: Array[int] = []
		for list in inputs:
			now.append(list[frame])
		sim.step(now)
		frame += 1
		if frame % Rollback.CHECK_EVERY == 0:
			_sums[frame] = sim.checksum()

# 還在場上的真人這個 frame 都到齊了；一個真人都沒有就不往前跑
func _complete() -> bool:
	var people := 0
	for side in inputs.size():
		if side in silent or bots.has(side):
			continue
		if inputs[side].size() <= frame:
			return false
		people += 1
	return people > 0

func _press(side: int, bits: int) -> void:
	var list: PackedByteArray = inputs[side]
	list.append(bits)
	inputs[side] = list
