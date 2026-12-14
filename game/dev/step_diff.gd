extends SceneTree

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var ad := V2CombatDataAdapter.new()
	var path := ProjectSettings.globalize_path("res://") \
		.path_join("../content-local/combat/scenarios/A_basic_phys.json")
	var sc := V2BattleScenario.load(path)
	var e1 := V2BattleEngine.new(ad); e1.setup(sc); e1.run()
	var sc2 := V2BattleScenario.load(path)
	var e2 := V2BattleEngine.new(ad); e2.setup(sc2)
	e2.enable_interactive(true)
	var steps := 0
	while steps < 100000:
		var r: Dictionary = e2.step(); steps += 1
		if str(r.get("status")) == "done": break
		if str(r.get("status")) == "need_command":
			var res: Dictionary = e2.submit_command({"type":"attack"})
			if not res.get("ok", false):
				print("submit fail ", res); break
	print("--- RUN events ---")
	for e in e1.state.events:
		print("%3d t%-3d %-18s %s" % [e["seq"], e["turn"], e["type"], JSON.stringify(e["data"]).left(120)])
	print("--- STEP events ---")
	for e in e2.state.events:
		print("%3d t%-3d %-18s %s" % [e["seq"], e["turn"], e["type"], JSON.stringify(e["data"]).left(120)])
	quit(0)
