# 客戶端的預測與回滾。不碰網路和畫面，方便用測試模擬任何網路狀況。
#
# 名詞：frame N 的狀態是「執行第 N 次 step 之前」的狀態。
# 雙方第 N 個 tick 按下的鍵，都用在 frame N + INPUT_DELAY。
extends RefCounted

const INPUT_DELAY := 2
const MAX_ROLLBACK := 8       # 對手輸入最多預測幾個 frame，超過就停下來等
const MAX_PACKET_INPUTS := 64 # 一個封包最多帶幾個 frame 的輸入
const MIN_REDUNDANCY := 8     # 就算對方都收到了，也重複帶最近這幾個
const CHECK_EVERY := 30       # 每隔幾個 frame 和伺服器比對一次
const KEEP_STATES := 64
const SYNC_COOLDOWN := 10     # 跑太前面時，最多每幾個 tick 讓一個 tick

var sim: RefCounted
var side := 0
var frame := 0                       # 下一個要模擬的 frame
var local := PackedByteArray()       # 自己每個 frame 的輸入
var remote := PackedByteArray()      # 對手已確定的輸入（從 0 起連續）
var peer_has := 0                    # 伺服器已收到自己幾個 frame 的輸入
var remote_advantage := 0

# 統計
var rollbacks := 0
var max_depth := 0
var depths := {}                     # 回滾格數 -> 次數
var stalls := 0
var skips := 0
var resyncs := 0

var _used := PackedByteArray()       # 模擬各 frame 時實際用的對手輸入
var _states := {}                    # frame -> save_state()
var _sums := {}                      # 要比對的 frame -> sim.checksum()
var _next_check := CHECK_EVERY
var _since_skip := 0
var _drift := 0.0            # 雙方領先量的差，平滑過，避免抖動造成誤判
var _pending := 0

# base：斷線接回時，new_sim 已經是第幾個 frame 的狀態（和伺服器的 Match.restart 對應）
func _init(new_sim: RefCounted, new_side: int, base := 0) -> void:
	sim = new_sim
	side = new_side
	frame = base
	local.resize(base + INPUT_DELAY)
	local.fill(0)
	remote = local.duplicate()
	peer_has = base + INPUT_DELAY
	_used.resize(base)
	_next_check = (base / CHECK_EVERY + 1) * CHECK_EVERY

# 每個 tick 呼叫一次。回傳 false 代表這個 tick 沒有前進（在等對手）。
func tick(bits: int) -> bool:
	_since_skip += 1
	_pending |= bits & 0xFF
	if frame - remote.size() >= MAX_ROLLBACK:
		stalls += 1
		return false
	# 時間同步：比對手快的一方偶爾讓一個 tick，避免只有一邊一直在回滾
	_drift = lerpf(_drift, _advantage() - remote_advantage, 0.05)
	if _since_skip > SYNC_COOLDOWN and _drift >= 2.0:
		_drift -= 2.0  # 讓一個 tick 會讓差距縮小 2
		_since_skip = 0
		skips += 1
		return false
	local.append(_pending)
	_pending = 0
	_step()
	return true

# 要送給伺服器的內容：[第一個 frame, 輸入們, 已收到對手幾個 frame, 領先量]
func outgoing() -> Array:
	var first := maxi(0, mini(peer_has, local.size() - MIN_REDUNDANCY))
	return [first, local.slice(first, first + MAX_PACKET_INPUTS), remote.size(), _advantage()]

# 伺服器轉來的對手輸入。has：伺服器已收到自己幾個 frame。
func receive(first: int, inputs: PackedByteArray, has: int, advantage: int) -> void:
	peer_has = clampi(has, peer_has, local.size())
	var old := remote.size()
	if first < 0 or first > old or first + inputs.size() <= old:
		return  # 過期、重複或中間有缺；之後的封包會補上
	remote_advantage = advantage
	remote.append_array(inputs.slice(old - first))
	for f in range(old, mini(remote.size(), frame)):
		if _used[f] != remote[f]:
			_rollback(f)
			return

# 可以拿去和伺服器比對的 [frame, checksum]；沒有就回傳空陣列。
func checksum_report() -> Array:
	var confirmed := mini(frame - 1, mini(remote.size(), peer_has))
	if _next_check > confirmed:
		return []
	var f := _next_check
	_next_check += CHECK_EVERY
	if not _sums.has(f):
		return []
	return [f, _sums[f]]

# 和伺服器算的不一樣：採用伺服器在 at 的完整狀態，再把之後的輸入重算一次。
func resync(at: int, state: Dictionary) -> void:
	if at < 0 or at > local.size():
		return
	resyncs += 1
	# 伺服器已經算到 at，代表 at 之前的輸入不會再用到
	while remote.size() < at:
		remote.append(0)
	peer_has = maxi(peer_has, at)
	var target := maxi(frame, at)
	_used.resize(target)
	sim.load_state(state)
	frame = at
	_states.clear()
	_sums.clear()
	while frame < target:
		_step()
	while local.size() < frame + INPUT_DELAY:  # 跳到伺服器進度時，維持輸入延遲
		local.append(0)
	_next_check = (at / CHECK_EVERY + 1) * CHECK_EVERY

func _advantage() -> int:
	return frame - (remote.size() - INPUT_DELAY)

func _predict(f: int) -> int:
	if f < remote.size():
		return remote[f]
	return remote[remote.size() - 1]  # 猜對手還按著同樣的鍵

func _step() -> void:
	_states[frame] = sim.save_state()
	_states.erase(frame - KEEP_STATES)
	if frame % CHECK_EVERY == 0:
		_sums[frame] = sim.checksum()
	var other := _predict(frame)
	if _used.size() <= frame:
		_used.resize(frame + 1)
	_used[frame] = other
	var mine: int = local[frame]
	var inputs: Array[int] = [0, 0]
	inputs[side] = mine
	inputs[1 - side] = other
	sim.step(inputs)
	frame += 1

func _rollback(from: int) -> void:
	var target := frame
	var depth := target - from
	rollbacks += 1
	max_depth = maxi(max_depth, depth)
	depths[depth] = depths.get(depth, 0) + 1
	sim.load_state(_states[from])
	frame = from
	while frame < target:
		_step()

func stats() -> String:
	var total := 0
	for d in depths:
		total += d * depths[d]
	return "rollbacks=%d avg=%.1f max=%d stalls=%d skips=%d resyncs=%d" % [
		rollbacks, float(total) / maxi(rollbacks, 1), max_depth, stalls, skips, resyncs]
