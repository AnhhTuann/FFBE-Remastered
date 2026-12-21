class_name V2StatusResolver
extends RefCounted
## Status ailment resolver for V2.12C.
##
## Handles application, resistance, and effects of status ailments:
## - Poison, Blind, Sleep, Paralysis, Confusion, Petrification, Stop
## - Doom and delayed effects
## - Status resistance calculations
## - Status removal and cure
##
## All mechanics are evidence-backed with confidence classifications.

const STATUS_POISON := "poison"
const STATUS_BLIND := "blind"
const STATUS_SLEEP := "sleep"
const STATUS_PARALYSIS := "paralysis"
const STATUS_CONFUSION := "confusion"
const STATUS_PETRIFICATION := "petrification"
const STATUS_STOP := "stop"
const STATUS_DOOM := "doom"

# Status effect parameters (PROVISIONAL - community-derived)
const STATUS_PARAMS = {
	"poison": {
		"damage_pct": 5.0,        # % max HP per turn
		"duration": 5,
		"resistance_stat": "spr",
		"confidence": "COMMUNITY_DERIVED"
	},
	"blind": {
		"accuracy_penalty": 50.0,  # % accuracy reduction
		"duration": 5,
		"resistance_stat": "spr",
		"confidence": "COMMUNITY_DERIVED"
	},
	"sleep": {
		"skip_turns": 1,          # turns to skip
		"duration": 3,
		"resistance_stat": "spr",
		"confidence": "COMMUNITY_DERIVED"
	},
	"paralysis": {
		"skip_chance": 30.0,      # % chance to skip turn
		"duration": 5,
		"resistance_stat": "spr",
		"confidence": "COMMUNITY_DERIVED"
	},
	"confusion": {
		"self_damage_chance": 25.0, # % chance to hit self
		"duration": 5,
		"resistance_stat": "spr",
		"confidence": "COMMUNITY_DERIVED"
	},
	"petrification": {
		"defense_bonus": 50.0,    # % defense increase
		"duration": 3,
		"resistance_stat": "spr",
		"confidence": "COMMUNITY_DERIVED"
	},
	"stop": {
		"action_delay": 1,        # extra turns before action
		"duration": 3,
		"resistance_stat": "spr",
		"confidence": "COMMUNITY_DERIVED"
	},
	"doom": {
		"doom_turns": 3,          # turns until death
		"duration": 3,
		"resistance_stat": "spr",
		"confidence": "COMMUNITY_DERIVED"
	},
}

var _registry: V2EffectRegistry = null
var _state: V2BattleState = null


func _init(p_registry: V2EffectRegistry, p_state: V2BattleState) -> void:
	_registry = p_registry
	_state = p_state


## Apply status ailment to a unit
func apply_status(unit: V2BattleUnit, status_name: String, 
		caster: V2BattleUnit = null, params: Dictionary = {}) -> Dictionary:
	if not STATUS_PARAMS.has(status_name):
		return {"ok": false, "reason": "unknown_status"}
	
	var status_params: Dictionary = STATUS_PARAMS[status_name]
	var merged_params := status_params.duplicate()
	merged_params.merge(params, true)
	
	# Calculate status resistance
	var resistance := calculate_resistance(unit, status_name)
	if _state.rng.chance(resistance / 100.0):
		_state.emit(V2BattleState.EV_STATUS_RESISTED, {
			"target": unit.uid, "status": status_name,
			"resistance": resistance})
		return {"ok": false, "reason": "status_resisted"}
	
	# Find or create status effect
	var existing := _find_status_effect(unit, status_name)
	if existing != null:
		# Refresh duration
		existing.remaining_turns = int(merged_params.get("duration", 5))
		_state.emit(V2BattleState.EV_STATUS_REFRESHED, {
			"target": unit.uid, "status": status_name,
			"effect_id": existing.effect_id})
		return {"ok": true, "effect": existing, "refreshed": true}
	
	# Create new status effect
	var effect := _create_status_effect(unit, status_name, merged_params, caster)
	unit.active_effects.append(effect)
	effect.activate(_state.turn_number)
	
	_state.emit(V2BattleState.EV_STATUS_APPLIED, {
		"target": unit.uid, "status": status_name,
		"caster": caster.uid if caster else -1,
		"effect_id": effect.effect_id,
		"duration": effect.duration_turns,
		"params": merged_params})
	
	return {"ok": true, "effect": effect}


## Calculate status resistance for a unit
func calculate_resistance(unit: V2BattleUnit, status_name: String) -> float:
	# Base resistance from stats
	var base_resist := 0.0
	var status_params: Dictionary = STATUS_PARAMS.get(status_name, {})
	var resist_stat: String = status_params.get("resistance_stat", "spr")
	
	# SPR provides natural status resistance (PROVISIONAL)
	var spr := unit.spr_eff()
	base_resist = min(50.0, spr / 20.0)  # SPR 1000 = 50% base resist
	
	# Add buff-based resistance
	var buff_resist := 0.0
	for buff in unit.buffs.get("status_resist", []):
		if int(buff.get("turns", 0)) > 0:
			buff_resist += float(buff.get("pct", 0))
	
	# Add effect-based resistance
	var effect_resist := 0.0
	for effect in unit.active_effects:
		if effect.category == V2EffectRegistry.CATEGORY_ADVANCED:
			var sem_text := " ".join(effect.semantics).to_lower()
			if "ailments resist" in sem_text or "status resist" in sem_text:
				effect_resist += float(effect.params.get("resist_pct", 0.0))
	
	return min(100.0, base_resist + buff_resist + effect_resist)


## Find existing status effect on unit
func _find_status_effect(unit: V2BattleUnit, status_name: String) -> V2EffectInstance:
	for effect in unit.active_effects:
		if effect.category == V2EffectRegistry.CATEGORY_STATUS:
			var sem_text := " ".join(effect.semantics).to_lower()
			if status_name in sem_text:
				return effect
	return null


## Create status effect instance
func _create_status_effect(unit: V2BattleUnit, status_name: String,
		params: Dictionary, caster: V2BattleUnit) -> V2EffectInstance:
	var effect := V2EffectInstance.new()
	var opcode_key := "status:%s" % status_name
	var semantics := [status_name]
	
	effect.initialize(opcode_key, semantics, 
		V2EffectRegistry.CATEGORY_STATUS,
		params.get("confidence", "COMMUNITY_DERIVED"),
		V2EffectInstance.TYPE_STATUS,
		unit.uid, caster.uid if caster else -1,
		params, int(params.get("duration", 5)),
		{"status_name": status_name})
	
	_state.assign_effect_id(effect)
	effect.source_refs = {
		"status_name": status_name,
		"params_source": "STATUS_PARAMS",
		"confidence": params.get("confidence", "COMMUNITY_DERIVED"),
	}
	
	return effect


## Check if unit can act (not affected by sleep, paralysis, etc.)
func can_act(unit: V2BattleUnit) -> Dictionary:
	# Check sleep
	if has_status(unit, STATUS_SLEEP):
		var sleep_effect := _find_status_effect(unit, STATUS_SLEEP)
		if sleep_effect != null and sleep_effect.is_active():
			return {"ok": false, "reason": "sleeping"}
	
	# Check paralysis
	if has_status(unit, STATUS_PARALYSIS):
		var para_effect := _find_status_effect(unit, STATUS_PARALYSIS)
		if para_effect != null and para_effect.is_active():
			var skip_chance := float(para_effect.params.get("skip_chance", 30.0))
			if _state.rng.chance(skip_chance / 100.0):
				return {"ok": false, "reason": "paralyzed"}
	
	# Check stop
	if has_status(unit, STATUS_STOP):
		var stop_effect := _find_status_effect(unit, STATUS_STOP)
		if stop_effect != null and stop_effect.is_active():
			return {"ok": false, "reason": "stopped"}
	
	# Check confusion (can act but may hit self)
	if has_status(unit, STATUS_CONFUSION):
		var conf_effect := _find_status_effect(unit, STATUS_CONFUSION)
		if conf_effect != null and conf_effect.is_active():
			var self_damage_chance := float(conf_effect.params.get("self_damage_chance", 25.0))
			if _state.rng.chance(self_damage_chance / 100.0):
				return {"ok": false, "reason": "confused_self_damage"}
	
	return {"ok": true}


## Get status effect parameters
func get_status_params(status_name: String) -> Dictionary:
	return STATUS_PARAMS.get(status_name, {})


## Check if unit has status
func has_status(unit: V2BattleUnit, status_name: String) -> bool:
	return _find_status_effect(unit, status_name) != null


## Cure specific status from unit
func cure_status(unit: V2BattleUnit, status_name: String) -> bool:
	var effect := _find_status_effect(unit, status_name)
	if effect != null:
		effect.dispel()
		unit.active_effects.erase(effect)
		_state.emit(V2BattleState.EV_STATUS_CURED, {
			"target": unit.uid, "status": status_name,
			"effect_id": effect.effect_id})
		return true
	return false


## Cure all status ailments from unit
func cure_all_statuses(unit: V2BattleUnit) -> Array:
	var cured := []
	var statuses := [STATUS_POISON, STATUS_BLIND, STATUS_SLEEP, 
		STATUS_PARALYSIS, STATUS_CONFUSION, STATUS_PETRIFICATION,
		STATUS_STOP, STATUS_DOOM]
	
	for status in statuses:
		if cure_status(unit, status):
			cured.append(status)
	
	return cured


## Process status tick effects (called at end of turn)
func process_status_ticks() -> void:
	for unit in _state.units:
		_process_unit_status_ticks(unit)


## Process status ticks for a specific unit
func _process_unit_status_ticks(unit: V2BattleUnit) -> void:
	if not unit.alive:
		return
	for effect in unit.active_effects:
		if effect.category != V2EffectRegistry.CATEGORY_STATUS:
			continue
		
		var sem_text := " ".join(effect.semantics).to_lower()
		
		# Poison damage
		if STATUS_POISON in sem_text and unit.alive:
			var damage_pct := float(effect.params.get("damage_pct", 5.0))
			var damage := int(floor(unit.hp_max * damage_pct / 100.0))
			if damage > 0:
				unit.damage(damage)
				_state.emit(V2BattleState.EV_STATUS_DAMAGE, {
					"target": unit.uid, "status": STATUS_POISON,
					"damage": damage, "effect_id": effect.effect_id})
		
		# Doom death
		elif STATUS_DOOM in sem_text and unit.alive:
			# Tick down doom turns
			effect.remaining_turns -= 1
			if effect.remaining_turns <= 0:
				unit.damage(unit.hp)
				_state.emit(V2BattleState.EV_STATUS_DEATH, {
					"target": unit.uid, "status": STATUS_DOOM,
					"effect_id": effect.effect_id})
	
	# Defeat notification is deduplicated at the state-transition
	# level: emit_unit_defeat fires only for the first observation of
	# each alive->dead transition, so units already reported dead by
	# direct damage or an earlier tick do not emit again. A revival
	# re-arms the latch for a later legitimate death.
	_state.emit_unit_defeat(unit, {"cause": "status_effect"})


## Get all status effects on unit
func get_unit_statuses(unit: V2BattleUnit) -> Array:
	var statuses := []
	for effect in unit.active_effects:
		if effect.category == V2EffectRegistry.CATEGORY_STATUS:
			var sem_text := " ".join(effect.semantics).to_lower()
			for status_name in STATUS_PARAMS.keys():
				if status_name in sem_text:
					statuses.append({
						"status": status_name,
						"effect": effect,
						"remaining_turns": effect.remaining_turns
					})
					break
	return statuses


## Serialize status data for battle log
func serialize_statuses() -> Array:
	var result := []
	for unit in _state.units:
		var statuses := get_unit_statuses(unit)
		if not statuses.is_empty():
			result.append({
				"unit_uid": unit.uid,
				"unit_name": unit.display_name,
				"statuses": statuses.map(func(s): return {
					"status": s["status"],
					"remaining_turns": s["remaining_turns"],
					"effect_id": s["effect"].effect_id
				})
			})
	return result
