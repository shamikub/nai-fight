# 客戶端的預測與回滾。不碰網路和畫面，方便用測試模擬任何網路狀況。
#
# 名詞：frame N 的狀態是「執行第 N 次 step 之前」的狀態。
# 大家第 N 個 tick 按下的鍵，都用在 frame N + INPUT_DELAY。
# 以座位（side）當索引的陣列裡，自己那一格不使用。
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
var remotes := []                    # 各座位已確定的輸入（從 0 起連續）
var peer_has := 0                    # 伺服器已收到自己幾個 frame 的輸入
var remote_advantages := []          # 各座位領先我幾個 frame
var others := []                     # 要等輸入的座位
var paced := []                      # 要對齊速度的座位（伺服器跑的電腦不算）

# 統計
var rollbacks := 0
var max_depth := 0
var depths := {}                     # 回滾格數 -> 次數
var stalls := 0
var skips := 0
var resyncs := 0

var _used := []                      # 各座位：模擬各 frame 時實際用的輸入
var _dirty := -1                     # 從這個 frame 起預測錯了，還沒重算；-1 = 沒有
var _states := {}                    # frame -> save_state()
var _sums := {}                      # 要比對的 frame -> sim.checksum()
var _next_check := CHECK_EVERY
var _since_skip := 0
var _drift := []             # 和各座位領先量的差，平滑過，避免抖動造成誤判
var _pending := 0

# base：斷線接回時，new_sim 已經是第幾個 frame 的狀態（和伺服器的 Match.restart 對應）
# seats：場上幾個位子；silent：不會再有輸入的座位（中途淘汰的人，輸入一律當 0）；cpu：電腦的座位
func _init(new_sim: RefCounted, new_side: int, base := 0, seats := 2, silent := [], cpu := []) -> void:
	sim = new_sim
	side = new_side
	frame = base
	local.resize(base + INPUT_DELAY)
	local.fill(0)
	for seat in seats:
		remotes.append(local.duplicate())
		remote_advantages.append(0)
		_drift.append(0.0)
		var used := PackedByteArray()
		used.resize(base)
		_used.append(used)
		if seat != side and not seat in silent:
			others.append(seat)
			if not seat in cpu:
				paced.append(seat)
	peer_has = base + INPUT_DELAY
	_next_check = (base / CHECK_EVERY + 1) * CHECK_EVERY

# 每個 tick 呼叫一次。回傳 false 代表這個 tick 沒有前進（在等對手）。
func tick(bits: int) -> bool:
	settle()
	_since_skip += 1
	_pending |= bits & 0xFF
	if frame - confirmed() >= MAX_ROLLBACK:
		stalls += 1
		return false
	# 時間同步：比最慢的人快就偶爾讓一個 tick，避免只有一邊一直在回滾
	var ahead := 0.0
	for seat in paced:
		_drift[seat] = lerpf(_drift[seat], _advantage(seat) - remote_advantages[seat], 0.05)
		ahead = maxf(ahead, _drift[seat])
	if _since_skip > SYNC_COOLDOWN and ahead >= 2.0:
		for seat in paced:
			_drift[seat] -= 2.0  # 讓一個 tick 會讓差距縮小 2
		_since_skip = 0
		skips += 1
		return false
	local.append(_pending)
	_pending = 0
	_step()
	return true

# 要送給伺服器的內容：[第一個 frame, 輸入們, 已收到各座位幾個 frame, 對各座位的領先量]
func outgoing() -> Array:
	var first := maxi(0, mini(peer_has, local.size() - MIN_REDUNDANCY))
	var acks := PackedInt32Array()
	var advantages := PackedInt32Array()
	for seat in remotes.size():
		acks.append(remotes[seat].size())
		advantages.append(_advantage(seat) if seat in others else 0)
	return [first, local.slice(first, first + MAX_PACKET_INPUTS), acks, advantages]

# 所有人的輸入都到齊到第幾個 frame
func confirmed() -> int:
	var least := local.size()
	for seat in others:
		least = mini(least, remotes[seat].size())
	return least

# 伺服器轉來 seat 的輸入。has：伺服器已收到自己幾個 frame。
# 這裡只記下要從哪裡重算：同一個 tick 收到好幾人的封包時，由 settle() 一次算完。
func receive(seat: int, first: int, inputs: PackedByteArray, has: int, advantage: int) -> void:
	if not seat in others:
		return
	peer_has = clampi(has, peer_has, local.size())
	var remote: PackedByteArray = remotes[seat]
	var old := remote.size()
	if first < 0 or first > old or first + inputs.size() <= old:
		return  # 過期、重複或中間有缺；之後的封包會補上
	remote_advantages[seat] = advantage
	remote.append_array(inputs.slice(old - first))
	remotes[seat] = remote
	for f in range(old, mini(remote.size(), frame)):
		if _used[seat][f] != remote[f]:
			_dirty = f if _dirty < 0 else mini(_dirty, f)
			return

# 把預測錯的 frame 重算
func settle() -> void:
	if _dirty >= 0:
		var from := _dirty
		_dirty = -1
		_rollback(from)

# 可以拿去和伺服器比對的 [frame, checksum]；沒有就回傳空陣列。
func checksum_report() -> Array:
	settle()
	if _next_check > mini(frame - 1, mini(confirmed(), peer_has)):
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
	settle()
	# 伺服器已經算到 at，代表 at 之前的輸入不會再用到
	for seat in others:
		var remote: PackedByteArray = remotes[seat]
		while remote.size() < at:
			remote.append(0)
		remotes[seat] = remote
	peer_has = maxi(peer_has, at)
	var target := maxi(frame, at)
	for seat in remotes.size():
		var used: PackedByteArray = _used[seat]
		used.resize(target)
		_used[seat] = used
	sim.load_state(state)
	frame = at
	_states.clear()
	_sums.clear()
	while frame < target:
		_step()
	while local.size() < frame + INPUT_DELAY:  # 跳到伺服器進度時，維持輸入延遲
		local.append(0)
	_next_check = (at / CHECK_EVERY + 1) * CHECK_EVERY

func _advantage(seat: int) -> int:
	return frame - (remotes[seat].size() - INPUT_DELAY)

func _predict(seat: int, f: int) -> int:
	var remote: PackedByteArray = remotes[seat]
	return remote[mini(f, remote.size() - 1)]  # 還沒收到的：猜他還按著同樣的鍵

func _step() -> void:
	_states[frame] = sim.save_state()
	_states.erase(frame - KEEP_STATES)
	if frame % CHECK_EVERY == 0:
		_sums[frame] = sim.checksum()
	var inputs: Array[int] = []
	inputs.resize(remotes.size())
	inputs[side] = local[frame]
	for seat in others:
		var guess := _predict(seat, frame)
		var used: PackedByteArray = _used[seat]
		if used.size() <= frame:
			used.resize(frame + 1)
		used[frame] = guess
		_used[seat] = used
		inputs[seat] = guess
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
