class_name V2ActionScheduler
extends RefCounted
## Round scheduler. One step plans commands or executes one due tick.
## The caller chooses when to step, never the next tick or its ordering.

var tick := 0
var actions: Array[V2ScheduledAction] = []
var hit_history := {} # target uid -> ordered impacts
var _config: Dictionary
var _next_id := 1
var _pending: Array = []
var _cursor := 0
var _sealed := false
var _reserved := {} # uid -> action
var _round := 0


func _init(config: Dictionary) -> void:
	_config = config.duplicate(true)


func special(id: String) -> Dictionary:
	return _config.get("profiles",{}).get(id,{}).get("special",{})


func next_tick() -> int:
	return _pending[_cursor].tick if _cursor < _pending.size() else tick


func _stamp(s: V2BattleState, id := 0, point := "") -> void:
	s.schedule_stamp = {"tick":tick, "action_id":id, "timing":point}


func _transition(s: V2BattleState, a: V2ScheduledAction, status: String, reason := "") -> void:
	a.execution_state = status
	a.reason = reason
	_stamp(s, a.action_id, status)
	s.emit("action_state", a.summary())


func _finish(e: V2BattleEngine, a: V2ScheduledAction, status: String, reason := "") -> void:
	if a.terminal:
		return
	a.terminal = true
	_transition(e.state, a, status, reason)
	if status == "COMPLETED":
		e.state.emit("action_end", {"actor":a.actor_uid})
		if e.enemy_ai.profiles.has(a.actor_uid):
			e.enemy_ai.profiles[a.actor_uid].executed(a.ability_id if a.ability_id != "" else "attack")
	if not a.decision.is_empty():
		a.decision.execution = "executed" if status == "COMPLETED" else status
		e.enemy_ai.log_decision(a.decision)


func undo(e: V2BattleEngine) -> bool:
	if _sealed or e.state.result != "ongoing":
		return false
	for i in range(actions.size() - 1, -1, -1):
		var a := actions[i]
		if not a.terminal and not e.state.unit_by_uid(a.actor_uid).is_enemy:
			_reserved.erase(a.actor_uid)
			_finish(e, a, "CANCELLED", "player undo")
			e._awaiting_uid = -1
			_stamp(e.state)
			return true
	return false


func has_orders() -> bool:
	return not _sealed and actions.any(func(a):return not a.terminal)


func ready(e: V2BattleEngine) -> bool:
	if not has_orders():
		return false
	for actor in e.state.allies():
		if actor.can_act() and not _reserved.has(actor.uid) and _hard_block(e, actor) == "":
			return false
	return true


func profile(plan: Dictionary, desc := {}) -> Dictionary:
	if not desc.is_empty():
		if not desc.ok or desc.effects.size() != 1:
			return {}
		var semantics: Array = desc.effects[0].semantics
		if semantics.is_empty() or not semantics.all(func(sem):return V2BattleEffectDispatcher.SUPPORTED.has(sem)):
			return {}
		var ops := semantics.filter(func(sem):return V2BattleEffectDispatcher.SUPPORTED[sem] != "_marker")
		if ops.size() != 1 and not (ops.size() == 2 and "base heal" in ops and "heal mod" in ops):
			return {}
	if not plan.get("ok", false) or plan.ops.size() != 1 or plan.get("mp_cost", 0) < 0:
		return {}
	var key: String = plan.get("ability_id", "attack")
	return V2ActionTimeline.resolve(plan, _config.get("profiles", {}).get(key, {}))


func _enqueue(e: V2BattleEngine, u: V2BattleUnit, cmd: Dictionary, decision := {}) -> Dictionary:
	if _sealed or _reserved.has(u.uid) or cmd.get("actor_uid") != u.uid:
		return {"ok":false, "reason":"duplicate or wrong actor"}
	if cmd.get("ability_id","") != "" and cmd.get("type") != "ability" and special(str(cmd.ability_id)):
		return {"ok":false,"reason":"ability command required"}
	var v := e.validate_command(cmd)
	if not v.ok:
		return v
	var plan := {"name":"Attack", "ok":true, "hit_sequence":u.attack_seq,
		"ops":[{"op":"power_phys", "power_pct":100.0, "side":"enemy", "area":"single"}]}
	if v.has("ability"):
		plan = e._ability_plan(v.ability)
	var timing := profile(plan, v.get("ability",{}).get("desc",{}))
	if timing.is_empty():
		return {"ok":false, "reason":"unsupported plan or timing"}
	var op: Dictionary = plan.ops[0]
	if op.op in ["status_inflict","status_ailment_chance"] and e.status_resolver.get_status_params(op.ailment_type).is_empty():
		return {"ok":false, "reason":"unknown status"}
	var side := str(op.get("side", ""))
	var area := str(op.get("area", ""))
	if side == "self":
		area = "single"
	if side not in ["enemy","ally","self","any"] or area not in ["single","all"]:
		return {"ok":false, "reason":"unsupported target shape"}
	if cmd.has("target_index") or not V2ActionTimeline.integer(cmd.get("target_uid", -1), -1, 2147483647):
		return {"ok":false, "reason":"expected target UID"}
	var target := int(cmd.get("target_uid", -1))
	if side == "any" and (area != "single" or target < 0):
		return {"ok":false, "reason":"ambiguous target"}
	if target >= 0 and (area == "all" or (side == "self" and target != u.uid)):
		return {"ok":false, "reason":"incompatible target"}
	var selection := V2BattleTargetResolver.resolve(e.state, u,
		{"side":side, "area":area, "target_uid":target})
	if not selection.ok:
		return selection
	var rank := int(_config.get("priority", {}).get(str(u.uid), 0))
	var a := V2ScheduledAction.new(_next_id, tick, u, plan, selection.targets, timing, rank)
	a.special = special(a.ability_id)
	_next_id += 1
	if plan.get("element_inflict"):
		var element := e.rules.element_index(str(plan.element_inflict))
		if element >= 0:
			a.element = element
	a.decision = decision
	if not decision.is_empty():
		decision.validation = "ok"
	actions.append(a)
	_reserved[u.uid] = a
	_transition(e.state, a, "QUEUED")
	_transition(e.state, a, "VALIDATED")
	_stamp(e.state)
	return {"ok":true, "action_id":a.action_id}


func submit(e: V2BattleEngine, cmd: Dictionary) -> Dictionary:
	var actor := e.awaiting_actor()
	if actor == null or e.state.result != "ongoing":
		return {"ok":false, "reason":"no actor awaiting command"}
	var result := _enqueue(e, actor, cmd.merged({"actor_uid":actor.uid}))
	if result.ok:
		e._awaiting_uid = -1
	return result


func _hard_block(e: V2BattleEngine, actor: V2BattleUnit) -> String:
	for status in ["stop", "sleep"]:
		if e.status_resolver.has_status(actor, status):
			return status
	return ""


func select_actor(e: V2BattleEngine, uid: int) -> bool:
	var actor := e.state.unit_by_uid(uid)
	if not _config.get("choose_actor",false) or e.awaiting_actor() == null or _sealed:
		return false
	if not actor or actor.is_enemy or not actor.can_act() or _reserved.has(uid) or _hard_block(e,actor):
		return false
	e._awaiting_uid = uid
	return true


func _planning_order(e: V2BattleEngine) -> Array:
	if not _config.get("choose_actor",false) or e._cmd_queue.is_empty():
		return e.state.units
	# Explicit replay commands preserve the player's FIFO order within a round.
	var ordered := []
	for cmd in e._cmd_queue:
		if cmd.get("_used",false):
			continue
		var actor := e.state.unit_by_uid(cmd.get("actor_uid",-1))
		if not actor or actor.is_enemy or actor in ordered:
			break
		ordered.append(actor)
	for u in e.state.units:
		if u not in ordered:
			ordered.append(u)
	return ordered


func _plan(e: V2BattleEngine) -> Dictionary:
	for u in _planning_order(e):
		if not u.can_act() or _reserved.has(u.uid):
			continue
		var blocked := _hard_block(e, u)
		if blocked != "":
			_reserved[u.uid] = null
			e.state.emit("status_blocked", {"unit":u.uid, "name":u.display_name, "reason":blocked})
			continue
		var decision := {}
		var cmd: Dictionary
		if u.is_enemy and e.enemy_ai.profiles.has(u.uid):
			decision = e._decide_enemy(u)
			cmd = decision.selected
		elif not u.is_enemy:
			cmd = e._interactive_ally_command(u)
			if cmd.is_empty() and not e.is_interactive():
				cmd = {"type":"attack","actor_uid":u.uid}
			if cmd.is_empty():
				e._awaiting_uid = u.uid
				return {"status":"need_command", "actor":u.uid}
		else:
			cmd = e._next_command(u)
		if cmd.is_empty():
			e.state.emit("enemy_skip", {"actor":u.uid, "reason":decision.reason})
			continue
		var result := _enqueue(e, u, cmd, decision)
		if not result.ok:
			e.state.emit("action_rejected", {"actor":u.uid,"reason":result.reason})
	_seal(e.state)
	return {"status":"acted"}


func _add(a: V2ScheduledAction, when: int, kind: String, index := -1) -> void:
	_pending.append({"tick":when, "action":a, "kind":kind, "index":index, "seq":_pending.size()})


func _seal(s: V2BattleState) -> void:
	_sealed = true
	var ordered := actions.filter(func(a):return not a.terminal)
	ordered.sort_custom(func(a,b):
		return a.priority > b.priority if a.priority != b.priority else a.action_id < b.action_id)
	var start := tick
	for a in ordered:
		a.assign_ticks(start + int(_config.get("delay", {}).get(str(a.actor_uid), 0)))
		_stamp(s, a.action_id, "SCHEDULED")
		s.emit("scheduled", a.summary())
		_add(a, a.start_tick, "prepare")
		_add(a, a.commit_tick, "execute")
		if a.special:
			_add(a, a.start_tick + int(a.special.launch), "launch")
		for i in a.hit_ticks.size():
			_add(a, a.hit_ticks[i], "impact", i)
		_add(a, a.recovery_tick, "recover")
		_add(a, a.completion_tick, "complete")
		start = start + int(_config.get("gap", 6)) if _config.mode == "overlap" else a.completion_tick + 1
	# Insertion order already incorporates priority, FIFO and within-action order.
	_pending.sort_custom(func(a,b):return a.tick < b.tick if a.tick != b.tick else a.seq < b.seq)
	_stamp(s)


func _commit(e: V2BattleEngine, a: V2ScheduledAction, actor: V2BattleUnit) -> void:
	if a.committed:
		return
	if a.special and actor.lb_gauge < a.special.cost:
		_finish(e,a,"INVALIDATED","insufficient LB")
		return
	if not actor.can_act() or actor.mp < a.cost:
		_finish(e, a, "INVALIDATED", "actor unavailable" if not actor.can_act() else "insufficient MP")
		return
	# Sole probabilistic status check. No reroll on individual hits.
	var gate := e.status_resolver.can_act(actor)
	if not gate.ok:
		e.state.emit("status_blocked", {"unit":actor.uid, "name":actor.display_name, "reason":gate.reason})
		_finish(e, a, "SKIPPED", gate.reason)
		return
	actor.acted_this_turn = true
	a.committed = true
	_transition(e.state, a, "EXECUTING")
	_stamp(e.state, a.action_id, "ON_ACTION_START")
	if a.special:
		actor.gain_lb(-int(a.special.cost))
		e.state.emit("gauge_change", {"actor":actor.uid,"target":actor.uid,"gauge":"lb",
			"amount":-int(a.special.cost),"total":actor.lb_gauge,"source":"special"})
	if a.command_type == "ability":
		actor.spend_mp(a.cost)
		e.state.emit("mp", {"actor":actor.uid, "cost":a.cost, "mp":actor.mp})
	var start := {"actor":actor.uid, "name":actor.display_name,
		"kind":a.command_type, "ability_id":a.ability_id, "ability_name":a.label,
		"family":a.family, "element":a.element, "ops":[a.op.op]}
	if a.special:
		start.special = a.special.duplicate(true)
	e.state.emit("action_start",start)
	e.state.chain.note_action(actor.side, a.family, a.element)


func _apply(e: V2BattleEngine, a: V2ScheduledAction, targets: Array, point: String, index: int) -> void:
	if a.timing.apply != point or targets.is_empty():
		return
	_stamp(e.state, a.action_id, point)
	var actor := e.state.unit_by_uid(a.actor_uid)
	if point == "ON_EACH_HIT":
		for target in targets:
			var hit := e._scheduled_hit(a, actor, target, index)
			var history: Array = hit_history.get(target.uid, [])
			hit.interval = tick - history[-1].tick if not history.is_empty() else -1
			history.append(hit)
			hit_history[target.uid] = history
	else:
		e.state.emit("scheduled_effect", {"actor":actor.uid, "op":a.op.op, "index":index,
			"targets":targets.map(func(t): return t.uid)})
		e._apply_op(actor, a.op, targets, {}, a.element, a.family, 0)
	a.processed.append(tick)


func _dispatch(e: V2BattleEngine, event: Dictionary) -> void:
	var a: V2ScheduledAction = event.action
	if a.terminal:
		return
	var s := e.state
	_stamp(s, a.action_id)
	var actor := s.unit_by_uid(a.actor_uid)
	if not actor.alive:
		_finish(e, a, "INTERRUPTED" if a.committed else "INVALIDATED", "actor defeated")
		return
	var targets := []
	for uid in a.target_uids:
		var target := s.unit_by_uid(uid)
		if target and target.alive:
			targets.append(target)
	if not a.committed and targets.is_empty():
		_finish(e, a, "INVALIDATED", "target defeated")
		return
	if a.committed and _config.get("interrupt", false):
		var reason := _hard_block(e, actor)
		if reason != "":
			_finish(e, a, "INTERRUPTED", reason)
			return
	match event.kind:
		"prepare":
			_transition(s, a, "PREPARING")
		"execute":
			_commit(e, a, actor)
			if a.committed:
				_apply(e, a, targets, "ON_ACTION_START", -1)
		"launch":
			if a.committed and not targets.is_empty():
				_stamp(s,a.action_id,"LAUNCH")
				s.emit("special_launch",{"actor":actor.uid,"pose":a.special.pose,
					"targets":targets.map(func(t):return t.uid)})
		"impact":
			if targets.is_empty():
				s.emit("impact_skipped", {"actor":actor.uid, "index":event.index, "reason":"target defeated"})
			elif a.timing.apply == "ON_EACH_HIT":
				_apply(e, a, targets, "ON_EACH_HIT", event.index)
			elif event.index == 0 and a.timing.apply == "ON_FIRST_HIT":
				_apply(e, a, targets, "ON_FIRST_HIT", event.index)
			elif event.index == a.hit_ticks.size() - 1:
				_apply(e, a, targets, "ON_FINAL_HIT", event.index)
		"recover":
			_transition(s, a, "RECOVERING")
		"complete":
			_apply(e, a, targets, "ON_ACTION_COMPLETE", -1)
			_finish(e, a, "COMPLETED")


func _ended(s: V2BattleState) -> bool:
	return s.result != "ongoing" or s.living("ally").is_empty() or s.living("enemy").is_empty()


func _close(e: V2BattleEngine, winner: V2ScheduledAction = null) -> Dictionary:
	var s := e.state
	for a in actions:
		if not a.terminal:
			if a == winner:
				_finish(e, a, "COMPLETED", "decisive impact")
			else:
				_finish(e, a, "INTERRUPTED" if a.committed else "INVALIDATED", "battle ended")
	_pending.clear()
	_cursor = 0
	_reserved.clear()
	_sealed = false
	e._awaiting_uid = -1
	e._turn_open = false
	_stamp(s, 0, "TURN_END")
	if not _ended(s):
		e.effect_lifecycle.tick_all_effects(true)
	s.end_turn()
	s.check_result()
	if s.turn_number > 10000 and s.result == "ongoing":
		s._set_result("aborted", "safety turn cap")
	return {"status":"done" if s.result != "ongoing" else "turn_end", "result":s.result}


func step(e: V2BattleEngine) -> Dictionary:
	var s := e.state
	if s.result != "ongoing":
		if e._turn_open:
			return _close(e)
		return {"status":"done", "result":s.result}
	if e._awaiting_uid >= 0:
		return {"status":"need_command", "actor":e._awaiting_uid}
	if not e._turn_open:
		actions.clear()
		if _round > 0:
			tick += 1
		_round += 1
		_stamp(s, 0, "TURN_START")
		s.begin_turn()
		e._turn_open = true
		e.status_resolver.process_status_ticks()
		_stamp(s)
		if _ended(s):
			return _close(e)
	if not _sealed:
		return _plan(e)
	if _cursor == _pending.size():
		return _close(e)
	tick = next_tick()
	while _cursor < _pending.size() and next_tick() == tick:
		var event: Dictionary = _pending[_cursor]
		_cursor += 1
		_dispatch(e, event)
		if _ended(s):
			return _close(e, event.action)
	_stamp(s)
	while _cursor < _pending.size() and _pending[_cursor].action.terminal:
		_cursor += 1
	return {"status":"acted", "tick":tick}
