extends SceneTree
## V2.12B headless battle test — synthetic fixtures (public CI safe)
## plus optional real-data scenarios when content-local exists.
## Run: godot --headless --path game -s res://v2/tests/battle_smoke.gd

var _failures := 0
var _checks := 0

const ENGINE_FIXTURE := "res://v2/tests/fixtures/combat_engine"
const SCEN_DIR := "res://v2/tests/fixtures/battle_scenarios"


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, name: String) -> void:
	_checks += 1
	if cond:
		print("PASS  %s" % name)
	else:
		_failures += 1
		printerr("FAIL  %s" % name)


func _adapter() -> V2CombatDataAdapter:
	# fixture dir needs absolute path for FileAccess
	var p := ProjectSettings.globalize_path(ENGINE_FIXTURE)
	return V2CombatDataAdapter.new(p)


func _run() -> void:
	await process_frame
	_test_adapter()
	_test_death_transitions()
	_test_synthetic_battle()
	_test_heal()
	_test_unsupported_reject()
	_test_determinism()
	_test_defeat()
	_test_multiunit()
	_test_real_data_if_present()
	print("----")
	print("battle_smoke: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _test_adapter() -> void:
	var ad := _adapter()
	_check(ad.is_ready(), "adapter ready on synthetic fixture")
	_check(ad.record_count() == 7, "fixture record count")
	var form = ad.resolve_unit_form("unitform:GL:900001@base")
	_check(form != null, "unitform resolves")
	_check(ad.resolve_ability("ability:GL:999999@base") == null,
		"unknown ability rejected")
	var desc := ad.describe_ability(ad.resolve_ability(
		"ability:GL:900001@base"))
	_check(desc.get("ok", false), "nuke ability describes ok")
	_check(desc.get("mp_cost") == 10, "mp cost decoded")


func _mk_engine() -> V2BattleEngine:
	return V2BattleEngine.new(_adapter())


func _scenario(id: String) -> V2BattleScenario:
	return V2BattleScenario.load(
		ProjectSettings.globalize_path(SCEN_DIR.path_join(id)))


func _test_synthetic_battle() -> void:
	var eng := _mk_engine()
	var sc := _scenario("synthetic_basic.json")
	var st := eng.setup(sc)
	_check(st != null, "synthetic battle setup")
	if st == null:
		for e in eng.diagnostics():
			printerr("  setup: %s" % e)
		return
	st = eng.run()
	_check(st.result == V2BattleState.RESULT_VICTORY,
		"synthetic battle reaches victory (%s)" % st.result_reason)
	_check(st.turn_number >= 1, "turns advanced")
	var dmg_events := st.events.filter(
		func(e): return e["type"] == V2BattleState.EV_DAMAGE)
	_check(dmg_events.size() > 0, "damage events emitted")
	var hit_events := st.events.filter(
		func(e): return e["type"] == V2BattleState.EV_HIT)
	_check(hit_events.size() > 0, "hit events emitted")


func _test_heal() -> void:
	var eng := _mk_engine()
	var sc := _scenario("synthetic_heal.json")
	var st := eng.setup(sc)
	_check(st != null, "heal scenario setup")
	if st == null:
		return
	st = eng.run()
	var heals := st.events.filter(
		func(e): return e["type"] == V2BattleState.EV_HEAL)
	_check(heals.size() > 0, "heal events emitted")
	_check(st.result == V2BattleState.RESULT_VICTORY,
		"heal battle resolves (%s)" % st.result_reason)


func _test_unsupported_reject() -> void:
	var eng := _mk_engine()
	var sc := _scenario("synthetic_unsupported.json")
	var st := eng.setup(sc)
	_check(st != null, "unsupported scenario setup")
	if st == null:
		return
	st = eng.run()
	var uns := st.events.filter(
		func(e): return e["type"] == V2BattleState.EV_UNSUPPORTED)
	_check(uns.size() > 0, "unsupported ability rejected explicitly")
	_check(st.warnings.size() > 0, "unsupported warning recorded")
	# battle must still terminate (attack fallback keeps it moving)
	_check(st.result != V2BattleState.RESULT_ONGOING,
		"battle terminates after rejection")


func _test_determinism() -> void:
	var f1 := _fingerprint("synthetic_basic.json")
	var f2 := _fingerprint("synthetic_basic.json")
	for name in ["synthetic_basic.json", "synthetic_multi.json", "synthetic_defeat.json"]:
		var stepped := _mk_engine()
		stepped.setup(_scenario(name))
		for i in 1000:
			if stepped.step().get("status") == "done":
				break
		_check(stepped.battle_fingerprint() == _fingerprint(name), "step/run parity " + name)
	_check(f1 == f2 and f1 != "", "deterministic replay fingerprint")


func _fingerprint(scn: String) -> String:
	var eng := _mk_engine()
	var st := eng.setup(_scenario(scn))
	if st == null:
		return ""
	eng.run()
	return eng.battle_fingerprint()


func _test_defeat() -> void:
	var eng := _mk_engine()
	var sc := _scenario("synthetic_defeat.json")
	var st := eng.setup(sc)
	_check(st != null, "defeat scenario setup")
	if st == null:
		return
	st = eng.run()
	_check(st.result == V2BattleState.RESULT_DEFEAT,
		"defeat result (%s)" % st.result_reason)


func _test_multiunit() -> void:
	var eng := _mk_engine()
	var sc := _scenario("synthetic_multi.json")
	var st := eng.setup(sc)
	_check(st != null, "multiunit scenario setup")
	if st == null:
		return
	_check(st.allies().size() == 2, "two allies built")
	_check(st.enemies().size() == 2, "two enemies built")
	st = eng.run()
	_check(st.result == V2BattleState.RESULT_VICTORY,
		"multiunit battle resolves (%s)" % st.result_reason)


func _test_real_data_if_present() -> void:
	# Real engine profile is local-only; run only when present.
	var ad := V2CombatDataAdapter.new()
	if not ad.is_ready():
		print("SKIP  real-data scenarios (engine profile absent)")
		return
	var dir := "/run/media/tuan/New Volume/FFBE-Data"
	# scenarios live in repo content-local/combat/scenarios
	var root := ProjectSettings.globalize_path("res://") \
		.path_join("../content-local/combat/scenarios")
	var files := DirAccess.get_files_at(root)
	var ran := 0
	for fn in files:
		if not fn.ends_with(".json"):
			continue
		var sc := V2BattleScenario.load(root.path_join(fn))
		if not sc.is_valid():
			printerr("SKIP  %s invalid: %s" % [fn, sc.errors])
			continue
		var eng := V2BattleEngine.new(ad)
		var st := eng.setup(sc)
		if st == null:
			printerr("SKIP  %s setup failed: %s"
				% [fn, eng.diagnostics()])
			continue
		eng.run()
		ran += 1
		print("REAL  %s -> %s (%d turns, %d events)"
			% [fn, st.result, st.turn_number, st.events.size()])
	_check(ran > 0, "at least one real-data scenario executed")


func _test_death_transitions() -> void:
	var state := V2BattleState.new()
	var resolver := V2StatusResolver.new(V2EffectRegistry.new(), state)
	var old := state.add_unit(V2BattleUnit.new())
	old.alive = false
	old.hp = 0
	var victim := state.add_unit(V2BattleUnit.new())
	victim.hp = 1
	victim.damage(1)
	state.emit_unit_defeat(victim)
	state.emit_unit_defeat(victim)
	for status in ["poison", "doom", "poison"]:
		var unit := state.add_unit(V2BattleUnit.new())
		unit.hp_max = 100
		unit.hp = 1
		var effect := V2EffectInstance.new()
		effect.category = V2EffectRegistry.CATEGORY_STATUS
		effect.semantics = [status]
		effect.remaining_turns = 1
		unit.active_effects.append(effect)
	resolver.process_status_ticks()
	resolver.process_status_ticks()
	var deaths := state.events.filter(func(e): return e.type == "unit_defeat")
	_check(deaths.map(func(e): return e.data.unit) == [victim.uid,
		state.units[2].uid, state.units[3].uid, state.units[4].uid],
		"direct and simultaneous status deaths once each, excluding prior corpse")
	victim.hp = 1
	victim.alive = true
	victim.damage(1)
	_check(not state.emit_unit_defeat(victim).is_empty(), "revival permits another defeat")
	_check(state.emit_unit_defeat(victim).is_empty(), "second death also emits once")
