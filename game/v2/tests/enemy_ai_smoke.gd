extends SceneTree
## Standalone synthetic fixtures. No cache, presentation or production adapter.
const SLASH := "ability:GL:900001@base"
const HEAL := "ability:GL:900002@base"
const UNKNOWN := "ability:GL:900003@base"
const MAGIC := "ability:GL:900004@base"
const GUARD := "ability:GL:900005@base"
const STOP := "ability:GL:900006@base"
const CURE := "ability:GL:900007@base"
var adapter: V2CombatDataAdapter
var targeted_complete := false
var checks := 0
var failures := 0
var metrics := {"completed":0,"invalid_commands":0,"invalid_targets":0,"corruption":0,
	"timeouts":0,"unsupported":0,"mismatches":0,"decisions":0,"usec":0,"max_usec":0}


func _init() -> void:
	call_deferred("run_tests")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func build(profile: String, battle_seed := 1) -> V2BattleEngine:
	var sc := V2BattleScenario.load("res://v2/tests/fixtures/battle_scenarios/synthetic_multi.json")
	sc.data.seed = battle_seed
	sc.data.commands = []
	sc.data.ruleset = "ffbe-provisional-1"
	for ally in sc.allies():
		ally.stats.hp = 1200
	for spec in sc.enemies():
		spec.ai = {"profile":profile}
		spec.stats.merge({"hp":2200,"mp":50,"atk":30,"mag":26,"def":20,"spr":18}, true)
		spec.abilities = [SLASH, HEAL, UNKNOWN]
		spec.element = "fire"
	var e := V2BattleEngine.new(adapter)
	check(e.setup(sc) != null, "setup")
	e.enemy_ai.diagnostics = true
	for u in e.state.enemies():
		for data in [[MAGIC,"1,1,15","skill int%",[0,160]], [GUARD,"1,2,3","def buff%",[0,25,3]],
				[STOP,"1,1,88","stop chance%",[0,100]], [CURE,"1,2,5","cure ailments",[0,100]]]:
			var entry: Dictionary = u.abilities[0].duplicate(true)
			entry.id = data[0]
			entry.desc.effects = [{"opcode_key":data[1],"semantics":[data[2]],"params":data[3],"status":"SYNTHETIC"}]
			u.abilities.append(entry)
	return e


func targeted() -> void:
	for bad in [{"profile":"missing"}, {"profile":"SUPPORT","threshold":-1},
			{"profile":"BOSS_PHASED","phases":[{"at":30},{"at":70}]},
			{"profile":"BOSS_PHASED","rules":{SLASH:{"cooldown":"no"}}}]:
		check(not V2EnemyAIProfile.new().configure(bad), "reject malformed configuration")
	var e := build("AGGRESSIVE")
	var a: V2BattleUnit = e.state.enemies()[0]
	var b: V2BattleUnit = e.state.enemies()[1]
	var loadout := a.abilities
	a.abilities = []
	check(e.enemy_ai.decide(e,a).selected.type == "attack","basic")
	a.abilities = loadout
	var before := e.battle_fingerprint()
	var d := e.enemy_ai.decide(e,a)
	check(d.selected.ability_id == SLASH,"damage ability")
	check(before == e.battle_fingerprint() and a.mp == 50 and a.hp == 2200,"pure evaluation")
	check(d.candidates.any(func(c): return c.get("reason") == "unsupported plan"),"unsupported excluded")
	check(not e.validate_command({"type":"invalid","actor_uid":a.uid}).ok,"unknown command")
	check(not V2BattleTargetResolver.resolve(e.state,a,{"target_uid":b.uid}).ok,"invalid target")
	a.mp = 0
	check(e.enemy_ai.decide(e,a).selected.type == "attack","MP fallback")
	a.mp = 50
	var x: V2BattleUnit = e.state.allies()[0]
	var y: V2BattleUnit = e.state.allies()[1]
	var invalid := {"selected":{"actor_uid":a.uid,"type":"attack","target_uid":b.uid}}
	e._submit_enemy_decision(a,e.enemy_ai.profiles[a.uid],invalid)
	check(invalid.validation == "invalid AI target" and not a.acted_this_turn,"reject before execution")
	x.hp = 30
	check(e.enemy_ai.decide(e,a).selected.target_uid == x.uid,"vulnerability")
	x.alive = false
	check(e.enemy_ai.decide(e,a).selected.target_uid == y.uid,"dead target")
	y.alive = false
	check(e.enemy_ai.decide(e,a).selected.is_empty(),"no target")
	y.alive = true
	x.alive = true
	x.hp = x.hp_max
	a.alive = false
	check(e.enemy_ai.decide(e,a).selected.is_empty(),"dead actor")
	a.alive = true
	check(not e.enemy_ai.decide(e,a).selected.is_empty(),"revived actor")
	for condition in ["sleep","stop","paralysis"]:
		e.status_resolver.apply_status(a,condition,b,{"skip_chance":100})
		check(not e._can_take_turn(a) and e.enemy_ai.traces[-1].reason != "",condition)
		e.status_resolver.cure_all_statuses(a)
	e.enemy_ai.register(a.uid, {"profile":"SUPPORT"})
	var support := e.enemy_ai.decide(e,a)
	check(support.selected.ability_id == GUARD,"buff on healthy party")
	for t in [a,b]:
		t.apply_buff("def",35,3)
	check(e.enemy_ai.decide(e,a).selected.type == "attack","avoid redundant buff and full HP heal")
	b.hp = 200
	d = e.enemy_ai.decide(e,a)
	check(d.selected.ability_id == HEAL and d.selected.target_uid == b.uid,"heal injured ally")
	e._auto_action(a)
	check(b.hp > 200 and a.mp == 42,"heal execution")
	a.acted_this_turn = false
	b.hp = b.hp_max
	var prior := e.state.events.size()
	e._status_targets(a,[b],{"ailment_type":"stop","chance":100})
	check(e.state.events.size() == prior + 1,"single application event")
	check(e.enemy_ai.decide(e,a).selected.ability_id == CURE,"curable status")
	e._auto_action(a)
	check(not e.status_resolver.has_status(b,"stop"),"cure execution")
	check(e.state.events.slice(prior).filter(func(ev): return ev.type == "status_cured").size() == 1,
		"single cure event")
	a.acted_this_turn = false
	e.enemy_ai.register(a.uid, {"profile":"MAGIC_OFFENSIVE"})
	x.element_resist = [65]
	y.element_resist = [0]
	d = e.enemy_ai.decide(e,a)
	check(d.selected.ability_id == MAGIC and d.selected.target_uid == y.uid,"resist")
	x.element_resist = [100]
	y.element_resist = [65]
	check(e.enemy_ai.decide(e,a).selected.target_uid == y.uid,"maximum resistance")
	# Exercise real null multipliers without changing the production rules.
	e._profile.element_mult.resist = 0.0
	check(e.enemy_ai.decide(e,a).selected.is_empty(),"element immunity")
	x.element_resist = [0]
	check(e.enemy_ai.decide(e,a).selected.target_uid == x.uid,"avoid immune target")
	e._profile.element_mult.resist = 0.5
	y.element_resist = [0]
	e.modifier_resolver.apply_barrier(x,"all",100,2,a)
	check(e.enemy_ai.decide(e,a).selected.target_uid == y.uid,"barrier")
	e.enemy_ai.register(a.uid, {"profile":"MIXED_TACTICAL"})
	x.apply_buff("status_resist",100,2)
	y.apply_buff("status_resist",100,2)
	check(e.enemy_ai.decide(e,a).selected.get("ability_id") != STOP,"immune to status")
	e.enemy_ai.register(a.uid, {"profile":"DEFENSIVE","threshold":40})
	b.hp = 800
	check(e.enemy_ai.decide(e,a).selected.get("ability_id") == HEAL,"defensive threshold")
	b.hp = b.hp_max
	e.enemy_ai.register(a.uid, {"profile":"BOSS_PHASED","opening":SLASH,
		"rules":{SLASH:{"once":true},MAGIC:{"min_phase":3,"cooldown":1}}})
	e.enemy_ai.register(b.uid, {"profile":"BOSS_PHASED"})
	var p: V2EnemyAIProfile = e.enemy_ai.profiles[a.uid]
	# Isolate special-action timing from the default emergency heal priority.
	a.abilities = loadout.filter(func(ab): return ab.id in [MAGIC,SLASH])
	a.mp = 50
	for hp in [2200,1540,660,659,2100]:
		a.hp = hp
		a.acted_this_turn = false
		e._auto_action(a)
		if hp == 1540 or hp == 660:
			check(p.phase == 1,"inclusive middle phase")
		if hp == 659:
			check(p.restriction(MAGIC,a) == "cooldown","special locked after use")
			check(e.enemy_ai.decide(e,b).phase == 1,"independent bosses")
	check(e.state.events.filter(func(ev):return ev.type == "enemy_phase").size() == 2,"deduplicated phases")
	check(p.phase == 2 and p.uses.get(SLASH) == 1,"persistent and once")
	check(p.uses.get(MAGIC) == 1 and p.restriction(MAGIC,a) == "","cooldown expired")
	p.config.reversible = true
	p.update_phase(a)
	check(p.phase == 0,"reversal")
	b.hp = 659
	b.acted_this_turn = false
	e._auto_action(b)
	var transitions := e.state.events.filter(func(ev):return ev.type == "enemy_phase")
	check(transitions.size() == 3 and transitions[-1].data == {"actor":b.uid,"from":1,"phase":3}, "direct phase jump")
	check(p.phase == 0 and e.enemy_ai.profiles[b.uid].phase == 2, "independent phase jump")
	var sc := e.scenario
	check(e.setup(sc) != null and e.enemy_ai.traces.is_empty(),"rematch")
	check(e.enemy_ai.profiles[a.uid].actions == 0 and e.enemy_ai.profiles[a.uid].ready.is_empty(),"fresh memory")

	targeted_complete = true


func audit(e: V2BattleEngine) -> void:
	if e.state.result in ["victory","defeat"]:
		metrics.completed += 1
	else:
		metrics.timeouts += 1
	for ev in e.state.events:
		if ev.type == V2BattleState.EV_REJECT:
			if "target" in str(ev.data):
				metrics.invalid_targets += 1
			else:
				metrics.invalid_commands += 1
		if ev.type == V2BattleState.EV_UNSUPPORTED:
			metrics.unsupported += 1
	for u in e.state.units:
		if u.hp < 0 or u.hp > u.hp_max or u.mp < 0 or u.mp > u.mp_max or u.alive != (u.hp > 0):
			metrics.corruption += 1
	for trace in e.enemy_ai.traces:
		if not trace.selected.is_empty():
			metrics.decisions += 1
			metrics.usec += trace.usec
			metrics.max_usec = maxi(metrics.max_usec,trace.usec)
			if trace.execution != "executed":
				metrics.invalid_commands += 1


func stress() -> void:
	for profile in V2EnemyAIProfile.WEIGHTS:
		for n in range(1,101):
			var batch := build(profile,n)
			var live := build(profile,n)
			live.enemy_ai.diagnostics = false
			live.enable_interactive(true)
			batch.run()
			for i in 1000:
				var step := live.step()
				if step.status == "done":
					break
				if step.status == "need_command":
					if not live.submit_command({"type":"attack"}).ok:
						metrics.invalid_commands += 1
			audit(batch)
			audit(live)
			var fp := batch.battle_fingerprint()
			var other := live.battle_fingerprint()
			if fp != other or not live.enemy_ai.traces.is_empty():
				metrics.mismatches += 1
			print("REPLAY ",profile," ",n," ",fp," ",other)
	print("METRICS ", JSON.stringify(metrics))
	check(metrics.completed == 1400 and metrics.decisions > 0,"completed")
	for key in ["invalid_commands","invalid_targets","corruption","timeouts","unsupported","mismatches"]:
		check(metrics[key] == 0,key)


func run_tests() -> void:
	adapter = V2CombatDataAdapter.new(ProjectSettings.globalize_path("res://v2/tests/fixtures/combat_engine"))
	targeted()
	check(targeted_complete,"targeted suite completed")
	stress()
	check(metrics.completed == 1400,"stress suite completed")
	adapter.close()
	print("AI checks ",checks," failures ",failures)
	quit(1 if failures else 0)
