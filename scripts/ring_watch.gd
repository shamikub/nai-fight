# 排隊中看擂台：拿到某一刻的完整狀態，之後用伺服器確定的雙方按鍵在手機上重算。不碰畫面。
extends RefCounted

const Sim := preload("res://scripts/sim.gd")
const BUFFER := 8      # 落後這麼多 frame 以內照正常速度播，多了就加快追上
const MAX_STEPS := 8

var id := 0
var chars := []
var names := []
var stage := 0
var sim: RefCounted
var hold := []         # 暫停中 [斷線的人（bit 0/1）, 剩幾毫秒]，恢復倒數 [0, 剩幾毫秒]
var winner := -2       # 打完且畫面也播到結尾才不是 -2
var reason := ""
var frame := 0
var _inputs := [PackedByteArray(), PackedByteArray()]  # 從 frame 開始還沒播的
var _result := {}
var _held := 0         # 收到 hold 之後過了幾個 tick

func _init(info: Dictionary) -> void:
	id = info.id
	chars = info.chars
	names = info.names
	stage = info.stage
	frame = info.frame
	sim = Sim.new(chars)
	sim.load_state(info.state)

# first 接不上（不該發生，訊息照順序送達）就整段不收
func feed(first: int, a: PackedByteArray, b: PackedByteArray, paused: Array) -> void:
	hold = paused
	_held = 0
	if first == frame + _inputs[0].size() and a.size() == b.size():
		_inputs[0].append_array(a)
		_inputs[1].append_array(b)

func finish(who: int, why: String, state: Dictionary) -> void:
	_result = {"winner": who, "reason": why, "state": state}

# 每個 physics tick 呼叫一次；畫面有變動回傳 true
func tick() -> bool:
	_held += 1
	if _held > 30:  # 一陣子沒有新的暫停訊息：已經恢復了
		hold = []
	var left: int = _inputs[0].size()
	var steps := mini(left, 1 + maxi(left - BUFFER, 0) / 4)
	steps = mini(steps, MAX_STEPS)
	for k in steps:
		var both: Array[int] = [_inputs[0][k], _inputs[1][k]]
		sim.step(both)
		frame += 1
	if steps > 0:
		_inputs[0] = _inputs[0].slice(steps)
		_inputs[1] = _inputs[1].slice(steps)
	if winner == -2 and not _result.is_empty() and _inputs[0].is_empty():
		if not _result.state.is_empty():  # 最後畫面以伺服器為準
			sim.load_state(_result.state)
		winner = _result.winner
		reason = _result.reason
		hold = []
		return true
	return steps > 0
