class_name V2EffectLifecycle
extends RefCounted
## Effect lifecycle manager for V2.12C.
##
## Manages the lifecycle of all active effects on units:
## - Application and activation
## - Turn-based ticking and expiration
## - Dispel and removal
## - Stacking and replacement rules
## - Status ailment processing
##
## All operations produce traceable events for battle logs.

var _registry: V2EffectRegistry = null
var _state: V2BattleState = null


func _init(p_registry: V2EffectRegistry, p_state: V2BattleState) -> void:
	_registry = p_registry
	_state = p_state


## Apply an effect to a unit
func apply_effect(unit: V2BattleUnit, opcode_key: String, 
		params: Dictionary, caster: V2BattleUnit = null,
		duration: int = 0, metadata: Dictionary = {}) -> Dictionary:
	# Validate opcode
	var validation := _registry.validate_opcode(opcode_key)
	if not validation.get("ok", false):
		return {"ok": false, "reason": validation.get("reason", "invalid")}
	
	# Get effect semantics
	var semantics := _registry.get_semantics(opcode_key)
	var category := _registry.classify_category(semantics)
	var confidence := _registry.get_confidence(opcode_key)
	var hint := _registry.get_target_hint(opcode_key)
	
	# Determine effect type
	var effect_type := _determine_effect_type(category, semantics)
	
	# Create effect instance
	var inst := V2EffectInstance.new()
	inst.initialize(opcode_key, semantics, category, confidence,
		effect_type, unit.uid, caster.uid if caster else -1,
		params, duration, metadata)
	_state.assign_effect_id(inst)
	inst.source_refs = {
		"opcode_key": opcode_key,
		"registry_path": _registry._registry_path,
		"confidence": confidence,
	}
	
	# Check stacking rules
	var stacking_result := _handle_stacking(unit, inst)
	if not stacking_result.get("ok", false):
		return stacking_result
	
	# Apply status resistance check for status effects
	if effect_type == V2EffectInstance.TYPE_STATUS:
		var resist_check := _check_status_resistance(unit, inst)
		if not resist_check.get("ok", false):
			return resist_check
	
	# Check proc chance
	if not inst.should_proc(_state.rng):
		return {"ok": false, "reason": "proc_chance_failed"}
	
	# Add to unit's active effects
	unit.active_effects.append(inst)
	inst.activate(_state.turn_number)
	
	# Emit event
	_state.emit(V2BattleState.EV_EFFECT_APPLIED, {
		"target": unit.uid, "caster": caster.uid if caster else -1,
		"effect_id": inst.effect_id, "opcode_key": opcode_key,
		"category": category, "type": effect_type,
		"confidence": confidence, "duration": duration,
		"params": params,
	})
	
	return {"ok": true, "effect": inst}


## Determine effect type from category and semantics
func _determine_effect_type(category: String, semantics: Array) -> String:
	match category:
		V2EffectRegistry.CATEGORY_BUFF:
			return V2EffectInstance.TYPE_BUFF
		V2EffectRegistry.CATEGORY_DEBUFF:
			return V2EffectInstance.TYPE_DEBUFF
		V2EffectRegistry.CATEGORY_STATUS:
			return V2EffectInstance.TYPE_STATUS
		V2EffectRegistry.CATEGORY_ADVANCED:
			return V2EffectInstance.TYPE_ADVANCED
		V2EffectRegistry.CATEGORY_GAUGE:
			return V2EffectInstance.TYPE_GAUGE
		_:
			# Check semantics for hints
			var sem_text := " ".join(semantics).to_lower()
			if "buff" in sem_text or "increase" in sem_text:
				return V2EffectInstance.TYPE_BUFF
			elif "debuff" in sem_text or "decrease" in sem_text:
				return V2EffectInstance.TYPE_DEBUFF
			elif "status" in sem_text or "ailment" in sem_text:
				return V2EffectInstance.TYPE_STATUS
			return V2EffectInstance.TYPE_ADVANCED


## Handle stacking rules for effects
func _handle_stacking(unit: V2BattleUnit, new_effect: V2EffectInstance) -> Dictionary:
	# Find existing effects with same opcode_key
	var existing := unit.active_effects.filter(
		func(e): return e.opcode_key == new_effect.opcode_key)
	
	if existing.is_empty():
		return {"ok": true}
	
	# Apply stacking rule
	match new_effect.stacking_rule:
		V2EffectInstance.STACK_REPLACE:
			# Remove all existing instances
			for old in existing:
				unit.active_effects.erase(old)
				_state.emit(V2BattleState.EV_EFFECT_REMOVED, {
					"target": unit.uid, "effect_id": old.effect_id,
					"reason": "replaced"})
			return {"ok": true}
		
		V2EffectInstance.STACK_ADDITIVE:
			# Allow multiple instances (values will be summed)
			return {"ok": true}
		
		V2EffectInstance.STACK_STRONGEST:
			# Keep only strongest
			var strongest := new_effect
			for old in existing:
				if old.is_stronger_than(strongest):
					strongest = old
				else:
					unit.active_effects.erase(old)
					_state.emit(V2BattleState.EV_EFFECT_REMOVED, {
						"target": unit.uid, "effect_id": old.effect_id,
						"reason": "weaker_replaced"})
			if strongest != new_effect:
				return {"ok": false, "reason": "weaker_than_existing"}
			return {"ok": true}
		
		V2EffectInstance.STACK_INDEPENDENT:
			# Allow unlimited instances
			return {"ok": true}
		
		_:
			return {"ok": false, "reason": "unknown_stacking_rule"}


## Check status resistance for status effects
func _check_status_resistance(unit: V2BattleUnit, effect: V2EffectInstance) -> Dictionary:
	# Calculate total status resistance from unit's buffs
	var total_resist := 0.0
	for buff in unit.buffs.get("status_resist", []):
		if int(buff.get("turns", 0)) > 0:
			total_resist += float(buff.get("pct", 0))
	
	# Add effect's own resistance check
	var effect_resist: float = effect.status_resistance
	var combined_resist: float = min(100.0, total_resist + effect_resist)
	
	# Roll for resistance
	if combined_resist > 0 and _state.rng.chance(combined_resist / 100.0):
		_state.emit(V2BattleState.EV_EFFECT_RESISTED, {
			"target": unit.uid, "effect_id": effect.effect_id,
			"resistance": combined_resist})
		return {"ok": false, "reason": "status_resisted"}
	
	return {"ok": true}


## Tick all effects on all units (called at end of turn)
func tick_all_effects(status_at_start := false) -> void:
	for unit in _state.units:
		_tick_unit_effects(unit, status_at_start)


## Tick effects on a specific unit
func _tick_unit_effects(unit: V2BattleUnit, status_at_start := false) -> void:
	var expired := []
	var effects_to_process := unit.active_effects.duplicate()
	
	for effect in effects_to_process:
		# Scheduled rounds already ran StatusResolver at TURN_START.
		# Doom owns a countdown there. Other statuses only age here.
		if status_at_start and effect.category == V2EffectRegistry.CATEGORY_STATUS:
			if "doom" in effect.semantics:
				if effect.remaining_turns <= 0:
					effect.expire()
					expired.append(effect)
				continue
		else:
			_process_effect_tick(unit, effect)
		
		# Tick lifecycle
		if not effect.tick():
			expired.append(effect)
	
	# Remove expired effects
	for effect in expired:
		unit.active_effects.erase(effect)
		_state.emit(V2BattleState.EV_EFFECT_EXPIRED, {
			"target": unit.uid, "effect_id": effect.effect_id,
			"opcode_key": effect.opcode_key,
			"category": effect.category})


## Process effect-specific tick behavior
func _process_effect_tick(unit: V2BattleUnit, effect: V2EffectInstance) -> void:
	match effect.category:
		V2EffectRegistry.CATEGORY_STATUS:
			_process_status_tick(unit, effect)
		V2EffectRegistry.CATEGORY_ADVANCED:
			_process_advanced_tick(unit, effect)
		V2EffectRegistry.CATEGORY_GAUGE:
			_process_gauge_tick(unit, effect)
		_:
			pass  # Other categories don't have tick behavior


## Process status ailment tick (poison damage, etc.)
func _process_status_tick(unit: V2BattleUnit, effect: V2EffectInstance) -> void:
	var sem_text := " ".join(effect.semantics).to_lower()
	
	# Poison: damage over time
	if "poison" in sem_text:
		var damage_pct := float(effect.params.get("damage_pct", 5.0))
		var damage := int(floor(unit.hp_max * damage_pct / 100.0))
		if damage > 0 and unit.alive:
			unit.damage(damage)
			_state.emit(V2BattleState.EV_STATUS_DAMAGE, {
				"target": unit.uid, "status": "poison",
				"damage": damage, "effect_id": effect.effect_id})
			_state.emit_unit_defeat(unit, {"cause": "status_tick"})
	
	# Doom: delayed death
	elif "doom" in sem_text:
		var doom_turns := int(effect.params.get("doom_turns", effect.remaining_turns))
		if effect.remaining_turns <= 1 and unit.alive:
			unit.damage(unit.hp)  # Kill unit
			_state.emit(V2BattleState.EV_STATUS_DEATH, {
				"target": unit.uid, "status": "doom",
				"effect_id": effect.effect_id})
			_state.emit_unit_defeat(unit, {"cause": "status_tick"})
	
	# Sleep: skip turn (handled in engine)
	elif "sleep" in sem_text:
		unit.set_meta("_sleep_turn", _state.turn_number)
	
	# Paralysis: chance to skip turn
	elif "paralysis" in sem_text:
		var skip_chance := float(effect.params.get("skip_chance", 30.0))
		if _state.rng.chance(skip_chance / 100.0):
			unit.set_meta("_paralyzed_turn", _state.turn_number)


## Process advanced effect tick (regeneration, barriers, etc.)
func _process_advanced_tick(unit: V2BattleUnit, effect: V2EffectInstance) -> void:
	var sem_text := " ".join(effect.semantics).to_lower()
	
	# HP regeneration
	if "hp recover" in sem_text or "regen" in sem_text:
		var heal_pct := float(effect.params.get("heal_pct", 5.0))
		var heal_amount := int(floor(unit.hp_max * heal_pct / 100.0))
		if heal_amount > 0 and unit.alive:
			var healed := unit.heal(heal_amount)
			_state.emit(V2BattleState.EV_REGENERATION, {
				"target": unit.uid, "amount": healed,
				"effect_id": effect.effect_id})
	
	# MP regeneration
	elif "mp recover" in sem_text or "mp regen" in sem_text:
		var mp_pct := float(effect.params.get("mp_pct", 5.0))
		var mp_amount := int(floor(unit.mp_max * mp_pct / 100.0))
		if mp_amount > 0 and unit.alive:
			var gained := unit.gain_mp(mp_amount)
			_state.emit(V2BattleState.EV_MP_REGEN, {
				"target": unit.uid, "amount": gained,
				"effect_id": effect.effect_id})


## Process gauge effect tick (LB gauge, etc.)
func _process_gauge_tick(unit: V2BattleUnit, effect: V2EffectInstance) -> void:
	var sem_text := " ".join(effect.semantics).to_lower()
	
	# LB gauge fill per turn
	if "lb gauge" in sem_text or "change lb" in sem_text:
		var gauge_amount := int(effect.params.get("gauge_amount", 5))
		unit.gain_lb(gauge_amount)
		_state.emit(V2BattleState.EV_GAUGE_CHANGE, {
			"target": unit.uid, "gauge": "lb", "amount": gauge_amount,
			"effect_id": effect.effect_id})


## Dispel effects from a unit
func dispel_effects(unit: V2BattleUnit, dispel_type: String = "all") -> Array:
	var dispelled := []
	var remaining := []
	
	for effect in unit.active_effects:
		var should_dispel := false
		match dispel_type:
			"all":
				should_dispel = effect.dispellable
			"buff":
				should_dispel = effect.dispellable and effect.type == V2EffectInstance.TYPE_BUFF
			"debuff":
				should_dispel = effect.dispellable and effect.type == V2EffectInstance.TYPE_DEBUFF
			"status":
				should_dispel = effect.dispellable and effect.type == V2EffectInstance.TYPE_STATUS
			_:
				should_dispel = effect.dispellable
		
		if should_dispel:
			effect.dispel()
			dispelled.append(effect)
			_state.emit(V2BattleState.EV_EFFECT_DISPELLED, {
				"target": unit.uid, "effect_id": effect.effect_id,
				"category": effect.category, "type": dispel_type})
		else:
			remaining.append(effect)
	
	unit.active_effects = remaining
	return dispelled


## Remove specific effect from unit
func remove_effect(unit: V2BattleUnit, effect_id: String) -> bool:
	for i in range(unit.active_effects.size()):
		var effect: V2EffectInstance = unit.active_effects[i]
		if effect.effect_id == effect_id:
			effect.remove()
			unit.active_effects.remove_at(i)
			_state.emit(V2BattleState.EV_EFFECT_REMOVED, {
				"target": unit.uid, "effect_id": effect_id,
				"reason": "manual"})
			return true
	return false


## Get all active effects for a unit
func get_unit_effects(unit: V2BattleUnit) -> Array:
	return unit.active_effects.duplicate()


## Get effects by category for a unit
func get_effects_by_category(unit: V2BattleUnit, category: String) -> Array:
	return unit.active_effects.filter(
		func(e): return e.category == category)


## Check if unit has specific status
func has_status(unit: V2BattleUnit, status_name: String) -> bool:
	for effect in unit.active_effects:
		if effect.category == V2EffectRegistry.CATEGORY_STATUS:
			var sem_text := " ".join(effect.semantics).to_lower()
			if status_name in sem_text:
				return true
	return false


## Clear all effects from a unit
func clear_all_effects(unit: V2BattleUnit) -> void:
	for effect in unit.active_effects:
		effect.remove()
		_state.emit(V2BattleState.EV_EFFECT_REMOVED, {
			"target": unit.uid, "effect_id": effect.effect_id,
			"reason": "cleared"})
	unit.active_effects.clear()


## Serialize all effects for battle log
func serialize_effects() -> Array:
	var result := []
	for unit in _state.units:
		for effect in unit.active_effects:
			result.append(effect.to_dict())
	return result


## Explicit single-operation synthetic profile. Avoid decoding a compound
## registry row as both HP and MP recovery. Use the normal expiry path.
func schedule_hp_regen(unit: V2BattleUnit, caster: V2BattleUnit, pct: float, turns: int) -> void:
	var inst := V2EffectInstance.new()
	inst.initialize("scheduled_hp_regen", ["hp recover steps"], V2EffectRegistry.CATEGORY_ADVANCED,
		"SYNTHETIC", V2EffectInstance.TYPE_ADVANCED, unit.uid, caster.uid, {"heal_pct":pct}, turns)
	_state.assign_effect_id(inst)
	_handle_stacking(unit, inst)
	unit.active_effects.append(inst)
	inst.activate(_state.turn_number)
	_state.emit(V2BattleState.EV_EFFECT_APPLIED, {"target":unit.uid, "caster":caster.uid,
		"effect_id":inst.effect_id, "category":inst.category, "duration":turns, "params":inst.params})
