# 伺服器負載量測的玩家端：一個程序扮演好幾場的雙方，每人每秒送 60 個輸入，記錄到對手收到為止的時間。
# 由 bench_load.py 啟動（會開好幾個程序分攤，量測端才不會自己變成瓶頸）。
# 用法：-- 埠 WebSocket埠（0 = 全部走 UDP） 第幾場開始 幾場 秒數 工作資料夾
extends SceneTree

const Net := preload("res://scripts/net.gd")
const Sim := preload("res://scripts/sim.gd")
const Identity := preload("res://scripts/auth/identity.gd")
const TICK_US := 1000000.0 / 60.0
const BUCKET := 0.1  # ms

class Player:
	var net: Node
	var foe: Player
	var host := false     # 由這一方邀請
	var mode := "solo"
	var me := {}
	var fighting := false
	var asked := 0
	var due := 0.0        # 下一個輸入的時間
	var sent := {}        # frame -> 送出時間 us
	var bits := PackedByteArray()
	var got := 0          # 已收到對手幾個 frame
	var held := 0

var players: Array[Player] = []
var lat := {}             # 第幾格（BUCKET ms） -> 次數
var worst := 0.0
var ended := 0
var refused := 0
var running := false
var rng := RandomNumberGenerator.new()

func _initialize() -> void:
	run.call_deferred()

func add(i: int, args: PackedStringArray) -> Player:
	var p := Player.new()
	var holder := Node.new()
	holder.name = "c%d" % i
	root.add_child(holder)
	set_multiplayer(SceneMultiplayer.new(), holder.get_path())
	var main := Node.new()  # 節點路徑要和真的伺服器一樣（Main/Net）
	main.name = "Main"
	holder.add_child(main)
	p.net = Net.new()
	p.net.name = "Net"
	main.add_child(p.net)
	# 產生金鑰很慢，存起來下次重用
	var dir := args[5].path_join("keys/%d" % i)
	DirAccess.make_dir_recursive_absolute(dir)
	p.net.identity = Identity.open(dir)
	if p.net.identity.user.is_empty():
		p.net.identity.register("量測%d" % i, "test-password", "")
	p.net.identity.key()
	p.net.character = Sim.CHARS[i % Sim.CHARS.size()]  # 八隻角色輪流
	p.host = i % 2 == 0
	p.mode = "duo" if (i / 2) % 4 == 3 else "solo"     # 四場有一場雙人換角
	p.net.lobby_changed.connect(func(_list, me): p.me = me)
	p.net.match_started.connect(func(_side, _chars, _stage, _items): _begin(p))
	p.net.select_changed.connect(func(info):
		if info.has("serial") and not info.locked[info.side]:
			p.net.select_lock.rpc_id(1, info.serial))
	p.net.match_ended.connect(func(_w, _r, _s):
		p.fighting = false
		if running:
			ended += 1)
	p.net.inputs_received.connect(_on_inputs.bind(p))
	p.net.refused.connect(func(_t): refused += 1)
	return p

func _begin(p: Player) -> void:
	p.sent = {}
	p.bits = PackedByteArray([0, 0])  # 前 2 個 frame 是輸入延遲
	p.got = 2
	p.due = Time.get_ticks_usec() + rng.randf() * TICK_US  # 真實玩家不會同時送
	p.fighting = true

func _on_inputs(_seat: int, first: int, bits: PackedByteArray, _has: int, _adv: int, p: Player) -> void:
	var now := Time.get_ticks_usec()
	for frame in range(p.got, first + bits.size()):
		if p.foe.sent.has(frame):
			if running:
				var ms: float = (now - p.foe.sent[frame]) / 1000.0
				worst = maxf(worst, ms)
				var k := int(ms / BUCKET)
				lat[k] = lat.get(k, 0) + 1
			p.foe.sent.erase(frame)
	p.got = maxi(p.got, first + bits.size())

func _send(p: Player) -> void:
	# 所有按鍵都會用到（含技能、必殺、換人），格擋多一點才不會太快打完
	if rng.randi_range(0, 11) == 0:
		p.held = [0, 1, 2, 4, 8, 8, 8, 16, 32, 64, Sim.SK1, Sim.SK2, Sim.ULT, Sim.SWAP][rng.randi_range(0, 13)]
	var next := p.bits.size()
	p.sent[next] = Time.get_ticks_usec()
	p.bits.append(p.held)
	var first := maxi(0, next - 7)
	p.net.send_input.rpc_id(1, 0, first, p.bits.slice(first), PackedInt32Array([p.got, p.got]), PackedInt32Array([0, 0]))
	p.net.flush()
	if next % 30 == 0:
		# 和真的手機一樣每 30 frame 回報一次；這裡沒有跑模擬，用不會被比對的 frame 編號
		p.net.report_checksum.rpc_id(1, next + 1, 0)

func _step_all() -> void:
	var now := Time.get_ticks_usec()
	for p in players:
		if p.fighting:
			if p.due <= now:
				p.due = maxf(p.due + TICK_US, now - 5 * TICK_US)
				_send(p)
		elif p.me.is_empty() or now < p.asked:
			continue
		elif p.host and p.me.invite.is_empty() and not p.foe.me.is_empty() and not p.foe.fighting:
			p.asked = now + 1000000
			p.net.invite_player.rpc_id(1, p.foe.me.id, p.mode)
		elif not p.host and not p.me.invite.is_empty():
			p.asked = now + 1000000
			p.net.answer_invite.rpc_id(1, p.me.invite.serial, true)

func run() -> void:
	var args := OS.get_cmdline_user_args()
	# headless 預設每格睡 6.9ms，量測端要關掉，不然量到的是自己的輪詢間隔
	OS.low_processor_usage_mode = false
	OS.low_processor_usage_mode_sleep_usec = 100
	Engine.max_fps = 4000
	var from := int(args[2]) * 2
	var count := int(args[3]) * 2
	rng.seed = 5 + from
	for i in count:
		players.append(add(from + i, args))
	for i in count:
		players[i].foe = players[i ^ 1]
	for i in count:
		# 每一場都是手機（UDP）對瀏覽器（WebSocket）
		if int(args[1]) > 0 and i % 2 == 1:
			players[i].net.join("ws://127.0.0.1:%s" % args[1], 0)
		else:
			players[i].net.join("127.0.0.1", int(args[0]))
		await process_frame
	var deadline := Time.get_ticks_msec() + 25000
	while not players.all(func(p): return p.fighting) and Time.get_ticks_msec() < deadline:
		_step_all()
		await process_frame
	print("BENCH ready fighting=%d refused=%d" % [players.filter(func(p): return p.fighting).size(), refused])
	while not FileAccess.file_exists(args[5].path_join("go")):  # 等其他程序也都開打
		_step_all()
		await process_frame
	running = true
	var end := Time.get_ticks_msec() + int(args[4]) * 1000
	while Time.get_ticks_msec() < end:
		_step_all()
		await process_frame
	print("BENCH result " + JSON.stringify({"lat": lat, "max": worst, "ended": ended, "refused": refused}))
	quit()
