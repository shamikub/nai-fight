# 量測觀戰對對戰 UDP 的影響：兩個客戶端每秒各送 60 個輸入，記錄到對手收到為止的時間。
# 伺服器要另外開（見 bench_spectate.py）。用法：-- 埠 秒數
extends SceneTree

const Net := preload("res://scripts/net.gd")
const Identity := preload("res://scripts/auth/identity.gd")

var nets := []
var sent := [{}, {}]   # frame -> 送出時間 us
var got := [2, 2]      # 各方已收到對手幾個 frame（前 2 個是輸入延遲）
var next := [2, 2]
var lat: Array[float] = []
var running := false

func _initialize() -> void:
	run.call_deferred()

func client(i: int, port: int) -> Node:
	var holder := Node.new()
	holder.name = "c%d" % i
	root.add_child(holder)
	set_multiplayer(SceneMultiplayer.new(), holder.get_path())
	var net := Net.new()
	net.name = "Net"
	var main := Node.new()  # 節點路徑要和真的伺服器一樣（Main/Net）
	main.name = "Main"
	holder.add_child(main)
	main.add_child(net)
	net.identity = Identity.open("")
	net.identity.set_nickname("量測%d" % i)
	net.inputs_received.connect(_on_inputs.bind(i))
	net.select_changed.connect(func(info):
		if info.has("serial") and not info.locked[info.side]:
			net.select_lock.rpc_id(1, info.serial))
	net.join("127.0.0.1", port)
	return net

func _on_inputs(first: int, bits: PackedByteArray, _has: int, _adv: int, i: int) -> void:
	var now := Time.get_ticks_usec()
	for frame in range(got[i], first + bits.size()):
		if sent[1 - i].has(frame):
			lat.append((now - sent[1 - i][frame]) / 1000.0)
	got[i] = maxi(got[i], first + bits.size())

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var port := int(args[0])
	# headless 預設每格睡 6.9ms，量測端要關掉，不然量到的是自己的輪詢間隔
	OS.low_processor_usage_mode = false
	OS.low_processor_usage_mode_sleep_usec = 100
	Engine.max_fps = 4000
	for i in 2:
		nets.append(client(i, port))
	for net in nets:
		while not net.online:
			await process_frame
	for net in nets:
		net.find_match.rpc_id(1, true)
	await create_timer(1.0).timeout
	var end := Time.get_ticks_msec() + int(args[1]) * 1000
	while Time.get_ticks_msec() < end:
		await physics_frame
		for i in 2:
			sent[i][next[i]] = Time.get_ticks_usec()
			# 和遊戲一樣帶最近幾格：只送一格的話，ENet 丟掉一包後面就全部接不上
			var first := maxi(2, next[i] - 7)
			var bits := PackedByteArray()
			bits.resize(next[i] - first + 1)
			nets[i].send_input.rpc_id(1, 0, first, bits, got[i], 0)
			nets[i].flush()
			next[i] += 1
	lat.sort()
	var n := lat.size()
	print("BENCH n=%d p50=%.2f p95=%.2f p99=%.2f max=%.2f" % [n, lat[n / 2], lat[n * 95 / 100], lat[n * 99 / 100], lat[n - 1]])
	quit(0 if n > 0 else 1)
