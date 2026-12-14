extends SceneTree
## V2.12C Effect System Smoke Test
## Tests the Status & Effect Engine components.

var _passed := 0
var _failed := 0
var _errors: Array = []


func _init() -> void:
	print("=== V2.12C Effect System Smoke Test ===")
	
	await _test_effect_registry()
	await _test_effect_instance()
	await _test_status_resolver()
	await _test_modifier_resolver()
	await _test_effect_lifecycle()
	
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


func _test_effect_registry() -> void:
	print("\n--- Testing EffectRegistry ---")
	
	var registry := V2EffectRegistry.new()
	_assert(registry.is_ready(), "EffectRegistry should be ready")
	_assert(registry.diagnostics.is_empty(), "EffectRegistry should have no diagnostics")
	
	# Test opcode lookup
	var opcodes := registry.all_opcodes()
	_assert(not opcodes.is_empty(), "Should have opcodes")
	
	# Test semantics lookup
	var semantics := registry.all_semantics()
	_assert(not semantics.is_empty(), "Should have semantics")
	
	# Test category classification
	var buff_opcodes := registry.get_by_category(V2EffectRegistry.CATEGORY_BUFF)
	_assert(not buff_opcodes.is_empty(), "Should have buff category opcodes")
	
	var status_opcodes := registry.get_by_category(V2EffectRegistry.CATEGORY_STATUS)
	_assert(not status_opcodes.is_empty(), "Should have status category opcodes")
	
	# Test validation
	var valid_result := registry.validate_opcode(opcodes[0] if not opcodes.is_empty() else "")
	_assert(valid_result.has("ok"), "validate_opcode should return result")


func _test_effect_instance() -> void:
	print("\n--- Testing EffectInstance ---")
	
	var inst := V2EffectInstance.new()
	inst.initialize("0,3,2", ["ailments resist%"], 
		V2EffectRegistry.CATEGORY_ADVANCED, "VERIFIED_CROSS_SOURCE",
		V2EffectInstance.TYPE_ADVANCED, 1, 2, {"resist_pct": 50.0}, 3)
	
	_assert(inst.effect_id != "", "Effect should have ID")
	_assert(inst.opcode_key == "0,3,2", "Opcode key should match")
	_assert(inst.category == V2EffectRegistry.CATEGORY_ADVANCED, "Category should match")
	_assert(inst.type == V2EffectInstance.TYPE_ADVANCED, "Type should match")
	_assert(inst.target_uid == 1, "Target UID should match")
	_assert(inst.caster_uid == 2, "Caster UID should match")
	_assert(inst.duration_turns == 3, "Duration should match")
	_assert(inst.remaining_turns == 3, "Remaining turns should match")
	
	# Test lifecycle
	inst.activate(0)
	_assert(inst.is_active(), "Effect should be active after activate")
	_assert(inst.lifecycle_state == V2EffectInstance.LIFECYCLE_ACTIVE, "State should be active")
	
	# Test tick
	var tick_result := inst.tick()
	_assert(tick_result, "Tick should return true")
	_assert(inst.remaining_turns == 2, "Remaining turns should decrease")
	
	# Test expiration
	inst.remaining_turns = 1
	var expire_result := inst.tick()
	_assert(not expire_result, "Tick should return false when expired")
	_assert(inst.is_expired(), "Effect should be expired")


func _test_status_resolver() -> void:
	print("\n--- Testing StatusResolver ---")
	
	var state := V2BattleState.new()
	state.rng = V2BattleRNG.new(12345)
	
	var registry := V2EffectRegistry.new()
	var resolver := V2StatusResolver.new(registry, state)
	
	# Create test unit
	var unit := V2BattleUnit.new()
	unit.uid = 1
	unit.display_name = "Test Unit"
	unit.side = V2BattleUnit.SIDE_ALLY
	unit.hp_max = 1000
	unit.hp = 1000
	unit.mp_max = 100
	unit.mp = 100
	unit.base_stats = {"atk": 100, "def": 100, "mag": 100, "spr": 100}
	
	# Test status application
	var result := resolver.apply_status(unit, V2StatusResolver.STATUS_POISON)
	_assert(result.get("ok", false), "Should apply poison status")
	_assert(unit.active_effects.size() > 0, "Unit should have active effects")
	
	# Test status resistance calculation
	var resistance := resolver.calculate_resistance(unit, V2StatusResolver.STATUS_POISON)
	_assert(resistance >= 0.0 and resistance <= 100.0, "Resistance should be in valid range")
	
	# Test status cure
	var cured := resolver.cure_status(unit, V2StatusResolver.STATUS_POISON)
	_assert(cured, "Should cure poison status")
	_assert(unit.active_effects.is_empty(), "Unit should have no active effects after cure")


func _test_modifier_resolver() -> void:
	print("\n--- Testing ModifierResolver ---")
	
	var state := V2BattleState.new()
	var resolver := V2ModifierResolver.new(state)
	
	# Create test unit
	var unit := V2BattleUnit.new()
	unit.uid = 1
	unit.display_name = "Test Unit"
	unit.side = V2BattleUnit.SIDE_ALLY
	unit.hp_max = 1000
	unit.hp = 1000
	unit.base_stats = {"atk": 100, "def": 100, "mag": 100, "spr": 100}
	
	# Test stat modifier
	var result := resolver.apply_stat_modifier(unit, V2ModifierResolver.MOD_ATK, 50.0, 3)
	_assert(result.get("ok", false), "Should apply stat modifier")
	_assert(unit.buff_pct("atk") == 50.0, "ATK buff should be 50%")
	
	# Test elemental modifier
	result = resolver.apply_elemental_modifier(unit, "fire", 25.0, 3)
	_assert(result.get("ok", false), "Should apply elemental modifier")
	_assert(unit.buff_pct("resist_fire") == 25.0, "Fire resist should be 25%")
	
	# Test barrier
	result = resolver.apply_barrier(unit, "all", 500, 3)
	_assert(result.get("ok", false), "Should apply barrier")
	var barrier_amount := resolver.get_barrier_amount(unit, "all")
	_assert(barrier_amount == 500, "Barrier amount should be 500")
	
	# Test barrier consumption
	var consume_result := resolver.consume_barrier(unit, 300, "all")
	_assert(consume_result.get("absorbed", 0) == 300, "Should absorb 300 damage")
	_assert(consume_result.get("remaining_damage", 0) == 0, "Should have 0 remaining damage")
	
	var remaining_barrier := resolver.get_barrier_amount(unit, "all")
	_assert(remaining_barrier == 200, "Barrier should be reduced to 200")


func _test_effect_lifecycle() -> void:
	print("\n--- Testing EffectLifecycle ---")
	
	var state := V2BattleState.new()
	state.rng = V2BattleRNG.new(12345)
	state.turn_number = 1
	
	var registry := V2EffectRegistry.new()
	var lifecycle := V2EffectLifecycle.new(registry, state)
	
	# Create test unit
	var unit := V2BattleUnit.new()
	unit.uid = 1
	unit.display_name = "Test Unit"
	unit.side = V2BattleUnit.SIDE_ALLY
	unit.hp_max = 1000
	unit.hp = 1000
	unit.base_stats = {"atk": 100, "def": 100, "mag": 100, "spr": 100}
	state.add_unit(unit)
	
	# Test effect application
	var result := lifecycle.apply_effect(unit, "0,3,2", {"resist_pct": 50.0}, null, 3)
	_assert(result.get("ok", false), "Should apply effect")
	_assert(unit.active_effects.size() > 0, "Unit should have active effects")
	
	# Test effect ticking
	lifecycle.tick_all_effects()
	var effect: V2EffectInstance = unit.active_effects[0]
	_assert(effect.remaining_turns == 2, "Effect should have 2 turns remaining")
	
	# Test effect expiration
	lifecycle.tick_all_effects()
	lifecycle.tick_all_effects()
	_assert(unit.active_effects.is_empty(), "Effect should be expired")
	
	# Test dispel
	result = lifecycle.apply_effect(unit, "0,3,2", {"resist_pct": 50.0}, null, 3)
	_assert(result.get("ok", false), "Should apply effect for dispel test")
	
	var dispelled := lifecycle.dispel_effects(unit, "all")
	_assert(not dispelled.is_empty(), "Should dispel effects")
	_assert(unit.active_effects.is_empty(), "Unit should have no effects after dispel")
