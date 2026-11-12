extends RefCounted
## Stamina: sprinting, bursts and jumps use it up, jogging, standing and dead
## balls give it back. A tired player has less top speed and burst, and a
## shakier release (a narrower green window, a wider CPU spread).

const Player = preload("res://scripts/player.gd")

const SPRINT_DRAIN := 0.05    # per second at full sprint: about 20 s of flat-out running empties it
const RUN_DRAIN := 0.004      # per second at a hard run (above jog speed)
const MOVE_COST := 0.012      # a dribble move
const JUMP_COST := 0.014      # a jump (shot, contest, rebound)
const REST := 0.016           # per second jogging or standing in play
const DEAD_REST := 0.06       # per second while the ball is dead (free throws, inbounds, timeouts)
const TIRED := 0.55           # below this the legs start to go

var p: Player


func _init(owner_node: Player) -> void:
	p = owner_node


func update(dt: float) -> void:
	var g = p.game
	var spd := Vector2(p.vel.x, p.vel.z).length()
	if not g.phase_is_live() or not g.ft.is_empty():
		p.energy = minf(1.0, p.energy + DEAD_REST * dt)
		return
	var top: float = Player.RUN_SPEED * p.speed_k
	if spd > top * 1.08:
		# the share of a full sprint
		var k := clampf((spd - top) / (Player.SPRINT_SPEED * p.speed_k - top), 0.0, 1.0)
		p.energy -= SPRINT_DRAIN * (0.4 + 0.6 * k) * dt
	elif spd > top * 0.85:
		p.energy -= RUN_DRAIN * dt
	else:
		p.energy += REST * (1.0 - spd / maxf(top, 0.1) * 0.5) * dt
	p.energy = clampf(p.energy, 0.0, 1.0)


func spend(cost: float) -> void:
	p.energy = maxf(0.0, p.energy - cost)


## 0 (fresh) .. 1 (spent): how much the tiredness shows.
func tired() -> float:
	return clampf((TIRED - p.energy) / TIRED, 0.0, 1.0)


## Top speed multiplier: a spent player loses about 12% of his speed.
func speed_mult() -> float:
	return 1.0 - 0.12 * tired()


## Acceleration multiplier: the first step goes first (about 25%).
func burst_mult() -> float:
	return 1.0 - 0.25 * tired()


## Green window multiplier: tired legs, shorter shots.
func release_mult() -> float:
	return 1.0 - 0.22 * tired()
