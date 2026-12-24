# 伺服器負載量測：N 場同時對戰（2N 個客戶端），每個每秒送 60 個輸入，記錄到對手收到為止的時間。
# 伺服器要另外開（見 bench_load.py）。用法：-- 埠 秒數 場數
extends SceneTree

const Net := preload("res://scripts/net.gd")
const Identity := preload("res://scripts/auth/identity.gd")

var nets := []
var sent := []         # frame -> 送出時間 us
var got := []          # 各方已收到對手幾個 frame（前 2 個是輸入延遲）
var next := []
var bits := []         # 各方送過的輸入
var foe := []          # 對手是第幾個客戶端
var ended := 0
var rng := RandomNumberGenerator.new()
var lat: Array[float] = []
var running := false

func _initialize() -> void:
	run.call_deferred()

func client(i: int, identity: RefCounted) -> Node:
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
	net.identity = identity
	net.inputs_received.connect(_on_inputs.bind(i))
	net.match_ended.connect(func(_w, _r, _s): ended += 1)
	return net

func _on_inputs(first: int, got_bits: PackedByteArray, _has: int, _adv: int, i: int) -> void:
	var now := Time.get_ticks_usec()
	var j: int = foe[i]
	for frame in range(got[i], first + got_bits.size()):
		if running and sent[j].has(frame):
			lat.append((now - sent[j][frame]) / 1000.0)
	got[i] = maxi(got[i], first + got_bits.size())

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var port := int(args[0])
	# headless 預設每格睡 6.9ms，量測端要關掉，不然量到的是自己的輪詢間隔
	OS.low_processor_usage_mode = false
	OS.low_processor_usage_mode_sleep_usec = 100
	Engine.max_fps = 4000
	rng.seed = 5
	var count := int(args[2]) * 2
	for i in count:
		sent.append({})
		got.append(2)
		next.append(2)
		bits.append(PackedByteArray([0, 0]))
		foe.append(i ^ 1)
	# 產生金鑰很慢，全部做完才連線，不然先連上的會在等待中斷線
	var ids := []
	for i in count:
		ids.append(Identity.open(""))
		ids[i].set_nickname("量測%d" % i)
		ids[i].key()
	print("BENCH keys %d ms" % Time.get_ticks_msec())
	for i in count:
		nets.append(client(i, ids[i]))
		nets[i].join("127.0.0.1", port)
		await process_frame
	for net in nets:
		while not net.online:
			await process_frame
	print("BENCH online %d ms" % Time.get_ticks_msec())
	# 一對一對排：兩個都進了佇列、配成一場，才排下一對
	for i in count:
		nets[i].find_match.rpc_id(1, true)
		if i % 2 == 1:
			await create_timer(0.15).timeout
	await create_timer(2.0).timeout  # 等開場倒數
	print("BENCH start")
	var end := Time.get_ticks_msec() + int(args[1]) * 1000
	var held := []
	held.resize(count)
	held.fill(0)
	running = true
	while Time.get_ticks_msec() < end:
		await physics_frame
		for i in count:
			# 走動、格擋、偶爾出招，讓模擬有事做又不會很快打完
			if rng.randi_range(0, 11) == 0:
				held[i] = [0, 1, 2, 4, 8, 8, 16, 32, 64][rng.randi_range(0, 8)]
			sent[i][next[i]] = Time.get_ticks_usec()
			bits[i].append(held[i])
			var first := maxi(0, next[i] - 7)
			nets[i].send_input.rpc_id(1, first, bits[i].slice(first), got[i], 0)
			nets[i].flush()
			next[i] += 1
	lat.sort()
	var n := lat.size()
	print("BENCH n=%d p50=%.2f p95=%.2f p99=%.2f max=%.2f ended=%d" % [n, lat[n / 2], lat[n * 95 / 100], lat[n * 99 / 100], lat[n - 1], ended])
	quit(0 if n > 0 else 1)
