class_name GreenFx
extends Node3D
## The look of a green release, picked separately from the celebration.
## Every effect (Player.FX_NAMES) is a recipe of building blocks ("parts":
## beams, rings, sparks, bolts, rockets...). Its rarity (Celebs.Tier) scales
## the parts and adds more of them: a Common Orbital Strike is a thin beam, an
## Exotic one is a huge beam with a lock-on, shockwaves, debris and a sky flash.
## Parts start when the ball drops (`scored`), or at the release (`rel`).
## View only: the match picks effect and rarity and sends them with the event.

const GREEN := Color(0.30, 1.0, 0.45)
const LIME := Color(0.70, 1.0, 0.30)
const MINT := Color(0.55, 1.0, 0.80)
const PALE := Color(0.85, 1.0, 0.88)
const GOLD := Color(1.0, 0.82, 0.30)
const VIOLET := Color(0.78, 0.45, 1.0)
const TIER_K := [0.55, 1.0, 1.6, 2.5]        # size of everything, by rarity
const ACC := [GREEN, MINT, GOLD, VIOLET]     # second colour, by rarity

var rig: RigView
var shake := 0.0              # camera shake the main view adds
var focus := -1               # a player the camera should hold on (-1 none)

var _runs: Array = []
var _spark_tex: Texture2D
var _rng := RandomNumberGenerator.new()


func setup(r: RigView) -> void:
	rig = r
	_rng.seed = 7
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.35, Color(1, 1, 1, 0.75))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(0.5, 0.0)
	gt.width = 64
	gt.height = 64
	_spark_tex = gt


func clear() -> void:
	for r in _runs:
		_free_run(r)
	_runs.clear()
	shake = 0.0
	focus = -1
	if rig != null:
		rig.lift.fill(0.0)


# =====================================================================
# events

## The ball just left the hand on a green.
func start(by: int, fx: int, tier := 0) -> void:
	for r in _runs:
		if r["by"] == by and not r.get("celeb", false):
			_free_run(r)
	_runs = _runs.filter(func(r): return r["by"] != by or r.get("celeb", false))
	_rng.seed = by * 1000 + fx * 10 + tier
	var parts := recipe(fx, clampi(tier, 0, 3))
	_runs.append({"by": by, "fx": fx, "tier": tier, "t": 0.0, "st": -1.0, "parts": parts})


## The green dropped through the net.
func scored(by: int) -> void:
	for r in _runs:
		if r["by"] == by and r["st"] < 0.0 and not r.get("celeb", false):
			r["st"] = 0.0
			focus = by


## A celebration started: rarer ones sparkle in their rarity's colour.
func celebrate(by: int, tier: int) -> void:
	if tier <= 0:
		return
	var col: Color = Celebs.TIER_COLS[tier]
	var parts: Array = []
	parts.append(_P("motes", 0.0, {"n": 14 * tier, "r": 0.5 + 0.25 * tier, "life": 1.6 + 1.2 * tier, "col": col, "size": 0.09 + 0.03 * tier}))
	if tier >= 2:
		parts.append(_P("wave", 0.0, {"r": 1.2 + 0.6 * tier, "life": 0.8, "col": col, "w": 0.1}))
	if tier >= 3:
		parts.append(_P("halo", 0.1, {"r": 0.32, "life": 4.5, "col": col, "spikes": 8}))
		parts.append(_P("burst", 0.0, {"n": 60, "v": 3.0, "g": -3.0, "life": 1.2, "size": 0.12, "col": PALE, "col2": col, "anchor": "chest"}))
	_runs.append({"by": by, "fx": -1, "tier": tier, "t": 0.0, "st": 0.0, "parts": parts, "celeb": true})


func step(dt: float, alpha: float) -> void:
	shake = maxf(shake - dt * 2.2, 0.0)
	var any_focus := false
	for n in range(_runs.size() - 1, -1, -1):
		var r: Dictionary = _runs[n]
		r["t"] += dt
		if r["st"] >= 0.0:
			r["st"] += dt
			if r["st"] < 4.0 and not r.get("celeb", false):
				any_focus = true
		var all_done := true
		for pt in r["parts"]:
			if pt["done"]:
				continue
			all_done = false
			var clock: float = r["t"] if pt["rel"] else r["st"]
			if clock < 0.0:
				continue
			var lt: float = clock - float(pt["at"])
			if lt < 0.0:
				continue
			if not pt["on"]:
				pt["on"] = true
				_begin(pt, r, alpha)
			if _tick(pt, r, lt, dt, alpha):
				pt["done"] = true
				_free_part(pt, r)
		if (all_done and r["st"] >= 0.0) or r["t"] > 14.0 or (r["st"] < 0.0 and r["t"] > 7.0):
			_free_run(r)
			_runs.remove_at(n)
	if not any_focus:
		focus = -1


func _free_run(r: Dictionary) -> void:
	for pt in r["parts"]:
		_free_part(pt, r)


func _free_part(pt: Dictionary, r: Dictionary) -> void:
	for nd in pt["nodes"]:
		if is_instance_valid(nd):
			nd.queue_free()
	pt["nodes"].clear()
	if pt["kind"] == "lift" and rig != null:
		rig.lift[r["by"]] = 0.0


# =====================================================================
# recipes

func _P(kind: String, at: float, p := {}) -> Dictionary:
	var d := p.duplicate()
	d["kind"] = kind
	d["at"] = at
	d["rel"] = p.get("rel", false)
	d["nodes"] = []
	d["on"] = false
	d["done"] = false
	return d


## The parts of an effect at a rarity. `k` grows everything with rarity and
## the higher tiers add layers on top of the core of the effect.
func recipe(fx: int, tier: int) -> Array:
	var k: float = TIER_K[tier]
	var acc: Color = ACC[tier]
	var T := tier
	var L: Array = []
	L.append(_P("glow", 0.0, {"amt": 0.6 + 0.13 * T, "life": 1.0 + 0.5 * T, "rel": true}))
	match fx:
		0:  # CLASSIC GLOW
			L.append(_P("burst", 0.0, {"n": 20 + 30 * T, "v": 1.5 * k, "g": -2.0, "life": 0.9, "size": 0.08 * sqrt(k), "col": PALE, "col2": GREEN, "anchor": "chest"}))
			if T >= 1: L.append(_P("wave", 0.0, {"r": 1.4 * k, "life": 0.7, "col": acc}))
			if T >= 2: L.append(_P("motes", 0.0, {"n": 30, "r": 0.7, "life": 2.5, "col": GREEN, "size": 0.1}))
			if T >= 3: L.append(_P("column", 0.0, {"r": 0.5, "h": 9.0, "life": 2.2, "a": 0.25, "col": acc}))
		1:  # ASCEND
			L.append(_P("lift", 0.0, {"h": 0.35 + 0.35 * T, "life": 2.0 + 0.45 * T}))
			L.append(_P("column", 0.0, {"r": 0.35 * k, "h": 3.0 + 2.5 * T, "life": 2.0 + 0.45 * T, "a": 0.22, "col": GREEN, "core": T >= 1}))
			if T >= 1: L.append(_P("spiral", 0.0, {"arms": 1 + T, "r": 0.45 * k, "h": 2.6 * k, "life": 2.2 + 0.4 * T, "col": acc}))
			if T >= 2: L.append(_P("sigil", 0.0, {"r": 0.8 * k, "life": 2.6 + 0.4 * T, "col": acc}))
			if T >= 3: L.append(_P("halo", 0.4, {"r": 0.3, "life": 2.8, "col": GOLD, "spikes": 8}))
		2:  # GREEN FLAMES
			L.append(_P("flames", 0.0, {"size": 0.7 + 0.35 * T, "hold": 1.6 + 0.5 * T, "rel": true, "col": acc}))
			if T >= 1: L.append(_P("ring_fire", 0.0, {"r": 0.6 * k, "life": 1.8 + 0.5 * T, "col": GREEN}))
			if T >= 2: L.append(_P("geyser", 0.0, {"v": 3.0 * k, "life": 1.2, "col": LIME, "col2": GREEN}))
			if T >= 3: L.append(_P("pillars", 0.15, {"n": 6, "r": 2.0, "h": 4.0, "life": 1.8, "col": acc, "fire": true}))
		3:  # ORBITAL STRIKE
			if T >= 1: L.append(_P("reticle", 0.0, {"r": 0.8 * k, "rel": true}))
			L.append(_P("skybeam", 0.0, {"r": 0.30 * k * k * 0.8 + 0.12, "life": 0.7 + 0.3 * T, "col": GREEN, "shake": 0.3 * T}))
			if T >= 1: L.append(_P("wave", 0.0, {"r": 2.0 * k, "life": 0.8, "col": GREEN}))
			if T >= 2: L.append(_P("burst", 0.0, {"n": 140, "v": 6.0, "g": -9.0, "life": 1.1, "size": 0.14, "col": PALE, "col2": GREEN, "anchor": "base"}))
			if T >= 2: L.append(_P("wave", 0.12, {"r": 3.0 * k, "life": 0.9, "col": acc, "w": 0.08}))
			if T >= 3:
				L.append(_P("cracks", 0.0, {"n": 10, "len": 4.5, "life": 2.5, "col": GREEN}))
				for i in 3:
					var a := TAU * i / 3.0
					L.append(_P("skybeam", 0.45 + 0.18 * i, {"r": 0.35, "life": 0.6, "col": acc, "off": Vector3(cos(a), 0, sin(a)) * 2.6, "shake": 0.4}))
		4:  # LIGHTNING
			L.append(_P("bolts", 0.0, {"n": 1 + 2 * T, "gap": 0.3, "spread": 0.8 + 0.4 * T, "w": 0.6 + 0.3 * T}))
			if T >= 1: L.append(_P("light", 0.0, {"e": 2.0 + T, "range": 6.0, "life": 0.3 + 0.35 * T, "col": PALE, "flicker": true}))
			if T >= 2: L.append(_P("aura", 0.0, {"r": 1.0, "life": 2.2, "col": acc}))
			if T >= 3: L.append(_P("bolts", 0.9, {"n": 6, "gap": 0.12, "spread": 3.5, "w": 1.4, "to_head": false}))
		5:  # FIREWORKS
			L.append(_P("rockets", 0.0, {"n": 1 + T + (2 if T == 3 else 0), "h": 3.0 + 0.35 * T, "size": 0.12 + 0.03 * T, "col": acc}))
			if T >= 2: L.append(_P("confetti", 1.0, {"n": 120, "life": 2.5}))
			if T >= 3: L.append(_P("rockets", 1.3, {"n": 5, "h": 4.2, "size": 0.2, "col": GOLD}))
		6:  # METEOR
			L.append(_P("meteor", 0.0, {"size": 0.15 * k + 0.1, "col": acc, "boom": k}))
			if T >= 2: L.append(_P("meteor", 0.35, {"size": 0.25, "col": GREEN, "boom": 1.0, "off": Vector3(2.2, 0, -1.5)}))
			if T >= 3:
				L.append(_P("meteor", 0.6, {"size": 0.25, "col": VIOLET, "boom": 1.2, "off": Vector3(-2.4, 0, -1.2)}))
				L.append(_P("cracks", 0.55, {"n": 9, "len": 3.5, "life": 2.5, "col": GREEN}))
		7:  # HALO
			L.append(_P("halo", 0.0, {"r": 0.22 + 0.06 * T, "life": 2.0 + 0.6 * T, "col": GOLD if T >= 2 else PALE}))
			if T >= 1: L.append(_P("skybeam", 0.0, {"r": 0.25 + 0.2 * T, "life": 1.6 + 0.4 * T, "col": PALE, "soft": true}))
			if T >= 2: L.append(_P("motes", 0.0, {"n": 40, "r": 1.0, "life": 2.8, "col": GOLD, "size": 0.1}))
			if T >= 3: L.append(_P("wings", 0.2, {"span": 1.6, "life": 3.0, "col": PALE}))
		8:  # WINGS
			L.append(_P("wings", 0.0, {"span": 0.6 + 0.4 * T, "life": 1.8 + 0.6 * T, "col": acc if T > 0 else GREEN}))
			if T >= 1: L.append(_P("lift", 0.2, {"h": 0.25 * T, "life": 1.8 + 0.5 * T}))
			if T >= 2: L.append(_P("burst", 0.3, {"n": 60, "v": 2.0, "g": -1.0, "life": 2.0, "size": 0.12, "col": PALE, "col2": acc, "anchor": "chest"}))
			if T >= 3: L.append(_P("halo", 0.3, {"r": 0.3, "life": 3.0, "col": GOLD, "spikes": 0}))
		9:  # ACID RAIN
			L.append(_P("rain", 0.0, {"r": 0.8 * k, "life": 1.6 + 0.6 * T, "rate": 60.0 * k, "col": GREEN}))
			if T >= 1: L.append(_P("ripples", 0.0, {"r": 0.8 * k, "life": 1.6 + 0.6 * T, "col": acc}))
			if T >= 2: L.append(_P("cloud", 0.0, {"r": 1.0 * k, "life": 1.6 + 0.6 * T}))
			if T >= 3: L.append(_P("bolts", 0.5, {"n": 3, "gap": 0.5, "spread": 2.0, "w": 1.0}))
		10:  # VORTEX
			L.append(_P("spiral", 0.0, {"arms": 2 + T, "r": 0.4 * k + 0.2, "h": 1.8 * k, "life": 1.6 + 0.5 * T, "col": GREEN, "spin": 2.0 + T}))
			if T >= 1: L.append(_P("sigil", 0.0, {"r": 0.9 * k, "life": 1.8 + 0.5 * T, "col": acc}))
			if T >= 2: L.append(_P("lift", 0.0, {"h": 0.6, "life": 2.4}))
			if T >= 3: L.append(_P("column", 0.0, {"r": 1.6, "h": 12.0, "life": 2.6, "a": 0.12, "col": VIOLET}))
		11:  # SHOCKWAVE
			for i in 1 + T:
				L.append(_P("wave", 0.18 * i, {"r": 2.0 * k, "life": 0.8, "col": GREEN if i % 2 == 0 else acc, "w": 0.12}))
			if T >= 1: L.append(_P("shake", 0.0, {"amt": 0.3 * T}))
			if T >= 2: L.append(_P("nova", 0.0, {"r": 1.2 * k, "life": 0.6, "col": acc}))
			if T >= 3: L.append(_P("burst", 0.0, {"n": 160, "v": 7.0, "g": -6.0, "life": 1.2, "size": 0.12, "col": PALE, "col2": VIOLET, "anchor": "base", "flat": true}))
		12:  # AURA
			L.append(_P("aura", 0.0, {"r": 0.6 + 0.3 * T, "life": 1.8 + 0.6 * T, "col": GREEN}))
			if T >= 1: L.append(_P("motes", 0.0, {"n": 20 + 20 * T, "r": 0.7 * k, "life": 2.0 + 0.6 * T, "col": acc, "size": 0.09}))
			if T >= 2: L.append(_P("aura", 0.2, {"r": 1.4 + 0.3 * T, "life": 2.2 + 0.4 * T, "col": acc}))
			if T >= 3: L.append(_P("lift", 0.0, {"h": 0.5, "life": 3.0}))
		13:  # PILLARS
			L.append(_P("pillars", 0.0, {"n": 2 + 2 * T, "r": 0.9 + 0.4 * T, "h": 1.2 + 1.2 * T, "life": 1.4 + 0.4 * T, "col": GREEN}))
			if T >= 1: L.append(_P("sigil", 0.0, {"r": 1.0 + 0.4 * T, "life": 1.6 + 0.4 * T, "col": acc}))
			if T >= 2: L.append(_P("shake", 0.0, {"amt": 0.5}))
			if T >= 3: L.append(_P("pillars", 0.35, {"n": 10, "r": 3.4, "h": 6.0, "life": 1.8, "col": VIOLET}))
		14:  # SIGIL
			L.append(_P("sigil", 0.0, {"r": 0.7 * k + 0.3, "life": 1.8 + 0.6 * T, "col": GREEN, "spokes": 4 + 2 * T}))
			if T >= 1: L.append(_P("column", 0.0, {"r": 0.7 * k, "h": 1.5 * k, "life": 1.8 + 0.6 * T, "a": 0.16, "col": acc}))
			if T >= 2: L.append(_P("sigil", 0.0, {"r": 0.5 * k, "life": 2.4, "col": acc, "y": 2.6, "spokes": 6}))
			if T >= 3: L.append(_P("skybeam", 0.8, {"r": 0.6, "life": 1.0, "col": VIOLET, "shake": 0.6}))
		15:  # SUPERNOVA
			L.append(_P("nova", 0.0, {"r": 0.8 * k, "life": 0.5 + 0.1 * T, "col": GREEN}))
			L.append(_P("burst", 0.0, {"n": int(40 * k), "v": 3.0 * k, "g": -2.0, "life": 1.2, "size": 0.12, "col": PALE, "col2": acc, "anchor": "chest"}))
			if T >= 1: L.append(_P("light", 0.0, {"e": 3.0 + T, "range": 8.0, "life": 0.6, "col": GREEN}))
			if T >= 2: L.append(_P("wave", 0.05, {"r": 3.5 * k, "life": 1.0, "col": acc}))
			if T >= 3: L.append(_P("nova", 0.5, {"r": 4.0, "life": 0.9, "col": VIOLET}))
			if T >= 3: L.append(_P("shake", 0.0, {"amt": 1.0}))
		16:  # ORBS
			L.append(_P("orbs", 0.0, {"n": 2 + 2 * T, "r": 0.6 + 0.2 * T, "life": 1.8 + 0.6 * T, "col": GREEN, "size": 0.07 + 0.02 * T}))
			if T >= 1: L.append(_P("orbs", 0.1, {"n": 1 + T, "r": 0.9 + 0.2 * T, "life": 1.8 + 0.6 * T, "col": acc, "size": 0.06, "rev": true}))
			if T >= 3: L.append(_P("orbs", 0.2, {"n": 8, "r": 1.7, "life": 3.0, "col": VIOLET, "size": 0.1, "high": true}))
		17:  # GEYSER
			L.append(_P("geyser", 0.0, {"v": 2.5 + 1.4 * T, "life": 1.0 + 0.4 * T, "col": PALE, "col2": GREEN}))
			if T >= 1: L.append(_P("wave", 0.0, {"r": 1.2 * k, "life": 0.6, "col": acc}))
			if T >= 2: L.append(_P("lift", 0.1, {"h": 0.7, "life": 2.0}))
			if T >= 3: L.append(_P("rain", 1.0, {"r": 2.0, "life": 2.0, "rate": 140.0, "col": VIOLET}))
		18:  # COMET
			L.append(_P("comet", 0.0, {"size": 0.12 + 0.08 * T, "col": acc if T > 0 else GREEN, "h": 4.0}))
			if T >= 1: L.append(_P("comet", 0.35, {"size": 0.12, "col": GREEN, "h": 4.8, "rev": true}))
			if T >= 2: L.append(_P("comet", 0.7, {"size": 0.18, "col": GOLD, "h": 3.6}))
			if T >= 3: L.append(_P("meteor", 1.1, {"size": 0.4, "col": VIOLET, "boom": 2.2}))
		19:  # CROWN
			L.append(_P("halo", 0.0, {"r": 0.2 + 0.04 * T, "life": 2.0 + 0.6 * T, "col": GREEN if T == 0 else GOLD, "spikes": 4 + 2 * T}))
			if T >= 1: L.append(_P("burst", 0.0, {"n": 40, "v": 1.5, "g": -1.0, "life": 1.2, "size": 0.09, "col": GOLD, "col2": GREEN, "anchor": "head"}))
			if T >= 2: L.append(_P("motes", 0.0, {"n": 40, "r": 0.9, "life": 2.8, "col": GOLD, "size": 0.09}))
			if T >= 3: L.append(_P("skybeam", 0.0, {"r": 0.9, "life": 2.0, "col": GOLD, "soft": true}))
		20:  # RIPPLE
			for i in 2 + T:
				L.append(_P("wave", 0.3 * i, {"r": (1.2 + 0.6 * T), "life": 1.0, "col": GREEN if i % 2 == 0 else acc, "w": 0.06}))
			if T >= 2: L.append(_P("ripples", 0.0, {"r": 1.6, "life": 2.0, "col": acc}))
			if T >= 3: L.append(_P("sigil", 0.0, {"r": 2.4, "life": 2.6, "col": VIOLET}))
		21:  # AURORA
			L.append(_P("curtain", 0.0, {"w": 2.0 * k, "h": 2.6 + 0.4 * T, "life": 2.0 + 0.6 * T, "col": GREEN, "col2": acc}))
			if T >= 2: L.append(_P("motes", 0.0, {"n": 40, "r": 1.0, "life": 2.6, "col": MINT, "size": 0.08}))
			if T >= 3: L.append(_P("curtain", 0.3, {"w": 6.0, "h": 4.2, "life": 2.6, "col": VIOLET, "col2": GREEN, "back": 2.5}))
		22:  # CONFETTI
			L.append(_P("confetti", 0.0, {"n": int(60 * k), "life": 1.8 + 0.4 * T}))
			if T >= 1: L.append(_P("confetti", 0.4, {"n": int(50 * k), "life": 2.0, "high": true}))
			if T >= 2: L.append(_P("rockets", 0.1, {"n": 2, "h": 3.2, "size": 0.12, "col": GOLD}))
			if T >= 3: L.append(_P("confetti", 0.8, {"n": 300, "life": 2.6, "high": true}))
		23:  # CODE RAIN
			L.append(_P("coderain", 0.0, {"r": 0.6 * k + 0.3, "life": 1.6 + 0.6 * T, "rate": 50.0 * k}))
			if T >= 1: L.append(_P("column", 0.0, {"r": 0.6 * k + 0.3, "h": 4.0, "life": 1.6 + 0.6 * T, "a": 0.08, "col": GREEN}))
			if T >= 2: L.append(_P("sigil", 0.0, {"r": 0.9 * k, "life": 2.4, "col": GREEN, "spokes": 12}))
			if T >= 3: L.append(_P("coderain", 0.2, {"r": 4.5, "life": 2.6, "rate": 260.0}))
		24:  # EARTHQUAKE
			L.append(_P("shake", 0.0, {"amt": 0.4 + 0.25 * T}))
			L.append(_P("cracks", 0.0, {"n": 3 + 2 * T, "len": 1.2 + 0.9 * T, "life": 1.8 + 0.5 * T, "col": GREEN}))
			if T >= 1: L.append(_P("burst", 0.0, {"n": 50 + 30 * T, "v": 3.5, "g": -9.0, "life": 1.0, "size": 0.1, "col": LIME, "col2": GREEN, "anchor": "base"}))
			if T >= 2: L.append(_P("pillars", 0.25, {"n": 5, "r": 2.2, "h": 1.6, "life": 1.6, "col": acc, "rock": true}))
			if T >= 3: L.append(_P("geyser", 0.4, {"v": 6.0, "life": 1.4, "col": VIOLET, "col2": GREEN}))
	# what every rarer green gets on top
	if T >= 1:
		L.append(_P("light", 0.0, {"e": 1.0 + 0.8 * T, "range": 5.0 + 2.0 * T, "life": 1.0 + 0.4 * T, "col": acc}))
	if T >= 3:
		L.append(_P("burst", 0.0, {"n": 80, "v": 4.5, "g": -4.0, "life": 1.4, "size": 0.12, "col": GOLD, "col2": VIOLET, "anchor": "chest"}))
		L.append(_P("shake", 0.0, {"amt": 0.5}))
	return L


# =====================================================================
# where things are

func _base(by: int, alpha: float) -> Vector3:
	var p := rig.joint(by, Body.PELVIS, alpha)
	return Vector3(p.x, 0.0, p.z)


func _jt(by: int, n: int, alpha: float) -> Vector3:
	return rig.joint(by, n, alpha)


func _anchor(pt: Dictionary, by: int, alpha: float) -> Vector3:
	match String(pt.get("anchor", "base")):
		"chest":
			return _jt(by, Body.CHEST, alpha)
		"head":
			return _jt(by, Body.HEAD, alpha) + Vector3.UP * 0.2
	return _base(by, alpha) + Vector3.UP * 0.05


# =====================================================================
# building block nodes

func _add_mat(col: Color, a := 1.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(col.r, col.g, col.b, a)
	return mat


func _own(pt: Dictionary, nd: Node3D) -> Node3D:
	add_child(nd)
	pt["nodes"].append(nd)
	return nd


func _mesh(pt: Dictionary, mesh: Mesh, col: Color, a := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _add_mat(col, a)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_own(pt, mi)
	return mi


func _alpha(mi: MeshInstance3D, a: float) -> void:
	(mi.material_override as StandardMaterial3D).albedo_color.a = clampf(a, 0.0, 1.0)


func _cyl_mesh(open := true) -> CylinderMesh:
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 1.0
	cm.radial_segments = 24
	cm.rings = 1
	cm.cap_top = not open
	cm.cap_bottom = not open
	return cm


func _torus(w := 0.08) -> TorusMesh:
	var tm := TorusMesh.new()
	tm.inner_radius = 1.0 - w
	tm.outer_radius = 1.0
	tm.rings = 48
	tm.ring_segments = 6
	return tm


func _sphere() -> SphereMesh:
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 24
	sm.rings = 12
	return sm


func _light(pt: Dictionary, col: Color, rng_m: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = col
	l.omni_range = rng_m
	l.light_energy = 0.0
	l.shadow_enabled = false
	_own(pt, l)
	return l


func _sparks(pt: Dictionary, amount: int, life: float, col_a: Color, col_b: Color, size: float, burst := false, tex := true) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = maxi(amount, 1)
	p.lifetime = life
	p.one_shot = burst
	p.explosiveness = 1.0 if burst else 0.0
	p.local_coords = false
	var qm := QuadMesh.new()
	qm.size = Vector2(size, size)
	p.mesh = qm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	if tex:
		mat.albedo_texture = _spark_tex
	p.material_override = mat
	var g := Gradient.new()
	g.set_color(0, col_a)
	g.set_color(1, Color(col_b.r, col_b.g, col_b.b, 0.0))
	p.color_ramp = g
	var c := Curve.new()
	c.add_point(Vector2(0, 1))
	c.add_point(Vector2(1, 0.2))
	p.scale_amount_curve = c
	p.emitting = false
	_own(pt, p)
	return p


func _seg_xf(p0: Vector3, p1: Vector3, rad: float) -> Transform3D:
	var d := p1 - p0
	var l := maxf(d.length(), 1e-4)
	var y := d / l
	var x := y.cross(Vector3.UP)
	if x.length_squared() < 1e-6:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z := x.cross(y)
	return Transform3D(Basis(x * rad, y * l, z * rad), (p0 + p1) * 0.5)


## Fade in over `fi`, hold, fade out over `fo` before `life`.
func _env(t: float, life: float, fi := 0.2, fo := 0.5) -> float:
	return MathX.smooth(MathX.remap01(t, 0.0, fi)) * (1.0 - MathX.smooth(MathX.remap01(t, life - fo, life)))


# =====================================================================
# parts: set-up

const FLAME_JOINTS := [Body.HEAD, Body.CHEST, Body.SPINE, Body.PELVIS, Body.HA_L, Body.HA_R, Body.EL_L, Body.EL_R, Body.KN_L, Body.KN_R, Body.AN_L, Body.AN_R]
const CONFETTI_COLS := [Color(0.3, 1.0, 0.45), Color(1.0, 0.85, 0.3), Color(0.85, 1.0, 0.9), Color(0.55, 1.0, 0.8), Color(0.8, 0.5, 1.0)]


func _begin(pt: Dictionary, r: Dictionary, alpha: float) -> void:
	var by: int = r["by"]
	var col: Color = pt.get("col", GREEN)
	match String(pt["kind"]):
		"burst":
			var n := int(pt["n"])
			var b := _sparks(pt, n, float(pt["life"]), pt.get("col", PALE), pt.get("col2", GREEN), float(pt["size"]), true)
			b.direction = Vector3.UP
			b.spread = 90.0 if pt.get("flat", false) else 180.0
			if pt.get("flat", false):
				b.flatness = 0.9
			b.initial_velocity_min = float(pt["v"]) * 0.6
			b.initial_velocity_max = float(pt["v"])
			b.gravity = Vector3(0, float(pt["g"]), 0)
			b.damping_min = 1.0
			b.damping_max = 2.0
			b.position = _anchor(pt, by, alpha)
			b.emitting = true
		"column":
			pt["a_mi"] = _mesh(pt, _cyl_mesh(), col)
			if pt.get("core", false):
				pt["b_mi"] = _mesh(pt, _cyl_mesh(), PALE)
		"wave":
			pt["a_mi"] = _mesh(pt, _torus(float(pt.get("w", 0.1))), col)
		"skybeam":
			pt["a_mi"] = _mesh(pt, _cyl_mesh(), col)
			pt["b_mi"] = _mesh(pt, _cyl_mesh(), PALE)
			pt["l"] = _light(pt, col, 9.0)
			pt["base"] = _base(by, alpha) + pt.get("off", Vector3.ZERO)
			if not pt.get("soft", false):
				var d := _sparks(pt, int(40 * float(pt["r"]) + 30), 1.0, PALE, col, 0.12, true)
				d.direction = Vector3.UP
				d.spread = 70.0
				d.initial_velocity_min = 2.5
				d.initial_velocity_max = 6.0 * minf(float(pt["r"]) + 0.6, 1.6)
				d.gravity = Vector3(0, -9.0, 0)
				d.position = pt["base"]
				pt["debris"] = d
		"reticle":
			pt["a_mi"] = _mesh(pt, _torus(0.05), GREEN)
			pt["b_mi"] = _mesh(pt, _torus(0.04), LIME)
			var ticks: Array = []
			for i in 4:
				var bm := BoxMesh.new()
				bm.size = Vector3(0.5, 0.01, 0.05)
				ticks.append(_mesh(pt, bm, GREEN))
			pt["ticks"] = ticks
		"flames":
			var list: Array = []
			var sz := float(pt["size"])
			for n in FLAME_JOINTS:
				var big: bool = n == Body.CHEST or n == Body.SPINE or n == Body.HEAD or n == Body.PELVIS
				var f := _sparks(pt, int((34 if big else 18) * sz), 0.45 if big else 0.36, Color(0.92, 1.0, 0.55), Color(0.05, 0.85, 0.25), (0.34 if big else 0.22) * sz)
				f.direction = Vector3.UP
				f.spread = 18.0
				f.initial_velocity_min = 0.4
				f.initial_velocity_max = 1.1 * sz
				f.gravity = Vector3(0, 3.4 * sz, 0)
				f.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
				f.emission_sphere_radius = (0.09 if big else 0.05) * sz
				f.emitting = true
				list.append(f)
			pt["list"] = list
			pt["l"] = _light(pt, Color(0.35, 1.0, 0.4), 4.0)
		"ring_fire", "ripples", "motes", "rain", "coderain", "geyser", "cloud":
			var e := _sparks(pt, 10, 1.0, PALE, col, 0.1)
			e.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
			e.emission_ring_axis = Vector3.UP
			e.emission_ring_height = 0.05
			match String(pt["kind"]):
				"ring_fire":
					_reset(e, 120, 0.55, Color(0.92, 1.0, 0.55), col, 0.3)
					e.emission_ring_radius = float(pt["r"])
					e.emission_ring_inner_radius = float(pt["r"]) * 0.85
					e.direction = Vector3.UP
					e.spread = 10.0
					e.initial_velocity_min = 0.5
					e.initial_velocity_max = 1.2
					e.gravity = Vector3(0, 3.0, 0)
				"ripples":
					_reset(e, 40, 0.8, PALE, col, 0.22)
					e.emission_ring_radius = float(pt["r"])
					e.emission_ring_inner_radius = 0.0
					e.gravity = Vector3.ZERO
					e.initial_velocity_max = 0.0
					e.initial_velocity_min = 0.0
					var c := Curve.new()
					c.add_point(Vector2(0, 0.2))
					c.add_point(Vector2(1, 1.4))
					e.scale_amount_curve = c
				"motes":
					_reset(e, int(pt["n"]), 1.6, PALE, col, float(pt.get("size", 0.08)))
					e.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
					e.emission_sphere_radius = float(pt["r"])
					e.gravity = Vector3(0, 0.4, 0)
					e.initial_velocity_min = 0.1
					e.initial_velocity_max = 0.4
					e.spread = 180.0
				"rain", "coderain":
					var code: bool = pt["kind"] == "coderain"
					var rate := float(pt.get("rate", 60.0))
					_reset(e, int(rate * 0.7), 0.7, PALE if code else col, GREEN, 0.06 if code else 0.07, not code)
					if code:
						(e.mesh as QuadMesh).size = Vector2(0.05, 0.35)
						e.color_ramp.set_color(0, Color(0.7, 1.0, 0.7))
					e.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
					e.emission_sphere_radius = float(pt["r"])
					e.direction = Vector3.DOWN
					e.spread = 2.0
					e.initial_velocity_min = 6.0 if not code else 3.5
					e.initial_velocity_max = 7.0 if not code else 5.0
					e.gravity = Vector3(0, -4.0, 0)
				"geyser":
					_reset(e, 120, 1.0, pt.get("col", PALE), pt.get("col2", GREEN), 0.16)
					e.emission_ring_radius = 0.35
					e.emission_ring_inner_radius = 0.0
					e.direction = Vector3.UP
					e.spread = 8.0
					e.initial_velocity_min = float(pt["v"]) * 0.8
					e.initial_velocity_max = float(pt["v"]) * 1.2
					e.gravity = Vector3(0, -6.0, 0)
				"cloud":
					_reset(e, 50, 1.6, Color(0.25, 0.45, 0.3, 0.8), Color(0.1, 0.4, 0.2), 0.9)
					e.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
					e.emission_sphere_radius = float(pt["r"])
					e.gravity = Vector3.ZERO
					e.initial_velocity_max = 0.2
					e.spread = 180.0
			e.emitting = true
			pt["e"] = e
		"spiral":
			var arms: Array = []
			for i in int(pt["arms"]):
				var s := _sparks(pt, 60, 0.7, PALE, col, 0.12)
				s.gravity = Vector3.ZERO
				s.initial_velocity_max = 0.1
				s.emitting = true
				arms.append(s)
			pt["arms_n"] = arms
		"orbs":
			var orbs: Array = []
			for i in int(pt["n"]):
				var mi := _mesh(pt, _sphere(), col, 0.9)
				var tr := _sparks(pt, 30, 0.4, PALE, col, float(pt["size"]) * 1.6)
				tr.gravity = Vector3.ZERO
				tr.initial_velocity_max = 0.0
				tr.emitting = true
				orbs.append([mi, tr])
			pt["orbs_n"] = orbs
		"halo":
			pt["a_mi"] = _mesh(pt, _torus(0.18), col)
			var sp: Array = []
			for i in int(pt.get("spikes", 0)):
				var pm := PrismMesh.new()
				pm.size = Vector3(0.07, 0.16, 0.03)
				sp.append(_mesh(pt, pm, col))
			pt["spk"] = sp
		"wings":
			var fs: Array = []
			for side in [-1.0, 1.0]:
				for i in 5:
					var bm := BoxMesh.new()
					bm.size = Vector3(1.0, 1.0, 1.0)
					fs.append([_mesh(pt, bm, col), side, i])
			pt["feathers"] = fs
		"aura":
			pt["a_mi"] = _mesh(pt, _sphere(), col)
		"pillars":
			var ps: Array = []
			for i in int(pt["n"]):
				var a := TAU * i / float(pt["n"]) + _rng.randf() * 0.4
				var mi := _mesh(pt, _cyl_mesh(false), col)
				ps.append([mi, Vector3(cos(a), 0, sin(a)) * float(pt["r"]), 0.08 * i])
			pt["ps"] = ps
		"sigil":
			pt["a_mi"] = _mesh(pt, _torus(0.06), col)
			pt["b_mi"] = _mesh(pt, _torus(0.04), col)
			var sk: Array = []
			for i in int(pt.get("spokes", 6)):
				var bm := BoxMesh.new()
				bm.size = Vector3(1.0, 0.01, 0.035)
				sk.append(_mesh(pt, bm, col))
			pt["spk"] = sk
		"nova":
			pt["a_mi"] = _mesh(pt, _sphere(), col)
			pt["b_mi"] = _mesh(pt, _sphere(), PALE)
		"light":
			pt["l"] = _light(pt, col, float(pt["range"]))
		"shake":
			shake = maxf(shake, float(pt["amt"]))
		"bolts":
			pt["next"] = 0
			pt["bolts"] = []
			pt["l"] = _light(pt, Color(0.5, 1.0, 0.6), 10.0)
			pt["flash"] = 0.0
		"rockets":
			var rk: Array = []
			var cols := [GREEN, LIME, MINT, PALE, col]
			for i in int(pt["n"]):
				var a := -PI * 0.5 + (i - (int(pt["n"]) - 1) * 0.5) * 0.55
				var off := Vector3(cos(a) * 1.9, 0.0, sin(a) * 1.2 - 0.6)
				var c2: Color = col if i % 2 == 0 else cols[i % cols.size()]
				var trail := _sparks(pt, 30, 0.35, PALE, c2, 0.09)
				trail.direction = Vector3.DOWN
				trail.spread = 10.0
				trail.initial_velocity_max = 0.8
				trail.gravity = Vector3(0, -1.0, 0)
				var burst := _sparks(pt, 110, 1.4, c2.lerp(PALE, 0.4), c2, float(pt["size"]) * 1.6, true)
				burst.direction = Vector3.UP
				burst.spread = 180.0
				burst.initial_velocity_min = 2.2
				burst.initial_velocity_max = 2.6 + float(pt["size"]) * 4.0
				burst.gravity = Vector3(0, -2.2, 0)
				burst.damping_min = 1.5
				burst.damping_max = 2.0
				rk.append({"at": 0.05 + i * 0.25, "off": off, "h": float(pt["h"]) + 0.4 * (i % 3), "trail": trail, "burst": burst, "pop": false})
			pt["rk"] = rk
			pt["l"] = _light(pt, col, 8.0)
			pt["fl"] = 0.0
		"meteor", "comet":
			var mi := _mesh(pt, _sphere(), col, 1.0)
			var tr := _sparks(pt, 90, 0.5, PALE, col, float(pt["size"]) * 2.0)
			tr.gravity = Vector3.ZERO
			tr.initial_velocity_max = 0.3
			tr.spread = 180.0
			tr.emitting = true
			pt["a_mi"] = mi
			pt["tr"] = tr
			var b0 := _base(by, alpha)
			if pt["kind"] == "meteor":
				pt["to"] = b0 + pt.get("off", Vector3(0.6, 0, -0.9))
				pt["from"] = pt["to"] + Vector3(-7.0, 16.0, -6.0)
			else:
				var sgn := -1.0 if pt.get("rev", false) else 1.0
				pt["from"] = b0 + Vector3(-9.0 * sgn, float(pt["h"]), -3.0)
				pt["to"] = b0 + Vector3(9.0 * sgn, float(pt["h"]) + 1.5, -3.5)
		"cracks":
			var cs: Array = []
			for i in int(pt["n"]):
				var a := TAU * i / float(pt["n"]) + _rng.randf_range(-0.3, 0.3)
				var pts: Array[Vector3] = [Vector3.ZERO]
				var dir := Vector3(cos(a), 0, sin(a))
				var ln := float(pt["len"]) * _rng.randf_range(0.7, 1.1)
				for s in 5:
					dir = dir.rotated(Vector3.UP, _rng.randf_range(-0.5, 0.5))
					pts.append(pts[-1] + dir * ln / 5.0)
				for s in pts.size() - 1:
					var mi := _mesh(pt, BoxMesh.new(), col)
					cs.append([mi, pts[s], pts[s + 1], float(s) / 5.0])
			pt["cs"] = cs
			pt["base"] = _base(by, alpha)
		"curtain":
			var em: Array = []
			var w := float(pt["w"])
			for i in 9:
				var e := _sparks(pt, 40, 1.4, pt.get("col", GREEN), pt.get("col2", MINT), 0.5)
				e.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
				e.emission_box_extents = Vector3(w / 18.0, 0.4, 0.05)
				e.gravity = Vector3(0, 0.5, 0)
				e.initial_velocity_max = 0.15
				e.emitting = true
				em.append(e)
			pt["em"] = em
		"confetti":
			var c := _sparks(pt, int(pt["n"]), float(pt["life"]), Color.WHITE, Color.WHITE, 0.09, true, false)
			(c.mesh as QuadMesh).size = Vector2(0.07, 0.04)
			var g := Gradient.new()
			for i in CONFETTI_COLS.size():
				var off := float(i) / (CONFETTI_COLS.size() - 1)
				if i < 2:
					g.set_color(i, CONFETTI_COLS[i])
					g.set_offset(i, off)
				else:
					g.add_point(off, CONFETTI_COLS[i])
			c.color_ramp = null
			c.color_initial_ramp = g
			c.direction = Vector3.UP
			c.spread = 35.0
			c.initial_velocity_min = 4.0
			c.initial_velocity_max = 6.5
			c.gravity = Vector3(0, -3.0, 0)
			c.damping_min = 1.0
			c.damping_max = 1.6
			c.angular_velocity_min = -400.0
			c.angular_velocity_max = 400.0
			c.position = _base(by, alpha) + Vector3.UP * (3.8 if pt.get("high", false) else 1.0)
			if pt.get("high", false):
				c.direction = Vector3.DOWN
				c.spread = 80.0
				c.initial_velocity_min = 1.0
				c.initial_velocity_max = 3.0
				c.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
				c.emission_sphere_radius = 1.6
			c.emitting = true


func _reset(e: CPUParticles3D, amount: int, life: float, ca: Color, cb: Color, size: float, tex := true) -> void:
	e.amount = maxi(amount, 1)
	e.lifetime = life
	(e.mesh as QuadMesh).size = Vector2(size, size)
	var g := Gradient.new()
	g.set_color(0, ca)
	g.set_color(1, Color(cb.r, cb.g, cb.b, 0.0))
	e.color_ramp = g
	if not tex:
		(e.material_override as StandardMaterial3D).albedo_texture = null


# =====================================================================
# parts: each frame. Returns true when the part is finished.

func _tick(pt: Dictionary, r: Dictionary, t: float, dt: float, alpha: float) -> bool:
	var by: int = r["by"]
	var base := _base(by, alpha)
	match String(pt["kind"]):
		"glow":
			if t < float(pt["life"]):
				rig.glow[by] = maxf(rig.glow[by], float(pt["amt"]))
			return t > float(pt["life"])
		"lift":
			var life := float(pt["life"])
			var up := MathX.smooth(MathX.remap01(t, 0.0, 0.7)) * (1.0 - MathX.smooth(MathX.remap01(t, life - 0.6, life)))
			rig.lift[by] = up * (float(pt["h"]) + 0.05 * sin(t * 3.4))
			rig.glow[by] = maxf(rig.glow[by], up * 0.8)
			if t > life:
				rig.lift[by] = 0.0
				return true
			return false
		"burst":
			return t > float(pt["life"]) + 0.1
		"column":
			var life2 := float(pt["life"])
			var vis := _env(t, life2, 0.3, 0.6)
			var h := float(pt["h"])
			for key in ["a_mi", "b_mi"]:
				if not pt.has(key):
					continue
				var mi: MeshInstance3D = pt[key]
				var rad := float(pt["r"]) * (1.0 if key == "a_mi" else 0.4)
				mi.position = base + Vector3.UP * h * 0.5
				mi.scale = Vector3(rad, h, rad)
				_alpha(mi, vis * float(pt["a"]) * (1.0 if key == "a_mi" else 1.5) * (0.85 + 0.15 * sin(t * 9.0)))
			return t > life2
		"wave":
			var u := MathX.remap01(t, 0.0, float(pt["life"]))
			var rr := lerpf(0.3, float(pt["r"]), MathX.smooth(u))
			var mi2: MeshInstance3D = pt["a_mi"]
			mi2.position = base + Vector3.UP * 0.04
			mi2.scale = Vector3(rr, 0.05, rr)
			_alpha(mi2, 0.9 * (1.0 - u))
			return u >= 1.0
		"skybeam":
			var life3 := float(pt["life"])
			var soft: bool = pt.get("soft", false)
			var w := MathX.smooth(MathX.remap01(t, 0.0, 0.3 if soft else 0.07)) * (1.0 - MathX.smooth(MathX.remap01(t, life3 * 0.4, life3)))
			var hb := 60.0
			var drop := 0.0 if soft else 1.0 - MathX.smooth(MathX.remap01(t, 0.0, 0.06))
			var bp: Vector3 = pt["base"]
			if soft:
				bp = base
			if not pt.has("hit"):
				pt["hit"] = true
				shake = maxf(shake, float(pt.get("shake", 0.0)))
				if pt.has("debris"):
					(pt["debris"] as CPUParticles3D).emitting = true
				rig.glow[by] = 1.0
			for key in ["a_mi", "b_mi"]:
				var mi3: MeshInstance3D = pt[key]
				var rad2 := float(pt["r"]) * (1.0 if key == "a_mi" else 0.38) * w * (1.0 + 0.06 * sin(t * 40.0))
				mi3.position = bp + Vector3.UP * (hb * 0.5 + drop * hb)
				mi3.scale = Vector3(maxf(rad2, 0.001), hb, maxf(rad2, 0.001))
				_alpha(mi3, (0.35 if key == "a_mi" else 0.8) * minf(w * 1.5, 1.0) * (0.6 if soft else 1.0))
			var l: OmniLight3D = pt["l"]
			l.position = bp + Vector3.UP * 1.5
			l.light_energy = (1.5 + 1.5 * float(pt["r"])) * w
			return t > life3 + 0.8
		"reticle":
			var st: float = r["st"]
			var lock := MathX.smooth(MathX.remap01(t, 0.0, 0.9))
			var vis2 := MathX.smooth(MathX.remap01(t, 0.0, 0.2))
			if st >= 0.0:
				vis2 *= 1.0 - MathX.smooth(MathX.remap01(st, 0.2, 0.5))
			var blink := 0.75 + 0.25 * signf(sin(t * 18.0))
			var rk := float(pt["r"])
			for key in ["a_mi", "b_mi"]:
				var mi4: MeshInstance3D = pt[key]
				var sc := lerpf(2.0, 1.0, lock) * rk * (1.0 if key == "a_mi" else 1.2)
				mi4.position = base + Vector3.UP * 0.03
				mi4.scale = Vector3(sc, 0.05, sc)
				mi4.rotation.y = t * (2.0 if key == "a_mi" else -3.0)
				_alpha(mi4, 0.85 * vis2 * blink)
			var ticks: Array = pt["ticks"]
			for i in ticks.size():
				var mi5: MeshInstance3D = ticks[i]
				var ang := TAU * i / 4.0 + t * 2.0
				var rad3 := lerpf(2.6, 1.3, lock) * rk
				mi5.position = base + Vector3(cos(ang) * rad3, 0.03, sin(ang) * rad3)
				mi5.rotation.y = -ang
				_alpha(mi5, 0.9 * vis2 * blink)
			return st > 0.6
		"flames":
			var st2: float = r["st"]
			var hold := float(pt["hold"])
			var on := (st2 < 0.0 and t < 6.0) or (st2 >= 0.0 and st2 < hold)
			var k := MathX.smooth(MathX.remap01(t, 0.0, 0.25))
			if st2 >= 0.0:
				k *= 1.0 - MathX.smooth(MathX.remap01(st2, hold - 0.5, hold))
			var list: Array = pt["list"]
			var sz := float(pt["size"])
			for i in list.size():
				var f: CPUParticles3D = list[i]
				f.position = _jt(by, FLAME_JOINTS[i], alpha)
				f.emitting = on
				var boost := 1.0 + (0.8 * (1.0 - MathX.remap01(st2, 0.0, 1.2)) if st2 >= 0.0 else 0.0)
				f.initial_velocity_max = 1.1 * boost * sz
				f.gravity = Vector3(0, 3.4 * boost * sz, 0)
			rig.glow[by] = maxf(rig.glow[by], 0.55 * k)
			var l2: OmniLight3D = pt["l"]
			l2.position = _jt(by, Body.CHEST, alpha)
			l2.light_energy = k * sz * (1.2 + 0.5 * sin(t * 23.0) + 0.3 * sin(t * 37.0))
			return not on and st2 > hold + 0.6
		"ring_fire", "ripples", "motes", "rain", "coderain", "geyser", "cloud":
			var e: CPUParticles3D = pt["e"]
			var life4 := float(pt["life"])
			var kd := String(pt["kind"])
			e.position = base + Vector3.UP * 0.03
			if kd == "motes":
				e.position = _jt(by, Body.CHEST, alpha)
			elif kd == "rain" or kd == "coderain":
				e.position = base + Vector3.UP * 5.0
			elif kd == "cloud":
				e.position = base + Vector3.UP * 5.2
			e.emitting = t < life4
			return t > life4 + e.lifetime + 0.1
		"spiral":
			var arms: Array = pt["arms_n"]
			var life5 := float(pt["life"])
			var spin := float(pt.get("spin", 2.0))
			for i in arms.size():
				var s: CPUParticles3D = arms[i]
				var ph := TAU * i / arms.size() + t * TAU * spin * 0.5
				var hh := fmod(t * 1.4 + float(i) / arms.size(), 1.0) * float(pt["h"])
				s.position = base + Vector3(cos(ph), 0.0, sin(ph)) * float(pt["r"]) + Vector3.UP * (0.1 + hh)
				s.emitting = t < life5
			return t > life5 + 0.8
		"orbs":
			var orbs: Array = pt["orbs_n"]
			var life6 := float(pt["life"])
			var vis3 := _env(t, life6, 0.3, 0.4)
			var dirn := -1.0 if pt.get("rev", false) else 1.0
			for i in orbs.size():
				var mi6: MeshInstance3D = orbs[i][0]
				var tr: CPUParticles3D = orbs[i][1]
				var ph2 := TAU * i / orbs.size() + t * 3.2 * dirn
				var y := (1.1 if not pt.get("high", false) else 2.4) + 0.3 * sin(t * 2.0 + i)
				var p := base + Vector3(cos(ph2), 0, sin(ph2)) * float(pt["r"]) * (0.4 + 0.6 * vis3) + Vector3.UP * y
				mi6.position = p
				var sz2 := float(pt["size"]) * vis3
				mi6.scale = Vector3.ONE * maxf(sz2, 0.001)
				_alpha(mi6, 0.9 * vis3)
				tr.position = p
				tr.emitting = t < life6
			return t > life6 + 0.5
		"halo":
			var life7 := float(pt["life"])
			var vis4 := _env(t, life7, 0.3, 0.5)
			var hp := _jt(by, Body.HEAD, alpha) + Vector3.UP * (0.24 + 0.03 * sin(t * 3.0))
			var rr2 := float(pt["r"])
			var mi7: MeshInstance3D = pt["a_mi"]
			mi7.position = hp
			mi7.scale = Vector3(rr2, 0.6, rr2)
			_alpha(mi7, 0.95 * vis4)
			var sp: Array = pt["spk"]
			for i in sp.size():
				var ang2 := TAU * i / sp.size() + t * 0.8
				var mi8: MeshInstance3D = sp[i]
				mi8.position = hp + Vector3(cos(ang2) * rr2, 0.1, sin(ang2) * rr2)
				mi8.rotation = Vector3(0, -ang2 + PI * 0.5, 0)
				_alpha(mi8, 0.95 * vis4)
			return t > life7
		"wings":
			var life8 := float(pt["life"])
			var vis5 := _env(t, life8, 0.4, 0.5)
			var ch := _jt(by, Body.CHEST, alpha)
			var nk := _jt(by, Body.NECK, alpha)
			var back := (ch - (_jt(by, Body.SH_L, alpha) + _jt(by, Body.SH_R, alpha)) * 0.5).normalized()
			var right := (_jt(by, Body.SH_R, alpha) - _jt(by, Body.SH_L, alpha)).normalized()
			var fwd := right.cross(Vector3.UP).normalized()
			var root := ch.lerp(nk, 0.5) - fwd * 0.12
			var flap := 0.35 * sin(t * 4.0)
			var span := float(pt["span"]) * vis5
			for f2 in pt["feathers"]:
				var mi9: MeshInstance3D = f2[0]
				var side: float = f2[1]
				var i2: int = f2[2]
				var ang3 := lerpf(0.9, -0.5, i2 / 4.0) + flap
				var dir := (right * side * cos(ang3) + Vector3.UP * sin(ang3) - fwd * 0.35).normalized()
				var ln := span * (1.0 - 0.12 * i2)
				var tip := root + dir * maxf(ln, 0.01)
				var yy := tip - root
				var xw := yy.cross(fwd).normalized()
				mi9.transform = Transform3D(Basis(fwd * 0.015, yy, xw * 0.13), (root + tip) * 0.5)
				_alpha(mi9, 0.75 * vis5)
			return t > life8
		"aura":
			var life9 := float(pt["life"])
			var vis6 := _env(t, life9, 0.3, 0.5)
			var mi10: MeshInstance3D = pt["a_mi"]
			var rr3 := float(pt["r"]) * (1.0 + 0.06 * sin(t * 6.0))
			mi10.position = _jt(by, Body.CHEST, alpha) - Vector3.UP * 0.2
			mi10.scale = Vector3(rr3 * 0.85, rr3 * 1.25, rr3 * 0.85)
			_alpha(mi10, 0.18 * vis6)
			return t > life9
		"pillars":
			var life10 := float(pt["life"])
			for p2 in pt["ps"]:
				var mi11: MeshInstance3D = p2[0]
				var tt := t - float(p2[2])
				var up2 := MathX.smooth(MathX.remap01(tt, 0.0, 0.18)) * (1.0 - MathX.smooth(MathX.remap01(tt, life10 - 0.5, life10)))
				var hh2 := float(pt["h"]) * up2
				var rad4 := 0.18 if pt.get("rock", false) else 0.14 + 0.03 * float(pt["h"])
				mi11.position = base + p2[1] + Vector3.UP * hh2 * 0.5
				mi11.scale = Vector3(rad4, maxf(hh2, 0.001), rad4)
				_alpha(mi11, 0.55 * up2)
			return t > life10 + 0.4
		"sigil":
			var life11 := float(pt["life"])
			var vis7 := _env(t, life11, 0.3, 0.5)
			var rr4 := float(pt["r"]) * (0.6 + 0.4 * MathX.smooth(MathX.remap01(t, 0.0, 0.4)))
			var y2 := 0.03 + float(pt.get("y", 0.0))
			var a_mi: MeshInstance3D = pt["a_mi"]
			var b_mi: MeshInstance3D = pt["b_mi"]
			a_mi.position = base + Vector3.UP * y2
			a_mi.scale = Vector3(rr4, 0.05, rr4)
			b_mi.position = base + Vector3.UP * y2
			b_mi.scale = Vector3(rr4 * 0.62, 0.05, rr4 * 0.62)
			_alpha(a_mi, 0.85 * vis7)
			_alpha(b_mi, 0.85 * vis7)
			var sk: Array = pt["spk"]
			for i in sk.size():
				var ang4 := TAU * i / sk.size() + t * 1.2
				var mi12: MeshInstance3D = sk[i]
				mi12.position = base + Vector3(cos(ang4), 0, sin(ang4)) * rr4 * 0.8 + Vector3.UP * y2
				mi12.rotation.y = -ang4
				mi12.scale = Vector3(rr4 * 0.4, 1, 1)
				_alpha(mi12, 0.8 * vis7)
			return t > life11
		"nova":
			var u2 := MathX.remap01(t, 0.0, float(pt["life"]))
			var rr5 := float(pt["r"]) * MathX.smooth(u2)
			var c0 := _jt(by, Body.CHEST, alpha)
			var na: MeshInstance3D = pt["a_mi"]
			var nb: MeshInstance3D = pt["b_mi"]
			na.position = c0
			na.scale = Vector3.ONE * maxf(rr5, 0.001)
			nb.position = c0
			nb.scale = Vector3.ONE * maxf(rr5 * 0.5, 0.001)
			_alpha(na, 0.45 * (1.0 - u2))
			_alpha(nb, 0.8 * (1.0 - u2) * (1.0 - u2))
			return u2 >= 1.0
		"light":
			var l3: OmniLight3D = pt["l"]
			var life12 := float(pt["life"])
			var f3 := 1.0 - MathX.remap01(t, 0.0, life12)
			if pt.get("flicker", false):
				f3 *= 0.6 + 0.4 * signf(sin(t * 47.0))
			l3.position = _jt(by, Body.CHEST, alpha) + Vector3.UP * 0.8
			l3.light_energy = float(pt["e"]) * f3
			return t > life12
		"shake":
			return true
		"bolts":
			return _bolts(pt, r, t, dt, alpha)
		"rockets":
			var done := true
			var rise := 0.75
			for k2 in pt["rk"]:
				var u3: float = (t - k2["at"]) / rise
				var trail: CPUParticles3D = k2["trail"]
				var top: Vector3 = base + k2["off"] + Vector3.UP * k2["h"]
				if u3 > 0.0 and u3 < 1.0:
					trail.emitting = true
					var ee := 1.0 - (1.0 - u3) * (1.0 - u3)
					trail.position = base + k2["off"] + Vector3.UP * (0.2 + (k2["h"] - 0.2) * ee)
				else:
					trail.emitting = false
				if u3 >= 1.0 and not k2["pop"]:
					k2["pop"] = true
					pt["fl"] = 1.0
					var bb: CPUParticles3D = k2["burst"]
					bb.position = top
					bb.emitting = true
					shake = maxf(shake, 0.2)
					rig.glow[by] = maxf(rig.glow[by], 0.8)
					(pt["l"] as OmniLight3D).position = top
				if u3 < 3.0:
					done = false
			pt["fl"] = maxf(float(pt["fl"]) - dt * 2.5, 0.0)
			(pt["l"] as OmniLight3D).light_energy = 3.0 * float(pt["fl"])
			return done
		"meteor", "comet":
			var dur := 0.55 if pt["kind"] == "meteor" else 1.3
			var u4 := clampf(t / dur, 0.0, 1.0)
			var from: Vector3 = pt["from"]
			var to: Vector3 = pt["to"]
			var p3 := from.lerp(to, u4 * u4 if pt["kind"] == "meteor" else u4)
			var mi13: MeshInstance3D = pt["a_mi"]
			var tr2: CPUParticles3D = pt["tr"]
			mi13.position = p3
			mi13.scale = Vector3.ONE * float(pt["size"])
			tr2.position = p3
			if u4 >= 1.0:
				mi13.visible = false
				tr2.emitting = false
				if pt["kind"] == "meteor" and not pt.has("boomed"):
					pt["boomed"] = true
					_meteor_boom(pt, r, to, float(pt["boom"]), pt.get("col", GREEN))
				if pt.has("bw"):
					var uw := MathX.remap01(t - dur, 0.0, 0.7)
					var bw: MeshInstance3D = pt["bw"]
					var rw := lerpf(0.3, float(pt["bw_r"]), MathX.smooth(uw))
					bw.position = (pt["bw_at"] as Vector3) + Vector3.UP * 0.04
					bw.scale = Vector3(rw, 0.05, rw)
					_alpha(bw, 0.9 * (1.0 - uw))
			return t > dur + 1.6
		"cracks":
			var life13 := float(pt["life"])
			var vis8 := 1.0 - MathX.smooth(MathX.remap01(t, life13 - 0.6, life13))
			var grow := MathX.remap01(t, 0.0, 0.5)
			var b2: Vector3 = pt["base"]
			for c2 in pt["cs"]:
				var mi14: MeshInstance3D = c2[0]
				var g2 := clampf((grow - float(c2[3])) * 5.0, 0.0, 1.0)
				var p0: Vector3 = b2 + c2[1] + Vector3.UP * 0.02
				var p1: Vector3 = b2 + (c2[1] as Vector3).lerp(c2[2], g2) + Vector3.UP * 0.02
				var dd := p1 - p0
				if dd.length() < 0.002:
					mi14.visible = false
					continue
				mi14.visible = true
				var zz := dd
				var xx := dd.cross(Vector3.UP).normalized() * 0.06
				mi14.transform = Transform3D(Basis(xx, Vector3.UP * 0.01, zz), (p0 + p1) * 0.5)
				_alpha(mi14, 0.9 * vis8 * (0.8 + 0.2 * sin(t * 12.0)))
			return t > life13
		"curtain":
			var life14 := float(pt["life"])
			var em: Array = pt["em"]
			var w2 := float(pt["w"])
			for i in em.size():
				var e2: CPUParticles3D = em[i]
				var x := (float(i) / (em.size() - 1) - 0.5) * w2
				e2.position = base + Vector3(x, float(pt["h"]) + 0.35 * sin(t * 1.5 + i * 0.7), -1.2 - float(pt.get("back", 0.0)) + 0.4 * sin(i * 1.3 + t))
				e2.emitting = t < life14
			return t > life14 + 1.5
		"confetti":
			return t > float(pt["life"]) + 0.2
	return true


func _meteor_boom(pt: Dictionary, r: Dictionary, at: Vector3, k: float, col: Color) -> void:
	var b := _sparks(pt, int(70 * k), 1.0, PALE, col, 0.14, true)
	b.direction = Vector3.UP
	b.spread = 70.0
	b.initial_velocity_min = 2.5
	b.initial_velocity_max = 5.0 * sqrt(k)
	b.gravity = Vector3(0, -9.0, 0)
	b.position = at + Vector3.UP * 0.05
	b.emitting = true
	pt["bw"] = _mesh(pt, _torus(0.1), col)
	pt["bw_r"] = 1.6 * k
	pt["bw_at"] = at
	shake = maxf(shake, 0.3 * k)
	rig.glow[r["by"]] = 1.0


# ------------------------------------------------------------- bolts
func _bolts(pt: Dictionary, r: Dictionary, t: float, dt: float, alpha: float) -> bool:
	var by: int = r["by"]
	var base := _base(by, alpha)
	var nx: int = pt["next"]
	var n := int(pt["n"])
	if nx < n and t >= nx * float(pt["gap"]):
		pt["next"] = nx + 1
		var tgt: Vector3
		if nx == 0 and pt.get("to_head", true):
			tgt = _jt(by, Body.HEAD, alpha) + Vector3.UP * 0.12
		else:
			var a := _rng.randf() * TAU
			tgt = base + Vector3(cos(a), 0.0, sin(a)) * _rng.randf_range(0.6, 1.0) * float(pt["spread"]) + Vector3.UP * 0.02
		_bolt(pt, tgt, float(pt["w"]))
		pt["flash"] = 1.0
		shake = maxf(shake, 0.25 + 0.1 * float(pt["w"]))
		rig.glow[by] = 1.0
		var sp := _sparks(pt, 30, 0.55, PALE, GREEN, 0.10, true)
		sp.direction = Vector3.UP
		sp.spread = 80.0
		sp.initial_velocity_min = 1.5
		sp.initial_velocity_max = 4.0
		sp.gravity = Vector3(0, -8.0, 0)
		sp.position = Vector3(tgt.x, maxf(tgt.y - 0.1, 0.02), tgt.z)
		sp.emitting = true
	pt["flash"] = maxf(float(pt["flash"]) - dt * 5.0, 0.0)
	var bolts: Array = pt["bolts"]
	for i in range(bolts.size() - 1, -1, -1):
		var b: Dictionary = bolts[i]
		b["t"] += dt
		var life := 0.26
		var a2: float = 1.0 - b["t"] / life
		var flick := 1.0 if int(b["t"] * 40.0) % 3 != 1 else 0.35
		for mi in b["segs"]:
			_alpha(mi, maxf(a2, 0.0) * flick * float(mi.get_meta("a")))
		if b["t"] > life:
			for mi in b["segs"]:
				mi.visible = false
			bolts.remove_at(i)
	var l: OmniLight3D = pt["l"]
	l.position = base + Vector3.UP * 3.0
	l.light_energy = 4.0 * float(pt["flash"])
	return int(pt["next"]) >= n and bolts.is_empty() and t > n * float(pt["gap"]) + 0.6


func _bolt(pt: Dictionary, to: Vector3, wk: float) -> void:
	var from := to + Vector3(_rng.randf_range(-2.5, 2.5), 16.0, _rng.randf_range(-1.5, 1.5))
	var pts: Array[Vector3] = [from]
	var n := 11
	for i in range(1, n):
		var u := float(i) / n
		var p := from.lerp(to, u)
		var j := 0.55 * (1.0 - u * 0.6)
		p += Vector3(_rng.randf_range(-j, j), 0.0, _rng.randf_range(-j, j))
		pts.append(p)
	pts.append(to)
	var segs: Array = []
	_bolt_line(pt, pts, segs, wk)
	for k in 2:
		var at := _rng.randi_range(2, n - 4)
		var fp: Array[Vector3] = [pts[at]]
		var dir := (pts[at + 1] - pts[at]).normalized()
		dir = (dir + Vector3(_rng.randf_range(-0.9, 0.9), -0.2, _rng.randf_range(-0.9, 0.9))).normalized()
		for i in 4:
			fp.append(fp[-1] + dir * _rng.randf_range(0.6, 1.1) + Vector3(_rng.randf_range(-0.25, 0.25), 0, _rng.randf_range(-0.25, 0.25)))
		_bolt_line(pt, fp, segs, 0.55 * wk)
	pt["bolts"].append({"t": 0.0, "segs": segs})


func _bolt_line(pt: Dictionary, pts: Array[Vector3], segs: Array, k: float) -> void:
	var cm := _cyl_mesh(false)
	cm.radial_segments = 6
	for i in pts.size() - 1:
		for layer in 2:
			var rad := (0.035 if layer == 0 else 0.14) * k
			var mi := _mesh(pt, cm, PALE if layer == 0 else GREEN, 1.0)
			mi.set_meta("a", 1.0 if layer == 0 else 0.45)
			mi.transform = _seg_xf(pts[i], pts[i + 1], rad)
			segs.append(mi)
