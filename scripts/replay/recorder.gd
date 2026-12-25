# 精彩重播的紀錄：邊打邊記「已確定」的雙方輸入和定期狀態，打完挑出片段。只放在記憶體。
#
# 做法：另外養一份 sim，只餵雙方都確定的輸入（自己的：伺服器已收到；對手的：已轉到手機），
# 所以它永遠不含預測。紀錄分段：斷線接回、伺服器修正之後從伺服器給的狀態另起一段，
# 片段不跨段。不碰網路和畫面。
extends RefCounted

const Sim := preload("res://scripts/sim.gd")

const KEY_EVERY := 120     # 每幾個 frame 存一份完整狀態
const MAX_CLIPS := 3
const MIN_LEN := 180       # 片段長度（frame）
const MAX_LEN := 330        # 加上結尾停格，播起來最多 6 秒
const KO_LEN := 240         # 有 K.O. 的片段還要慢動作，所以更短
const KO_BEFORE := 180
const KO_AFTER := 60
const COMBO_HITS := 4      # 少於這麼多下的連段不算精彩
const COMBO_DAMAGE := 40   # 傷害低於這個的連段不算精彩
const LOW_HP := 45         # 逆轉：剩這麼少（雙人兩倍）…
const BEHIND := 36         # …而且比對手少這麼多，最後贏下這回合
const DISTRUST := 240      # 發現算的和伺服器不同時，往前丟掉這麼多 frame
const MAX_TAIL := 60       # 結尾沒收齊輸入時，最多容許缺這麼多 frame

var segments: Array = []
var _sim: RefCounted       # 目前這段算到的狀態
var _seg: Dictionary
var _runs: Array = []      # 被打的那一方正在累積的連段
var _low := []

# state：第 0 個 frame 的狀態（sim.save_state()）
func _init(state: Dictionary) -> void:
	_begin(0, state)

# 目前這段已經算到第幾個 frame
func frame() -> int:
	return _seg.end

# 每個 tick 呼叫：把新確定的 frame 算進來。session 是 Rollback
func follow(session: RefCounted) -> void:
	var upto: int = mini(session.frame, mini(session.confirmed(), session.peer_has))
	while _seg.end < upto and _sim.winner == -2:
		var f: int = _seg.end
		_step(_inputs_at(session, f))

# 每個人在第 f 個 frame 的輸入；還沒收到的用最後收到的代替
static func _inputs_at(session: RefCounted, f: int) -> Array[int]:
	var out: Array[int] = []
	out.resize(session.remotes.size())
	out[session.side] = session.local[f]
	for seat in session.others:
		var remote: PackedByteArray = session.remotes[seat]
		out[seat] = remote[mini(f, remote.size() - 1)]
	return out

# 單機對戰：沒有預測，每個 tick 的輸入都是確定的
func add(inputs: Array) -> void:
	if _sim.winner == -2:
		_step(inputs)

# 斷線接回：伺服器給的第 at 個 frame 的狀態。之前記下的都是確定過的，只丟掉超過 at 的
func restart(at: int, state: Dictionary) -> void:
	var cut: int = mini(at, _seg.end)
	if at >= _seg.base and at <= _seg.end and _sum_at(_seg, at) != _sum(state):
		cut = at - DISTRUST
	_break(cut, at, state)

# 伺服器修正（resync）。要在 session.resync() 之前呼叫，之後它的輸入有一段是填 0 的
func corrected(at: int, state: Dictionary) -> void:
	if at >= _seg.base and at <= _seg.end and _sum_at(_seg, at) == _sum(state):
		return  # 紀錄和伺服器一樣，錯的只是畫面上的預測
	# 不一樣，或伺服器比紀錄新、沒辦法比對：保守一點
	_break(mini(at - DISTRUST, _seg.end), at, state)

# 整場結束。final：伺服器的最後狀態；complete：正常打完（不是斷線判決）
func finish(session: RefCounted, final: Dictionary, complete: bool) -> void:
	follow(session)
	if not complete or final.is_empty() or _sim.winner != -2:
		_close_runs()
		return
	# 最後幾個 frame 的確認常常還沒到：先用手上的輸入試算，和伺服器最後的狀態一樣才採用
	var trial := _copy(_sim)
	var tail: Array = []
	var f: int = _seg.end
	while trial.winner == -2 and f < session.local.size() and tail.size() < MAX_TAIL:
		var inputs := _inputs_at(session, f)
		trial.step(inputs)
		tail.append(inputs)
		f += 1
	if trial.checksum() == _sum(final):
		for inputs in tail:
			_step(inputs)
	elif session.frame - _seg.end <= MAX_TAIL:
		# 對不上：中間不猜，直接接伺服器的最後一格
		var before: Array = _sim.fighters.duplicate(true)
		var pause_before: int = _sim.pause
		_sim.load_state(final)
		_seg.final = var_to_bytes(final)
		_observe(before, pause_before, -2, _seg.end + 1)
	_close_runs()

# ---- 紀錄 ----

func _begin(at: int, state: Dictionary) -> void:
	_sim = Sim.new(state.chars if state.teams.is_empty() else state.teams)
	_sim.load_state(state)
	_seg = {"base": at, "end": at, "inputs": PackedByteArray(), "keys": [_key(at)], "events": [], "fights": [at], "final": PackedByteArray()}
	segments.append(_seg)
	_runs = _sim.fighters.map(func(_f): return {})
	_low = _sim.fighters.map(func(_f): return false)

# 目前這段留到 cut，之後從伺服器在 at 的狀態另起一段
func _break(cut: int, at: int, state: Dictionary) -> void:
	_close_runs()
	_truncate(_seg, maxi(cut, _seg.base))
	if _seg.end == _seg.base:
		segments.erase(_seg)
	_begin(at, state)

func _truncate(seg: Dictionary, end: int) -> void:
	if end >= seg.end:
		return
	seg.end = end
	seg.inputs.resize((end - seg.base) * _sim.fighters.size())
	seg.keys = seg.keys.filter(func(k): return k.frame <= end)
	seg.events = seg.events.filter(func(e): return e.at <= end)
	seg.fights = seg.fights.filter(func(f): return f <= end)

func _key(at: int) -> Dictionary:
	return {"frame": at, "state": var_to_bytes(_sim.save_state()), "sum": _sim.checksum()}

func _step(inputs: Array) -> void:
	var before: Array = _sim.fighters.duplicate(true)
	var pause_before: int = _sim.pause
	var winner_before: int = _sim.winner
	var freeze_before: int = _sim.freeze
	for bits in inputs:
		_seg.inputs.append(bits)
	_sim.step(inputs)
	_seg.end += 1
	if (_seg.end - _seg.base) % KEY_EVERY == 0:
		_seg.keys.append(_key(_seg.end))
	if freeze_before > 0 and _sim.freeze == 0:
		_seg.fights.append(_seg.end)
	_observe(before, pause_before, winner_before, _seg.end)

# ---- 找事件：比較前後兩格 ----

func _observe(before: Array, pause_before: int, winner_before: int, at: int) -> void:
	var count: int = _sim.fighters.size()
	for i in count:
		var f: Dictionary = _sim.fighters[i]
		var p: Dictionary = before[i]
		if f.slot != p.slot or f.hp >= p.hp:  # 換人或回合重置：不是被打
			continue
		var by: int = 1 - i if count == 2 else f.by
		if by < 0:  # 大亂鬥斷線淘汰：不是被打倒的
			continue
		var lost: int = p.hp - f.hp
		var blocked: bool = f.act in ["block", "broken"]
		var ult := not blocked and _is_ult(before[by], _sim.fighters[by])
		if ult:
			_add_ult(by, lost, at)
		if not blocked and f.combo > 0 and f.act in ["hurt", "knockdown"]:
			var run: Dictionary = _runs[i]
			if run.is_empty() or f.combo <= run.hits:
				_close_run(i)
				run = {"type": "combo", "by": by, "start": at, "at": at, "hits": 0, "damage": 0}
				_runs[i] = run
			run.hits = f.combo
			run.damage += lost
			run.at = at
		if f.hp == 0:
			_close_run(i)
			_seg.events.append({"type": "ko", "by": by, "start": at, "at": at, "ult": ult, "final": false})
	for i in count:
		if _sim.fighters[i].combo == 0:
			_close_run(i)
	var max_total := LOW_HP * (2 if _sim.duo() else 1)
	var total: Array = _sim.fighters.map(func(f): return f.hp + f.bench_hp)
	var most: int = total.max()
	for i in count:
		if total[i] > 0 and total[i] <= max_total and most - total[i] >= BEHIND:
			_low[i] = true
	var over: bool = winner_before == -2 and _sim.winner != -2
	if over or pause_before == 0 and _sim.pause > 0:
		for i in count:
			if _low[i] and total[i] == most and total.count(most) == 1:
				_seg.events.append({"type": "comeback", "by": i, "start": at, "at": at})
			_low[i] = false
		_close_runs()
	if over:  # 最後一個倒下的那一下是決勝 K.O.
		for k in range(_seg.events.size() - 1, -1, -1):
			var e: Dictionary = _seg.events[k]
			if e.type == "ko" and e.at == at:
				e.final = true

func _is_ult(before: Dictionary, after: Dictionary) -> bool:
	if before.act == "ult" or after.act == "ult":
		return true
	return before.shot == "ult" and before.shot_t > 0 and (after.shot_t == 0 or after.shot_mask != before.shot_mask)

# 同一次必殺的多段傷害算一件事
func _add_ult(by: int, damage: int, at: int) -> void:
	for k in range(_seg.events.size() - 1, -1, -1):
		var e: Dictionary = _seg.events[k]
		if e.type == "ult" and e.by == by and at - e.at <= 45:
			e.damage += damage
			e.at = at
			return
	_seg.events.append({"type": "ult", "by": by, "start": at, "at": at, "damage": damage})

func _close_run(i: int) -> void:
	var run: Dictionary = _runs[i]
	if not run.is_empty() and (run.hits >= COMBO_HITS or run.damage >= COMBO_DAMAGE):
		_seg.events.append(run)
	_runs[i] = {}

func _close_runs() -> void:
	for i in _runs.size():
		_close_run(i)

# ---- 挑片段 ----

# 最多 MAX_CLIPS 段，照發生順序。每段：{seg, start, end, ko（frame，沒有是 -1）, final, title, score}
func clips() -> Array:
	var candidates: Array = []
	var longest := {}
	var hardest := {}
	var best_ult := {}
	for s in segments.size():
		for e in segments[s].events:
			match e.type:
				"ko":
					var label := "必殺 K.O." if e.ult else ("決勝 K.O." if e.final else "K.O.")
					candidates.append(_clip(s, e, label, 1000 if e.final else 400 + (100 if e.ult else 0), true))
				"comeback":
					candidates.append(_clip(s, e, "逆轉勝", 600))
				"combo":
					if e.hits >= COMBO_HITS and (longest.is_empty() or e.hits > longest.e.hits):
						longest = {"s": s, "e": e}
					if e.damage >= COMBO_DAMAGE and (hardest.is_empty() or e.damage > hardest.e.damage):
						hardest = {"s": s, "e": e}
				"ult":
					if best_ult.is_empty() or e.damage > best_ult.e.damage:
						best_ult = {"s": s, "e": e}
	if not longest.is_empty():
		candidates.append(_clip(longest.s, longest.e, "%d 連擊" % longest.e.hits, 300 + longest.e.hits * 10))
	if not hardest.is_empty():
		candidates.append(_clip(hardest.s, hardest.e, "%d 傷害連段" % hardest.e.damage, 250 + hardest.e.damage))
	if not best_ult.is_empty():
		candidates.append(_clip(best_ult.s, best_ult.e, "必殺命中", 200 + best_ult.e.damage))
	candidates.sort_custom(func(a, b): return a.score > b.score)
	var chosen: Array = []
	for c in candidates:
		if c.end <= c.start:
			continue
		var into := {}
		for other in chosen:
			if other.seg == c.seg and c.start < other.end and other.start < c.end:
				into = other
				break
		if into.is_empty():
			if chosen.size() < MAX_CLIPS:
				chosen.append(c)
			continue
		# 重疊：合併。合起來太長就只留分數高的那段
		var start: int = mini(into.start, c.start)
		var end: int = maxi(into.end, c.end)
		if end - start <= (KO_LEN if into.ko >= 0 or c.ko >= 0 else MAX_LEN):
			into.start = start
			into.end = end
		if c.event >= into.start and c.event <= into.end and into.labels.size() < 2 and not c.labels[0] in into.labels:
			# 「必殺 K.O.」已經講了必殺命中
			if not (c.labels[0] == "必殺命中" and into.labels[0] == "必殺 K.O."):
				into.labels.append(c.labels[0])
		if into.ko < 0:
			into.ko = c.ko
	chosen = chosen.filter(_verify)
	chosen.sort_custom(func(a, b): return a.seg < b.seg or a.seg == b.seg and a.start < b.start)
	for c in chosen:
		c.title = "・".join(PackedStringArray(c.labels))
	return chosen

func _clip(s: int, e: Dictionary, label: String, score: int, ko := false) -> Dictionary:
	var seg: Dictionary = segments[s]
	var has_final: bool = not seg.final.is_empty()
	var last: int = seg.end + (1 if has_final else 0)
	var floor_at: int = seg.base
	for f in seg.fights:  # 不從回合開始前的倒數播起
		if f <= e.start:
			floor_at = f
	var start: int
	var end: int
	if ko:
		start = maxi(e.at - KO_BEFORE, floor_at)
		end = mini(e.at + KO_AFTER, last)
	else:
		end = mini(e.at + 45, last)
		start = maxi(maxi(e.start - 60, end - MAX_LEN), floor_at)
	if end - start < MIN_LEN:
		start = maxi(end - MIN_LEN, floor_at)
		end = mini(start + MIN_LEN, last)
	return {"seg": s, "start": start, "end": end, "ko": e.at if ko else -1, "event": e.at,
		"final": ko and e.final, "labels": [label], "title": label, "score": score}

# 重算一遍，經過的定期狀態都要對得上；對不上的片段寧可不播
func _verify(c: Dictionary) -> bool:
	var seg: Dictionary = segments[c.seg]
	var end: int = mini(c.end, seg.end)
	var sim := rebuild(seg, c.start)
	for f in range(c.start, end):
		step_in(sim, seg, f)
		for k in seg.keys:
			if k.frame == f + 1 and k.sum != sim.checksum():
				return false
	return true

# ---- 重算 ----

# 這一段第 at 個 frame 的 sim
static func rebuild(seg: Dictionary, at: int) -> RefCounted:
	var key: Dictionary = seg.keys[0]
	for k in seg.keys:
		if k.frame <= at:
			key = k
	var state: Dictionary = bytes_to_var(key.state)
	var sim := Sim.new(state.chars if state.teams.is_empty() else state.teams)
	sim.load_state(state)
	for f in range(key.frame, at):
		step_in(sim, seg, f)
	return sim

# 把第 f 個 frame 的輸入套上去
static func step_in(sim: RefCounted, seg: Dictionary, f: int) -> void:
	var count: int = sim.fighters.size()
	sim.step(seg.inputs.slice((f - seg.base) * count, (f - seg.base + 1) * count))

# 紀錄目前占用的位元組（輸入和定期狀態；事件很小不算）
func memory_bytes() -> int:
	var total := 0
	for seg in segments:
		total += seg.inputs.size() + seg.final.size()
		for k in seg.keys:
			total += k.state.size()
	return total

func _sum_at(seg: Dictionary, at: int) -> int:
	return rebuild(seg, at).checksum()

func _sum(state: Dictionary) -> int:
	var sim := Sim.new(state.chars if state.teams.is_empty() else state.teams)
	sim.load_state(state)
	return sim.checksum()

func _copy(sim: RefCounted) -> RefCounted:
	var state: Dictionary = sim.save_state()
	var out := Sim.new(state.chars if state.teams.is_empty() else state.teams)
	out.load_state(state)
	return out
