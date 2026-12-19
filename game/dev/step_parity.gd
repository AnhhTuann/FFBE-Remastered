extends SceneTree

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var synthetic := "--synthetic" in OS.get_cmdline_user_args()
	var ad := V2CombatDataAdapter.new(ProjectSettings.globalize_path(
		"res://v2/tests/fixtures/combat_engine")) if synthetic else V2CombatDataAdapter.new()
	if not ad.is_ready():
		printerr("adapter not ready: %s" % str(ad.diagnostics)); quit(1); return
	var dir := ProjectSettings.globalize_path("res://") \
		.path_join("../content-local/combat/scenarios")
	if synthetic:
		dir = ProjectSettings.globalize_path("res://v2/tests/fixtures/battle_scenarios")
	var fails := 0
	var tested := 0
	for fn in DirAccess.get_files_at(dir):
		if not fn.ends_with(".json"): continue
		var path := dir.path_join(fn)
		var sc := V2BattleScenario.load(path)
		if not sc.is_valid(): continue
		# run() reference
		var e1 := V2BattleEngine.new(ad)
		if e1.setup(sc) == null: continue
		e1.run()
		var fp1 := e1.battle_fingerprint()
		# step-driven with scripted commands (mirror scenario commands + default attack)
		var sc2 := V2BattleScenario.load(path)
		var e2 := V2BattleEngine.new(ad)
		if e2.setup(sc2) == null: continue
		e2.enable_interactive(true)
		var steps := 0
		while steps < 200000:
			var r: Dictionary = e2.step()
			steps += 1
			match str(r.get("status")):
				"done":
					break
				"need_command":
					# default: attack (scenarios with commands get them
					# auto-consumed by _interactive_ally_command)
					var res: Dictionary = e2.submit_command(
						{"type": "attack"})
					if not res.get("ok", false):
						printerr("%s submit fail: %s" % [fn, str(res)])
						fails += 1
						break
				_:
					pass
		var fp2 := e2.battle_fingerprint()
		tested += 1
		if fp1 != fp2:
			printerr("MISMATCH %s\n  run :%s\n  step:%s" % [fn, fp1, fp2])
			fails += 1
		else:
			print("OK %s fp=%s" % [fn, fp1.left(12)])
	print("== step parity: %d tested, %d failures ==" % [tested, fails])
	ad.close()
	quit(1 if fails > 0 or tested == 0 else 0)
