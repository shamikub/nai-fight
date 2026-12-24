# 伺服器負載統計：環境變數 NAIJIA_STATS=秒數 時，每隔這麼久印一行 "load {…}"（JSON）。沒設就不量。
extends RefCounted

var every_ms := 0
var step_us := 0          # 模擬總耗時
var step_max_us := 0
var steps := 0
var loop_max_us := 0      # 主迴圈最久一圈
var _last_loop := 0
var _next := 0

func _init() -> void:
	every_ms = int(OS.get_environment("NAIJIA_STATS").to_float() * 1000)

func on() -> bool:
	return every_ms > 0

func simulated(us: int, count: int) -> void:
	if count > 0:
		steps += count
		step_us += us
		step_max_us = maxi(step_max_us, us / count)

# 主迴圈每圈呼叫一次
func loop(peer: MultiplayerPeer, players: int, matches: int) -> void:
	var now := Time.get_ticks_usec()
	if _last_loop > 0:
		loop_max_us = maxi(loop_max_us, now - _last_loop)
	_last_loop = now
	if now < _next:
		return
	var line := {"players": players, "matches": matches, "steps": steps, "step_us": step_us,
		"step_max_us": step_max_us, "loop_max_ms": loop_max_us / 1000.0}
	line.merge(_traffic(peer))
	if _next > 0:
		print("load " + JSON.stringify(line))
	_next = now + every_ms * 1000
	steps = 0
	step_us = 0
	step_max_us = 0
	loop_max_us = 0

# 上次之後收送的封包（UDP 封包；WebSocket 是訊息數）與 KB
func _traffic(peer: MultiplayerPeer) -> Dictionary:
	var enet: ENetMultiplayerPeer = peer if peer is ENetMultiplayerPeer else peer.enet
	var out := {
		"rx": int(enet.host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_PACKETS)),
		"tx": int(enet.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_PACKETS)),
		"rx_kb": enet.host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA) / 1024.0,
		"tx_kb": enet.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA) / 1024.0}
	if peer != enet:
		out.rx += peer.ws_rx
		out.tx += peer.ws_tx
		out.rx_kb += peer.ws_rx_bytes / 1024.0
		out.tx_kb += peer.ws_tx_bytes / 1024.0
		peer.ws_rx = 0
		peer.ws_tx = 0
		peer.ws_rx_bytes = 0
		peer.ws_tx_bytes = 0
	return out
