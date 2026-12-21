class_name V2EnemyActionEvaluator
extends RefCounted
## Conservative policy for one supported operation per ability.
## Resolve without RNG. Never inspect queued commands or predict rolls.

static func candidates(engine: V2BattleEngine, actor: V2BattleUnit,
		profile: V2EnemyAIProfile, cmd: Dictionary) -> Array:
	var id: String = cmd.get("ability_id", "attack")
	var rejected := {"id":id, "targets":[]}
	var valid := engine.validate_command(cmd)
	if not valid.ok:
		rejected.reason = valid.reason
		return [rejected]
	var op := {"op":"power_phys", "area":"single", "side":"enemy"}
	if cmd.type == "ability":
		var plan := engine._ability_plan(valid.ability)
		if not valid.ability.desc.ok or not plan.ok or plan.ops.size() != 1 or plan.mp_cost < 0:
			rejected.reason = "unsupported plan"
			return [rejected]
		op = plan.ops[0]
	var damage := engine._is_damage_op(op)
	var side := str(op.get("side", ""))
	var area := str(op.get("area", ""))
	if side == "":
		side = "enemy" if damage else "ally"
	if area == "":
		area = "all" if damage else "single"
	side = engine._norm_side(side, actor)
	if area not in ["single","all","area","enemy_all","ally_all","random"] and side != "self":
		rejected.reason = "unsupported target shape"
		return [rejected]
	area = engine._norm_area(area)
	if area == "random" or (area == "all" and side == "any"):
		rejected.reason = "ambiguous targets"
		return [rejected]
	var pool := V2BattleTargetResolver.resolve(engine.state, actor, {"side":side,"area":"all"})
	if not pool.ok:
		rejected.reason = pool.reason
		return [rejected]
	rejected.targets = pool.targets.map(func(t): return t.uid)
	var restriction := profile.restriction(id, actor)
	if restriction != "" and cmd.type != "attack":
		rejected.reason = restriction
		return [rejected]
	var options := []
	var group := {"id":id, "targets":rejected.targets, "score":0, "command":cmd}
	for target in pool.targets:
		var item := {"id":id, "targets":[target.uid]}
		var value := score(engine, actor, target, profile, op, id)
		if area == "all":
			if value.has("score"):
				group.score += value.score
			continue
		item.merge(value)
		if item.has("score"):
			item.command = cmd.merged({"target_uid":target.uid})
		options.append(item)
	if area == "all":
		if group.score > 0:
			return [group]
		rejected.reason = "no useful recipients"
		return [rejected]
	return options


static func score(engine: V2BattleEngine, actor: V2BattleUnit, target: V2BattleUnit,
		profile: V2EnemyAIProfile, op: Dictionary, id: String) -> Dictionary:
	var kind: String = op.op
	var role := ""
	var bonus := 0
	var missing := int(100.0 * (target.hp_max - target.hp) / maxi(1, target.hp_max))
	var hostile := target.side != actor.side
	var modifiers := engine.modifier_resolver
	var statuses := engine.status_resolver
	var above_threshold := target.hp * 100 > float(profile.config.get("threshold", 60)) * target.hp_max
	if kind in ["power_phys","power_mag","fixed_damage"]:
		role = "magic" if kind == "power_mag" else "physical"
		if id == "attack":
			role = "attack"
		if not hostile:
			return {"reason":"friendly fire"}
		var family := "magic" if kind == "power_mag" else "physical"
		if kind != "fixed_damage":
			var affinity := engine.rules.element_mult_for(engine._profile, actor.element,
				engine._resist_array(target))
			if affinity.mult <= 0:
				return {"reason":"element immune or absorbed"}
			# The provisional rules do not equate 100 resistance to null.
			if affinity.resist_value >= 100:
				bonus -= 15
			bonus += int(40 * (affinity.mult - 1.0))
		bonus -= int(modifiers.get_damage_mitigation(target, family) / 4)
		if modifiers.get_barrier_amount(target, family) > 0:
			bonus -= 12
		if profile.name != "BASIC_OFFENSIVE":
			bonus += int(missing * 0.4)
	elif kind in ["status_inflict", "status_ailment_chance", "status_stop_chance"]:
		role = "status"
		var ailment := str(op.get("ailment_type", ""))
		if not hostile or statuses.get_status_params(ailment).is_empty() or op.chance <= 0:
			return {"reason":"invalid ailment or recipient"}
		if statuses.has_status(target, ailment) or statuses.calculate_resistance(target, ailment) >= 100:
			return {"reason":"already affected or immune"}
	elif hostile:
		return {"reason":"wrong side"}
	elif kind == "heal":
		role = "heal"
		if target.hp >= target.hp_max or (profile.name == "DEFENSIVE" and above_threshold):
			return {"reason":"healing unnecessary"}
		bonus = missing
	elif kind == "status_cure":
		role = "cure"
		if statuses.get_unit_statuses(target).is_empty():
			return {"reason":"no status"}
	elif kind.begins_with("buff_") or kind.begins_with("mitigate_") or kind == "barrier_hp":
		role = "guard"
		if profile.name == "DEFENSIVE" and above_threshold:
			return {"reason":"above guard threshold"}
		if kind == "barrier_hp":
			if modifiers.get_barrier_amount(target) > 0:
				return {"reason":"existing barrier"}
		elif target.buff_pct(op.get("stat", kind)) >= float(op.pct):
			return {"reason":"redundant buff"}
		bonus = int(missing * 0.3)
	else:
		return {"reason":"unsupported operation"}
	var weights := profile.weights()
	var priority := int(weights.get(id, weights.get(role, 10 if role == "attack" else 0)))
	if priority <= 0 and role != "attack":
		return {"reason":"disabled role"}
	if profile.actions == 0 and id == profile.config.get("opening", ""):
		priority += 10000
	return {"score":maxi(1, priority + bonus), "role":role}
