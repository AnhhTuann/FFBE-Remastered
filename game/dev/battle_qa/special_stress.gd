extends RefCounted
## Runs inside the same isolated synthetic pack as the GUI.
const Pack = preload("special_pack.gd")
var adapter: V2CombatDataAdapter
var metrics := {"completed":0,"actions":0,"hits":0,"invalid":0,"duplicates":0,
	"resources":0,"mismatches":0,"timeouts":0,"specials":0,"rejections":0}


func build(sc: V2BattleScenario, live := true) -> V2BattleEngine:
	var e := V2BattleEngine.new(adapter)
	e.enable_interactive(live)
	e.setup(sc)
	return e


func focused(qa) -> void:
	var sc := Pack.build(qa,3)
	var broken: Dictionary = sc.data.schedule.duplicate(true)
	broken.profiles[Pack.key(2)].special.launch = 30
	qa.check(not V2ActionTimeline.valid(broken),"reject late launch")
	var invalid: Dictionary = sc.data.schedule.duplicate(true)
	invalid.profiles[Pack.key(2)].special.cost = -1
	qa.check(not V2ActionTimeline.valid(invalid),"reject negative LB")
	sc.allies()[0].gauge = {"max":120,"gain":60,"start":0}
	var cmd := {"type":"ability","ability_id":Pack.key(2),"target_uid":2}
	for phase in ["before","after","undo","target","empty","drain"]:
		var e := build(sc)
		e.step()
		var actor := e.awaiting_actor()
		qa.check(not e.submit_command(cmd).ok,"empty gauge")
		actor.gain_lb(99)
		qa.check(not e.submit_command(cmd).ok,"insufficient")
		actor.gain_lb(500)
		qa.check(actor.lb_gauge == 120 and actor.to_dict().lb_max == 120,"overflow")
		actor.gain_lb(-500)
		qa.check(actor.lb_gauge == 0,"floor")
		actor.gain_lb(100)
		qa.check(not e.submit_command({"type":"ability","ability_id":Pack.key(2),"target_uid":1}).ok,"wrong side")
		qa.check(not e.submit_command({"ability_id":Pack.key(2)}).ok,"no silent attack")
		qa.check(e.submit_command(cmd).ok and not e.submit_command(cmd).ok,"duplicate")
		metrics.rejections += 5
		if phase == "undo":
			qa.check(e.scheduler.undo(e) and actor.lb_gauge == 100,"undo")
			continue
		e.step()
		e.step()
		var target := e.state.unit_by_uid(2)
		match phase:
			"before": actor.alive = false
			"empty": target.alive = false
			"drain": actor.gain_lb(-50)
			"after":
				e.step()
				actor.alive = false
			"target":
				target.hp = 1
		for i in 30:
			if e.step().status in ["done","turn_end"]:
				break
		var a := e.scheduler.actions[0]
		if phase == "after":
			qa.check(a.execution_state == "INTERRUPTED" and actor.lb_gauge == 0,"no refund")
		elif phase == "target":
			qa.check(e.scheduler.hit_history[2].size() == 1,"stop on death")
		else:
			qa.check(not a.committed and actor.lb_gauge == (50 if phase=="drain" else 100),"precommit invalidation")


func audit(e: V2BattleEngine) -> void:
	var seen := {}
	var costs := {}
	var balances := {}
	for ev in e.state.events:
		var d: Dictionary = ev.data
		if ev.type == "battle_start":
			for u in d.allies+d.enemies:
				balances[u.uid] = u.lb_gauge
		if ev.type == "action_start":
			metrics.actions += 1
			if d.has("special"):
				metrics.specials += 1
				if costs.get(ev.action_id,0) != d.special.cost:
					metrics.resources += 1
				costs.erase(ev.action_id)
		if ev.type == "gauge_change":
			balances[d.actor] += d.amount
			if balances[d.actor] != d.total:
				metrics.resources += 1
			if d.source == "special":
				if costs.has(ev.action_id):
					metrics.duplicates += 1
				costs[ev.action_id] = -d.amount
		if ev.type == "hit":
			metrics.hits += 1
			var k := Vector3i(ev.action_id,d.target,ev.hit_index)
			if seen.has(k):
				metrics.duplicates += 1
			seen[k] = true
		if ev.type == "action_rejected":
			metrics.invalid += 1
	for u in e.state.units:
		if balances[u.uid] != u.lb_gauge or u.lb_gauge < 0 or u.lb_gauge > u.lb_max:
			metrics.resources += 1
	metrics.resources += costs.size()
	if e.state.result in ["victory","defeat"]:
		metrics.completed += 1
	else:
		metrics.timeouts += 1


func run(qa) -> void:
	adapter = V2CombatDataAdapter.new(qa.cache.get_base_dir().path_join("engine"))
	focused(qa)
	for n in range(1,9):
		for seed_id in range(100):
			var sc := Pack.build(qa,n)
			sc.data.seed = seed_id
			var live := build(sc)
			var inputs := []
			for i in 1024:
				var r := live.step()
				if r.status == "done":
					break
				if r.status != "need_command":
					continue
				if seed_id%2 and live.scheduler.actions.is_empty() and live.state.allies().size() > 1:
					var last: V2BattleUnit = live.state.allies().back()
					if last.can_act():
						qa.check(live.scheduler.select_actor(live,last.uid),"select last")
				var actor := live.awaiting_actor()
				var cmd := {"type":"attack","actor_uid":actor.uid}
				if actor.lb_gauge >= 100 and (n != 8 or seed_id%2 == 0):
					cmd.type = "ability"
					cmd.ability_id = actor.abilities[0].id
				var preview := live.command_targets(actor,cmd)
				if preview.needs_target:
					cmd.target_uid = preview.candidates[seed_id%preview.candidates.size()]
				if not live.submit_command(cmd).ok:
					metrics.invalid += 1
					break
				inputs.append(cmd)
			var batch := build(sc,false)
			batch.run(inputs)
			audit(live)
			audit(batch)
			if batch.battle_fingerprint() != live.battle_fingerprint() or batch.snapshot() != live.snapshot():
				metrics.mismatches += 1
	qa.record("limit_stress",metrics)
	qa.check(metrics.completed == 1600 and metrics.specials > 0,"completed")
	for k in ["invalid","duplicates","resources","mismatches","timeouts"]:
		qa.check(metrics[k] == 0,k)


func controls(qa) -> void:
	qa.start(Pack.build(qa,7))
	var screen: V2BattleScreen = qa.screen
	var p := screen.presenter
	await qa.process_frame
	await qa.process_frame
	qa.check(screen._command_open and p.speed() == 1.0 and p.engine.scheduler.tick == 0,"wait for input")
	await qa.tap(KEY_2)
	qa.check(p.engine.awaiting_actor().uid == 2,"actor hotkey")
	screen._select_and_confirm(1)
	qa.check(screen._targeting and not p.pick_target(1).ok,"ally rejected")
	screen._cancel_target()
	screen._select_and_confirm(1)
	screen._pick(8)
	await qa.process_frame
	var action: V2ScheduledAction = p.engine.scheduler.actions[0]
	qa.check(action.actor_uid == 2 and action.target_uids == [8] and action.ability_id == Pack.key(2),"preserved order")
	screen._undo_order()
	await qa.process_frame
	qa.check(action.execution_state == "CANCELLED" and p.state.unit_by_uid(2).lb_gauge == 100,"free undo")
	p._views[5].actor_clicked.emit(5)
	qa.check(p.engine.awaiting_actor().uid == 5,"actor click")
	qa.inspect_footer()
	qa.inspect_slots()
