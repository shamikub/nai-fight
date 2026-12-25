# 打擊感：命中時畫面短暫停住，鏡頭往打擊點推一下。
# 只改畫面：對戰模擬、輸入和連線照常跑，停格結束就直接畫最新的狀態。
extends RefCounted

# 種類 -> [停格秒數, 鏡頭拉近比例, 順著出手方向推的距離]
const KINDS := {
	"block": [0.03, 0.0, 3.0],
	"light": [0.045, 0.01, 4.0],
	"heavy": [0.08, 0.04, 12.0],
	"ult": [0.1, 0.07, 16.0],
	"ko": [0.14, 0.09, 10.0],
}
const CHAIN_GAP := 0.25    # 這麼短的時間內又打中（連段、多段招）
const CHAIN_HOLD := 0.025  # 只停這麼久，才不會整個卡住

var hold := 0.0
var zoom := 0.0
var push := Vector2.ZERO
var focus := Vector2(640, 500)
var _fresh := false   # 打中的那一格還沒畫出來
var _since := 1.0

func reset() -> void:
	hold = 0.0
	zoom = 0.0
	push = Vector2.ZERO
	_fresh = false
	_since = 1.0

# at：打擊點（遊戲像素）；dir：出手方向 ±1
func hit(kind: String, at: Vector2, dir: float) -> void:
	var k: Array = KINDS[kind]
	var stop: float = k[0]
	if _since < CHAIN_GAP and kind != "ko":
		stop = minf(stop, CHAIN_HOLD)
	hold = maxf(hold, stop)
	_fresh = true
	_since = 0.0
	if k[1] >= zoom:  # 同一瞬間有兩下時取重的
		zoom = k[1]
		push = Vector2(dir * k[2], 0)
		focus = at

# 每個畫面呼叫一次；回傳 true 表示這一格停住，不要重畫角色
func update(delta: float) -> bool:
	_since += delta
	if _fresh:  # 先讓打中的姿勢畫出來
		_fresh = false
		return false
	if hold > 0.0:
		hold -= delta
		return true
	zoom *= exp(-delta * 9.0)
	push *= exp(-delta * 14.0)
	return false

# 疊在原本的鏡頭上：以打擊點在螢幕上的位置為中心放大，再順著出手方向推
func apply(camera: Node2D) -> void:
	var pivot := camera.position + focus * camera.scale
	var s := 1.0 + zoom
	camera.position = pivot + (camera.position - pivot) * s + push
	camera.scale *= s
