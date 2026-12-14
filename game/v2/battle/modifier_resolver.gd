class_name V2ModifierResolver
extends RefCounted
## Modifier resolver for V2.12C.
##
## Handles stat modifiers, elemental modifiers, and other battle modifiers:
## - ATK/DEF/MAG/SPR buffs and debuffs
## - Elemental resistance changes
## - Killer modifiers
## - Damage mitigation
## - Stat ignore effects
##
## Integrates with existing buff system and provides unified modifier resolution.

const MOD_ATK := "atk"
const MOD_DEF := "def"
const MOD_MAG := "mag"
const MOD_SPR := "spr"
const MOD_HP := "hp"
const MOD_MP := "mp"

# Element names for resistance modifiers
const ELEMENTS := ["fire", "ice", "lightning", "water", 
	"earth", "wind", "light", "dark"]

var _state: V2BattleState = null


func _init(p_state: V2BattleState) -> void:
	_state = p_state


## Apply stat modifier to unit
func apply_stat_modifier(unit: V2BattleUnit, stat: String, 
		pct: float, turns: int, flat: int = 0, 
		caster: V2BattleUnit = null) -> Dictionary:
	# Validate stat
	if stat not in [MOD_ATK, MOD_DEF, MOD_MAG, MOD_SPR, MOD_HP, MOD_MP]:
		return {"ok": false, "reason": "invalid_stat"}
	
	# Apply buff using existing system
	unit.apply_buff(stat, pct, turns, flat)
	
	# Emit event
	_state.emit(V2BattleState.EV_MODIFIER_APPLIED, {
		"target": unit.uid, "stat": stat, "pct": pct,
		"flat": flat, "turns": turns,
		"caster": caster.uid if caster else -1,
		"type": "buff" if pct >= 0 else "debuff"})
	
	return {"ok": true}


## Apply elemental resistance modifier
func apply_elemental_modifier(unit: V2BattleUnit, element: String,
		pct: float, turns: int, caster: V2BattleUnit = null) -> Dictionary:
	if element not in ELEMENTS:
		return {"ok": false, "reason": "invalid_element"}
	
	# Apply as buff with elemental prefix
	var buff_stat := "resist_" + element
	unit.apply_buff(buff_stat, pct, turns)
	
	_state.emit(V2BattleState.EV_MODIFIER_APPLIED, {
		"target": unit.uid, "element": element, "pct": pct,
		"turns": turns, "caster": caster.uid if caster else -1,
		"type": "elemental_resist"})
	
	return {"ok": true}


## Apply all-elements resistance modifier
func apply_all_elements_modifier(unit: V2BattleUnit, pct: float,
		turns: int, caster: V2BattleUnit = null) -> Dictionary:
	unit.apply_buff("resist_all", pct, turns)
	
	_state.emit(V2BattleState.EV_MODIFIER_APPLIED, {
		"target": unit.uid, "element": "all", "pct": pct,
		"turns": turns, "caster": caster.uid if caster else -1,
		"type": "elemental_resist_all"})
	
	return {"ok": true}


## Apply damage mitigation modifier
func apply_mitigation_modifier(unit: V2BattleUnit, pct: float,
		turns: int, damage_type: String = "all",
		caster: V2BattleUnit = null) -> Dictionary:
	var buff_stat := "mitigate_" + damage_type
	unit.apply_buff(buff_stat, pct, turns)
	
	_state.emit(V2BattleState.EV_MODIFIER_APPLIED, {
		"target": unit.uid, "damage_type": damage_type, "pct": pct,
		"turns": turns, "caster": caster.uid if caster else -1,
		"type": "mitigation"})
	
	return {"ok": true}


## Apply stat ignore modifier (offensive)
func apply_ignore_modifier(caster: V2BattleUnit, stat: String,
		pct: float, caster_unit: V2BattleUnit = null) -> Dictionary:
	if stat not in [MOD_DEF, MOD_SPR]:
		return {"ok": false, "reason": "invalid_ignore_stat"}
	
	# Store as meta for action-scoped modifier
	var meta_key := "_ignore_" + stat
	caster.set_meta(meta_key, float(caster.get_meta(meta_key, 0.0)) + pct)
	
	_state.emit(V2BattleState.EV_MODIFIER_APPLIED, {
		"target": caster.uid, "stat": stat, "pct": pct,
		"caster": caster_unit.uid if caster_unit else -1,
		"type": "ignore", "scope": "action"})
	
	return {"ok": true}


## Apply killer modifier (damage bonus vs specific unit types)
func apply_killer_modifier(caster: V2BattleUnit, target_type: String,
		pct: float, turns: int = 0) -> Dictionary:
	var buff_stat := "killer_" + target_type
	caster.apply_buff(buff_stat, pct, turns if turns > 0 else 999)
	
	_state.emit(V2BattleState.EV_MODIFIER_APPLIED, {
		"target": caster.uid, "target_type": target_type, "pct": pct,
		"turns": turns, "type": "killer"})
	
	return {"ok": true}


## Get effective stat with all modifiers
func get_effective_stat(unit: V2BattleUnit, stat: String) -> float:
	# Start with base stat
	var value := unit.stat_base(stat)
	
	# Apply buffs
	value = unit.stat_eff(stat)
	
	# Apply status effect modifiers
	for effect in unit.active_effects:
		if effect.category == V2EffectRegistry.CATEGORY_ADVANCED:
			var sem_text := " ".join(effect.semantics).to_lower()
			# Check for stat-specific modifiers in advanced effects
			if stat in sem_text and "buff" in sem_text:
				value *= 1.0 + float(effect.params.get("stat_buff_pct", 0.0)) / 100.0
			elif stat in sem_text and "debuff" in sem_text:
				value *= 1.0 - float(effect.params.get("stat_debuff_pct", 0.0)) / 100.0
	
	return maxf(value, 0.0)


## Get elemental resistance with modifiers
func get_elemental_resistance(unit: V2BattleUnit, element: String) -> float:
	# Base resistance from unitform
	var base_resist := 0.0
	var elem_idx := V2DamageRules.ELEMENTS.find(element)
	if elem_idx >= 0 and elem_idx < unit.element_resist.size():
		base_resist = float(unit.element_resist[elem_idx])
	
	# Add buff-based resistance
	var buff_resist := unit.buff_pct("resist_" + element)
	var all_resist := unit.buff_pct("resist_all")
	
	# Add effect-based resistance
	var effect_resist := 0.0
	for effect in unit.active_effects:
		if effect.category == V2EffectRegistry.CATEGORY_ELEMENTAL:
			var sem_text := " ".join(effect.semantics).to_lower()
			if element in sem_text and "resist" in sem_text:
				effect_resist += float(effect.params.get("resist_pct", 0.0))
	
	return base_resist + buff_resist + all_resist + effect_resist


## Get damage mitigation for unit
func get_damage_mitigation(unit: V2BattleUnit, damage_type: String = "all") -> float:
	var total_mitigation := 0.0
	
	# Check buffs
	for buff_stat in ["mitigate_all", "mitigate_" + damage_type]:
		total_mitigation += unit.buff_pct(buff_stat)
	
	# Check effects
	for effect in unit.active_effects:
		if effect.category == V2EffectRegistry.CATEGORY_ADVANCED:
			var sem_text := " ".join(effect.semantics).to_lower()
			if "reduce damage" in sem_text or "mitigation" in sem_text:
				var effect_mit := float(effect.params.get("mitigation_pct", 0.0))
				if damage_type == "all" or damage_type in sem_text:
					total_mitigation += effect_mit
	
	return min(100.0, total_mitigation)


## Check if unit has killer bonus vs target
func get_killer_bonus(caster: V2BattleUnit, target: V2BattleUnit) -> float:
	var total_bonus := 0.0
	
	# Check unit categories/types
	var target_type := ""
	if target.is_enemy:
		target_type = "enemy"
	else:
		target_type = "ally"
	
	# Element-based killers
	var target_element := target.element_name.to_lower()
	if target_element != "":
		total_bonus += caster.buff_pct("killer_" + target_element)
	
	# Type-based killers
	total_bonus += caster.buff_pct("killer_" + target_type)
	
	# Race-based killers (if available)
	if target.source_refs.has("race"):
		var race := str(target.source_refs["race"]).to_lower()
		total_bonus += caster.buff_pct("killer_" + race)
	
	return total_bonus


## Apply barrier effect
func apply_barrier(unit: V2BattleUnit, barrier_type: String,
		amount: int, turns: int, caster: V2BattleUnit = null) -> Dictionary:
	var buff_stat := "barrier_" + barrier_type
	unit.apply_buff(buff_stat, 0.0, turns, amount)
	
	_state.emit(V2BattleState.EV_MODIFIER_APPLIED, {
		"target": unit.uid, "barrier_type": barrier_type,
		"amount": amount, "turns": turns,
		"caster": caster.uid if caster else -1,
		"type": "barrier"})
	
	return {"ok": true}


## Get barrier amount for unit
func get_barrier_amount(unit: V2BattleUnit, barrier_type: String = "all") -> int:
	var total := 0
	for buff in unit.buffs.get("barrier_all", []):
		if int(buff.get("turns", 0)) > 0:
			total += int(buff.get("flat", 0))
	
	if barrier_type != "all":
		for buff in unit.buffs.get("barrier_" + barrier_type, []):
			if int(buff.get("turns", 0)) > 0:
				total += int(buff.get("flat", 0))
	
	return total


## Check and consume barrier for damage
func consume_barrier(unit: V2BattleUnit, damage: int, 
		damage_type: String = "all") -> Dictionary:
	var barrier_amount := get_barrier_amount(unit, damage_type)
	if barrier_amount <= 0:
		return {"absorbed": 0, "remaining_damage": damage}
	
	var absorbed := mini(barrier_amount, damage)
	var remaining := damage - absorbed
	
	# Reduce barrier amount
	_reduce_barrier(unit, absorbed, damage_type)
	
	_state.emit(V2BattleState.EV_BARRIER_ABSORB, {
		"target": unit.uid, "absorbed": absorbed,
		"remaining_damage": remaining, "damage_type": damage_type})
	
	return {"absorbed": absorbed, "remaining_damage": remaining}


## Reduce barrier amount after absorption
func _reduce_barrier(unit: V2BattleUnit, amount: int, 
		damage_type: String = "all") -> void:
	var remaining_to_reduce := amount
	
	# Reduce from specific barrier first
	if damage_type != "all":
		var specific_buffs: Array = unit.buffs.get("barrier_" + damage_type, [])
		for buff in specific_buffs:
			if remaining_to_reduce <= 0:
				break
			var current := int(buff.get("flat", 0))
			var reduce := mini(current, remaining_to_reduce)
			buff["flat"] = current - reduce
			remaining_to_reduce -= reduce
	
	# Reduce from all barrier
	if remaining_to_reduce > 0:
		var all_buffs: Array = unit.buffs.get("barrier_all", [])
		for buff in all_buffs:
			if remaining_to_reduce <= 0:
				break
			var current := int(buff.get("flat", 0))
			var reduce := mini(current, remaining_to_reduce)
			buff["flat"] = current - reduce
			remaining_to_reduce -= reduce
	
	# Clean up empty barriers
	for stat in unit.buffs.keys():
		if stat.begins_with("barrier_"):
			unit.buffs[stat] = unit.buffs[stat].filter(
				func(b): return int(b.get("flat", 0)) > 0)


## Clear all modifiers from unit
func clear_modifiers(unit: V2BattleUnit) -> void:
	unit.clear_buffs()
	# Clear action-scoped modifiers
	for key in unit.get_meta_list():
		if key.begins_with("_ignore_") or key.begins_with("_dmg_inc"):
			unit.remove_meta(key)
	
	_state.emit(V2BattleState.EV_MODIFIER_CLEARED, {
		"target": unit.uid, "reason": "manual"})


## Serialize modifier data for battle log
func serialize_modifiers() -> Array:
	var result := []
	for unit in _state.units:
		var modifiers := {
			"unit_uid": unit.uid,
			"buffs": unit.buffs.duplicate(true),
			"element_resist": unit.element_resist.duplicate(),
			"action_modifiers": {}
		}
		
		# Get action-scoped modifiers
		for key in unit.get_meta_list():
			if key.begins_with("_"):
				modifiers["action_modifiers"][key] = unit.get_meta(key)
		
		result.append(modifiers)
	return result
