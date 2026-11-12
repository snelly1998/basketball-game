class_name NetGame
extends Node
## Online play. One machine hosts and runs the real match; everyone else
## sends their InputFrame and draws the snapshots that come back. Players can
## join and leave at any time, and the CPU plays every spot nobody holds.
##
## The transport is whatever MultiplayerPeer `host()` and `join()` create
## (ENet here), so another one, such as WebRTC or Steam, can replace it
## without touching anything else.

signal joined(info: Dictionary)      # this machine got into a game
signal left(reason: String)          # this machine lost or failed its connection
signal peers_changed

const PORT := 24601
const BEACON_PORT := 24602
const MAX_PEERS := 9
const SNAP_EVERY := 2                # ticks between snapshots (30 a second)
const FORWARD := ["sfx", "cut", "score", "block", "steal", "green", "celebrate"]

var is_host := false
var is_client := false
var m: Match                         # host: the match being played
var info := {}                       # host: what a joiner needs to set up its screen
var peer_team := {}                  # host: peer id -> team
var snap := PackedByteArray()        # client: newest snapshot
var snap_n := 0
var events: Array = []               # client: events waiting to be played
var found := {}                      # games seen on the local network: ip -> {port, n, t}
var inputs_rx := 0
var _udp: PacketPeerUDP
var _listen: PacketPeerUDP
var _beacon_t := 0.0
var _tick := 0


func _ready() -> void:
	multiplayer.peer_disconnected.connect(_on_peer_gone)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func() -> void: _drop("Could not connect"))
	multiplayer.server_disconnected.connect(func() -> void: _drop("The host left the game"))


# ------------------------------------------------------------- hosting
func host(match_: Match, info_: Dictionary, port := PORT) -> bool:
	leave()
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(port, MAX_PEERS) != OK:
		return false
	multiplayer.multiplayer_peer = peer
	is_host = true
	info = info_
	info["port"] = port
	set_match(match_)
	_udp = PacketPeerUDP.new()
	_udp.set_broadcast_enabled(true)
	_udp.set_dest_address("255.255.255.255", BEACON_PORT)
	return true


## A new match on the host: everyone who is connected keeps a seat.
func set_match(match_: Match) -> void:
	m = match_
	for id in peer_team:
		m.add_seat(id, peer_team[id])
		var d := info.duplicate()
		d["team"] = peer_team[id]
		s_welcome.rpc_id(id, d)


func players_online() -> int:
	return peer_team.size() + 1


## Call on the host after every match tick, before its events are cleared.
func after_tick() -> void:
	if not is_host or peer_team.is_empty():
		return
	var list: Array = []
	for e in m.events:
		if FORWARD.has(e["t"]):
			list.append(e)
	if not list.is_empty():
		s_events.rpc(list)
	_tick += 1
	if _tick % SNAP_EVERY == 0:
		var c := NetSnap.common(m)
		for id in peer_team:
			var bytes := c.duplicate()
			bytes.append_array(NetSnap.tail(m, m.seat(id)))
			s_snap.rpc_id(id, bytes)


func _on_peer_gone(id: int) -> void:
	if is_host and peer_team.has(id):
		peer_team.erase(id)
		if m != null:
			m.remove_seat(id)
		peers_changed.emit()


# ------------------------------------------------------------- joining
func join(addr: String, side: int, port := PORT) -> bool:
	leave()
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(addr, port) != OK:
		return false
	multiplayer.multiplayer_peer = peer
	is_client = true
	_side = side
	return true


var _side := 0


func _on_connected() -> void:
	c_hello.rpc_id(1, _side)


func send_input(f: InputFrame) -> void:
	if is_client and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		c_input.rpc_id(1, NetSnap.pack_input(f))


func _drop(reason: String) -> void:
	if is_client:
		leave()
		left.emit(reason)


func leave() -> void:
	if is_host or is_client:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	is_host = false
	is_client = false
	peer_team.clear()
	events.clear()
	snap = PackedByteArray()
	snap_n = 0
	m = null
	if _udp != null:
		_udp.close()
		_udp = null


# ------------------------------------------------------------- messages
@rpc("any_peer", "call_remote", "reliable")
func c_hello(side: int) -> void:
	if not is_host:
		return
	var id := multiplayer.get_remote_sender_id()
	var team := clampi(side, 0, 1)
	var n := [1, 0]          # the host plays on team 0
	for t in peer_team.values():
		n[t] += 1
	if n[team] >= 5:
		team = 1 - team
	peer_team[id] = team
	m.add_seat(id, team)
	var d := info.duplicate()
	d["team"] = team
	s_welcome.rpc_id(id, d)
	peers_changed.emit()


@rpc("authority", "call_remote", "reliable")
func s_welcome(d: Dictionary) -> void:
	joined.emit(d)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func c_input(bytes: PackedByteArray) -> void:
	if not is_host or m == null:
		return
	var st := m.seat(multiplayer.get_remote_sender_id())
	if st != null:
		NetSnap.unpack_input(st.inp, bytes)
		inputs_rx += 1


@rpc("authority", "call_remote", "unreliable_ordered")
func s_snap(bytes: PackedByteArray) -> void:
	snap = bytes
	snap_n += 1


@rpc("authority", "call_remote", "reliable")
func s_events(list: Array) -> void:
	events.append_array(list)


# ------------------------------------------------------------- finding games on the local network
func listen_lan(on: bool) -> void:
	if on and _listen == null:
		_listen = PacketPeerUDP.new()
		if _listen.bind(BEACON_PORT) != OK:
			_listen = null
	elif not on and _listen != null:
		_listen.close()
		_listen = null
		found.clear()


func _process(dt: float) -> void:
	if is_host and _udp != null:
		_beacon_t -= dt
		if _beacon_t <= 0.0:
			_beacon_t = 1.0
			_udp.put_packet(("stickball %d %d" % [int(info.get("port", PORT)), players_online()]).to_utf8_buffer())
	if _listen != null:
		var now := Time.get_ticks_msec() / 1000.0
		while _listen.get_available_packet_count() > 0:
			var parts := _listen.get_packet().get_string_from_utf8().split(" ")
			var ip := _listen.get_packet_ip()
			if parts.size() == 3 and parts[0] == "stickball" and ip != "":
				found[ip] = {"port": int(parts[1]), "n": int(parts[2]), "t": now}
		for ip in found.keys():
			if now - float(found[ip]["t"]) > 3.5:
				found.erase(ip)


## This machine's addresses on the local network, for telling friends.
static func local_addresses() -> Array[String]:
	var out: Array[String] = []
	for a in IP.get_local_addresses():
		if a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254."):
			out.append(a)
	return out
