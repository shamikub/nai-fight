# 連線層：伺服器負責配對與判定，手機端只送按鍵、收畫面狀態。
extends Node

const Sim := preload("res://scripts/sim.gd")
const DEFAULT_PORT := 7777
const PROTOCOL := 1

signal status(text: String)
signal match_started(side: int)
signal state_received(state: Dictionary)
signal match_ended(winner: int, reason: String)
signal connection_lost(text: String)

var waiting := 0          # 伺服器：等待配對的 peer id（0 = 沒有人）
var matches := {}         # 伺服器：peer id -> match

func start_server(port: int) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, 64)
	if err != OK:
		return err
	multiplayer.server_relay = false  # 玩家之間不需要知道彼此
	multiplayer.multiplayer_peer = peer
	multiplayer.peer_disconnected.connect(_on_peer_left)
	print("server listening on udp %d" % port)
	return OK

func join(address: String, port: int) -> Error:
	leave()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	return OK

func leave() -> void:
	for pair in [[multiplayer.connected_to_server, _on_connected], [multiplayer.connection_failed, _on_failed],
			[multiplayer.server_disconnected, _on_server_gone]]:
		if pair[0].is_connected(pair[1]):
			pair[0].disconnect(pair[1])
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()

func _on_connected() -> void:
	status.emit("已連上伺服器，等待對手…")
	find_match.rpc_id(1, PROTOCOL)

func _on_failed() -> void:
	leave()
	connection_lost.emit("連不上伺服器，請確認位址和防火牆")

func _on_server_gone() -> void:
	leave()
	connection_lost.emit("和伺服器的連線中斷")

# ---- 伺服器 ----

@rpc("any_peer", "call_remote", "reliable")
func find_match(version: int) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if version != PROTOCOL:
		ended.rpc_id(id, -1, "版本不符，請更新 App")
		return
	if matches.has(id) or waiting == id:
		return
	if waiting == 0:
		waiting = id
		return
	var m := {"sim": Sim.new(), "peers": [waiting, id], "latch": [0, 0], "held": [0, 0]}
	waiting = 0
	for side in 2:
		matches[m.peers[side]] = m
		started.rpc_id(m.peers[side], side)
	print("match start %s" % [m.peers])

@rpc("any_peer", "call_remote", "unreliable_ordered")
func send_input(bits: int) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if not matches.has(id):
		return
	var m: Dictionary = matches[id]
	var side: int = m.peers.find(id)
	m.held[side] = bits & Sim.INPUT_MASK
	m.latch[side] |= m.held[side]  # 兩個 tick 之間的短按不能漏掉

func _physics_process(_delta: float) -> void:
	if matches.is_empty() or not multiplayer.is_server():
		return
	var done := []
	for m in matches.values():
		if m in done:
			continue
		done.append(m)
		m.sim.step(m.latch)
		m.latch = m.held.duplicate()
		var snap: Dictionary = m.sim.snapshot()
		for id in m.peers:
			state.rpc_id(id, snap)
		if m.sim.winner != -2:
			_finish(m, m.sim.winner, "")

func _finish(m: Dictionary, winner: int, reason: String, gone := 0) -> void:
	for id in m.peers:
		matches.erase(id)
		if id != gone:
			ended.rpc_id(id, winner, reason)
	print("match end winner=%d %s" % [winner, reason])

func _on_peer_left(id: int) -> void:
	if waiting == id:
		waiting = 0
	if matches.has(id):
		var m: Dictionary = matches[id]
		_finish(m, 1 - m.peers.find(id), "對手離線", id)

# ---- 手機端 ----

@rpc("authority", "call_remote", "reliable")
func started(side: int) -> void:
	match_started.emit(side)

@rpc("authority", "call_remote", "unreliable_ordered")
func state(snap: Dictionary) -> void:
	state_received.emit(snap)

@rpc("authority", "call_remote", "reliable")
func ended(winner: int, reason: String) -> void:
	match_ended.emit(winner, reason)
