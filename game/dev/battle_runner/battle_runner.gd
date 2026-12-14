extends SceneTree
## V2.12B headless battle diagnostic runner.
##
## Runs ffbe-battle-scenario/1 JSON files against the real engine
## profile (or FFBE_COMBAT_ENGINE_DIR / synthetic fixture) and prints
## a structured battle report: parties, turns, commands, damage,
## hits, events, result, warnings and replay fingerprint.
##
## Usage:
##   godot --headless --path game -s res://dev/battle_runner/battle_runner.gd -- \
##       --scenario=<path.json> [--scenario=<path2.json> ...]
##       [--engine=<dir>] [--replay] [--events]
##
## --replay runs every scenario twice and verifies identical
## fingerprints (deterministic replay check).
## --events dumps the full event log per battle.
## With no --scenario, runs all *.json in
## <repo>/content-local/combat/scenarios/ (local-only real data).

var _failures := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var scenarios: Array = []
	var engine_dir := ""
	var do_replay := false
	var show_events := false
	for a in args:
		if a.begins_with("--scenario="):
			scenarios.append(a.trim_prefix("--scenario="))
		elif a.begins_with("--engine="):
			engine_dir = a.trim_prefix("--engine=")
		elif a == "--replay":
			do_replay = true
		elif a == "--events":
			show_events = true
	if scenarios.is_empty():
		var root := ProjectSettings.globalize_path("res://") \
			.path_join("../content-local/combat/scenarios")
		if DirAccess.dir_exists_absolute(root):
			for fn in DirAccess.get_files_at(root):
				if fn.ends_with(".json"):
					scenarios.append(root.path_join(fn))
	if scenarios.is_empty():
		printerr("no scenarios found")
		quit(2)
		return
	var ad := V2CombatDataAdapter.new(engine_dir)
	if not ad.is_ready():
		printerr("combat adapter not ready: %s" % str(ad.diagnostics))
		quit(2)
		return
	print("== engine records: %d ==" % ad.record_count())
	for path in scenarios:
		_run_scenario(path, ad, do_replay, show_events)
	print("== done: %d scenario failures ==" % _failures)
	quit(1 if _failures > 0 else 0)


func _run_scenario(path: String, ad: V2CombatDataAdapter,
		do_replay: bool, show_events: bool) -> void:
	var sc := V2BattleScenario.load(path)
	print("\n### %s" % path.get_file())
	if not sc.is_valid():
		printerr("  INVALID: %s" % str(sc.errors))
		_failures += 1
		return
	print("  scenario: %s" % JSON.stringify(sc.describe()))
	var eng := V2BattleEngine.new(ad)
	var st := eng.setup(sc)
	if st == null:
		printerr("  SETUP FAILED: %s" % str(eng.diagnostics()))
		_failures += 1
		return
	_print_parties(st)
	eng.run()
	_print_result(st, eng)
	if show_events:
		for e in st.events:
			print("   ev %3d t%-3d %-18s %s" % [
				e["seq"], e["turn"], e["type"],
				JSON.stringify(e["data"]).substr(0, 200)])
	if do_replay:
		var eng2 := V2BattleEngine.new(ad)
		var st2 := eng2.setup(sc)
		eng2.run()
		var fp1 := eng.battle_fingerprint()
		var fp2 := eng2.battle_fingerprint()
		if fp1 == fp2:
			print("  REPLAY OK  fingerprint=%s" % fp1)
		else:
			printerr("  REPLAY MISMATCH %s != %s" % [fp1, fp2])
			_failures += 1
	ad.close()


func _print_parties(st: V2BattleState) -> void:
	for u in st.units:
		print(("  %-5s uid=%-3d %-28s lv=%-4d hp=%-6d/%-6d mp=%-4d/%-4d "
			+ "atk=%-5d def=%-5d mag=%-5d spr=%-5d elem=%s abils=%d") % [
				u.side, u.uid, u.display_name.left(28), u.level,
				u.hp, u.hp_max, u.mp, u.mp_max,
				int(u.atk_eff()), int(u.def_eff()),
				int(u.mag_eff()), int(u.spr_eff()),
				u.element_name, u.abilities.size()])


func _print_result(st: V2BattleState, eng: V2BattleEngine) -> void:
	print("  RESULT: %s (%s) after %d turns"
		% [st.result, st.result_reason, st.turn_number])
	var counts := {}
	for e in st.events:
		counts[e["type"]] = int(counts.get(e["type"], 0)) + 1
	print("  events: %s" % JSON.stringify(counts))
	var dmg := 0
	var healed := 0
	for e in st.events:
		if e["type"] == V2BattleState.EV_DAMAGE:
			dmg += int(e["data"].get("amount", 0))
		elif e["type"] == V2BattleState.EV_HEAL:
			healed += int(e["data"].get("amount", 0))
	print("  total damage=%d total healing=%d warnings=%d rng_draws=%d"
		% [dmg, healed, st.warnings.size(),
			st.rng.log_size() if st.rng else 0])
	for w in st.warnings:
		print("  WARN t%s: %s" % [str(w.get("turn", "?")), w.get("msg", "")])
	# surviving units
	for u in st.units:
		if u.alive:
			print("  alive: %s hp=%d/%d mp=%d/%d"
				% [u.display_name, u.hp, u.hp_max, u.mp, u.mp_max])
		else:
			print("  dead : %s" % u.display_name)
