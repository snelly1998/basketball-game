class_name NetGame
extends Node
## Online play. One machine hosts and runs the real match; everyone else
## sends their InputFrame and draws the snapshots that come back. Friends
## gather in a lobby (name, team, position), the host starts the game, and
## people can still join and leave while it runs. The CPU plays every spot
## nobody holds.
##
## The transport is whatever MultiplayerPeer `host()` and `join()` create
## (ENet here), so another one, such as WebRTC or Steam, can replace it
## without touching anything else.
##
## What keeps it smooth over the internet:
## - Snapshots carry their tick and wait in a small buffer, so the screen
##   blends between two real snapshots a few ticks behind the newest one.
##   The buffer grows by itself when packets arrive unevenly.
## - Every input packet repeats the last few frames, and the host plays them
##   one per tick, so a lost or late packet loses no button press.
## - The shot meter is judged on what the shooter saw: the release carries
##   the meter time on their screen and the host allows for their lag.
## - A silent connection is dropped after about 6 seconds, and a join that
##   finds nobody gives up after 7.

signal joined(info: Dictionary)      # client: the host started a match (or one was running)
signal lobby                         # client: in the host's lobby, waiting for the start
signal left(reason: String)          # client: lost or failed the connection
signal peers_changed                 # host: somebody joined or left
signal roster_changed                # anyone: names, teams or pings changed

const VERSION := 2                   # bump when the messages change; older games are told to update
const PORT := 24601
const BEACON_PORT := 24602
const MAX_PEERS := 9
const SNAP_EVERY := 2                # ticks between snapshots (30 a second)
const FORWARD := ["sfx", "cut", "score", "block", "steal", "green", "celebrate"]
const JOIN_TIMEOUT := 7.0
const REDUNDANCY := 4                # frames repeated in every input packet
const POSITIONS := ["ANY", "PG", "SG", "SF", "PF", "C"]

var is_host := false
var is_client := false
var started := false                 # a match is being played
var m: Match                         # host: the match being played
var info := {}                       # host: what a joiner needs to set up its screen
var roster := {}                     # peer id -> {name, team, lock, ping}; the host is 1
var my_id := 0
var my_name := "PLAYER"
var want_team := 0
var want_lock := -1
var port := PORT
var lag_comp := true                 # host: judge remote shots on what the shooter saw

# client
var buf: Array = []                  # snapshots [tick, bytes], oldest first
var events: Array = []               # events waiting for their tick
var render_tick := -1.0              # the moment of the match on screen (fractional)
var delay := 4.0                     # ticks the screen stays behind the newest snapshot
var underruns := 0                   # times the screen caught up with the newest snapshot
var snaps_rx := 0
var ping_ms := 0
var _jitter := 0.0
var _extra := 0.0
var _last_arrival := -1.0
var _join_t := -1.0
var _addr := ""

# host
var inputs_rx := 0
var _q := {}                         # peer id -> Array of InputFrame waiting
var _last_seq := {}
var _lag := {}                       # peer id -> ticks that peer sees behind us
var _roster_t := 0.0

# input sending (client)
var _seq := 0
var _hist: Array = []

# finding games and opening the router
var found := {}                      # games seen on the local network: ip -> {port, n, name, t}
var upnp_state := ""                 # "", "trying", "open", "failed"
var public_ip := ""
var _udp: PacketPeerUDP
var _listen: PacketPeerUDP
var _beacon_t := 0.0
var _tick := 0
var _upnp: UPNP
var _upnp_thread: Thread
var _upnp_mapped := 0


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_gone)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func() -> void: _drop("No game answered at %s. Check the address, and that the host's game is open." % _addr))
	multiplayer.server_disconnected.connect(func() -> void: _drop("Lost the connection to the host (they left, or the network dropped)."))


func _exit_tree() -> void:
	leave()
	if _upnp_thread != null:
		_upnp_thread.wait_to_finish()
		_upnp_thread = null


# ------------------------------------------------------------- hosting
## Open a game for friends to join. Nothing is played until `start`.
func host(port_ := PORT, open_router := true) -> bool:
	leave()
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(port_, MAX_PEERS) != OK:
		return false
	multiplayer.multiplayer_peer = peer
	is_host = true
	port = port_
	my_id = 1
	roster = {1: {"name": my_name, "team": want_team, "lock": want_lock, "ping": 0}}
	_udp = PacketPeerUDP.new()
	_udp.set_broadcast_enabled(true)
	_udp.set_dest_address("255.255.255.255", BEACON_PORT)
	if open_router:
		_open_router()
	roster_changed.emit()
	return true


## Start (or restart) a match. Everyone in the lobby gets a seat.
func start(match_: Match, info_: Dictionary) -> void:
	m = match_
	info = info_
	info["port"] = port
	started = true
	_q.clear()
	_last_seq.clear()
	for id in roster:
		if id != 1:
			_seat(id)
			s_start.rpc_id(id, _info_for(id))


## Back to the lobby: the match ends, everyone stays connected.
func stop() -> void:
	if not is_host:
		return
	started = false
	m = null
	s_lobby.rpc()


## Kept for older callers: a new match on the host.
func set_match(match_: Match) -> void:
	start(match_, info)


func players_online() -> int:
	return roster.size() if is_host else maxi(roster.size(), 1)


## The host changes its own team or position.
func set_mine(team: int, lock: int) -> void:
	want_team = team
	want_lock = lock
	if is_host:
		_set_player(1, team, lock)
	elif is_client and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		c_set.rpc_id(1, team, lock)


func _info_for(id: int) -> Dictionary:
	var d := info.duplicate()
	d["team"] = int(roster[id]["team"])
	d["lock"] = int(roster[id]["lock"])
	return d


func _seat(id: int) -> void:
	if m == null or id == 1:
		return
	var st := m.add_seat(id, int(roster[id]["team"]))
	st.lock = int(roster[id]["lock"])


## Puts a person on a team (moving them if it is full) and a position
## (dropping it if a teammate already has it).
func _set_player(id: int, team: int, lock: int) -> void:
	team = clampi(team, 0, 1)
	var n := [0, 0]
	for o in roster:
		if o != id:
			n[int(roster[o]["team"])] += 1
	if n[team] >= 5:
		team = 1 - team
	lock = clampi(lock, -1, 4)
	for o in roster:
		if o != id and int(roster[o]["team"]) == team and int(roster[o]["lock"]) == lock:
			lock = -1
	roster[id]["team"] = team
	roster[id]["lock"] = lock
	if id == 1:
		want_team = team
		want_lock = lock
	elif started:
		_seat(id)
		s_team.rpc_id(id, team, lock)
	_send_roster()


func _send_roster() -> void:
	if is_host:
		s_roster.rpc(roster)
		roster_changed.emit()


## Call on the host before every match tick: hands each remote seat its next input.
func feed_inputs() -> void:
	if not is_host or m == null:
		return
	for id in _q:
		var st := m.seat(id)
		var q: Array = _q[id]
		if st == null or q.is_empty():
			continue
		# a backlog (packets that came in a bunch) is played faster, never dropped
		while q.size() > 3:
			_merge(q[0], q[1])
			q.pop_front()
		var f: InputFrame = q.pop_front()
		st.inp.copy_from(f)
		st.inp.lag = clampf(float(_lag.get(id, 0)) * Match.DT, 0.0, 0.40) if lag_comp else 0.0
		if not lag_comp:
			st.inp.rel_st = -1.0


## Folds frame `a` into the next frame `b` so no tap is lost.
static func _merge(a: InputFrame, b: InputFrame) -> void:
	b.pass_btn = b.pass_btn or a.pass_btn
	b.jump = b.jump or a.jump
	b.steal = b.steal or a.steal
	b.switch_btn = b.switch_btn or a.switch_btn
	b.screen = b.screen or a.screen
	b.celebrate = maxi(a.celebrate, b.celebrate)
	if b.rel_st < 0.0:
		b.rel_st = a.rel_st


## Call on the host after every match tick, before its events are cleared.
func after_tick() -> void:
	if not is_host or m == null or roster.size() < 2:
		return
	var list: Array = []
	for e in m.events:
		if FORWARD.has(e["t"]):
			var e2: Dictionary = e.duplicate()
			e2["k"] = m.tick_n
			list.append(e2)
	if not list.is_empty():
		s_events.rpc(list)
	_tick += 1
	if _tick % SNAP_EVERY == 0:
		var c := NetSnap.common(m)
		for id in roster:
			if id == 1:
				continue
			var bytes := c.duplicate()
			bytes.append_array(NetSnap.tail(m, m.seat(id)))
			s_snap.rpc_id(id, bytes)


func _on_peer_connected(id: int) -> void:
	if is_host:
		var ep := _enet_peer(id)
		if ep != null:
			ep.set_timeout(32, 3000, 6000)


func _on_peer_gone(id: int) -> void:
	if is_host and roster.has(id):
		roster.erase(id)
		_q.erase(id)
		_last_seq.erase(id)
		_lag.erase(id)
		if m != null:
			m.remove_seat(id)
		_send_roster()
		peers_changed.emit()


func _enet_peer(id: int) -> ENetPacketPeer:
	var mp := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if mp == null or mp.host == null:
		return null
	return mp.get_peer(id)


# ------------------------------------------------------------- joining
## Connect to a host. `addr` can be an IP, a name, "ip:port" or a join code.
func join(addr: String, port_ := PORT) -> bool:
	leave()
	var target := parse_address(addr, port_)
	if target.is_empty():
		return false
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(target[0], target[1]) != OK:
		return false
	multiplayer.multiplayer_peer = peer
	is_client = true
	_addr = addr.strip_edges()
	_join_t = JOIN_TIMEOUT
	return true


func connected() -> bool:
	return is_client and _join_t < 0.0 and my_id != 0


func _on_connected() -> void:
	_join_t = -1.0
	var ep := _enet_peer(1)
	if ep != null:
		ep.set_timeout(32, 3000, 6000)
	c_hello.rpc_id(1, VERSION, my_name, want_team, want_lock)


## Send this tick's input. `view_tick` is the tick on screen.
func send_input(f: InputFrame) -> void:
	if not is_client or not started or multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	_seq += 1
	_hist.push_front(NetSnap.pack_frame(f))
	if _hist.size() > REDUNDANCY:
		_hist.resize(REDUNDANCY)
	c_input.rpc_id(1, NetSnap.pack_inputs(_seq, int(render_tick), _hist))


func _drop(reason: String) -> void:
	if is_client:
		leave()
		left.emit(reason)


func leave() -> void:
	if is_host or is_client:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if _upnp_mapped > 0 and _upnp != null:
		_upnp.delete_port_mapping(_upnp_mapped, "UDP")
	_upnp_mapped = 0
	upnp_state = ""
	public_ip = ""
	is_host = false
	is_client = false
	started = false
	roster.clear()
	_q.clear()
	_last_seq.clear()
	_lag.clear()
	events.clear()
	buf.clear()
	_hist.clear()
	render_tick = -1.0
	snaps_rx = 0
	my_id = 0
	_join_t = -1.0
	m = null
	if _udp != null:
		_udp.close()
		_udp = null


# ------------------------------------------------------------- messages
@rpc("any_peer", "call_remote", "reliable")
func c_hello(version: int, name_: String, team: int, lock: int) -> void:
	if not is_host:
		return
	var id := multiplayer.get_remote_sender_id()
	if version != VERSION:
		s_reject.rpc_id(id, "The host has a different version of the game (%d, yours is %d). Both of you need the same build." % [VERSION, version])
		_kick_later(id)
		return
	if roster.size() >= 10:
		s_reject.rpc_id(id, "The game is full (10 people).")
		_kick_later(id)
		return
	roster[id] = {"name": clean_name(name_), "team": 0, "lock": -1, "ping": 0}
	_set_player(id, team, lock)
	s_welcome.rpc_id(id, {"id": id, "host": roster[1]["name"]})
	if started:
		_seat(id)
		s_start.rpc_id(id, _info_for(id))
	peers_changed.emit()


func _kick_later(id: int) -> void:
	var ep := _enet_peer(id)
	if ep != null:
		ep.peer_disconnect_later()


@rpc("any_peer", "call_remote", "reliable")
func c_set(team: int, lock: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if is_host and roster.has(id):
		_set_player(id, team, lock)


@rpc("authority", "call_remote", "reliable")
func s_welcome(d: Dictionary) -> void:
	my_id = int(d["id"])
	lobby.emit()


@rpc("authority", "call_remote", "reliable")
func s_reject(reason: String) -> void:
	_drop(reason)


@rpc("authority", "call_remote", "reliable")
func s_roster(r: Dictionary) -> void:
	roster = r
	if roster.has(my_id):
		want_team = int(roster[my_id]["team"])
		want_lock = int(roster[my_id]["lock"])
	roster_changed.emit()


@rpc("authority", "call_remote", "reliable")
func s_team(team: int, lock: int) -> void:
	want_team = team
	want_lock = lock
	roster_changed.emit()


@rpc("authority", "call_remote", "reliable")
func s_start(d: Dictionary) -> void:
	started = true
	buf.clear()
	events.clear()
	render_tick = -1.0
	_hist.clear()
	_jitter = 0.0
	_extra = 0.0
	_last_arrival = -1.0
	underruns = 0
	joined.emit(d)


@rpc("authority", "call_remote", "reliable")
func s_lobby() -> void:
	started = false
	buf.clear()
	events.clear()
	lobby.emit()


@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func c_input(bytes: PackedByteArray) -> void:
	if not is_host or m == null or bytes.size() < 9:
		return
	var id := multiplayer.get_remote_sender_id()
	if m.seat(id) == null:
		return
	var seq := bytes.decode_u32(0)
	var view := bytes.decode_u32(4)
	var n := bytes[8]
	if bytes.size() != 9 + n * NetSnap.FRAME:
		return
	inputs_rx += 1
	if view > 0:
		var lag := float(m.tick_n - view)
		_lag[id] = lerpf(float(_lag.get(id, lag)), lag, 0.2)
	var last: int = _last_seq.get(id, 0)
	if not _q.has(id):
		_q[id] = []
	for k in range(n - 1, -1, -1):
		var s := seq - k
		if s <= last:
			continue
		var f := InputFrame.new()
		NetSnap.unpack_frame(f, bytes.slice(9 + k * NetSnap.FRAME, 9 + (k + 1) * NetSnap.FRAME))
		_q[id].append(f)
		last = s
	_last_seq[id] = last
	if _q[id].size() > 12:
		_q[id] = _q[id].slice(_q[id].size() - 12)


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func s_snap(bytes: PackedByteArray) -> void:
	if not started:
		return
	var t := bytes.decode_u32(0)
	if render_tick >= 0.0 and t < render_tick - 2.0:
		return                       # too late to show
	var i := buf.size()
	while i > 0 and int(buf[i - 1][0]) > t:
		i -= 1
	if i > 0 and int(buf[i - 1][0]) == t:
		return
	buf.insert(i, [t, bytes])
	snaps_rx += 1
	# how unevenly they arrive decides how far behind the screen stays
	var now := Time.get_ticks_usec() / 1e6
	if _last_arrival > 0.0:
		var dev := absf((now - _last_arrival) - SNAP_EVERY * Match.DT)
		_jitter = maxf(dev, _jitter * 0.995) if dev > _jitter else lerpf(_jitter, dev, 0.01)
	_last_arrival = now


@rpc("authority", "call_remote", "reliable")
func s_events(list: Array) -> void:
	events.append_array(list)


# ------------------------------------------------------------- the client's screen
## Moves the moment on screen forward. Returns [older, newer, alpha] of the
## two snapshots to blend, or [] when there is nothing to show yet.
func advance_view(dt: float) -> Array:
	if buf.is_empty():
		return []
	var newest := float(buf.back()[0])
	delay = clampf(SNAP_EVERY + 1.5 + _jitter * 60.0 * 1.6 + _extra, 3.0, 18.0)
	_extra = maxf(_extra - dt * 0.25, 0.0)
	var target := newest - delay
	if render_tick < 0.0 or absf(target - render_tick) > 45.0:
		render_tick = target
	else:
		# run a little fast or slow to drift back to the target
		var speed := 1.0 + clampf((target - render_tick) * 0.04, -0.08, 0.08)
		render_tick += dt / Match.DT * speed
	if render_tick > newest:
		render_tick = newest
		underruns += 1
		_extra = minf(_extra + 1.0, 8.0)
	# drop what is behind the older of the two
	while buf.size() > 2 and float(buf[1][0]) <= render_tick:
		buf.pop_front()
	var a: Array = buf[0]
	if buf.size() == 1 or float(a[0]) > render_tick:
		return [a, a, 1.0]
	var b: Array = buf[1]
	var span := float(b[0]) - float(a[0])
	return [a, b, clampf((render_tick - float(a[0])) / span, 0.0, 1.0)]


## Events whose moment has come on screen.
func due_events() -> Array:
	var out: Array = []
	var keep: Array = []
	for e in events:
		if render_tick < 0.0 or float(e.get("k", 0)) <= render_tick + 0.5:
			out.append(e)
		else:
			keep.append(e)
	events = keep
	return out


# ------------------------------------------------------------- housekeeping
func _process(dt: float) -> void:
	if is_client and _join_t >= 0.0:
		_join_t -= dt
		if _join_t < 0.0:
			_join_t = -1.0
			_drop("No game answered at %s. Check the address, and that the host's game is open." % _addr)
			return
	if is_client:
		var ep := _enet_peer(1)
		if ep != null:
			ping_ms = int(ep.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))
	if is_host:
		_roster_t -= dt
		if _roster_t <= 0.0:
			_roster_t = 2.0
			var changed := false
			for id in roster:
				if id == 1:
					continue
				var ep := _enet_peer(id)
				if ep != null:
					var p := int(ep.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))
					changed = changed or p != int(roster[id]["ping"])
					roster[id]["ping"] = p
			if changed:
				_send_roster()
	if is_host and _udp != null:
		_beacon_t -= dt
		if _beacon_t <= 0.0:
			_beacon_t = 1.0
			_udp.put_packet(("stickball %d %d %s" % [port, players_online(), my_name.replace(" ", "_")]).to_utf8_buffer())
	if _listen != null:
		var now := Time.get_ticks_msec() / 1000.0
		while _listen.get_available_packet_count() > 0:
			var parts := _listen.get_packet().get_string_from_utf8().split(" ")
			var ip := _listen.get_packet_ip()
			if parts.size() >= 3 and parts[0] == "stickball" and ip != "":
				var nm := parts[3].replace("_", " ") if parts.size() >= 4 else ""
				found[ip] = {"port": int(parts[1]), "n": int(parts[2]), "name": nm, "t": now}
		for ip in found.keys():
			if now - float(found[ip]["t"]) > 3.5:
				found.erase(ip)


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


# ------------------------------------------------------------- opening the router (UPnP)
## Asks the router to forward the game port, in the background. Many home
## routers allow it; when one does, friends can join over the internet with
## the public address or its code and nobody has to touch the router.
func _open_router() -> void:
	if _upnp_thread != null:
		if _upnp_thread.is_alive():
			return
		_upnp_thread.wait_to_finish()
	upnp_state = "trying"
	_upnp_thread = Thread.new()
	_upnp_thread.start(_upnp_work.bind(port))


func _upnp_work(p: int) -> void:
	var u := UPNP.new()
	var ok := false
	var ip := ""
	if u.discover(2000, 2, "InternetGatewayDevice") == UPNP.UPNP_RESULT_SUCCESS and u.get_gateway() != null and u.get_gateway().is_valid_gateway():
		ok = u.add_port_mapping(p, p, "Stick Ball", "UDP", 0) == UPNP.UPNP_RESULT_SUCCESS
		ip = u.query_external_address()
	_upnp_done.call_deferred(ok, ip, u, p)


func _upnp_done(ok: bool, ip: String, u: UPNP, p: int) -> void:
	if not is_host or p != port:
		if ok:
			u.delete_port_mapping(p, "UDP")
		return
	_upnp = u
	_upnp_mapped = p if ok else 0
	upnp_state = "open" if ok else "failed"
	public_ip = ip if ok else ""
	roster_changed.emit()


# ------------------------------------------------------------- addresses and codes
## This machine's addresses, best for friends first: [[label, ip], ...].
func addresses() -> Array:
	var out: Array = []
	var ts: Array = []
	var lan: Array = []
	for a in IP.get_local_addresses():
		if a.count(".") != 3 or a.begins_with("127.") or a.begins_with("169.254."):
			continue
		var o := a.split(".")
		var o1 := int(o[1])
		if o[0] == "100" and o1 >= 64 and o1 <= 127:
			ts.append(a)
		else:
			lan.append(a)
	for a in ts:
		out.append(["TAILSCALE", a])
	if public_ip != "" and upnp_state == "open":
		out.append(["INTERNET", public_ip])
	lan.sort_custom(func(x: String, y: String) -> bool: return _lan_rank(x) < _lan_rank(y))
	for a in lan:
		out.append(["HOME NETWORK", a])
	return out


static func _lan_rank(a: String) -> int:
	if a.begins_with("192.168."):
		return 0
	if a.begins_with("10."):
		return 1
	return 2


## This machine's addresses on the local network, for telling friends.
static func local_addresses() -> Array[String]:
	var out: Array[String] = []
	for a in IP.get_local_addresses():
		if a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254."):
			out.append(a)
	return out


const CODE_ABC := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"


## A short code for an IPv4 address (and a port if it is not the usual one),
## easier to read out than the address: "1A2B-3C4" or "1A2B-3C4-24700".
static func code_for(ip: String, p := PORT) -> String:
	var o := ip.split(".")
	if o.size() != 4:
		return ""
	var v := 0
	for s in o:
		v = (v << 8) | (int(s) & 255)
	var c := ""
	for i in 7:
		c = CODE_ABC[v & 31] + c
		v >>= 5
	c = c.substr(0, 4) + "-" + c.substr(4)
	if p != PORT:
		c += "-%d" % p
	return c


## [host, port] for whatever was typed: a code, "ip", "name", "ip:port". [] if empty.
static func parse_address(s: String, default_port := PORT) -> Array:
	s = s.strip_edges()
	if s == "":
		return []
	var parts := s.to_upper().split("-")
	if parts.size() >= 2 and parts[0].length() == 4 and parts[1].length() == 3 and not s.contains("."):
		var v := 0
		var ok := true
		for ch in (parts[0] + parts[1]).replace("O", "0").replace("I", "1").replace("L", "1"):
			var d := CODE_ABC.find(ch)
			if d < 0:
				ok = false
				break
			v = (v << 5) | d
		if ok and v < (1 << 32):
			var ip := "%d.%d.%d.%d" % [(v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255]
			var p := default_port
			if parts.size() >= 3 and parts[2].is_valid_int():
				p = int(parts[2])
			return [ip, p]
	if s.count(":") == 1:
		var hp := s.split(":")
		if hp[1].is_valid_int():
			return [hp[0], int(hp[1])]
	return [s, default_port]


static func clean_name(s: String) -> String:
	var out := ""
	for ch in s.strip_edges():
		if ch.is_valid_identifier() or ch.is_valid_int() or ch == " " or ch == "-":
			out += ch
	out = out.strip_edges().substr(0, 14)
	return out if out != "" else "PLAYER"
