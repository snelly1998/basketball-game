class_name Scenarios
## Set pieces for testing and for videos: `--scenario=NAME`.

const SOLO_SCRIPT := [
	# [from, to, move_x, move_z, sprint, stick ("" or name), shoot]
	[0.0, 1.6, 0.6, 0.0, false, "", false],
	[1.6, 1.7, 0.6, 0.0, false, "cross", false],
	[1.7, 3.0, 0.6, 0.0, false, "", false],
	[3.0, 3.1, 0.6, 0.0, false, "btl", false],
	[3.1, 4.4, 0.6, 0.0, false, "", false],
	[4.4, 4.5, 0.6, 0.0, false, "bhb", false],
	[4.5, 5.8, 0.6, 0.0, false, "", false],
	[5.8, 5.9, 0.6, 0.0, false, "hesi", false],
	[5.9, 7.2, 1.0, 0.0, false, "", false],
	[7.2, 7.3, 1.0, 0.0, false, "spin", false],
	[7.3, 8.6, 1.0, 0.0, false, "", false],
	[8.6, 8.7, 0.3, 0.0, false, "stepback", false],
	[8.7, 9.3, 0.0, 0.0, false, "", false],
	[9.3, 9.9, 0.0, 0.0, false, "", true],
]


static func apply(m: Match, name: String) -> void:
	m.scenario = name
	m.scen_t = 0.0
	m.freeze_clock = true
	match name:
		"solo", "run", "layup", "dunk", "jumper", "green", "green1", "green2", "green3", "green4":
			for p in m.players:
				p.place(Vector3(-13.0 + p.idx * 0.9, 0, -7.0), PI * 0.5)
			var p0 := m.players[0]
			var start := Vector3(-12.5, 0, 0.5)
			if name == "run":
				start = Vector3(-12.0, 0, 1.0)
			if name == "layup" or name == "dunk":
				start = Vector3(4.0, 0, 2.5)
			if name == "jumper":
				start = Vector3(6.5, 0, 1.0)
			if name.begins_with("green"):
				start = Vector3(5.5, 0, 1.6)     # a three from the top
			p0.place(start, 0.0)
			m.phase = Match.Ph.LIVE
			m.inbounder = -1
			m.off_team = 0
			m.ball.pos = p0.pos + Vector3(0.3, 1.1, 0)
			m.ball.state = Ball.St.LOOSE
			m.give_ball(p0)
		"ft":
			# straight to the line for two shots
			m.freeze_clock = false
			m.scenario = ""
			m._dead_for_ft(4, 2, "SHOOTING FOUL")
			m.ph_t = 1.0
		"hook":
			for p in m.players:
				p.place(Vector3(-13.0 + p.idx * 0.9, 0, -7.0), PI * 0.5)
			var hk := m.players[4]
			var hdf := m.players[9]
			hk.place(Vector3(Court.RIM_X - 3.4, 0, 2.6), 0.0)
			hdf.place(Vector3(Court.RIM_X - 2.3, 0, 1.9), PI)
			m.phase = Match.Ph.LIVE
			m.inbounder = -1
			m.off_team = 0
			m.ball.pos = hk.pos + Vector3(0.3, 1.1, 0)
			m.ball.state = Ball.St.LOOSE
			m.give_ball(hk)
		"one_on_one":
			for p in m.players:
				p.place(Vector3(-13.0 + p.idx * 0.9, 0, -7.0), PI * 0.5)
			var a := m.players[0]
			var d := m.players[5]
			a.place(Vector3(4.0, 0, 0.5), 0.0)
			d.place(Vector3(6.2, 0, 0.4), PI)
			m.phase = Match.Ph.LIVE
			m.inbounder = -1
			m.off_team = 0
			m.ball.pos = a.pos + Vector3(0.3, 1.1, 0)
			m.ball.state = Ball.St.LOOSE
			m.give_ball(a)


## Returns true when the scenario drives this player itself.
static func drive(m: Match, p: Player) -> bool:
	var t := m.scen_t
	match m.scenario:
		"solo":
			if p.idx != 0:
				return true
			for row in SOLO_SCRIPT:
				if t >= row[0] and t < row[1]:
					p.inp.move = Vector3(row[2], 0, row[3])
					p.inp.sprint = row[4]
					if row[5] != "":
						p.inp.stick = stick_for(p, row[5])
					p.inp.shoot = row[6]
			return true
		"run":
			if p.idx != 0:
				return true
			var ph := fmod(t, 9.0)
			p.inp.move = Vector3(1, 0, 0) if ph < 3.4 else (Vector3(0, 0, 0) if ph < 4.4 else Vector3(0.3, 0, 1) if ph < 6.0 else Vector3(-0.2, 0, -1) if ph < 7.6 else Vector3.ZERO)
			p.inp.sprint = ph < 3.4
			return true
		"layup", "dunk":
			if p.idx != 0:
				return true
			var hd := p.hoop_dir()
			p.inp.move = hd
			p.inp.sprint = m.scenario == "dunk"
			var d := Court.hoop_dist(p.pos, 1.0)
			p.inp.shoot = d < (3.3 if m.scenario == "layup" else 3.1) and p.has_ball()
			if not p.has_ball() and p.state == Player.St.FREE:
				p.inp.move = Vector3.ZERO
			return true
		"jumper":
			if p.idx != 0:
				return true
			p.inp.shoot = t > 1.0 and (p.state != Player.St.SHOT or p.st_t < p.sh_ideal)
			return true
		"green", "green1", "green2", "green3", "green4":
			# a three released right at the top of the meter, then a celebration
			if p.idx != 0:
				return true
			p.inp.shoot = t > 1.0 and (p.state != Player.St.SHOT or p.st_t < p.sh_ideal)
			var kind := 1 if m.scenario == "green" else int(m.scenario.substr(5))
			if m.phase == Match.Ph.SCORED and m.ph_t > 0.15 and p.can_celebrate():
				p.inp.celebrate = kind
			return true
		"hook":
			if p.idx == 9:
				p.inp.stance = true
				return true
			if p.idx != 4:
				return true
			# dribble across the lane, then shoot on the move
			if p.has_ball() and p.state != Player.St.SHOT:
				p.inp.move = Vector3(0.15, 0, -1.0)
				p.inp.shoot = t > 1.6
			elif p.state == Player.St.SHOT:
				p.inp.shoot = p.st_t < p.sh_ideal
			return true
		"one_on_one":
			return p.idx != 0 and p.idx != 5
	return false


static func stick_for(p: Player, move: String) -> Vector3:
	var sd := p.side_sign()
	var r := MathX.right(p.yaw)
	var f := p.fwd()
	match move:
		"cross": return r * -sd
		"btl": return (r * -sd - f).normalized()
		"bhb": return (r * sd - f).normalized()
		"hesi": return r * sd
		"spin": return f
		"stepback": return -f
	return Vector3.ZERO
