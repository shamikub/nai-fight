# 播一段精彩片段：每個 tick 決定要不要往前一格。用 sim 重算，不碰畫面。
extends RefCounted

const Recorder := preload("res://scripts/replay/recorder.gd")

const SLOW_BEFORE := 12   # K.O. 前後這幾格放慢
const SLOW_AFTER := 30
const SLOW := 3           # 慢幾倍
const HOLD := 30          # 播完停住幾個 tick

var sim: RefCounted
var frame := 0            # sim 目前是第幾個 frame
var done := false
var _seg: Dictionary
var _clip: Dictionary
var _wait := 0
var _hold := HOLD

func _init(segment: Dictionary, clip: Dictionary) -> void:
	_seg = segment
	_clip = clip
	frame = clip.start
	sim = Recorder.rebuild(segment, clip.start)

func slow() -> bool:
	return _clip.ko >= 0 and frame >= _clip.ko - SLOW_BEFORE and frame < _clip.ko + SLOW_AFTER

# 每個 tick 呼叫一次。回傳 true 代表狀態變了，要重畫
func tick() -> bool:
	if _wait > 0:
		_wait -= 1
		return false
	if frame >= _clip.end:
		_hold -= 1
		done = _hold <= 0
		return false
	if frame < _seg.end:
		Recorder.step_in(sim, _seg, frame)
	else:  # 伺服器的最後一格
		sim.load_state(bytes_to_var(_seg.final))
	frame += 1
	if slow():
		_wait = SLOW - 1
	return true
