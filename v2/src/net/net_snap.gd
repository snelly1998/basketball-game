class_name NetSnap
## Packs what a remote screen needs to draw the match (about 1.2 kB), and a
## player's input. The host sends snapshots; players send their InputFrame.

const MM := 1000.0     # joint positions travel as whole millimetres


static func _q(v: float) -> int:
	return clampi(int(round(v * MM)), -32767, 32767)


## The part of a snapshot every player gets.
static func common(m: Match) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_u32(m.tick_n)
	b.put_u16(m.score[0])
	b.put_u16(m.score[1])
	b.put_u8(m.quarter)
	b.put_u8(m.phase)
	b.put_8(m.off_team)
	b.put_u8(m.team_fouls[0])
	b.put_u8(m.team_fouls[1])
	b.put_float(m.clock)
	b.put_float(m.shot_clock)
	b.put_float(m.banner_t)
	b.put_utf8_string(m.banner)
	var ball := m.ball
	for v in [ball.pos, ball.vel]:
		b.put_float(v.x)
		b.put_float(v.y)
		b.put_float(v.z)
	b.put_u8(ball.state)
	b.put_8(ball.holder)
	for p in m.players:
		var j := p.body.j
		for n in Body.COUNT:
			b.put_16(_q(j[n].x))
			b.put_16(_q(j[n].y))
			b.put_16(_q(j[n].z))
	# who plays whom, for the name tags (the host's own seat is peer 1)
	b.put_u8(m.seats.size())
	for st in m.seats:
		b.put_u32(1 if st.id == 0 else st.id)
		b.put_8(st.ctrl)
	return b.data_array


## The part only one player gets: who he controls and his shot meter.
static func tail(m: Match, st: Match.Seat) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	var c := st.ctrl if st != null else -1
	b.put_8(c)
	if c >= 0:
		var p := m.players[c]
		b.put_u8(p.state)
		b.put_u8(p.shot)
		b.put_u8(1 if p.sh_launched else 0)
		b.put_u8(p.meter_grade)
		b.put_float(p.meter)
		b.put_float(p.meter_show)
		b.put_float(p.sh_ideal)
		b.put_float(p.sh_rel_t)
		b.put_float(p.sh_quality)
		b.put_float(m.green_window(p))
		b.put_u8(1 if p.green else 0)
	return b.data_array


## Write a received snapshot into a match that is only being displayed.
## Returns [[peer id, player index], ...] for everyone playing.
static func apply(m: Match, bytes: PackedByteArray) -> Array:
	var b := StreamPeerBuffer.new()
	b.data_array = bytes
	m.tick_n = b.get_u32()
	m.score[0] = b.get_u16()
	m.score[1] = b.get_u16()
	m.quarter = b.get_u8()
	m.phase = b.get_u8()
	m.off_team = b.get_8()
	m.team_fouls[0] = b.get_u8()
	m.team_fouls[1] = b.get_u8()
	m.clock = b.get_float()
	m.shot_clock = b.get_float()
	m.banner_t = b.get_float()
	m.banner = b.get_utf8_string()
	var ball := m.ball
	ball.pos = Vector3(b.get_float(), b.get_float(), b.get_float())
	ball.vel = Vector3(b.get_float(), b.get_float(), b.get_float())
	ball.state = b.get_u8()
	ball.holder = b.get_8()
	for p in m.players:
		var j := p.body.j
		for n in Body.COUNT:
			j[n] = Vector3(b.get_16() / MM, b.get_16() / MM, b.get_16() / MM)
		p.body.j = j
		p.pos = Vector3(j[Body.PELVIS].x, 0.0, j[Body.PELVIS].z)
		p.human = false
	var seats: Array = []
	for i in b.get_u8():
		var id := b.get_u32()
		seats.append([id, b.get_8()])
	var c := b.get_8()
	m.ctrl = c
	m.net_green = -1.0
	if c >= 0:
		var p := m.players[c]
		p.human = true
		p.state = b.get_u8()
		p.shot = b.get_u8()
		p.sh_launched = b.get_u8() == 1
		p.meter_grade = b.get_u8()
		p.meter = b.get_float()
		p.meter_show = b.get_float()
		p.sh_ideal = b.get_float()
		p.sh_rel_t = b.get_float()
		p.sh_quality = b.get_float()
		m.net_green = b.get_float()
		p.green = b.get_u8() == 1
	return seats


static func pack_input(f: InputFrame) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_8(clampi(int(round(f.move.x * 127.0)), -127, 127))
	b.put_8(clampi(int(round(f.move.z * 127.0)), -127, 127))
	b.put_8(clampi(int(round(f.stick.x * 127.0)), -127, 127))
	b.put_8(clampi(int(round(f.stick.z * 127.0)), -127, 127))
	var bits := 0
	var flags := [f.sprint, f.shoot, f.pass_btn, f.steal, f.jump, f.stance, f.screen, f.switch_btn]
	for i in flags.size():
		if flags[i]:
			bits |= 1 << i
	b.put_u8(bits)
	b.put_u8(clampi(f.celebrate, 0, Player.CELEB_COUNT))
	return b.data_array


static func unpack_input(f: InputFrame, bytes: PackedByteArray) -> void:
	if bytes.size() != 6:
		return
	var b := StreamPeerBuffer.new()
	b.data_array = bytes
	f.clear()
	var mx := b.get_8() / 127.0
	var mz := b.get_8() / 127.0
	f.move = Vector3(mx, 0, mz).limit_length(1.0)
	var sx := b.get_8() / 127.0
	var sz := b.get_8() / 127.0
	f.stick = Vector3(sx, 0, sz).limit_length(1.0)
	var bits := b.get_u8()
	f.sprint = bits & 1 != 0
	f.shoot = bits & 2 != 0
	f.pass_btn = bits & 4 != 0
	f.steal = bits & 8 != 0
	f.jump = bits & 16 != 0
	f.stance = bits & 32 != 0
	f.screen = bits & 64 != 0
	f.switch_btn = bits & 128 != 0
	f.celebrate = b.get_u8()


## A player's input as it travels: the six bytes of pack_input plus the
## release time they saw (in milliseconds, -1 none).
static func pack_frame(f: InputFrame) -> PackedByteArray:
	var bytes := pack_input(f)
	var b := StreamPeerBuffer.new()
	b.put_16(-1 if f.rel_st < 0.0 else clampi(int(round(f.rel_st * 1000.0)), 0, 32000))
	bytes.append_array(b.data_array)
	return bytes


static func unpack_frame(f: InputFrame, bytes: PackedByteArray) -> void:
	unpack_input(f, bytes.slice(0, 6))
	var ms := bytes.decode_s16(6)
	f.rel_st = -1.0 if ms < 0 else ms / 1000.0


const FRAME := 8


## One input packet: a sequence number, the tick the sender is looking at and
## its newest frames (newest first), so a lost packet loses no button press.
static func pack_inputs(seq: int, view_tick: int, frames: Array) -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_u32(seq)
	b.put_u32(maxi(view_tick, 0))
	b.put_u8(frames.size())
	var out := b.data_array
	for fb in frames:
		out.append_array(fb)
	return out
