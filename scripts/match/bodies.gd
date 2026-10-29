extends RefCounted
## Bodies on the floor: nobody overlaps anybody, nobody stands under the rim,
## and running into an opponent is a bump that costs both of them speed.

const Game = preload("res://scripts/game.gd")
const Court = preload("res://scripts/court.gd")
const Player = preload("res://scripts/player.gd")
const Geom = preload("res://scripts/util/geom.gd")

var g: Game


func _init(owner_node: Game) -> void:
	g = owner_node


func separate() -> void:
	# a few passes so a crowd in the paint settles without anyone overlapping
	for it in 3:
		_separate_pass(it == 0)
	_rim_exclusion()
	_separate_pass(false)
	var worst := 9.0
	for i in g.players.size():
		for j in range(i + 1, g.players.size()):
			worst = minf(worst, Geom.flat_dist(g.players[i].pos, g.players[j].pos))
	if worst < 0.5:
		g.stats["overlaps"] = g.stats.get("overlaps", 0) + 1
	g.stats["closest"] = minf(g.stats.get("closest", 9.0), worst)
	for p in g.players:
		p.sync_transform()


func _separate_pass(first: bool) -> void:
	var n := g.players.size()
	for i in n:
		var a = g.players[i]
		for j in range(i + 1, n):
			var b = g.players[j]
			var dx: float = b.pos.x - a.pos.x
			var dz: float = b.pos.z - a.pos.z
			var l := sqrt(dx * dx + dz * dz)
			var md: float = 0.31 * (a.size + b.size)      # bigger bodies take up more floor
			if l < md and l > 0.0001:
				var nrm := Vector3(dx / l, 0.0, dz / l)     # from a to b
				var opp: bool = a.team != b.team
				# the heavier body gives less ground
				var ma: float = pow(a.size, 3.0)
				var mb: float = pow(b.size, 3.0)
				var wa := mb / (ma + mb)
				var wb := ma / (ma + mb)
				# a set screen doesn't give ground, and defenders who run into it get hung up
				if a.screen_set and opp:
					wa = 0.0
					wb = 1.0
					b.stumble(0.12)
				elif b.screen_set and opp:
					wa = 1.0
					wb = 0.0
					a.stumble(0.12)
				elif opp and (a.posting or b.posting):
					# backing down: the post player moves the defender, harder with RT
					var poster = a if a.posting else b
					var into: float = poster.vel.dot(nrm if poster == a else -nrm)
					if into > 0.3:
						var w: float = 0.25 if poster.aggressive else 0.4
						if (b if poster == a else a).intense:
							w += 0.1          # a defender digging in gives up less
						wa = w if poster == a else 1.0 - w
						wb = 1.0 - wa
				if opp and first:
					_contact(a, b, nrm)
				var push := md - l
				a.pos.x -= dx / l * push * wa
				a.pos.z -= dz / l * push * wa
				b.pos.x += dx / l * push * wb
				b.pos.z += dz / l * push * wb
	if first:
		for p in g.players:
			p.contact_cd = maxf(0.0, p.contact_cd - 1.0 / 60.0)


func _rim_exclusion() -> void:
	# nobody stands directly under the rim (keeps layups finishable)
	for p in g.players:
		for side in [-1, 1]:
			var hx: float = Court.RIM_X * side
			var dx: float = p.pos.x - hx
			var l := sqrt(dx * dx + p.pos.z * p.pos.z)
			if l < 1.0:
				var out: Vector2 = Vector2(-side, 0.0) if l < 0.001 else Vector2(dx, p.pos.z) / l
				p.pos.x = hx + out.x
				p.pos.z = out.y
		p.sync_transform()


## Body contact between two opponents who are touching. Running into someone
## at speed is a bump: both lose speed and the runner is knocked off line.
## Any contact on a shooter during the gather bothers the shot.
func _contact(a, b, nrm: Vector3) -> void:
	var closing: float = (a.vel - b.vel).dot(nrm)    # > 0: moving into each other
	if g.fouls.shooting_contact(a, b, nrm) or g.fouls.shooting_contact(b, a, -nrm):
		return
	for me in [a, b]:
		if me.state == Player.State.SHOOTING and not me.shot_released and me.has_ball():
			# leaning on a shooter adds a little; a real collision (below) adds more
			if me.shot_contact < 0.35:
				me.shot_contact = minf(me.shot_contact + 0.004 + maxf(closing, 0.0) * 0.004, 0.35)
		if not me.on_ground():
			me.vel *= 0.92
	if closing < 3.0 or a.contact_cd > 0.0 or b.contact_cd > 0.0:
		return
	var strength := clampf((closing - 3.0) / 4.0 + 0.15, 0.15, 0.6)
	# the one doing the running gets moved; a set defender holds his ground
	var a_run: float = maxf(a.vel.dot(nrm), 0.0)
	var b_run: float = maxf(-b.vel.dot(nrm), 0.0)
	for pair in [[a, nrm, a_run, b_run], [b, -nrm, b_run, a_run]]:
		var me = pair[0]
		var n: Vector3 = pair[1]
		var mine: float = pair[2]
		var theirs: float = pair[3]
		var share := 0.5
		if mine + theirs > 0.01:
			share = mine / (mine + theirs)
		# lose the speed going into the other player, and get turned off line
		var into: float = me.vel.dot(n)
		if into > 0.0:
			me.vel -= n * into * (0.5 + 0.4 * share)
		var off := Vector3(-n.z, 0.0, n.x) * (1.0 if randf() < 0.5 else -1.0)
		me.vel += off * share * closing * 0.25
		me.bump(-n, strength * (0.3 + 0.7 * share))
		me.contact_cd = 0.8
		if share > 0.75 and me.on_ground() and me.state == Player.State.NORMAL:
			me.stumble(0.08 + 0.12 * share)
	if g.autoplay and strength > 0.45:
		print("  contact %s vs %s %.2f" % [a.role, b.role, strength])
