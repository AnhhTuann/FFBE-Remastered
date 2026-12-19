extends SceneTree
## V2.12D battle presentation smoke test (headless).
## Drives V2BattlePresenter through real engine battles using the
## synthetic combat fixture (public-CI safe) and, when present, the
## local-only real-data scenarios.
##
## Run: godot --headless --path game -s res://v2/tests/battle_presentation_smoke.gd

var _failures := 0
var _checks := 0

const ENGINE_FIXTURE := "res://v2/tests/fixtures/combat_engine"
const SCEN_DIR := "res://v2/tests/fixtures/battle_scenarios"
const REAL_SCEN_DIR := "../content-local/combat/scenarios"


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
	return V2CombatDataAdapter.new(
		ProjectSettings.globalize_path(ENGINE_FIXTURE))


func _scenario(name: String) -> V2BattleScenario:
	return V2BattleScenario.load(
		ProjectSettings.globalize_path(SCEN_DIR).path_join(name))


func _run() -> void:
	await process_frame
	_test_assets_api()
	await _test_interactive_battle("synthetic_defeat.json",
		"interactive defeat battle completes")
	await _test_scripted_battle("synthetic_basic.json",
		"scripted-command battle auto-resolves")
	await _test_command_api()
	await _test_real_data_if_present()
	# Let the audio server release the final one-shot before tree teardown.
	await create_timer(0.4).timeout
	print("----")
	print("battle_presentation_smoke: %d checks, %d failures"
		% [_checks, _failures])
	quit(1 if _failures > 0 else 0)


# ------------------------------------------------------------------

func _test_assets_api() -> void:
	_check(V2BattleAssets.cache_root() != "", "cache_root resolves")
	var p := V2BattleAssets.parse_id("unitform:GL:100044807@base")
	_check(str(p.get("native", "")) == "100044807",
		"parse_id extracts native id")
	# baked clips may be absent on CI — just verify API shape
	var clips := V2BattleAssets.available_clips(
		V2BattleAssets.clip_dir_for("unitform:GL:100044807@base"))
	_check(clips is Array, "available_clips returns array")
	# V2.12D.1: background catalog must list composites only — never
	# bare SSBP layer fragments (battle_bg_NNNN_VV_L[_L].png)
	var cat := V2BattleAssets.battle_bg_catalog()
	_check(cat is Array, "battle_bg_catalog returns array")
	var layer_leaks := 0
	for e in cat:
		# only PNG-kind entries can be layer fragments; .jpg files are
		# flattened images regardless of numeric suffix
		if str(e.get("kind", "")) != "png":
			continue
		var stem := str(e.get("stem", ""))
		var segs: Array = stem.trim_prefix("battle_bg_").split("_") \
			if stem.begins_with("battle_bg_") else []
		if segs.size() >= 3 and segs[0].is_valid_int() \
				and segs[1].is_valid_int():
			layer_leaks += 1
	_check(layer_leaks == 0,
		"battle_bg_catalog excludes SSBP layer fragments")
	var bg := V2BattleAssets.battle_bg_path()
	_check(bg != "" and (bg.ends_with(".jpg")
			or bg.ends_with(".jpeg") or bg.ends_with(".png")),
		"battle_bg_path resolves a composite image")
	# explicit stem must resolve to the flattened jpg composite
	var bg2 := V2BattleAssets.battle_bg_path("battle_bg_0003_01")
	_check(bg2.ends_with(".jpg") or bg2.ends_with(".jpeg"),
		"stem resolution prefers jpg composite")


## Drive a presenter battle to completion. When `play` is true the
## test issues player commands on command_needed; otherwise scenario
## commands drive allies automatically.
func _drive_battle(sc: V2BattleScenario, ad: V2CombatDataAdapter,
		play: bool, tag: String) -> V2BattlePresenter:
	var p := V2BattlePresenter.new()
	root.add_child(p)
	p.adapter = ad
	_check(p.start_battle(sc), "%s: start_battle ok" % tag)
	p.set_speed(4.0)   # headless: drain the event queue faster
	var frames := 0
	var commands_issued := 0
	while frames < 6000:
		await process_frame
		frames += 1
		if p.is_battle_finished():
			break
		if play and p.engine != null:
			var u = p.engine.awaiting_actor()
			if u != null:
				var res: Dictionary = p.issue_command(
					u.uid, "attack")
				if str(res.get("reason", "")) == "target_required":
					var cands: Array = res.get("candidates", [])
					if not cands.is_empty():
						p.pick_target(int(cands[0]))
						commands_issued += 1
				elif res.get("ok", false):
					commands_issued += 1
	# let trailing events drain (already covered by is_battle_finished,
	# but give the queue a bounded extra window)
	for i in range(300):
		await process_frame
		if p.is_battle_finished():
			break
	print("   [%s] result=%s finished=%s turns=%d frames=%d cmds=%d" % [
		tag, p.battle_result(), p.is_battle_finished(),
		p.state.turn_number if p.state else -1,
		frames, commands_issued])
	return p


func _test_interactive_battle(scen_file: String, tag: String) -> void:
	var ad := _adapter()
	var sc := _scenario(scen_file)
	_check(sc.is_valid(), "%s: scenario valid" % tag)
	var p := await _drive_battle(sc, ad, true, tag)
	_check(p != null and p.state != null, "%s: state exists" % tag)
	if p == null or p.state == null:
		return
	_check(p.battle_result() == V2BattleState.RESULT_DEFEAT
		or p.battle_result() == V2BattleState.RESULT_VICTORY
		or p.battle_result() == V2BattleState.RESULT_ABORTED,
		"%s: battle reached a terminal result" % tag)
	_check(p.is_battle_finished(),
		"%s: presentation finished (events drained)" % tag)
	_check(p.state.events.size() > 0, "%s: events logged" % tag)
	_check(not p._views.is_empty(), "%s: actor views created" % tag)
	# every unit got a view
	var all_viewed := true
	for u in p.state.units:
		if not p._views.has(u.uid):
			all_viewed = false
	_check(all_viewed, "%s: all units have actor views" % tag)
	p.queue_free()
	await process_frame
	ad.close()


func _test_scripted_battle(scen_file: String, tag: String) -> void:
	var ad := _adapter()
	var sc := _scenario(scen_file)
	var p := await _drive_battle(sc, ad, false, tag)
	_check(p != null and p.state != null, "%s: state exists" % tag)
	if p and p.state:
		_check(p.battle_result() == V2BattleState.RESULT_VICTORY,
			"%s: scripted battle victory" % tag)
		_check(p.is_battle_finished(),
			"%s: presentation finished" % tag)
		for unit in p.state.units:
			if unit.is_enemy and not unit.alive:
				_check(not p._views[unit.uid].visible, "enemy hidden before victory")
		p.queue_free()
		await process_frame
	ad.close()


func _test_command_api() -> void:
	var ad := _adapter()
	var sc := _scenario("synthetic_multi.json")
	sc.data["commands"] = []  # force an interactive prompt
	if not sc.is_valid():
		ad.close()
		return
	var p := V2BattlePresenter.new()
	root.add_child(p)
	p.adapter = ad
	_check(p.start_battle(sc), "command_api: battle started")
	if p.engine == null:
		p.queue_free()
		ad.close()
		return
	# step until first command prompt
	var steps := 0
	while steps < 200:
		var r: Dictionary = p.engine.step()
		if str(r.get("status")) == "need_command":
			break
		steps += 1
	var u = p.engine.awaiting_actor()
	_check(u != null, "command_api: awaiting actor exists")
	if u != null:
		var opts := p.command_options_for(u.uid)
		_check(not opts.is_empty(), "command_api: options returned")
		_check(opts.has("attack"), "command_api: attack entry present")
		_check(opts.has("abilities"), "command_api: abilities list")
		var prev := p.preview_targets(u.uid, "attack")
		_check(prev.has("needs_target"),
			"command_api: target preview shape")
		# invalid command must not mutate state
		var hp_before: int = u.hp
		var bad := p.engine.submit_command(
			{"type": "ability", "ability_id": "bogus::id"})
		_check(not bad.get("ok", true),
			"command_api: bogus ability rejected")
		_check(u.hp == hp_before,
			"command_api: rejection did not mutate hp")
		var noawait := p.engine.submit_command({"type": "attack"})
		# second submit while awaiting may still be awaiting same actor
		_check(typeof(noawait) == TYPE_DICTIONARY,
			"command_api: submit returns dict")
	p.queue_free()
	await process_frame
	ad.close()


func _test_real_data_if_present() -> void:
	var dir := ProjectSettings.globalize_path("res://") \
		.path_join(REAL_SCEN_DIR)
	if not DirAccess.dir_exists_absolute(dir):
		print("SKIP  real-data scenarios (content-local absent)")
		return
	var names := []
	for fn in DirAccess.get_files_at(dir):
		if fn.ends_with(".json"):
			names.append(fn)
	names.sort()
	var ad := V2CombatDataAdapter.new()   # auto-detect engine dir
	if not ad.is_ready():
		print("SKIP  real-data: combat engine dir not found")
		return
	# run the smallest deterministic scenario (A) headless through
	# presenter with scripted commands -> exercises full pipeline
	var sc := V2BattleScenario.load(dir.path_join("A_basic_phys.json"))
	if sc.is_valid():
		var p := await _drive_battle(sc, ad, false,
			"real:A_basic_phys")
		_check(p != null and p.state != null,
			"real: scenario A presenter battle")
		if p and p.state:
			_check(p.battle_result() != "ongoing",
				"real: scenario A reached result %s"
					% p.battle_result())
			_check(p.is_battle_finished(),
				"real: scenario A presentation finished")
			p.queue_free()
			await process_frame
	ad.close()
