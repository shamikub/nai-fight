# 伺服器上的一場比賽：收輸入、轉給對手、跑權威模擬。不碰網路，方便測試。
extends RefCounted

const Rollback := preload("res://scripts/rollback.gd")
const MAX_AHEAD := 600  # 不接受超前模擬太多的輸入，避免被塞爆記憶體

var sim: RefCounted
var frame := 0
var inputs := [PackedByteArray(), PackedByteArray()]
var resyncs := 0

var _acked := [0, 0]        # 各方已收到對手幾個 frame
var _sums := {}             # frame -> 權威 checksum
var _reports := [{}, {}]    # 還沒比對的 [side] frame -> checksum
var _resynced := [0, 0]     # 各方最後一次重送狀態的 frame

func _init(new_sim: RefCounted) -> void:
	sim = new_sim
	for side in 2:
		inputs[side].resize(Rollback.INPUT_DELAY)

# 斷線暫停後接回：丟掉權威模擬還沒用到的輸入，雙方從同一個 frame 重新開始
func restart() -> void:
	for side in 2:
		var kept: PackedByteArray = inputs[side].slice(0, frame)
		for i in Rollback.INPUT_DELAY:
			kept.append(0)
		inputs[side] = kept
		_reports[side].clear()
	_acked = [frame + Rollback.INPUT_DELAY, frame + Rollback.INPUT_DELAY]
	_resynced = [frame, frame]  # 暫停前送出、晚到的 checksum 不再比對

# 收到 side 的輸入封包。回傳要立刻轉給對手的 [first, inputs, has, advantage]。
# 這裡不跑模擬：先把大家的輸入都轉出去，再由 advance() 補算，轉發才不用排在模擬後面。
func receive(side: int, first: int, bits: PackedByteArray, ack: int, advantage: int) -> Array:
	var mine: PackedByteArray = inputs[side]
	var old := mine.size()
	if bits.size() <= Rollback.MAX_PACKET_INPUTS and first >= 0 and first <= old and first + bits.size() > old:
		mine.append_array(bits.slice(old - first))  # 已收過的 frame 不能改
		if mine.size() > frame + MAX_AHEAD:
			mine.resize(frame + MAX_AHEAD)
		inputs[side] = mine
	_acked[side] = clampi(ack, _acked[side], inputs[1 - side].size())
	var other := 1 - side
	var from := maxi(0, mini(_acked[other], mine.size() - Rollback.MIN_REDUNDANCY))
	return [from, mine.slice(from, from + Rollback.MAX_PACKET_INPUTS), inputs[other].size(), advantage]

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

# 把雙方輸入都到齊的 frame 算完
func advance() -> void:
	while sim.winner == -2 and inputs[0].size() > frame and inputs[1].size() > frame:
		var both: Array[int] = [inputs[0][frame], inputs[1][frame]]
		sim.step(both)
		frame += 1
		if frame % Rollback.CHECK_EVERY == 0:
			_sums[frame] = sim.checksum()
