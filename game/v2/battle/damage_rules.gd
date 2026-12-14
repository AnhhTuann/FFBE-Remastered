class_name V2DamageRules
extends RefCounted
## Configurable damage/heal rule profiles (V2.12B).
##
## Every profile records evidence class and confidence. The default
## profile implements the community-derived FFBE chain documented in
## docs/v2/research/original-ffbe/mechanics_registry.json
## (MEC-DMG-01/02/03, verification=PARTIAL, sources=community_wiki):
##
##   phys: DMG = ATK^2 / DEF_eff * power * element_mult * variance
##   mag:  DMG = MAG^2 / SPR_eff * power * element_mult * variance
##
## Unresolved in source (level-correction table, weapon variance,
## rounding order): exposed as profile params defaulting to neutral,
## each recorded in the calculation breakdown. NOTHING here is
## claimed as verified original behavior — confidence is
## COMMUNITY_PROVISIONAL unless a profile says otherwise.

const CONF_COMMUNITY := "COMMUNITY_PROVISIONAL"
const CONF_SOURCE := "SOURCE_DERIVED"
const CONF_EXPERIMENTAL := "EXPERIMENTAL"

# element id -> index into unitform element_resist array.
# Order assumption PROVISIONAL: FFBE community order
# Fire, Ice, Lightning, Water, Earth, Wind, Light, Dark.
const ELEMENTS := ["fire", "ice", "lightning", "water",
	"earth", "wind", "light", "dark"]
const ELEMENT_MULT := {"weak": 1.5, "normal": 1.0, "resist": 0.5,
	"null": 0.0, "absorb": -1.0}

var profiles := {}


func _init() -> void:
	register_default_profiles()


func register_default_profiles() -> void:
	profiles["ffbe-provisional-1"] = {
		"id": "ffbe-provisional-1",
		"confidence": CONF_COMMUNITY,
		"evidence": "MEC-DMG-01/02/03 community_wiki PARTIAL; "
			+ "params positional semantics unverified",
		"description": "ATK^2/DEF_eff and MAG^2/SPR_eff chain, "
			+ "uniform variance, floor rounding",
		"variance_min": 0.85,
		"variance_max": 1.0,
		"power_scale": 1.0,          # skill% -> multiplier /100
		"level_correction": 1.0,     # unresolved in source -> neutral
		"weapon_variance": 1.0,      # unresolved in source -> neutral
		"rounding": "floor",
		"crit_multiplier": 1.5,      # MEC-DMG exception (community)
		"crit_chance": 0.0,          # not modeled in V2.12B
		"def_floor": 1.0,
		"element_table": ELEMENTS.duplicate(),
		"element_mult": ELEMENT_MULT.duplicate(),
	}
	profiles["ffbe-fixed-1"] = {
		"id": "ffbe-fixed-1",
		"confidence": CONF_EXPERIMENTAL,
		"evidence": "explicit experimental profile for tests",
		"description": "flat damage = power, no variance",
		"variance_min": 1.0, "variance_max": 1.0,
		"power_scale": 1.0, "level_correction": 1.0,
		"weapon_variance": 1.0, "rounding": "floor",
		"crit_multiplier": 1.0, "crit_chance": 0.0,
		"def_floor": 1.0,
		"element_table": ELEMENTS.duplicate(),
		"element_mult": ELEMENT_MULT.duplicate(),
	}


func get_profile(id: String) -> Dictionary:
	return profiles.get(id, {})


func profile_ids() -> Array:
	return profiles.keys()


func element_index(name: String) -> int:
	var n := name.to_lower()
	return ELEMENTS.find(n)


func element_mult_for(profile: Dictionary, attack_element: int,
		defender_resist: Array) -> Dictionary:
	## defender_resist: raw element_resist array (8 entries, -100..100
	## community convention where positive = resist). PROVISIONAL
	## mapping: >=50 resist(0.5), <=-50 weak(1.5), else normal.
	if attack_element < 0 or attack_element >= ELEMENTS.size():
		return {"mult": 1.0, "kind": "normal", "resist_value": 0}
	var rv := 0
	if attack_element < defender_resist.size():
		rv = int(defender_resist[attack_element])
	var kind := "normal"
	var mult := 1.0
	if rv >= 50:
		kind = "resist"
		mult = float(profile["element_mult"]["resist"])
	elif rv <= -50:
		kind = "weak"
		mult = float(profile["element_mult"]["weak"])
	return {"mult": mult, "kind": kind, "resist_value": rv}


## Core damage formula. All inputs are effective (buffed) stats.
## power_pct: ability power as percent (e.g. 180 = 180%).
## Returns {amount, breakdown, confidence}.
func compute_damage(profile: Dictionary, attacker: V2BattleUnit,
		defender: V2BattleUnit, opts: Dictionary) -> Dictionary:
	var family: String = opts.get("family", "physical")
	var power_pct: float = opts.get("power_pct", 100.0)
	var attack_element: int = opts.get("element", -1)
	var rng: V2BattleRNG = opts.get("rng")
	var defender_resist: Array = opts.get("defender_resist", [])

	var atk_stat := attacker.atk_eff() if family != "magic" \
		else attacker.mag_eff()
	var def_stat: float
	if opts.has("def_stat_override"):
		def_stat = float(opts["def_stat_override"])
	else:
		def_stat = defender.def_eff() if family != "magic" \
			else defender.spr_eff()
	def_stat = maxf(def_stat, float(profile["def_floor"]))

	var el := element_mult_for(profile, attack_element,
		defender_resist)
	var power := power_pct / 100.0 * float(profile["power_scale"])
	var base := pow(atk_stat, 2.0) / def_stat * power \
		* float(profile["level_correction"]) \
		* float(profile["weapon_variance"])
	var var_min := float(profile["variance_min"])
	var var_max := float(profile["variance_max"])
	var variance := 1.0
	if rng != null and var_max > var_min:
		variance = rng.variance(var_min, var_max)
	var raw: float = base * float(el["mult"]) * variance
	var amount := int(floor(raw))
	var breakdown := {
		"family": family, "power_pct": power_pct,
		"atk_stat": atk_stat, "def_stat": def_stat,
		"element_mult": el["mult"], "element_kind": el["kind"],
		"element_resist_value": el["resist_value"],
		"variance": variance,
		"level_correction": profile["level_correction"],
		"weapon_variance": profile["weapon_variance"],
		"base_before_variance": base,
		"raw": raw,
	}
	return {"amount": amount, "breakdown": breakdown,
		"confidence": profile["confidence"],
		"ruleset": profile["id"]}


## Heal: base + mod% of a scaling stat. Positional param semantics are
## unverified (registry: param_names null) — extraction heuristic is
## recorded in breakdown["param_assumption"].
func compute_heal(profile: Dictionary, caster: V2BattleUnit,
		target: V2BattleUnit, opts: Dictionary) -> Dictionary:
	var base := int(opts.get("base", 0))
	var mod_pct := float(opts.get("mod_pct", 0))
	var scale_stat := str(opts.get("scale_stat", "spr"))
	var scale := target.stat_eff(scale_stat) \
		if opts.get("scale_target", false) \
		else caster.stat_eff(scale_stat)
	var amount := base + int(round(scale * mod_pct / 100.0))
	return {"amount": max(0, amount),
		"breakdown": {"base": base, "mod_pct": mod_pct,
			"scale_stat": scale_stat, "scale_value": scale,
			"param_assumption": "positional params unverified; "
				+ "base=param[2], mod=param[3] heuristic"},
		"confidence": profile["confidence"],
		"ruleset": profile["id"]}


## Percent-of-max-HP damage (e.g. 'hp damage max%/min%').
func compute_percent_hp_damage(profile: Dictionary,
		target: V2BattleUnit, pct_min: float, pct_max: float,
		rng: V2BattleRNG) -> Dictionary:
	var pct := pct_min
	if rng != null and pct_max > pct_min:
		pct = rng.rangef(pct_min, pct_max, "pct_hp_damage")
	var amount := int(floor(target.hp_max * pct / 100.0))
	return {"amount": amount,
		"breakdown": {"pct": pct, "of": "hp_max"},
		"confidence": profile["confidence"],
		"ruleset": profile["id"]}
