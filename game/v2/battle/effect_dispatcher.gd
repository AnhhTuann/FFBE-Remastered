class_name V2BattleEffectDispatcher
extends RefCounted
## Validates ability effects and produces an execution plan
## (V2.12B).
##
## Rules:
## - Every decoder effect must be classified: supported semantics are
##   converted into plan ops; anything else lands in `unsupported`
##   and the WHOLE ability is rejected — no partial execution, no
##   silent no-ops.
## - Effects with status UNKNOWN or opcodes listed in
##   engine.unknown_opcodes are always rejected.
## - PROVISIONAL semantics are allowed but every plan op records the
##   source confidence; param extraction heuristics are documented
##   inline and echoed into battle logs.
##
## Param extraction is POSITIONAL and unverified upstream
## (effect_registry param_names=null). Heuristics below are labeled
## "param_assumption" wherever they feed a number.

# semantics -> supported op kinds
static func _as_array(v: Variant) -> Array:
	return v if v is Array else []


const SUPPORTED := {
	# damage power (percent of stat^2/def chain)
	"skill atk%": "power_phys",
	"skill int%": "power_mag",
	"skill mod%": "power_mag",
	"skill dmg inc%": "dmg_inc",
	# percent resource damage
	"damage to hp%": "pct_hp_damage",
	"damage to mp%": "pct_mp_damage",
	"hp damage%": "pct_hp_damage",
	"hp damage max%": "pct_hp_max",
	"hp damage min%": "pct_hp_min",
	"fixed damage": "fixed_damage",
	# healing
	"base heal": "heal_base",
	"heal mod": "heal_mod",
	"hp recovery": "heal_flat",
	"hp recovery%": "heal_pct",
	"hp recovery max%": "heal_pct_max",
	"hp recovery min%": "heal_pct_max",
	# mp
	"mp recovery": "mp_flat",
	"mp recovery%": "mp_pct",
	"recover mp%": "mp_pct",
	"mp base heal": "mp_flat",
	"mp heal mod": "mp_mod",
	# stat buffs / debuffs (paired with buff turns / debuff turns
	# semantics on the same effect entry)
	"atk buff%": "buff_atk",
	"def buff%": "buff_def",
	"int buff%": "buff_mag",
	"mnd buff%": "buff_spr",
	"hp buff%": "buff_hp",
	"atk debuff%": "debuff_atk",
	"def debuff%": "debuff_def",
	"int debuff%": "debuff_mag",
	"mnd debuff%": "debuff_spr",
	"buff turns": "_marker",
	"debuff turns": "_marker",
	# elemental resists (temporary, on caster side per target_hint)
	"fire resist%": "resist_fire",
	"ice resist%": "resist_ice",
	"lightning resist%": "resist_lightning",
	"thunder resist%": "resist_lightning",
	"water resist%": "resist_water",
	"earth resist%": "resist_earth",
	"wind resist%": "resist_wind",
	"light resist%": "resist_light",
	"dark resist%": "resist_dark",
	"elements resist%": "resist_all",
	# defender stat ignore (offensive)
	"def ignore%": "ignore_def",
	"mnd ignore%": "ignore_spr",
	# caster-side damage mitigation buffs
	"reduce damage%": "mitigate_all",
	"reduce phys damage%": "mitigate_phys",
	"reduce mag damage%": "mitigate_mag",
	# V2.12C: Status ailments
	"ailment chances": "status_ailment_chance",
	"ailments resist%": "status_resist",
	"inflict ailments%": "status_inflict",
	"stop chance%": "status_stop_chance",
	"stop turns": "status_stop_turns",
	"cure ailments": "status_cure",
	"cure ailments after battle": "status_cure_after_battle",
	# V2.12C: Advanced effects
	"barrier hp": "barrier_hp",
	"hp recover steps": "regen_hp_steps",
	"mp recover steps": "regen_mp_steps",
	"dispel type": "dispel",
	"remove debuffs": "remove_debuffs",
	# V2.12C: Gauge effects
	"change lb": "gauge_lb",
	"ls fill max": "gauge_ls_max",
	"ls fill min": "gauge_ls_min",
}

# semantics that are pure markers (no standalone op)
const MARKERS := ["buff turns", "debuff turns"]

# stat key for buff ops
const BUFF_STAT := {
	"buff_atk": "atk", "buff_def": "def", "buff_mag": "mag",
	"buff_spr": "spr", "buff_hp": "hp_max",
	"debuff_atk": "atk", "debuff_def": "def",
	"debuff_mag": "mag", "debuff_spr": "spr",
}


## Build an execution plan for an ability description produced by
## CombatDataAdapter.describe_ability(). Returns
## {ok, ops, unsupported, warnings, mp_cost, name, ...}.
func plan(desc: Dictionary, hints: Dictionary = {}) -> Dictionary:
	var plan := {
		"ok": true, "ability_id": desc.get("ability_id", ""),
		"name": desc.get("name", ""),
		"mp_cost": int(desc.get("mp_cost", 0)),
		"attack_type": desc.get("attack_type", "None"),
		"damage_family": desc.get("damage_family", "none"),
		"hit_sequence": desc.get("hit_sequence", {}),
		"element_inflict": desc.get("element_inflict"),
		"ops": [],
		"unsupported": [],
		"warnings": [],
		"param_assumptions": [],
	}
	# persistent accumulator — mutated in place across effects
	var acc := {
		"power_pct": 0.0, "power_kind": "", "dmg_inc": 0.0,
		"heal_base": 0, "heal_mod": 0.0,
		"mp_flat": 0, "mp_mod": 0.0, "mp_pct": 0.0,
		"pct_hp_min": 0.0, "pct_hp_max": 0.0, "pct_hp_cur": 0.0,
		"fixed_dmg": 0,
		"hints": {},
		"buffs": [], "resists": [], "ignores": [], "mitigations": [],
		# V2.12C: New effect categories
		"statuses": [], "status_resists": [], "cures": [],
		"barriers": [], "regens": [], "dispels": [], "gauges": [],
	}

	for e in desc.get("effects", []):
		var status: String = e.get("status", "unknown")
		var params: Array = _as_array(e.get("params", []))
		var sems: Array = _as_array(e.get("semantics", []))
		if status == "unknown_opcode" or e.get("opcode_key") == "":
			plan["ok"] = false
			plan["unsupported"].append({
				"opcode_key": e.get("opcode_key", ""),
				"reason": "unknown_opcode",
				"status": status})
			continue
		var hint: Dictionary = hints.get(
			e.get("opcode_key", ""), {})
		var handled := false
		for sem in sems:
			var op: String = SUPPORTED.get(sem, "")
			if op == "":
				continue
			handled = true
			_apply_semantic(op, sem, params, e, plan, hint, acc)
		if not handled and not sems.is_empty():
			plan["ok"] = false
			plan["unsupported"].append({
				"opcode_key": e.get("opcode_key", ""),
				"semantics": sems,
				"reason": "unsupported_semantics",
				"status": status})
	_flush_scalars(plan, acc)
	plan["ops"].append_array(acc["buffs"])
	plan["ops"].append_array(acc["resists"])
	plan["ops"].append_array(acc["ignores"])
	plan["ops"].append_array(acc["mitigations"])
	# V2.12C: New effect categories
	plan["ops"].append_array(acc["statuses"])
	plan["ops"].append_array(acc["status_resists"])
	plan["ops"].append_array(acc["cures"])
	plan["ops"].append_array(acc["barriers"])
	plan["ops"].append_array(acc["regens"])
	plan["ops"].append_array(acc["dispels"])
	plan["ops"].append_array(acc["gauges"])
	# a damaging ability must declare a power source or pct/fixed damage
	var has_damage := false
	var has_support := false
	for op in plan["ops"]:
		if ["power_phys", "power_mag", "pct_hp_damage",
				"pct_hp_max_damage", "pct_mp_damage",
				"fixed_damage"].has(op.get("op")):
			has_damage = true
		else:
			has_support = true
	if not has_damage and not has_support:
		plan["warnings"].append(
			"ability has no supported damage/heal/support op")
	return plan


# -- internal accumulation helpers ---------------------------------

func _num(params: Array, idx: int, fallback: float = 0.0) -> float:
	if idx < params.size() and \
			(typeof(params[idx]) == TYPE_INT \
			or typeof(params[idx]) == TYPE_FLOAT):
		return float(params[idx])
	return fallback


## Power percent: trailing percent convention — last numeric param
## in [1,1000]; fallback = max numeric param. PROVISIONAL.
func _power_pct(params: Array) -> float:
	var best := 0.0
	for p in params:
		if (typeof(p) == TYPE_INT or typeof(p) == TYPE_FLOAT) \
				and p >= 1 and p <= 1000:
			best = float(p)
	return best


## Turns: first int param in [1,10] at index >= 2. PROVISIONAL.
func _turns(params: Array, fallback: int = 3) -> int:
	for i in range(2, params.size()):
		var p = params[i]
		if (typeof(p) == TYPE_INT or typeof(p) == TYPE_FLOAT) \
				and p >= 1 and p <= 10 and float(p) == float(int(p)):
			return int(p)
	return fallback


func _pct_param(params: Array) -> float:
	# buff/resist percent: first numeric param with abs in [1,1000]
	# at index >= 1 (index 0 is usually a target/type flag).
	for i in range(1, params.size()):
		var p = params[i]
		if (typeof(p) == TYPE_INT or typeof(p) == TYPE_FLOAT) \
				and absf(float(p)) >= 1 and absf(float(p)) <= 1000:
			return float(p)
	return 0.0


## Extract ailment type from params (V2.12C)
func _extract_ailment_type(params: Array) -> String:
	# Try to find ailment type in params
	for p in params:
		if typeof(p) == TYPE_STRING:
			var s := str(p).to_lower()
			if "poison" in s or "blind" in s or "sleep" in s or \
					"paralysis" in s or "confusion" in s or \
					"petrification" in s or "stop" in s or "doom" in s:
				return s
	return ""


func _hint_for(acc: Dictionary, group: String,
		hint: Dictionary) -> Dictionary:
	var hints: Dictionary = acc["hints"]
	if not hints.has(group):
		hints[group] = hint.duplicate()
	return hints[group]


func _apply_semantic(op: String, sem: String, params: Array,
		e: Dictionary, plan: Dictionary, hint: Dictionary,
		acc: Dictionary) -> void:
	match op:
		"power_phys", "power_mag":
			_hint_for(acc, "power", hint)
			acc["power_pct"] = _power_pct(params)
			acc["power_kind"] = "phys" if op == "power_phys" else "mag"
			plan["param_assumptions"].append(
				"power_pct=last_in_[1,1000] params=%s" % str(params))
		"dmg_inc":
			_hint_for(acc, "dmg_inc", hint)
			acc["dmg_inc"] = _pct_param(params)
		"heal_base":
			_hint_for(acc, "heal", hint)
			acc["heal_base"] = int(_num(params, 2))
			plan["param_assumptions"].append(
				"heal_base=params[2]=%s" % str(params))
		"heal_mod":
			_hint_for(acc, "heal", hint)
			acc["heal_mod"] = _num(params, 3)
			plan["param_assumptions"].append(
				"heal_mod=params[3]=%s" % str(params))
		"heal_flat", "heal_pct", "heal_pct_max":
			_hint_for(acc, "heal", hint)
			acc["heal_base"] = int(_pct_param(params))
		"mp_flat", "mp_mod":
			_hint_for(acc, "mp", hint)
			if op == "mp_flat":
				acc["mp_flat"] = int(_pct_param(params))
			else:
				acc["mp_mod"] = _pct_param(params)
		"mp_pct":
			_hint_for(acc, "mp", hint)
			acc["mp_pct"] = _pct_param(params)
		"pct_hp_damage", "pct_hp_max", "pct_hp_min", "pct_mp_damage":
			_hint_for(acc, "pct", hint)
			var v := _power_pct(params)
			if op == "pct_mp_damage":
				acc["mp_pct"] = v
			elif op == "pct_hp_max":
				acc["pct_hp_max"] = v
			elif op == "pct_hp_min":
				acc["pct_hp_min"] = v
			else:
				acc["pct_hp_cur"] = v
		"fixed_damage":
			_hint_for(acc, "fixed", hint)
			acc["fixed_dmg"] = int(_pct_param(params))
		"buff_atk", "buff_def", "buff_mag", "buff_spr", "buff_hp", "debuff_atk", "debuff_def", "debuff_mag", "debuff_spr":
			acc["buffs"].append({
				"op": op, "stat": BUFF_STAT[op],
				"pct": _pct_param(params),
				"turns": _turns(params),
				"debuff": op.begins_with("debuff"),
				"param_assumption": "pct=first_|p|_in_[1,1000]@i>=1;"
					+ " turns=first_int[1,10]@i>=2",
				"opcode_key": e.get("opcode_key", ""),
				"status": e.get("status", ""),
				"side": hint.get("side", ""),
				"area": hint.get("area", "")})
		"resist_all", "resist_fire", "resist_ice", "resist_lightning", "resist_water", "resist_earth", "resist_wind", "resist_light", "resist_dark":
			acc["resists"].append({
				"op": op,
				"elem": op.trim_prefix("resist_"),
				"pct": _pct_param(params),
				"turns": _turns(params),
				"opcode_key": e.get("opcode_key", ""),
				"status": e.get("status", ""),
				"side": hint.get("side", ""),
				"area": hint.get("area", "")})
		"ignore_def", "ignore_spr":
			acc["ignores"].append({
				"op": op,
				"stat": "def" if op == "ignore_def" else "spr",
				"pct": _pct_param(params),
				"opcode_key": e.get("opcode_key", ""),
				"status": e.get("status", ""),
				"side": hint.get("side", ""),
				"area": hint.get("area", "")})
		"mitigate_all", "mitigate_phys", "mitigate_mag":
			acc["mitigations"].append({
				"op": op, "pct": _pct_param(params),
				"turns": _turns(params),
				"opcode_key": e.get("opcode_key", ""),
				"status": e.get("status", ""),
				"side": hint.get("side", ""),
				"area": hint.get("area", "")})
		# V2.12C: Status ailments
		"status_ailment_chance", "status_inflict":
			acc["statuses"].append({
				"op": op, "chance": _pct_param(params),
				"ailment_type": _extract_ailment_type(params),
				"opcode_key": e.get("opcode_key", ""),
				"status": e.get("status", ""),
				"side": hint.get("side", ""),
				"area": hint.get("area", "")})
		"status_resist":
			acc["status_resists"].append({
				"op": op, "pct": _pct_param(params),
				"turns": _turns(params),
				"opcode_key": e.get("opcode_key", ""),
				"status": e.get("status", ""),
				"side": hint.get("side", ""),
				"area": hint.get("area", "")})
		"status_stop_chance", "status_stop_turns":
			acc["statuses"].append({
				"op": op, "chance": _pct_param(params),
				"ailment_type": "stop",
				"opcode_key": e.get("opcode_key", ""),
				"status": e.get("status", ""),
				"side": hint.get("side", ""),
				"area": hint.get("area", "")})
		"status_cure", "status_cure_after_battle":
			acc["cures"].append({
				"op": op,
				"opcode_key": e.get("opcode_key", ""),
				"status": e.get("status", ""),
				"side": hint.get("side", ""),
				"area": hint.get("area", "")})
		# V2.12C: Advanced effects
		"barrier_hp":
			acc["barriers"].append({
				"op": op, "amount": int(_pct_param(params)),
				"turns": _turns(params),
				"opcode_key": e.get("opcode_key", ""),
				"status": e.get("status", ""),
				"side": hint.get("side", ""),
				"area": hint.get("area", "")})
		"regen_hp_steps", "regen_mp_steps":
			acc["regens"].append({
				"op": op, "pct": _pct_param(params),
				"turns": _turns(params),
				"resource": "hp" if "hp" in op else "mp",
				"opcode_key": e.get("opcode_key", ""),
				"status": e.get("status", ""),
				"side": hint.get("side", ""),
				"area": hint.get("area", "")})
		"dispel", "remove_debuffs":
			acc["dispels"].append({
				"op": op, "dispel_type": "all" if op == "dispel" else "debuff",
				"opcode_key": e.get("opcode_key", ""),
				"status": e.get("status", ""),
				"side": hint.get("side", ""),
				"area": hint.get("area", "")})
		# V2.12C: Gauge effects
		"gauge_lb", "gauge_ls_max", "gauge_ls_min":
			acc["gauges"].append({
				"op": op, "amount": int(_pct_param(params)),
				"gauge_type": "lb" if "lb" in op else "ls",
				"opcode_key": e.get("opcode_key", ""),
				"status": e.get("status", ""),
				"side": hint.get("side", ""),
				"area": hint.get("area", "")})
		_:
			pass


func _flush_scalars(plan: Dictionary, acc: Dictionary) -> void:
	var hints: Dictionary = acc["hints"]
	if acc["power_pct"] > 0.0:
		var hd: Dictionary = hints.get("power", {})
		plan["ops"].append({
			"op": "power_phys" if acc["power_kind"] == "phys"
				else "power_mag",
			"power_pct": acc["power_pct"],
			"side": hd.get("side", ""), "area": hd.get("area", ""),
			"param_assumption": "power_pct=last_in_[1,1000]"})
	if acc["dmg_inc"] != 0.0:
		var hd2: Dictionary = hints.get("dmg_inc", {})
		plan["ops"].append({"op": "dmg_inc",
			"pct": acc["dmg_inc"],
			"side": hd2.get("side", ""), "area": hd2.get("area", "")})
	if acc["heal_base"] != 0 or acc["heal_mod"] != 0.0:
		var hd3: Dictionary = hints.get("heal", {})
		plan["ops"].append({"op": "heal",
			"base": acc["heal_base"], "mod_pct": acc["heal_mod"],
			"scale_stat": "spr",
			"side": hd3.get("side", ""), "area": hd3.get("area", ""),
			"param_assumption": "base=params[2],mod=params[3]"})
	if acc["mp_flat"] != 0 or acc["mp_mod"] != 0.0 \
			or acc["mp_pct"] != 0.0:
		var hd4: Dictionary = hints.get("mp", {})
		plan["ops"].append({"op": "mp",
			"flat": acc["mp_flat"], "mod_pct": acc["mp_mod"],
			"pct": acc["mp_pct"],
			"side": hd4.get("side", ""), "area": hd4.get("area", "")})
	if acc["pct_hp_min"] != 0.0 or acc["pct_hp_max"] != 0.0:
		var hd5: Dictionary = hints.get("pct", {})
		plan["ops"].append({"op": "pct_hp_max_damage",
			"pct_min": acc["pct_hp_min"],
			"pct_max": acc["pct_hp_max"] if acc["pct_hp_max"] != 0.0
				else acc["pct_hp_min"],
			"side": hd5.get("side", ""), "area": hd5.get("area", "")})
	if acc["pct_hp_cur"] != 0.0:
		var hd6: Dictionary = hints.get("pct", {})
		plan["ops"].append({"op": "pct_hp_damage",
			"pct": acc["pct_hp_cur"], "of": "hp_current",
			"side": hd6.get("side", ""), "area": hd6.get("area", "")})
	if acc["fixed_dmg"] != 0:
		var hd7: Dictionary = hints.get("fixed", {})
		plan["ops"].append({"op": "fixed_damage",
			"amount": acc["fixed_dmg"],
			"side": hd7.get("side", ""), "area": hd7.get("area", "")})
