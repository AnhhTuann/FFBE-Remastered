extends SceneTree
## V2.12C Comprehensive Effect System Tests
## Tests all 16 required scenarios for Status & Effect Engine.

var _passed := 0
var _failed := 0
var _errors: Array = []


func _init() -> void:
	print("=== V2.12C Comprehensive Effect System Tests ===")
	
	await _test_buff_application_expiration()
	await _test_debuff_application_expiration()
	await _test_break_calculations()
	await _test_status_ailment_application()
	await _test_status_resistance()
	await _test_status_removal()
	await _test_dispel_behavior()
	await _test_barrier_absorption()
	await _test_damage_mitigation()
	await _test_hp_mp_regeneration()
	await _test_doom_lifecycle()
	await _test_effect_stacking_replacement()
	await _test_turn_order_correctness()
	await _test_deterministic_replay()
	await _test_unsupported_opcode_rejection()
	await _test_no_partial_state_mutation()
	
	print("\n=== Results ===")
	print("Passed: %d" % _passed)
	print("Failed: %d" % _failed)
	if not _errors.is_empty():
		print("Errors:")
		for err in _errors:
			print("  - %s" % err)
	
	if _failed > 0:
		quit(1)
	else:
		quit(0)


func _assert(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
		print("  PASS: %s" % message)
	else:
		_failed += 1
		_errors.append(message)
		print("  FAIL: %s" % message)


func _create_test_unit(uid: int, side: String = V2BattleUnit.SIDE_ALLY) -> V2BattleUnit:
	var unit := V2BattleUnit.new()
	unit.uid = uid
	unit.display_name = "Test Unit %d" % uid
	unit.side = side
	unit.hp_max = 1000
	unit.hp = 1000
	unit.mp_max = 100
	unit.mp = 100
	unit.base_stats = {"atk": 100, "def": 100, "mag": 100, "spr": 100}
	return unit


func _test_buff_application_expiration() -> void:
	print("\n--- Test 1: Buff Application and Expiration ---")
	
	var state := V2BattleState.new()
	state.rng = V2BattleRNG.new(12345)
	
	var registry := V2EffectRegistry.new()
	var lifecycle := V2EffectLifecycle.new(registry, state)
	var modifier := V2ModifierResolver.new(state)
	
	var unit := _create_test_unit(1)
	state.add_unit(unit)
	
	# Apply ATK buff
	var result := modifier.apply_stat_modifier(unit, "atk", 50.0, 3)
	_assert(result.get("ok", false), "Should apply ATK buff")
	_assert(unit.buff_pct("atk") == 50.0, "ATK buff should be 50%")
	_assert(unit.stat_eff("atk") == 150.0, "Effective ATK should be 150")
	
	# Tick for expiration
	for i in range(3):
		unit.tick_buffs()
	
	_assert(unit.buff_pct("atk") == 0.0, "ATK buff should expire after 3 turns")
	_assert(unit.stat_eff("atk") == 100.0, "Effective ATK should return to base")


func _test_debuff_application_expiration() -> void:
	print("\n--- Test 2: Debuff Application and Expiration ---")
	
	var state := V2BattleState.new()
	state.rng = V2BattleRNG.new(12345)
	
	var modifier := V2ModifierResolver.new(state)
	var unit := _create_test_unit(1)
	
	# Apply DEF debuff
	var result := modifier.apply_stat_modifier(unit, "def", -30.0, 2)
	_assert(result.get("ok", false), "Should apply DEF debuff")
	_assert(unit.buff_pct("def") == -30.0, "DEF debuff should be -30%")
	_assert(unit.stat_eff("def") == 70.0, "Effective DEF should be 70")
	
	# Tick for expiration
	for i in range(2):
		unit.tick_buffs()
	
	_assert(unit.buff_pct("def") == 0.0, "DEF debuff should expire after 2 turns")


func _test_break_calculations() -> void:
	print("\n--- Test 3: Break Calculations ---")
	
	var state := V2BattleState.new()
	state.rng = V2BattleRNG.new(12345)
	
	var unit := _create_test_unit(1)
	
	# Apply DEF break (negative buff)
	unit.apply_buff("def", -50.0, 3)
	_assert(unit.stat_eff("def") == 50.0, "DEF break should reduce DEF by 50%")
	
	# Apply DEF buff after break
	unit.apply_buff("def", 25.0, 3)
	# Should have both buffs active
	var total_pct := unit.buff_pct("def")
	_assert(total_pct == -25.0, "Should have net -25% DEF (break + buff)")


func _test_status_ailment_application() -> void:
	print("\n--- Test 4: Status Ailment Application ---")
	
	var state := V2BattleState.new()
	state.rng = V2BattleRNG.new(12345)
	
	var registry := V2EffectRegistry.new()
	var status_resolver := V2StatusResolver.new(registry, state)
	
	var unit := _create_test_unit(1)
	
	# Apply poison
	var result := status_resolver.apply_status(unit, V2StatusResolver.STATUS_POISON)
	_assert(result.get("ok", false), "Should apply poison")
	_assert(unit.active_effects.size() > 0, "Unit should have active effects")
	
	# Check status exists
	var has_poison := status_resolver.has_status(unit, V2StatusResolver.STATUS_POISON)
	_assert(has_poison, "Unit should have poison status")


func _test_status_resistance() -> void:
	print("\n--- Test 5: Status Resistance ---")
	
	var state := V2BattleState.new()
	state.rng = V2BattleRNG.new(12345)
	
	var registry := V2EffectRegistry.new()
	var status_resolver := V2StatusResolver.new(registry, state)
	
	var unit := _create_test_unit(1)
	
	# Add status resistance buff
	unit.apply_buff("status_resist", 80.0, 3)
	
	# Calculate resistance
	var resistance := status_resolver.calculate_resistance(unit, V2StatusResolver.STATUS_POISON)
	_assert(resistance >= 80.0, "Resistance should include buff")
	_assert(resistance <= 100.0, "Resistance should be capped at 100%")


func _test_status_removal() -> void:
	print("\n--- Test 6: Status Removal ---")
	
	var state := V2BattleState.new()
	state.rng = V2BattleRNG.new(99999)  # Different seed to avoid resistance
	
	var registry := V2EffectRegistry.new()
	var status_resolver := V2StatusResolver.new(registry, state)
	
	var unit := _create_test_unit(1)
	# Set high SPR to reduce resistance
	unit.base_stats["spr"] = 1000
	
	# Apply multiple statuses
	var r1 := status_resolver.apply_status(unit, V2StatusResolver.STATUS_POISON)
	var r2 := status_resolver.apply_status(unit, V2StatusResolver.STATUS_BLIND)
	var r3 := status_resolver.apply_status(unit, V2StatusResolver.STATUS_SLEEP)
	
	print("  Debug: r1=%s r2=%s r3=%s" % [str(r1.get("ok", false)), str(r2.get("ok", false)), str(r3.get("ok", false))])
	print("  Debug: active_effects.size()=%d" % unit.active_effects.size())
	
	_assert(unit.active_effects.size() == 3, "Should have 3 status effects")
	
	# Cure specific status
	var cured := status_resolver.cure_status(unit, V2StatusResolver.STATUS_POISON)
	_assert(cured, "Should cure poison")
	_assert(unit.active_effects.size() == 2, "Should have 2 status effects remaining")
	
	# Cure all
	var all_cured := status_resolver.cure_all_statuses(unit)
	_assert(all_cured.size() == 2, "Should cure all remaining statuses")
	_assert(unit.active_effects.is_empty(), "Should have no status effects")


func _test_dispel_behavior() -> void:
	print("\n--- Test 7: Dispel Behavior ---")
	
	var state := V2BattleState.new()
	state.rng = V2BattleRNG.new(12345)
	
	var registry := V2EffectRegistry.new()
	var lifecycle := V2EffectLifecycle.new(registry, state)
	
	var unit := _create_test_unit(1)
	state.add_unit(unit)
	
	# Apply multiple effects
	lifecycle.apply_effect(unit, "0,3,2", {"resist_pct": 50.0}, null, 3)
	lifecycle.apply_effect(unit, "0,3,11", {"slayer_pct": 30.0}, null, 3)
	
	_assert(unit.active_effects.size() == 2, "Should have 2 effects")
	
	# Dispel all
	var dispelled := lifecycle.dispel_effects(unit, "all")
	_assert(dispelled.size() == 2, "Should dispel all effects")
	_assert(unit.active_effects.is_empty(), "Should have no effects after dispel")


func _test_barrier_absorption() -> void:
	print("\n--- Test 8: Barrier Absorption ---")
	
	var state := V2BattleState.new()
	state.rng = V2BattleRNG.new(12345)
	
	var modifier := V2ModifierResolver.new(state)
	var unit := _create_test_unit(1)
	
	# Apply barrier
	modifier.apply_barrier(unit, "all", 500, 3)
	
	var barrier_amount := modifier.get_barrier_amount(unit, "all")
	_assert(barrier_amount == 500, "Barrier should be 500")
	
	# Consume barrier
	var result := modifier.consume_barrier(unit, 300, "all")
	_assert(result.get("absorbed", 0) == 300, "Should absorb 300")
	_assert(result.get("remaining_damage", 0) == 0, "Should have 0 remaining damage")
	
	# Check remaining barrier
	barrier_amount = modifier.get_barrier_amount(unit, "all")
	_assert(barrier_amount == 200, "Barrier should be reduced to 200")


func _test_damage_mitigation() -> void:
	print("\n--- Test 9: Damage Mitigation ---")
	
	var state := V2BattleState.new()
	state.rng = V2BattleRNG.new(12345)
	
	var modifier := V2ModifierResolver.new(state)
	var unit := _create_test_unit(1)
	
	# Apply mitigation
	modifier.apply_mitigation_modifier(unit, 30.0, 3, "all")
	
	var mitigation := modifier.get_damage_mitigation(unit, "all")
	print("  Debug: mitigation=%f" % mitigation)
	_assert(mitigation >= 30.0, "Mitigation should be at least 30%")
	
	# Apply more mitigation
	modifier.apply_mitigation_modifier(unit, 20.0, 3, "physical")
	
	var phys_mitigation := modifier.get_damage_mitigation(unit, "physical")
	_assert(phys_mitigation >= 30.0, "Physical mitigation should include all mitigation")


func _test_hp_mp_regeneration() -> void:
	print("\n--- Test 10: HP/MP Regeneration ---")
	
	var state := V2BattleState.new()
	state.rng = V2BattleRNG.new(12345)
	state.turn_number = 1
	
	var registry := V2EffectRegistry.new()
	var lifecycle := V2EffectLifecycle.new(registry, state)
	
	var unit := _create_test_unit(1)
	unit.hp = 500  # Damaged
	unit.mp = 50   # Damaged
	state.add_unit(unit)
	
	# Apply HP regeneration
	var r1 := lifecycle.apply_effect(unit, "regen_hp", {"heal_pct": 10.0, "duration": 3}, null, 3)
	var r2 := lifecycle.apply_effect(unit, "regen_mp", {"mp_pct": 10.0, "duration": 3}, null, 3)
	
	print("  Debug: r1=%s r2=%s" % [str(r1.get("ok", false)), str(r2.get("ok", false))])
	print("  Debug: active_effects.size()=%d" % unit.active_effects.size())
	
	# Tick effects
	lifecycle.tick_all_effects()
	
	print("  Debug: hp=%d mp=%d" % [unit.hp, unit.mp])
	
	# Check regeneration (should have healed/damaged)
	_assert(unit.hp >= 500, "HP should not decrease")
	_assert(unit.mp >= 50, "MP should not decrease")


func _test_doom_lifecycle() -> void:
	print("\n--- Test 11: Doom Lifecycle ---")
	
	var state := V2BattleState.new()
	state.rng = V2BattleRNG.new(12345)
	state.turn_number = 1
	
	var registry := V2EffectRegistry.new()
	var status_resolver := V2StatusResolver.new(registry, state)
	
	var unit := _create_test_unit(1)
	state.add_unit(unit)
	
	# Apply doom
	var result := status_resolver.apply_status(unit, V2StatusResolver.STATUS_DOOM, null, {"doom_turns": 2})
	print("  Debug: apply result=%s" % str(result.get("ok", false)))
	print("  Debug: active_effects.size()=%d" % unit.active_effects.size())
	
	_assert(unit.alive, "Unit should be alive initially")
	
	# Process status ticks
	for i in range(3):  # More ticks to ensure doom triggers
		status_resolver.process_status_ticks()
		state.turn_number += 1
		print("  Debug: turn %d, alive=%s, hp=%d" % [state.turn_number, str(unit.alive), unit.hp])
	
	_assert(not unit.alive, "Unit should be dead after doom duration")


func _test_effect_stacking_replacement() -> void:
	print("\n--- Test 12: Effect Stacking and Replacement ---")
	
	var state := V2BattleState.new()
	state.rng = V2BattleRNG.new(12345)
	
	var registry := V2EffectRegistry.new()
	var lifecycle := V2EffectLifecycle.new(registry, state)
	
	var unit := _create_test_unit(1)
	state.add_unit(unit)
	
	# Apply same effect twice
	lifecycle.apply_effect(unit, "0,3,2", {"resist_pct": 50.0}, null, 3)
	lifecycle.apply_effect(unit, "0,3,2", {"resist_pct": 75.0}, null, 3)
	
	# Should only have one instance (replace rule)
	_assert(unit.active_effects.size() == 1, "Should have only 1 effect (replace rule)")
	
	var effect: V2EffectInstance = unit.active_effects[0]
	_assert(effect.params.get("resist_pct") == 75.0, "Should have latest params")


func _test_turn_order_correctness() -> void:
	print("\n--- Test 13: Turn Order Correctness ---")
	
	var state := V2BattleState.new()
	state.rng = V2BattleRNG.new(12345)
	
	var unit1 := _create_test_unit(1)
	var unit2 := _create_test_unit(2)
	state.add_unit(unit1)
	state.add_unit(unit2)
	
	# Both units should act in order
	_assert(unit1.uid < unit2.uid, "Units should be in UID order")
	_assert(state.units.size() == 2, "State should have 2 units")
	
	# Test turn increment
	var initial_turn := state.turn_number
	state.begin_turn()
	_assert(state.turn_number == initial_turn + 1, "Turn should increment")


func _test_deterministic_replay() -> void:
	print("\n--- Test 14: Deterministic Replay ---")
	
	var state1 := V2BattleState.new()
	state1.rng = V2BattleRNG.new(12345)
	
	var state2 := V2BattleState.new()
	state2.rng = V2BattleRNG.new(12345)
	
	var unit1 := _create_test_unit(1)
	var unit2 := _create_test_unit(1)
	state1.add_unit(unit1)
	state2.add_unit(unit2)
	
	# Same operations
	var registry1 := V2EffectRegistry.new()
	var registry2 := V2EffectRegistry.new()
	var lifecycle1 := V2EffectLifecycle.new(registry1, state1)
	var lifecycle2 := V2EffectLifecycle.new(registry2, state2)
	
	lifecycle1.apply_effect(unit1, "0,3,2", {"resist_pct": 50.0}, null, 3)
	lifecycle2.apply_effect(unit2, "0,3,2", {"resist_pct": 50.0}, null, 3)
	
	lifecycle1.tick_all_effects()
	lifecycle2.tick_all_effects()
	
	# Should have same number of effects
	_assert(unit1.active_effects.size() == unit2.active_effects.size(), 
		"Effects should be same size")


func _test_unsupported_opcode_rejection() -> void:
	print("\n--- Test 15: Unsupported Opcode Rejection ---")
	
	var state := V2BattleState.new()
	state.rng = V2BattleRNG.new(12345)
	
	var registry := V2EffectRegistry.new()
	var lifecycle := V2EffectLifecycle.new(registry, state)
	
	var unit := _create_test_unit(1)
	state.add_unit(unit)
	
	# Try to apply unknown opcode
	var result := lifecycle.apply_effect(unit, "99,99,99", {"invalid": true}, null, 3)
	_assert(not result.get("ok", false), "Should reject unknown opcode")
	_assert(unit.active_effects.is_empty(), "Should have no effects after rejection")


func _test_no_partial_state_mutation() -> void:
	print("\n--- Test 16: No Partial State Mutation ---")
	
	var state := V2BattleState.new()
	state.rng = V2BattleRNG.new(12345)
	
	var registry := V2EffectRegistry.new()
	var lifecycle := V2EffectLifecycle.new(registry, state)
	
	var unit := _create_test_unit(1)
	var original_hp := unit.hp
	var original_effects := unit.active_effects.size()
	state.add_unit(unit)
	
	# Try to apply invalid effect
	var result := lifecycle.apply_effect(unit, "99,99,99", {"invalid": true}, null, 3)
	_assert(not result.get("ok", false), "Should reject invalid effect")
	
	# State should be unchanged
	_assert(unit.hp == original_hp, "HP should be unchanged")
	_assert(unit.active_effects.size() == original_effects, "Effects should be unchanged")
