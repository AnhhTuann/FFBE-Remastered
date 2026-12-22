extends SceneTree
## Seeded timeline checks against the committed synthetic fixture only.
const SLASH := "ability:GL:900001@base"
const CURE := "ability:GL:900002@base"
const FIVE := [12,18,24,30,36]
var adapter: V2CombatDataAdapter
var checks := 0
var failures := 0
var focused_complete := false
var metrics := {"completed":0, "actions":0, "hits":0, "effects":0, "steps":0,
	"invalid":0, "duplicates":0, "ordering":0, "invariants":0, "timeouts":0, "mismatches":0,
	"step_usec":0, "peak_step_usec":0}


func _init() -> void:
	call_deferred("run_tests")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func scenario(config: Dictionary, n := 1, foes := 1) -> V2BattleScenario:
	var sc := V2BattleScenario.load("res://v2/tests/fixtures/battle_scenarios/synthetic_multi.json")
	sc.data.commands = []
	sc.data.schedule = config
	var friend: Dictionary = sc.allies()[0]
	friend.stats.merge({"hp":1800, "mp":100}, true)
	friend.abilities = [SLASH, CURE]
	var foe: Dictionary = sc.enemies()[0]
	foe.stats.merge({"hp":3600, "mp":100, "atk":40}, true)
	foe.ai = {"profile":"BOSS_PHASED"}
	sc.data.allies = []
	sc.data.enemies = []
	for i in n:
		sc.allies().append(friend.duplicate(true))
	for i in foes:
		sc.enemies().append(foe.duplicate(true))
	return sc


func build(sc: V2BattleScenario, live := false) -> V2BattleEngine:
	var e := V2BattleEngine.new(adapter)
	e.enable_interactive(live)
	check(e.setup(sc) != null, "setup")
	return e


func skill(id := SLASH, uid := -1) -> Dictionary:
	return {"type":"ability", "ability_id":id, "target_uid":uid}


func five(actor: V2BattleUnit) -> void:
	actor.abilities[0].desc.hit_sequence = {"count":5, "weights":[10,15,20,25,30],
		"frames":[3,8,13,21,34]}


func support(actor: V2BattleUnit, code: String, semantic: String, params: Array) -> void:
	var desc: Dictionary = actor.abilities[0].desc
	desc.effects = [{"opcode_key":code, "semantics":[semantic], "status":"SYNTHETIC", "params":params}]
	desc.damage_family = "none"
	desc.attack_type = "None"


func events(e: V2BattleEngine, kind: String, actor := -1) -> Array:
	return e.state.events.filter(func(ev):
		return ev.type == kind and (actor < 0 or ev.data.get("actor") == actor))


func finish_turn(e: V2BattleEngine) -> void:
	for i in 256:
		var step := e.step()
		if step.status in ["turn_end", "done"]:
			return
	check(false,"turn failed to terminate")


func commands() -> void:
	var sc := scenario({"mode":"serial","priority":{"2":10}}, 2)
	var e := build(sc, true)
	var actor := e.state.unit_by_uid(1)
	check(e.step().actor == 1, "first ally")
	var before := e.battle_fingerprint()
	check(not e.submit_command(skill(SLASH,1)).ok and e.battle_fingerprint() == before, "invalid target")
	check(e.submit_command(skill()).ok, "queue")
	check(not e.submit_command(skill()).ok, "duplicate submission")
	check(e.step().actor == 2 and not e.submit_command({"actor_uid":1}).ok, "duplicate actor")
	check(e.scheduler.undo(e) and actor.mp == 100, "undo before commitment")
	check(e.scheduler.actions[0].execution_state == "CANCELLED", "cancelled terminal")
	check(e.step().actor == 1 and e.submit_command(skill()).ok, "reselect first")
	check(e.step().actor == 2 and e.submit_command({"type":"attack"}).ok, "second command")
	e.step()
	check(not e.scheduler.undo(e), "sealed queue")
	finish_turn(e)
	check(events(e,"action_start").map(func(ev):return ev.data.actor) == [2,1,3], "priority then FIFO")
	check(actor.mp == 90 and events(e,"mp",1).size() == 1, "one commitment")
	check(events(e,"hit",1).size() == 1 and events(e,"damage",1).size() == 1, "single hit")
	check(e.setup(sc) != null and e.scheduler.tick == 0 and e.scheduler.actions.is_empty()
		and e.scheduler.hit_history.is_empty() and e.state.turn_number == 0, "rematch reset")
	check(not V2ActionTimeline.valid({"mode":"serial","profiles":{SLASH:{"hits":[12,12]}}}), "bad profile")
	e.step()
	var ab: Dictionary = e.state.units[0].abilities[0].desc
	ab.effects.append(ab.effects[0].duplicate(true))
	check(not e.submit_command(skill()).ok and e.state.units[0].mp == 100, "compound rejected")


func impacts() -> void:
	var sc := scenario({"mode":"overlap","gap":6,"profiles":{SLASH:{"hits":FIVE}}},2)
	sc.data.commands = [skill(),skill()]
	var e := build(sc)
	five(e.state.units[0])
	five(e.state.units[1])
	var target := e.state.unit_by_uid(3)
	e.step()
	e.step()
	check(e.scheduler.tick == 0 and e.state.units[0].mp == 100, "preparing")
	e.step()
	check(e.scheduler.tick == 4 and e.state.units[0].mp == 90 and target.hp == 3600,"commit without damage")
	finish_turn(e)
	var a := e.scheduler.actions[0]
	check(a.processed == FIVE and a.recovery_tick == 48 and a.completion_tick == 54, "five-hit schedule")
	check(target.hp == 1040 and events(e,"damage",1).size() == 5, "split total")
	var history: Array = e.scheduler.hit_history[3]
	check(history.map(func(h):return h.tick) == [12,18,18,24,24,30,30,36,36,42],"overlap ticks")
	check(events(e,"hit",1).map(func(h):return h.data.frame) == [3,8,13,21,34],
		"source frames stay separate from logical ticks")
	check(history[1].actor == 1 and history[2].actor == 2 and history[2].interval == 0, "same tick attribution")
	check(events(e,"action_end").size() == 3,"one completion each")
	sc = scenario({"mode":"serial"},1,2)
	sc.enemies()[0].stats.hp = 100
	e = build(sc)
	finish_turn(e)
	check(events(e,"hit",1).size() == 1 and events(e,"impact_skipped",1).size() == 2, "dead target skips")
	check(e.state.units[2].hp == 3600 and e.scheduler.actions[1].execution_state == "INVALIDATED", "no retarget or dead enemy")
	sc = scenario({"mode":"overlap","gap":0},2)
	sc.enemies()[0].stats.hp = 1
	e = build(sc)
	e.run()
	var fp := e.battle_fingerprint()
	e.step()
	check(e.state.result == "victory" and events(e,"hit").size() == 1 and e.battle_fingerprint() == fp,
		"terminal queue drained")
	check(e.scheduler.actions.all(func(x):return x.terminal),"terminal states")


func gating() -> void:
	for condition in ["dead", "stop", "sleep", "mp", "target"]:
		var sc := scenario({"mode":"serial"},2,2)
		sc.data.commands = [skill(SLASH,3)]
		var e := build(sc)
		var actor := e.state.unit_by_uid(1)
		e.step()
		e.step()
		match condition:
			"dead": actor.damage(actor.hp)
			"mp": actor.spend_mp(100)
			"target": e.state.units[2].damage(3600)
			_: check(e.status_resolver.apply_status(actor, condition).ok, "condition")
		e.step()
		check(e.scheduler.actions[0].execution_state == ("SKIPPED" if condition in ["sleep","stop"] else "INVALIDATED"),
			"commit gate " + condition)
		check(events(e,"mp",1).is_empty() and events(e,"hit",1).is_empty(), "no invalid mutation")
	for interrupt in [false,true]:
		var sc := scenario({"mode":"serial", "interrupt":interrupt})
		sc.data.commands = [skill()]
		var e := build(sc)
		five(e.state.units[0])
		for i in 4:
			e.step()
		check(e.status_resolver.apply_status(e.state.units[0],"stop").ok,"stop after first impact")
		finish_turn(e)
		check(events(e,"hit",1).size() == (1 if interrupt else 5) and e.state.units[0].mp == 90,
			"configurable interruption without refund")
		check(e.scheduler.actions[0].execution_state == ("INTERRUPTED" if interrupt else "COMPLETED"),
			"interruption terminal")


func effects() -> void:
	for point in ["ON_ACTION_START","ON_FIRST_HIT","ON_FINAL_HIT","ON_ACTION_COMPLETE"]:
		var sc := scenario({"mode":"serial","profiles":{CURE:{"hits":FIVE,"apply":point}}})
		sc.data.commands = [skill(CURE,1)]
		var e := build(sc)
		e.state.units[0].damage(300)
		finish_turn(e)
		var heals := events(e,"heal")
		check(heals.size() == 1 and heals[0].data.amount > 0 and heals[0].tick == {
			"ON_ACTION_START":4, "ON_FIRST_HIT":12, "ON_FINAL_HIT":36, "ON_ACTION_COMPLETE":54}[point],
			"single heal " + point)
	for row in [["1,2,127","barrier hp",25],["1,2,3","def buff%",25],
			["2,1,24","atk debuff%",25],["0,3,101","reduce damage%",25],
			["0,3,72","change lb",25],["1,3,29","hp recover steps",10],
			["1,1,88","stop chance%",100],["1,2,5","cure ailments",100]]:
		var sc := scenario({"mode":"serial"})
		sc.data.commands = [skill()]
		var e := build(sc)
		var actor := e.state.unit_by_uid(1)
		support(actor,row[0],row[1],[0,row[2],2])
		if row[1] == "hp recover steps":
			actor.damage(500)
		if row[1] == "cure ailments":
			e.status_resolver.apply_status(actor,"blind")
		finish_turn(e)
		check(events(e,"scheduled_effect").size() == 1,"one effect " + row[1])
		match row[1]:
			"barrier hp": check(actor.hp == 1785 and events(e,"barrier_absorb")[0].data.absorbed == 25,"barrier")
			"def buff%":
				check(actor.buff_pct("def") == 25 and actor.hp == 1768,"buff")
				finish_turn(e)
				check(actor.buff_pct("def") == 0,"buff expiry")
			"atk debuff%": check(e.state.units[1].buff_pct("atk") == -25 and actor.hp == 1778,"debuff")
			"reduce damage%": check(actor.hp == 1770,"mitigation")
			"change lb": check(actor.lb_gauge == 25 and events(e,"gauge_change").size() == 1,"gauge")
			"hp recover steps":
				check(events(e,"regeneration")[0].data.amount == 180 and actor.hp == 1440,"end turn regen")
				finish_turn(e)
				check(events(e,"effect_expired").size() == 1 and events(e,"regeneration").size() == 2,"regen expiry")
			"stop chance%": check(events(e,"status_applied").size() == 1 and events(e,"hit",2).is_empty(),"scheduled Stop")
			"cure ailments": check(events(e,"status_cured").size() == 1 and actor.active_effects.is_empty(),"status cure")
	var e := build(scenario({"mode":"serial"}))
	e.status_resolver.apply_status(e.state.units[0],"poison")
	e.step()
	finish_turn(e)
	check(events(e,"status_damage").size() == 1 and events(e,"status_damage")[0].timing == "TURN_START", "one poison tick per turn")
	check(e.state.units[0].active_effects[0].remaining_turns == 4, "one duration decrement")
	e = build(scenario({"mode":"serial"}))
	e.status_resolver.apply_status(e.state.units[0],"doom")
	for i in 3:
		finish_turn(e)
		check(e.state.units[0].alive == (i < 2), "doom countdown")


func bosses() -> void:
	var sc := scenario({"mode":"serial"},1,2)
	sc.data.commands = [skill(SLASH,2),skill(SLASH,2)]
	var e := build(sc)
	five(e.state.units[0])
	for i in 3:
		finish_turn(e)
	var phases := events(e,"enemy_phase")
	check(phases.size() == 2 and phases[0].turn == 2 and phases[1].turn == 3,"phase on next plan")
	check(e.enemy_ai.profiles[2].phase == 2 and e.enemy_ai.profiles[3].phase == 0, "independent bosses")
	focused_complete = true


func audit(e: V2BattleEngine) -> void:
	if e.state.result in ["victory","defeat"]:
		metrics.completed += 1
	else:
		metrics.timeouts += 1
	var seen := {}
	var last := -1
	var terminal := false
	var balance := {}
	for i in e.state.events.size():
		var ev: Dictionary = e.state.events[i]
		if ev.tick < last or ev.seq != i:
			metrics.ordering += 1
		last = ev.tick
		var key := "%s/%d" % [ev.type,ev.action_id]
		match ev.type:
			"scheduled":
				metrics.actions += 1
				balance[ev.action_id] = false
			"action_state":
				if ev.data.state in ["COMPLETED","INTERRUPTED","INVALIDATED","SKIPPED"]:
					if balance.get(ev.action_id,true):
						metrics.duplicates += 1
					balance[ev.action_id] = true
				continue
			"hit","damage":
				key += "/%d/%d" % [ev.hit_index,ev.data.target]
				if ev.type == "hit":
					metrics.hits += 1
			"scheduled_effect": metrics.effects += 1
			"victory","defeat": terminal = true
			"action_rejected","unsupported_action": metrics.invalid += 1
			"mp","action_end","action_start": pass
			_: continue
		if seen.has(key):
			metrics.duplicates += 1
		seen[key] = true
		if terminal and ev.type in ["hit","damage","scheduled_effect"]:
			metrics.invariants += 1
	if false in balance.values() or not e.scheduler.actions.all(func(a):return a.terminal):
		metrics.invariants += 1
	for u in e.state.units:
		if u.hp < 0 or u.hp > u.hp_max or u.mp < 0 or u.mp > u.mp_max or u.alive != (u.hp > 0):
			metrics.invariants += 1


func stress() -> void:
	for mode in ["serial","overlap"]:
		for n in range(1,101):
			var sc := scenario({"mode":mode,"gap":6 if n % 2 else 0},2)
			sc.data.seed = n
			sc.data.ruleset = "ffbe-provisional-1"
			var cmds := [skill(),skill(CURE,1),skill(),skill()]
			var batch := build(sc)
			var live := build(sc,true)
			for e in [batch,live]:
				five(e.state.units[0])
			batch.run(cmds)
			live.enemy_ai.diagnostics = true
			var cursor := 0
			for i in 1024:
				var start := Time.get_ticks_usec()
				var r := live.step()
				var elapsed := Time.get_ticks_usec() - start
				metrics.steps += 1
				metrics.step_usec += elapsed
				metrics.peak_step_usec = maxi(metrics.peak_step_usec, elapsed)
				if r.status == "need_command":
					var cmd: Dictionary = cmds[cursor] if cursor < cmds.size() else {"type":"attack"}
					if not live.submit_command(cmd).ok:
						metrics.invalid += 1
						break
					cursor += 1
				elif r.status == "done":
					break
			audit(batch)
			audit(live)
			var left := batch.battle_fingerprint()
			var right := live.battle_fingerprint()
			if left != right or batch.snapshot() != live.snapshot():
				metrics.mismatches += 1
			print("SCHEDULE ",mode," ",n," ",left," ",right)
	print("METRICS ",JSON.stringify(metrics))
	check(metrics.completed == 400 and metrics.hits > 0 and metrics.effects > 0, "completed stress")
	for key in ["duplicates","ordering","invariants","timeouts","invalid","mismatches"]:
		check(metrics[key] == 0,key)


func run_tests() -> void:
	adapter = V2CombatDataAdapter.new(ProjectSettings.globalize_path("res://v2/tests/fixtures/combat_engine"))
	commands()
	impacts()
	gating()
	effects()
	bosses()
	if not "--focused" in OS.get_cmdline_user_args():
		stress()
		check(metrics.completed == 400,"stress finished")
	check(focused_complete,"focused tests finished")
	adapter.close()
	print("Scheduler checks ",checks," failures ",failures)
	quit(1 if failures else 0)
