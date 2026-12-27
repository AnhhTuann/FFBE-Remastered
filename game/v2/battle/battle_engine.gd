class_name V2BattleEngine
extends RefCounted
## FFBE turn-based battle engine (V2.12B).
##
## Scope: deterministic, data-driven, headless battle simulation over
## the V2.12A engine-ready combat profile.
##
## Default scheduling model: PROVISIONAL sequential rounds — each living unit
## acts once per turn in roster order (allies then enemies). Real
## FFBE uses an action-queue/timing system (MEC action scheduling is
## NOT restored); this foundation emits the events needed to layer
## real scheduling on later without schema changes.
##
## Enemy AI profiles are opt-in. Legacy attack and cycle remain available.
##
## All formulas are rule-profile driven; default profile is
## COMMUNITY_PROVISIONAL — see V2DamageRules.

var adapter: V2CombatDataAdapter = null
var rules: V2DamageRules = null
var dispatcher := V2BattleEffectDispatcher.new()
var state: V2BattleState = null
var scenario: V2BattleScenario = null

# V2.12C: Effect system components
var effect_registry: V2EffectRegistry = null
var effect_lifecycle: V2EffectLifecycle = null
var status_resolver: V2StatusResolver = null
var modifier_resolver: V2ModifierResolver = null

var _profile := {}
var _cmd_queue: Array = []
var _cmd_cursor := 0
var scheduler: V2ActionScheduler
var enemy_ai := V2EnemyAIController.new()
var _enemy_ai_idx := {}         # uid -> cycle cursor
var _setup_errors: Array = []

# V2.12D: interactive step-wise execution state. run() is unchanged;
# these fields are only used when enable_interactive(true) is active.
var _interactive := false
var _step_units: Array = []     # units remaining to act this turn
var _awaiting_uid := -1         # ally uid waiting for a UI command
var _turn_open := false         # a step-driven turn awaits end_turn


func _init(p_adapter: V2CombatDataAdapter = null,
		p_rules: V2DamageRules = null) -> void:
	adapter = p_adapter if p_adapter != null \
		else V2CombatDataAdapter.new()
	rules = p_rules if p_rules != null else V2DamageRules.new()
	
	# Initialize V2.12C effect system components
	effect_registry = V2EffectRegistry.new()
	if not effect_registry.is_ready():
		push_warning("V2EffectRegistry not ready: %s" % str(effect_registry.diagnostics))


func _initialize_effect_system() -> void:
	"""Initialize effect system components after state is created."""
	if state == null:
		return
	
	effect_lifecycle = V2EffectLifecycle.new(effect_registry, state)
	status_resolver = V2StatusResolver.new(effect_registry, state)
	modifier_resolver = V2ModifierResolver.new(state)


func diagnostics() -> Array:
	return _setup_errors


# ------------------------------------------------------------------
# Setup
# ------------------------------------------------------------------

## Build battle state from a scenario. Returns state or null on
## fatal setup errors (all errors collected in diagnostics()).
func setup(sc: V2BattleScenario) -> V2BattleState:
	scenario = sc
	enable_interactive(_interactive)
	_enemy_ai_idx.clear()
	enemy_ai = V2EnemyAIController.new()
	enemy_ai.diagnostics = "--ai-trace" in OS.get_cmdline_user_args()
	_setup_errors.clear()
	if not adapter.is_ready():
		_setup_errors.append("combat adapter not ready: %s"
			% str(adapter.diagnostics))
		return null
	if not sc.is_valid():
		for e in sc.errors:
			_setup_errors.append(e)
		return null
	_profile = rules.get_profile(sc.ruleset())
	if _profile.is_empty():
		_setup_errors.append("unknown ruleset '%s'" % sc.ruleset())
		return null

	scheduler = null
	var schedule: Variant = sc.data.get("schedule", {"mode":"legacy"})
	if not schedule is Dictionary or schedule.get("mode") != "legacy":
		if not V2ActionTimeline.valid(schedule):
			_setup_errors.append("invalid schedule")
			return null
		scheduler = V2ActionScheduler.new(schedule)
	state = V2BattleState.new()
	if scheduler:
		state.schedule_stamp = {"tick":0, "action_id":0, "timing":"SETUP"}
	state.rng = V2BattleRNG.new(sc.battle_seed())
	state.ruleset_id = sc.ruleset()
	state.scenario_meta = sc.describe()
	state.max_turns = sc.max_turns()

	for spec in sc.allies():
		var u := _build_ally(spec)
		if u != null:
			state.add_unit(u)
	for spec in sc.enemies():
		var u := _build_enemy(spec)
		if u != null:
			state.add_unit(u)
			var ai = spec.get("ai")
			if ai is Dictionary and ai.has("profile"):
				if not enemy_ai.register(u.uid, ai):
					_setup_errors.append("invalid AI profile for uid %d" % u.uid)

	if scheduler:
		var specs := sc.allies() + sc.enemies()
		for i in state.units.size():
			var spec: Dictionary = specs[i]
			if not spec.has("gauge"):
				continue
			var g: Variant = spec.gauge
			if (not g is Dictionary
					or not V2ActionTimeline.integer(g.get("max",100),1,100000)
					or not V2ActionTimeline.integer(g.get("gain"),0,100000)
					or not V2ActionTimeline.integer(g.get("start",0),0,100000)):
				_setup_errors.append("invalid gauge")
				continue
			var unit: V2BattleUnit = state.units[i]
			unit.lb_max = g.get("max",100)
			unit.lb_gain = g.gain
			unit.gain_lb(g.get("start",0))

	if state.allies().is_empty():
		_setup_errors.append("no allied units built")
	if state.enemies().is_empty():
		_setup_errors.append("no enemy units built")
	if not _setup_errors.is_empty():
		return null

	_cmd_queue = sc.commands().duplicate(true)
	_cmd_cursor = 0
	state.emit(V2BattleState.EV_BATTLE_START, {
		"scenario": sc.describe(),
		"ruleset": sc.ruleset(),
		"confidence": _profile.get("confidence", ""),
		"allies": state.allies().map(func(u): return u.to_dict()),
		"enemies": state.enemies().map(func(u): return u.to_dict()),
	})
	
	# Initialize V2.12C effect system
	_initialize_effect_system()
	
	return state


func _region_check(id: String, sc: V2BattleScenario) -> bool:
	var r := adapter.region_of(id)
	if r != "" and r != sc.region():
		_setup_errors.append("region mismatch: %s (%s) vs scenario %s"
			% [id, r, sc.region()])
		return false
	return true


func _build_ally(spec: Dictionary) -> V2BattleUnit:
	var form_id: String = spec.get("id", "")
	if form_id == "":
		_setup_errors.append("ally missing id")
		return null
	if not _region_check(form_id, scenario):
		return null
	var form = adapter.resolve_unit_form(form_id)
	if form == null:
		_setup_errors.append("unitform not found/ineligible: %s (%s)"
			% [form_id, adapter.last_error(form_id)])
		return null
	var fdesc := adapter.describe_unit_form(form)
	var level := int(spec.get("level", 1))

	var u := V2BattleUnit.new()
	u.unit_id = fdesc.get("unit_ref", "")
	u.form_id = form_id
	u.side = V2BattleUnit.SIDE_ALLY
	var form_name: Variant = fdesc.get("name", "")
	u.display_name = str(form_name) if form_name != null else ""
	if u.display_name == "":
		# unitform native_fields.name is often null in the profile —
		# fall back to the canonical unit record's name
		var urec = adapter.resolve_unit(fdesc.get("unit_ref", ""))
		if urec != null:
			var uname: Variant = urec.get("native_fields", {}) \
				.get("name", "")
			u.display_name = str(uname) if uname != null else ""
	if u.display_name == "":
		u.display_name = form_id.get_slice("@", 0).get_slice(":", -1)
	u.level = level
	u.is_enemy = false
	u.element = rules.element_index(fdesc.get("element_name", ""))
	u.element_resist = fdesc.get("element_resist", [])
	u.source_refs = {"unitform": form_id,
		"unit": u.unit_id,
		"limitburst": fdesc.get("limitburst_ref", ""),
		"brave_shift": fdesc.get("brave_shift_ref", ""),
		"leader_skill": fdesc.get("leader_skill_ref", "")}
	u.provenance = form.get("provenance", {})

	# stats: unitstats record -> level interpolation (PROVISIONAL:
	# values[0]=lv1 ref, values[1]=lv100 ref, linear)
	var stats_rec = adapter.resolve_stats_for_form(form_id)
	var values := {}
	if stats_rec != null:
		values = adapter.describe_stats(stats_rec).get("values", {})
	else:
		_setup_errors.append(
			"unitstats missing for %s — stats default to spec/1" % form_id)
	var spec_stats: Dictionary = spec.get("stats") if spec.get("stats") is Dictionary else {}
	for sk in ["hp", "mp", "atk", "def", "mag", "spr"]:
		var arr: Array = values.get(sk.to_upper(), [])
		var v := _stat_at_level(arr, level)
		if spec_stats.has(sk):
			v = int(spec_stats[sk])
		u.base_stats[sk] = v
	u.hp_max = int(u.base_stats["hp"])
	u.hp = u.hp_max
	u.mp_max = int(u.base_stats["mp"])
	u.mp = u.mp_max if spec.get("mp", null) == null \
		else int(spec.get("mp"))
	u.abilities = _validated_abilities(spec.get("abilities") if spec.get("abilities") is Array else [])
	u.attack_seq = adapter.hit_sequence_of(form)
	u.element_name = fdesc.get("element_name", "")
	return u


func _build_enemy(spec: Dictionary) -> V2BattleUnit:
	var enemy_id: String = spec.get("id", "")
	var u := V2BattleUnit.new()
	u.side = V2BattleUnit.SIDE_ENEMY
	u.is_enemy = true
	u.level = int(spec.get("level", 1))
	if enemy_id != "":
		if not _region_check(enemy_id, scenario):
			return null
		var rec = adapter.resolve_enemy(enemy_id)
		if rec != null:
			var ed := adapter.describe_enemy(rec)
			u.unit_id = enemy_id
			u.form_id = enemy_id
			u.display_name = ed.get("name", "")
			if u.display_name == "":
				u.display_name = enemy_id.get_slice(":", -1).split("@")[0]
			u.source_refs = {"enemy": enemy_id,
				"skillset_refs": ed.get("skillset_refs", [])}
			u.provenance = rec.get("provenance", {})
		else:
			_setup_errors.append(
				"enemy not found/ineligible: %s (%s)"
				% [enemy_id, adapter.last_error(enemy_id)])
			return null
	else:
		u.display_name = spec.get("name", "enemy")
		if u.display_name == "":
			u.display_name = "enemy"
	# enemy stats are encounter-scoped — scenario MUST supply them
	var st: Dictionary = spec.get("stats") if spec.get("stats") is Dictionary else {}
	if st.is_empty():
		_setup_errors.append(
			"enemy '%s' has no stats block — enemy stats are "
			+ "encounter-scoped in source data and must be "
			+ "supplied by the scenario" % u.display_name)
		return null
	for sk in ["hp", "mp", "atk", "def", "mag", "spr"]:
		u.base_stats[sk] = int(st.get(sk, 0))
	u.hp_max = int(st.get("hp", u.base_stats["hp"]))
	u.hp = u.hp_max
	u.mp_max = int(st.get("mp", 0))
	u.mp = u.mp_max
	u.element = rules.element_index(str(spec.get("element", "")))
	u.element_resist = spec.get("element_resist", [])
	u.abilities = _validated_abilities(spec.get("abilities") if spec.get("abilities") is Array else [])
	u.attack_seq = _enemy_attack_seq(spec)
	u.element_name = str(spec.get("element", ""))
	var ai = spec.get("ai", "attack")
	u.ai = str(ai.get("profile", "attack")) if ai is Dictionary else str(ai)
	return u


func _enemy_attack_seq(spec: Dictionary) -> Dictionary:
	# enemies have no unitform hit_sequence; scenario may supply
	# {"hits":[...],"weights":[...],"frames":[...]} — otherwise a
	# single 100% hit is assumed (PROVISIONAL, documented).
	var hs: Dictionary = spec.get("attack", {})
	if hs.is_empty():
		return {"count": 1, "weights": [100], "frames": [0],
			"confidence": "ASSUMED"}
	return {
		"count": int(hs.get("count", hs.get("hits", []).size())),
		"weights": hs.get("weights", [100]),
		"frames": hs.get("frames", [0]),
		"confidence": "SCENARIO"}


func _validated_abilities(ids: Array) -> Array:
	var out := []
	for aid in ids:
		var id := str(aid)
		if not _region_check(id, scenario):
			continue
		var rec = adapter.resolve_ability(id)
		if rec == null:
			_setup_errors.append("ability not found/ineligible: %s (%s)"
				% [id, adapter.last_error(id)])
			continue
		var desc := adapter.describe_ability(rec)
		if not desc.get("ok", false):
			# not fatal: the ability stays in the loadout and is
			# rejected explicitly at execution time (EV_UNSUPPORTED)
			pass
		out.append({"id": id, "desc": desc, "plan": null})
	return out


static func _stat_at_level(values: Array, level: int) -> int:
	## PROVISIONAL interpolation: values[0] = lv1 reference,
	## values[1] = lv100 reference, linear between. Source array
	## semantics are "raw_source_array" (unverified) — recorded in
	## every battle log via unit provenance.
	if values.is_empty():
		return 0
	if values.size() == 1:
		return int(values[0])
	var v0 := float(values[0])
	var v1 := float(values[1])
	var t := clampf(float(level - 1) / 99.0, 0.0, 1.0)
	return int(round(v0 + (v1 - v0) * t))


# ------------------------------------------------------------------
# Command submission (interactive path)
# ------------------------------------------------------------------

## Validate a command without executing. Returns {ok, reason}.
func validate_command(cmd: Dictionary) -> Dictionary:
	if state == null:
		return {"ok": false, "reason": "no battle state"}
	var actor := _actor_of(cmd)
	if actor == null:
		return {"ok": false, "reason": "actor not found"}
	if not actor.can_act():
		return {"ok": false,
			"reason": "actor cannot act (dead or already acted)"}
	match str(cmd.get("type", "attack")):
		"attack":
			return {"ok": true, "actor": actor}
		"ability":
			var ab := _find_ability(actor, str(cmd.get("ability_id", "")))
			if ab.is_empty():
				return {"ok": false,
					"reason": "ability not in unit loadout: %s"
						% str(cmd.get("ability_id", ""))}
			var special := scheduler.special(ab.id) if scheduler else {}
			if special and (actor.lb_gain < 0 or actor.lb_gauge < special.cost):
				return {"ok":false, "reason":"insufficient LB"}
			if actor.mp < int(ab["desc"].get("mp_cost", 0)):
				return {"ok": false, "reason": "insufficient MP"}
			return {"ok": true, "actor": actor, "ability": ab}
		_:
			return {"ok": false,
				"reason": "unsupported command type '%s'"
					% str(cmd.get("type"))}


func _actor_of(cmd: Dictionary) -> V2BattleUnit:
	var uid := int(cmd.get("actor_uid", -1))
	if uid >= 0:
		return state.unit_by_uid(uid)
	var idx := int(cmd.get("actor_index", -1))
	var side := str(cmd.get("side", "ally"))
	var pool: Array = state.living(
		V2BattleUnit.SIDE_ALLY if side == "ally"
		else V2BattleUnit.SIDE_ENEMY)
	if idx >= 0 and idx < pool.size():
		return pool[idx]
	return null


func _find_ability(actor: V2BattleUnit, ability_id: String) -> Dictionary:
	for ab in actor.abilities:
		if ab.get("id") == ability_id:
			return ab
	return {}


# ------------------------------------------------------------------
# Autonomous run (headless / scripted)
# ------------------------------------------------------------------

## Run the battle to completion. ally_cmds: optional explicit command
## queue (beyond scenario.commands). Returns final state.
func run(ally_cmds: Array = []) -> V2BattleState:
	if _cmd_queue.is_empty() and not ally_cmds.is_empty():
		_cmd_queue = ally_cmds.duplicate(true)
	if scheduler:
		var was_interactive := _interactive
		_interactive = false
		_awaiting_uid = -1
		while state.result == V2BattleState.RESULT_ONGOING:
			step()
		_interactive = was_interactive
		return state
	while state.result == V2BattleState.RESULT_ONGOING:
		state.begin_turn()
		
		# V2.12C: Process status effects at start of turn
		if status_resolver != null:
			status_resolver.process_status_ticks()
		
		for u in state.units.duplicate():
			if state.result != V2BattleState.RESULT_ONGOING:
				break
			if _can_take_turn(u):
				_auto_action(u)
		state.check_result()
		
		# V2.12C: Tick all effects at end of turn
		if effect_lifecycle != null:
			effect_lifecycle.tick_all_effects()
		
		state.end_turn()
		if state.turn_number > 10000:
			state.result = V2BattleState.RESULT_ABORTED
			state.result_reason = "safety turn cap"
			break
	return state


## Build the execution plan for an ability loadout entry. Pure —
## shared by _execute_command and the V2.12D command preview API.
func _ability_plan(ability: Dictionary) -> Dictionary:
	var desc: Dictionary = ability["desc"]
	var hints := {}
	for e in desc.get("effects", []):
		hints[e.get("opcode_key", "")] = \
			adapter.hint_for_opcode(e.get("opcode_key", ""))
	var plan := dispatcher.plan(desc, hints)
	var special := scheduler.special(ability.id) if scheduler else {}
	if special and plan.get("ok",false) and plan.ops.size() == 1:
		plan.ops[0].area = special.area
		plan.ops[0].side = special.side
		if special.has("element"):
			plan.element_inflict = special.element
	return plan


# ------------------------------------------------------------------
# V2.12D: interactive step-wise execution
# ------------------------------------------------------------------
#
# step() advances the simulation one atomic unit action at a time and
# pauses when an allied unit needs a player command. It mirrors run()'s
# turn structure exactly (begin_turn -> status ticks -> per-unit act ->
# check_result -> effect ticks -> end_turn -> turn cap) so a
# step-driven battle with scripted submit_command calls produces the
# identical event log and fingerprint as run().

## Enable/disable interactive mode. Disabling clears pending step
## state; the next run()/step() starts a fresh turn boundary.
func enable_interactive(on := true) -> void:
	_interactive = on
	_step_units.clear()
	_awaiting_uid = -1
	_turn_open = false


func is_interactive() -> bool:
	return _interactive


## Unit currently waiting for a player command, or null.
func awaiting_actor() -> V2BattleUnit:
	if _awaiting_uid < 0 or state == null:
		return null
	return state.unit_by_uid(_awaiting_uid)


## Advance the battle by one atomic step.
## Returns {status, ...}:
##   "done"         — battle finished/aborted (result field set)
##   "acted"        — one unit (player or enemy) completed an action
##   "need_command" — an ally unit awaits a command (actor uid set)
##   "turn_end"     — a turn boundary was crossed
func step() -> Dictionary:
	if state == null:
		return {"status": "done", "result": "no_state"}
	if scheduler:
		return scheduler.step(self)
	if state.result != V2BattleState.RESULT_ONGOING:
		# run() always closes an open turn (check_result, effect
		# ticks, end_turn) even when the result was decided mid-turn
		if _turn_open:
			_step_end_turn()
		return {"status": "done", "result": state.result,
			"reason": state.result_reason}
	if _awaiting_uid >= 0:
		return {"status": "need_command", "actor": _awaiting_uid}
	if _step_units.is_empty():
		_step_begin_turn()
	while not _step_units.is_empty():
		if state.result != V2BattleState.RESULT_ONGOING:
			_step_end_turn()
			return {"status": "done", "result": state.result,
				"reason": state.result_reason}
		var u: V2BattleUnit = _step_units.pop_front()
		if not _can_take_turn(u):
			continue
		if _interactive and u.side == V2BattleUnit.SIDE_ALLY:
			var cmd := _interactive_ally_command(u)
			if cmd.is_empty():
				_awaiting_uid = u.uid
				return {"status": "need_command", "actor": u.uid}
			_execute_command(cmd)
		else:
			_auto_action(u)
		if _step_units.is_empty():
			# last unit of the turn acted — close the turn exactly
			# like run() does after its per-turn unit loop
			_step_end_turn()
			return {"status": "turn_end",
				"turn": state.turn_number, "actor": u.uid}
		return {"status": "acted", "actor": u.uid}
	_step_end_turn()
	return {"status": "turn_end", "turn": state.turn_number}


func _step_begin_turn() -> void:
	state.begin_turn()
	_turn_open = true
	if status_resolver != null:
		status_resolver.process_status_ticks()
	_step_units = state.units.duplicate()


func _step_end_turn() -> void:
	_step_units.clear()
	_turn_open = false
	state.check_result()
	if effect_lifecycle != null:
		effect_lifecycle.tick_all_effects()
	state.end_turn()
	if state.turn_number > 10000:
		state.result = V2BattleState.RESULT_ABORTED
		state.result_reason = "safety turn cap"


## Scenario-declared command matching this ally, or {} when the
## player must supply one. Mirrors _next_command's matching rules.
func _interactive_ally_command(u: V2BattleUnit) -> Dictionary:
	var allies := state.allies()
	var my_idx := allies.find(u)
	for i in range(_cmd_queue.size()):
		var c: Dictionary = _cmd_queue[i]
		if c.get("_used", false):
			continue
		if scheduler and c.get("actor_uid",u.uid) != u.uid:
			continue
		var want := int(c.get("actor_index", -1))
		if want == -1 or want == my_idx:
			c["_used"] = true
			var out := c.duplicate()
			out["actor_uid"] = u.uid
			return out
	return {}


## Submit a player command for the awaiting actor. The command is
## validated through the same path as scripted commands — invalid
## commands are rejected without mutating battle state.
## Returns {ok, reason?}.
func submit_command(cmd: Dictionary) -> Dictionary:
	if scheduler:
		return scheduler.submit(self, cmd)
	var u := awaiting_actor()
	if u == null:
		return {"ok": false, "reason": "no actor awaiting command"}
	var c := cmd.duplicate()
	c["actor_uid"] = u.uid
	var v := validate_command(c)
	if not v.get("ok", false):
		return {"ok": false, "reason": v.get("reason", "invalid")}
	# explicit target must be a living unit on a valid side; an omitted
	# target_uid keeps engine semantics (deterministic first target),
	# matching run()/scenario behavior
	var tids: Dictionary = command_targets(u, c)
	if tids.get("needs_target", false) \
			and int(c.get("target_uid", -1)) >= 0:
		var tuid := int(c.get("target_uid", -1))
		var pool_side := str(tids.get("side", "enemy"))
		# resolver/validator speak unit sides ("ally"/"enemy"), not
		# actor-relative hints — "self" targets are same-side units
		if pool_side == "self":
			pool_side = u.side
		var vs := V2BattleTargetResolver.validate_selection(
			state, tuid, pool_side)
		if not vs.get("ok", false):
			return {"ok": false,
				"reason": "invalid target: %s" % vs.get("reason", "")}
	_awaiting_uid = -1
	_execute_command(c)
	return {"ok": true}


## Command menu description for an actor: attack plus every loadout
## ability with validation status. Used by the V2.12D command UI.
## Returns {actor_uid, name, mp, mp_max, attack: {...}, abilities: [...]}.
func command_options(actor_uid: int) -> Dictionary:
	var u := state.unit_by_uid(actor_uid) if state else null
	if u == null:
		return {}
	var out := {
		"actor_uid": u.uid, "name": u.display_name,
		"mp": u.mp, "mp_max": u.mp_max,
		"attack": {"id": "", "name": "Attack", "mp_cost": 0,
			"supported": true, "family": "physical",
			"element": u.element_name, "hits": u.attack_seq},
		"abilities": [],
	}
	for ab in u.abilities:
		var desc: Dictionary = ab.get("desc", {})
		var plan := _ability_plan(ab)
		var supported: bool = plan.get("ok", false)
		var reason := ""
		if not supported:
			reason = "unsupported effects: %s" % str(
				plan.get("unsupported", plan.get("name", "?")))
		if scheduler and scheduler.profile(plan,desc).is_empty():
			supported = false
			reason = "unsupported timeline"
		var cost := int(plan.get("mp_cost", desc.get("mp_cost", 0)))
		if u.mp < cost:
			supported = false
			reason = "insufficient MP"
		var special := scheduler.special(ab.id) if scheduler else {}
		if special:
			var valid := validate_command({"type":"ability","actor_uid":u.uid,"ability_id":ab.id})
			if not valid.ok:
				supported = false
				reason = valid.reason
			elif supported and not V2BattleTargetResolver.resolve(state,u,plan.ops[0]).ok:
				supported = false
				reason = "no target"
		var fam := "magic" \
			if str(plan.get("damage_family", "")) == "magic" \
				or str(plan.get("attack_type", "")) \
					in ["Magic", "BlackMagic", "WhiteMagic"] \
			else "physical"
		out["abilities"].append({
			"id": ab.get("id", ""),
			"name": plan.get("name", desc.get("name", ab.get("id", ""))),
			"mp_cost": cost, "lb_cost":special.get("cost",0), "supported": supported,
			"reason": reason, "family": fam,
			"element": str(plan.get("element_inflict")
				or u.element_name),
			"hit_sequence": plan.get("hit_sequence", {}),
			"multihit": int(plan.get("multihit", 0)),
			"kind": desc.get("kind", ""),
		})
	return out


## Targeting preview for a command: whether the player must pick a
## target, which side the picker covers, and the candidate uids.
## Returns {needs_target, side, area, candidates: [uid]}.
func command_targets(actor: V2BattleUnit, cmd: Dictionary) -> Dictionary:
	var is_attack := str(cmd.get("type", "attack")) == "attack"
	var plan := {}
	if is_attack:
		plan = {"ops": [{"op": "power_phys", "power_pct": 100.0,
			"side": "enemy", "area": "single"}], "ok": true}
	else:
		var ab := _find_ability(actor, str(cmd.get("ability_id", "")))
		if ab.is_empty():
			return {"needs_target": false, "side": "", "area": "",
				"candidates": []}
		plan = _ability_plan(ab)
	# first single-target op group determines the picker (mirrors
	# _execute_plan's target_uid consumption order)
	for op in plan.get("ops", []):
		var side := str(op.get("side", ""))
		var area := str(op.get("area", ""))
		if side == "":
			side = "enemy" if _is_damage_op(op) else "ally"
		if area == "":
			area = "all" if _is_damage_op(op) else "single"
		var rside := _norm_side(side, actor)
		var rarea := _norm_area(area)
		if rarea != "single":
			continue
		var candidates: Array = []
		match rside:
			"self":
				candidates = [actor.uid] if actor.alive else []
			"enemy":
				var foes := state.living(
					V2BattleUnit.SIDE_ENEMY) \
					if actor.side == V2BattleUnit.SIDE_ALLY \
					else state.living(V2BattleUnit.SIDE_ALLY)
				candidates = foes.map(func(u): return u.uid)
			"ally":
				candidates = state.living(actor.side) \
					.map(func(u): return u.uid)
			"any":
				candidates = state.units.filter(
					func(u): return u.alive) \
					.map(func(u): return u.uid)
		return {"needs_target": not candidates.is_empty(),
			"side": rside, "area": rarea,
			"candidates": candidates}
	return {"needs_target": false, "side": "", "area": "",
		"candidates": []}


# Status gating can draw RNG (paralysis/confusion). Check exactly once.
func _can_take_turn(u: V2BattleUnit) -> bool:
	var reason := ""
	if not u.can_act():
		reason = "dead or already acted"
	elif status_resolver != null:
		var check := status_resolver.can_act(u)
		if not check.ok:
			reason = check.reason
			state.emit(V2BattleState.EV_STATUS_BLOCKED, {
				"unit":u.uid, "reason":reason, "name":u.display_name})
	if reason != "" and enemy_ai.diagnostics and enemy_ai.profiles.has(u.uid):
		enemy_ai.log_decision(enemy_ai.decide(self, u, reason))
	return reason == ""


func _auto_action(u: V2BattleUnit) -> void:
	if not enemy_ai.profiles.has(u.uid):
		_execute_command(_next_command(u))
		return
	var profile: V2EnemyAIProfile = enemy_ai.profiles[u.uid]
	var decision := _decide_enemy(u)
	_submit_enemy_decision(u, profile, decision)
	enemy_ai.log_decision(decision)


func _decide_enemy(u: V2BattleUnit) -> Dictionary:
	var profile: V2EnemyAIProfile = enemy_ai.profiles[u.uid]
	var previous := profile.phase + 1
	var decision := enemy_ai.decide(self, u)
	if previous != decision.phase:
		state.emit("enemy_phase", {"actor":u.uid, "from":previous, "phase":decision.phase})
	return decision


func _submit_enemy_decision(u: V2BattleUnit, profile: V2EnemyAIProfile, decision: Dictionary) -> void:
	var cmd: Dictionary = decision.selected
	if cmd.is_empty():
		state.emit("enemy_skip", {"actor":u.uid, "reason":decision.reason})
		return
	var validation := validate_command(cmd)
	if cmd.get("actor_uid") != u.uid:
		validation = {"ok":false, "reason":"invalid AI actor"}
	if validation.ok and cmd.has("target_uid"):
		var pool := command_targets(u, cmd)
		if not pool.candidates.has(cmd.target_uid):
			validation = {"ok":false, "reason":"invalid AI target"}
	if not validation.ok:
		decision.validation = validation.reason
		state.emit(V2BattleState.EV_REJECT, {"actor":u.uid, "reason":validation.reason})
		return
	decision.validation = "ok"
	var first := state.events.size()
	_execute_command(cmd)
	decision.execution = "failed"
	for i in range(first, state.events.size()):
		var event: Dictionary = state.events[i]
		if event.type in [V2BattleState.EV_REJECT, V2BattleState.EV_UNSUPPORTED]:
			return
		if event.type == V2BattleState.EV_ACTION_END:
			profile.executed(cmd.get("ability_id", "attack"))
			decision.execution = "executed"
			return


func _next_command(u: V2BattleUnit) -> Dictionary:
	if u.side == V2BattleUnit.SIDE_ALLY:
		# command entries are consumed only by their matching actor
		# (actor_index = roster position among allies, -1 = wildcard
		# first-come). Non-matching entries stay queued.
		var allies := state.allies()
		var my_idx := allies.find(u)
		for i in range(_cmd_queue.size()):
			var c: Dictionary = _cmd_queue[i]
			if c.get("_used", false):
				continue
			var want := int(c.get("actor_index", -1))
			if want == -1 or want == my_idx:
				c["_used"] = true
				var out := c.duplicate()
				out["actor_uid"] = u.uid
				return out
		# default: attack
		return {"actor_uid": u.uid, "type": "attack"}
	# enemy
	return _enemy_command(u)


func _enemy_command(u: V2BattleUnit) -> Dictionary:
	var ai: String = u.ai
	if ai == "cycle" and not u.abilities.is_empty():
		var idx: int = _enemy_ai_idx.get(u.uid, 0)
		_enemy_ai_idx[u.uid] = idx + 1
		var ab: Dictionary = u.abilities[idx % u.abilities.size()]
		return {"actor_uid": u.uid, "type": "ability",
			"ability_id": ab["id"]}
	return {"actor_uid": u.uid, "type": "attack"}


# ------------------------------------------------------------------
# Execution
# ------------------------------------------------------------------

func _execute_command(cmd: Dictionary) -> void:
	var actor := _actor_of(cmd)
	if actor == null or not actor.alive:
		state.emit(V2BattleState.EV_REJECT,
			{"reason": "actor invalid", "cmd": cmd})
		return
	var v := validate_command(cmd)
	if not v.get("ok", false):
		state.emit(V2BattleState.EV_REJECT,
			{"reason": v.get("reason", ""), "cmd": cmd})
		actor.acted_this_turn = true   # avoid infinite loops
		return
	actor.acted_this_turn = true
	var ability: Dictionary = v.get("ability", {})
	var is_attack := str(cmd.get("type", "attack")) == "attack"
	var plan := {}
	var hit_seq := {}
	var element := actor.element
	var element_name: String = actor.element_name
	var family := "physical"
	var multihit := 0

	if is_attack:
		family = "physical"
		hit_seq = actor.attack_seq
		plan = {"ops": [{"op": "power_phys", "power_pct": 100.0,
			"side": "enemy", "area": "single"}],
			"ok": true, "name": "Attack"}
	else:
		plan = _ability_plan(ability)
		if not plan.get("ok", false):
			state.emit(V2BattleState.EV_UNSUPPORTED, {
				"actor": actor.uid, "ability_id": ability["id"],
				"name": plan.get("name", ""),
				"unsupported": plan.get("unsupported", []),
				"warnings": plan.get("warnings", [])})
			state.warn("unsupported ability rejected: %s (%s)"
				% [ability["id"], plan.get("name", "")])
			return
		for w in plan.get("warnings", []):
			state.warn("%s: %s" % [ability["id"], w])
		if int(plan.get("mp_cost", 0)) > actor.mp:
			state.emit(V2BattleState.EV_REJECT,
				{"reason": "insufficient MP", "actor": actor.uid})
			return
		actor.spend_mp(int(plan["mp_cost"]))
		state.emit(V2BattleState.EV_MP, {
			"actor": actor.uid, "cost": int(plan["mp_cost"]),
			"mp": actor.mp})
		hit_seq = plan.get("hit_sequence", {})
		family = "magic" if str(plan.get("damage_family", "")) \
			== "magic" or str(plan.get("attack_type", "")) \
			in ["Magic", "BlackMagic", "WhiteMagic"] else "physical"
		multihit = int(plan.get("multihit", 0))
		var ei = rules.element_index(
			str(plan.get("element_inflict") or element_name))
		if ei >= 0:
			element = ei

	state.emit(V2BattleState.EV_ACTION_START, {
		"actor": actor.uid, "name": actor.display_name,
		"kind": "attack" if is_attack else "ability",
		"ability_id": "" if is_attack else ability["id"],
		"ability_name": "Attack" if is_attack
			else plan.get("name", ability["id"]),
		"family": family, "element": element,
		# V2.12D.2: unique op names — lets presentation pick the right
		# animation semantic (damage vs heal/bound-only actions)
		"ops": _op_kinds(plan),
		"confidence": _profile.get("confidence", "")})
	state.chain.note_action(actor.side, family, element)

	_execute_plan(actor, plan, hit_seq, element, family, multihit,
		cmd)
	_clear_action_meta(actor)
	state.emit(V2BattleState.EV_ACTION_END, {"actor": actor.uid})
	state.check_result()


## Unique op names in a resolved plan (presentation hint only —
## never affects simulation).
func _op_kinds(plan: Dictionary) -> Array:
	var out: Array = []
	for op in plan.get("ops", []):
		var k := str(op.get("op", ""))
		if k != "" and not out.has(k):
			out.append(k)
	return out


func _execute_plan(actor: V2BattleUnit, plan: Dictionary,
		hit_seq: Dictionary, element: int, family: String,
		multihit: int, cmd: Dictionary) -> void:
	# first pass: action-scoped modifiers (dmg_inc, def/spr ignore)
	# must be registered BEFORE damage ops execute regardless of
	# plan op ordering.
	for op in plan.get("ops", []):
		match str(op.get("op", "")):
			"dmg_inc":
				actor.set_meta("_dmg_inc", float(
					actor.get_meta("_dmg_inc", 0.0)) \
					+ float(op.get("pct", 0.0)))
			"ignore_def", "ignore_spr":
				actor.set_meta("_ignore_" + op["stat"], float(
					actor.get_meta("_ignore_" + op["stat"], 0.0)) \
					+ float(op.get("pct", 0.0)))
	# group ops by resolved target set signature (side+area)
	var groups := {}   # "side|area" -> {ops:[], targets:[]}
	var player_uid := int(cmd.get("target_uid", -1))
	var uid_used := false
	for op in plan.get("ops", []):
		var side := str(op.get("side", ""))
		var area := str(op.get("area", ""))
		if side == "":
			side = "enemy" if _is_damage_op(op) else "ally"
		if area == "":
			area = "all" if _is_damage_op(op) else "single"
		# normalize hint side vocabulary to resolver sides
		var rside := _norm_side(side, actor)
		var key := "%s|%s" % [rside, area]
		if not groups.has(key):
			var spec := {"side": rside, "area": _norm_area(area)}
			if player_uid >= 0 and area == "single" \
					and not uid_used:
				spec["target_uid"] = player_uid
				uid_used = true
			var tr := V2BattleTargetResolver.resolve(
				state, actor, spec, state.rng)
			if not tr.get("ok", false):
				state.emit(V2BattleState.EV_REJECT, {
					"reason": "target resolution failed: %s"
						% tr.get("reason", ""),
					"op": op.get("op", "")})
				state.warn("target resolution failed: %s"
					% tr.get("reason", ""))
				continue
			groups[key] = {"ops": [], "targets": tr["targets"],
				"spec": spec}
		groups[key]["ops"].append(op)

	for key in groups.keys():
		var g: Dictionary = groups[key]
		for op in g["ops"]:
			_apply_op(actor, op, g["targets"], hit_seq, element,
				family, multihit)


func _is_damage_op(op: Dictionary) -> bool:
	return ["power_phys", "power_mag", "pct_hp_damage",
		"pct_hp_max_damage", "pct_mp_damage", "fixed_damage",
		"dmg_inc"].has(op.get("op", ""))


func _norm_side(side: String, actor: V2BattleUnit) -> String:
	match side:
		"enemy":
			return "enemy"   # resolver interprets relative to actor
		"ally", "self":
			return "ally" if side == "ally" else "self"
		"any", "both", "all":
			return "any"
		_:
			return side


func _norm_area(area: String) -> String:
	match area:
		"all", "area", "enemy_all", "ally_all":
			return "all"
		"random":
			return "random"
		_:
			return "single"


func _apply_op(actor: V2BattleUnit, op: Dictionary,
		targets: Array, hit_seq: Dictionary, element: int,
		family: String, multihit: int) -> void:
	match str(op.get("op", "")):
		"power_phys", "power_mag":
			var fam := "physical" if op["op"] == "power_phys" \
				else "magic"
			var power := float(op.get("power_pct", 100.0))
			_damage_targets(actor, targets, {
				"family": fam, "power_pct": power,
				"element": element,
				"hit_seq": hit_seq if not hit_seq.is_empty()
					else actor.attack_seq,
				"multihit": multihit})
		"pct_hp_max_damage":
			_pct_hp_targets(targets, op, false)
		"pct_hp_damage":
			_pct_hp_targets(targets, op, true)
		"pct_mp_damage":
			for t in targets:
				if t == null or not t.alive:
					continue
				var amt := int(floor(t.mp * float(op.get("pct", 0))
					/ 100.0))
				t.spend_mp(amt)
				state.emit(V2BattleState.EV_MP, {
					"actor": actor.uid, "target": t.uid,
					"amount": -amt, "mp": t.mp})
		"fixed_damage":
			for t in targets:
				if t == null or not t.alive:
					continue
				_apply_hit_damage(actor, t, int(op.get("amount", 0)),
					{"family": "fixed", "element": -1,
						"hit_seq": {"count": 1, "weights": [100],
							"frames": [0]}})
		"heal":
			_heal_targets(actor, targets, op)
		"mp":
			_mp_targets(actor, targets, op)
		"buff_atk", "buff_def", "buff_mag", "buff_spr", "buff_hp", "debuff_atk", "debuff_def", "debuff_mag", "debuff_spr":
			_buff_targets(actor, targets, op)
		"resist_all", "resist_fire", "resist_ice", "resist_lightning", "resist_water", "resist_earth", "resist_wind", "resist_light", "resist_dark":
			_resist_targets(actor, targets, op)
		"mitigate_all", "mitigate_phys", "mitigate_mag":
			_mitigate_targets(actor, targets, op)
		# V2.12C: Status effects
		"status_ailment_chance", "status_inflict", "status_stop_chance", "status_stop_turns":
			_status_targets(actor, targets, op)
		"status_resist":
			_status_resist_targets(actor, targets, op)
		"status_cure", "status_cure_after_battle":
			_status_cure_targets(actor, targets, op)
		# V2.12C: Advanced effects
		"barrier_hp":
			_barrier_targets(actor, targets, op)
		"regen_hp_steps", "regen_mp_steps":
			_regen_targets(actor, targets, op)
		"dispel", "remove_debuffs":
			_dispel_targets(actor, targets, op)
		# V2.12C: Gauge effects
		"gauge_lb", "gauge_ls_max", "gauge_ls_min":
			_gauge_targets(actor, targets, op)
		_:
			if not ["dmg_inc", "ignore_def", "ignore_spr"].has(
					str(op.get("op", ""))):
				state.warn("unhandled plan op '%s'"
					% str(op.get("op")))


# clear per-action meta after each command
func _clear_action_meta(actor: V2BattleUnit) -> void:
	for k in ["_dmg_inc", "_ignore_def", "_ignore_spr"]:
		if actor.has_meta(k):
			actor.remove_meta(k)


func _damage_targets(actor: V2BattleUnit, targets: Array,
		opts: Dictionary) -> void:
	for t in targets:
		if t == null or not t.alive:
			continue
		var res := _roll_damage(actor, t, opts)
		_apply_hit_damage(actor, t, int(res["amount"]), {
			"family": opts["family"], "element": opts["element"],
			"hit_seq": opts.get("hit_seq", {}),
			"breakdown": res["breakdown"],
			"confidence": res["confidence"],
			"ruleset": res["ruleset"]})


func _roll_damage(actor: V2BattleUnit, t: V2BattleUnit, opts: Dictionary) -> Dictionary:
	var power := float(opts.get("power_pct", 100.0))
	var dmg_inc := float(actor.get_meta("_dmg_inc", 0.0))
	var ign_def := float(actor.get_meta("_ignore_def", 0.0))
	var ign_spr := float(actor.get_meta("_ignore_spr", 0.0))
	var dopts := {
		"family": opts["family"],
		"power_pct": power * (1.0 + dmg_inc / 100.0),
		"element": opts["element"],
		"rng": state.rng,
		"defender_resist": _resist_array(t),
	}
	# def/spr ignore: reduce defender's effective defense stat
	var ign := ign_def if opts["family"] == "physical" \
		else ign_spr
	if ign > 0.0:
		dopts["def_stat_override"] = \
			(t.def_eff() if opts["family"] == "physical"
				else t.spr_eff()) * (1.0 - ign / 100.0)
	return rules.compute_damage(
		_profile, actor, t, dopts)


func _resist_array(t: V2BattleUnit) -> Array:
	# build effective resist array: base + temporary buffs
	var out := t.element_resist.duplicate()
	var names := ["fire", "ice", "lightning", "water",
		"earth", "wind", "light", "dark"]
	for i in range(names.size()):
		var idx := i if i < out.size() else -1
		var v := t.resist_pct(i)
		if idx >= 0:
			out[idx] = v
	return out


func _apply_hit_damage(actor: V2BattleUnit, target: V2BattleUnit,
		total: int, info: Dictionary) -> void:
	if total <= 0 or not target.alive:
		return
	var amounts := _damage_parts(target, total, info)
	var dealt := 0
	for h in amounts:
		var amt: int = h["amount"]
		if amt <= 0:
			continue
		dealt += _land_hit(actor, target, h, info)
		if not target.alive:
			break
	# LB gauge foundation: dealt damage grants gauge (MEC-LB-01
	# PARTIAL — flat 1% per hit landing, provisional)
	if dealt > 0 and actor.side == V2BattleUnit.SIDE_ALLY:
		actor.gain_lb(mini(amounts.size(), 3))


func _damage_parts(target: V2BattleUnit, total: int, info: Dictionary) -> Array:
	# defender mitigation buffs (reduce damage% / phys / mag)
	var mit := target.buff_pct("mitigate_all")
	var fam := str(info.get("family", "physical"))
	mit += target.buff_pct("mitigate_" + fam)
	if mit != 0.0:
		total = int(floor(total * maxf(0.0, 1.0 - mit / 100.0)))
	return V2BattleHitResolver.hit_amounts(
		total, info.get("hit_seq", {}))


func _land_hit(actor: V2BattleUnit, target: V2BattleUnit, h: Dictionary, info: Dictionary) -> int:
	var fam := str(info.get("family", "physical"))
	var amt := int(h.amount)
	var remaining := amt
	if scheduler and amt > 0:
		remaining = modifier_resolver.consume_barrier(target, amt, fam).remaining_damage
	var real := target.damage(remaining)
	state.emit(V2BattleState.EV_HIT, {
		"actor": actor.uid, "target": target.uid,
		"hit_index": h["index"], "frame": h["frame"],
		"weight_pct": h["weight_pct"], "amount": amt,
		"family": fam, "element": info.get("element", -1)})
	state.emit(V2BattleState.EV_DAMAGE, {
		"actor": actor.uid, "target": target.uid,
		"amount": real, "hp": target.hp,
		"breakdown": info.get("breakdown", {}),
		"confidence": info.get("confidence", ""),
		"ruleset": info.get("ruleset", "")})
	if not target.alive:
		state.emit_unit_defeat(target)
	return real


# Freeze the existing action total and its integer split at the first impact.
# Barrier is live for every part. No further RNG is consumed by later hits.
func _scheduled_hit(a: V2ScheduledAction, actor: V2BattleUnit,
		target: V2BattleUnit, index: int) -> Dictionary:
	if not a.rolls.has(target.uid):
		var info := {"family":a.family, "element":a.element, "hit_seq":a.timing.sequence}
		var total := 0
		if a.op.op == "fixed_damage":
			total = int(a.op.amount)
			info.family = "fixed"
			info.element = -1
		else:
			info.power_pct = a.op.power_pct
			var roll := _roll_damage(actor, target, info)
			total = int(roll.amount)
			info.merge(roll)
		a.rolls[target.uid] = {"parts":_damage_parts(target, total, info), "info":info, "credited":false}
	var roll: Dictionary = a.rolls[target.uid]
	var part: Dictionary = roll.parts[index]
	state.schedule_stamp.hit_index = index
	var real := _land_hit(actor, target, part, roll.info)
	var legacy := actor.lb_gain < 0
	var earns := not actor.is_enemy if legacy else a.special.is_empty() and actor.lb_gain > 0
	if real > 0 and earns and not roll.credited:
		var previous := actor.lb_gauge
		actor.gain_lb(mini(roll.parts.size(), 3) if legacy else actor.lb_gain)
		roll.credited = true
		state.emit("gauge_change", {"actor":actor.uid, "target":actor.uid,
			"gauge":"lb", "amount":actor.lb_gauge-previous, "total":actor.lb_gauge, "source":"impact"})
	return {"action_id":a.action_id, "actor":actor.uid, "target":target.uid,
		"tick":scheduler.tick, "index":index, "amount":real}


func _pct_hp_targets(targets: Array, op: Dictionary,
		current_hp: bool) -> void:
	for t in targets:
		if t == null or not t.alive:
			continue
		var pool: int = t.hp if current_hp else t.hp_max
		var pct := float(op.get("pct", op.get("pct_min", 0)))
		if op.has("pct_max") and float(op["pct_max"]) \
				> float(op.get("pct_min", 0)):
			pct = state.rng.rangef(float(op["pct_min"]),
				float(op["pct_max"]), "pct_hp_damage")
		var amt := int(floor(pool * pct / 100.0))
		var real: int = t.damage(amt)
		state.emit(V2BattleState.EV_DAMAGE, {
			"target": t.uid, "amount": real, "hp": t.hp,
			"kind": "percent_hp", "pct": pct,
			"confidence": _profile.get("confidence", "")})
		if not t.alive:
			state.emit_unit_defeat(t)


func _heal_targets(actor: V2BattleUnit, targets: Array,
	op: Dictionary) -> void:
	for t in targets:
		if t == null or not t.alive:
			continue
		var res := rules.compute_heal(_profile, actor, t, {
			"base": int(op.get("base", 0)),
			"mod_pct": float(op.get("mod_pct", 0)),
			"scale_stat": str(op.get("scale_stat", "spr"))})
		var real: int = t.heal(int(res["amount"]))
		state.emit(V2BattleState.EV_HEAL, {
			"actor": actor.uid, "target": t.uid,
			"amount": real, "hp": t.hp,
			"breakdown": res["breakdown"],
			"confidence": res["confidence"]})


func _mp_targets(actor: V2BattleUnit, targets: Array,
	op: Dictionary) -> void:
	for t in targets:
		if t == null or not t.alive:
			continue
		var amt := int(op.get("flat", 0))
		if float(op.get("mod_pct", 0)) != 0.0:
			amt += int(round(actor.spr_eff()
				* float(op["mod_pct"]) / 100.0))
		if float(op.get("pct", 0)) != 0.0:
			amt += int(floor(t.mp_max
				* float(op["pct"]) / 100.0))
		var real: int = t.gain_mp(max(0, amt))
		state.emit(V2BattleState.EV_MP, {
			"actor": actor.uid, "target": t.uid,
			"amount": real, "mp": t.mp})


func _buff_targets(actor: V2BattleUnit, targets: Array,
	op: Dictionary) -> void:
	var stat: String = op.get("stat", "")
	var pct := float(op.get("pct", 0))
	if op.get("debuff", false):
		pct = -absf(pct)
	var turns := int(op.get("turns", 3))
	for t in targets:
		if t == null or not t.alive:
			continue
		t.apply_buff(stat, pct, turns)
		state.emit(V2BattleState.EV_BUFF, {
			"actor": actor.uid, "target": t.uid,
			"stat": stat, "pct": pct, "turns": turns,
			"debuff": op.get("debuff", false)})


func _resist_targets(actor: V2BattleUnit, targets: Array,
	op: Dictionary) -> void:
	var elem: String = str(op.get("elem", "all"))
	var stat := "resist_all" if elem == "all" \
		else "resist_" + elem
	var pct := float(op.get("pct", 0))
	var turns := int(op.get("turns", 3))
	for t in targets:
		if t == null or not t.alive:
			continue
		t.apply_buff(stat, pct, turns)
		state.emit(V2BattleState.EV_BUFF, {
			"actor": actor.uid, "target": t.uid,
			"stat": stat, "pct": pct, "turns": turns,
			"kind": "resist"})


func _mitigate_targets(actor: V2BattleUnit, targets: Array,
	op: Dictionary) -> void:
	var stat := "mitigate_all" if op["op"] == "mitigate_all" \
		else "mitigate_" + str(op["op"]).trim_prefix("mitigate_")
	var pct := float(op.get("pct", 0))
	var turns := int(op.get("turns", 3))
	for t in targets:
		if t == null or not t.alive:
			continue
		t.apply_buff(stat, pct, turns)
		state.emit(V2BattleState.EV_BUFF, {
			"actor": actor.uid, "target": t.uid,
			"stat": stat, "pct": pct, "turns": turns,
			"kind": "mitigate"})


func _clear_action_meta_wrap(actor: V2BattleUnit) -> void:
	_clear_action_meta(actor)


# ------------------------------------------------------------------
# V2.12C: Effect system handlers
# ------------------------------------------------------------------

func _status_targets(actor: V2BattleUnit, targets: Array,
	op: Dictionary) -> void:
	"""Apply status ailments to targets."""
	if status_resolver == null:
		state.warn("status_resolver not initialized")
		return
	
	var chance := float(op.get("chance", 100.0))
	var ailment_type := str(op.get("ailment_type", ""))
	
	# If no specific ailment type, try to infer from opcode
	if ailment_type == "":
		ailment_type = _infer_ailment_type(op.get("opcode_key", ""))
	
	for t in targets:
		if t == null or not t.alive:
			continue
		
		# Roll for proc chance
		if chance < 100.0 and not state.rng.chance(chance / 100.0):
			continue
		
		# The resolver owns the application/refresh event and its audio cue.
		status_resolver.apply_status(t, ailment_type, actor)


func _status_resist_targets(actor: V2BattleUnit, targets: Array,
	op: Dictionary) -> void:
	"""Apply status resistance buff to targets."""
	var pct := float(op.get("pct", 0))
	var turns := int(op.get("turns", 3))
	
	for t in targets:
		if t == null or not t.alive:
			continue
		t.apply_buff("status_resist", pct, turns)
		state.emit(V2BattleState.EV_BUFF, {
			"actor": actor.uid, "target": t.uid,
			"stat": "status_resist", "pct": pct, "turns": turns,
			"kind": "status_resist"})


func _status_cure_targets(actor: V2BattleUnit, targets: Array,
	op: Dictionary) -> void:
	"""Cure status ailments from targets."""
	if status_resolver == null:
		state.warn("status_resolver not initialized")
		return
	
	for t in targets:
		if t == null or not t.alive:
			continue
		# Each removed status already emits its own cure event.
		status_resolver.cure_all_statuses(t)


func _barrier_targets(actor: V2BattleUnit, targets: Array,
	op: Dictionary) -> void:
	"""Apply barrier to targets."""
	if modifier_resolver == null:
		state.warn("modifier_resolver not initialized")
		return
	
	var amount := int(op.get("amount", 0))
	var turns := int(op.get("turns", 3))
	
	for t in targets:
		if t == null or not t.alive:
			continue
		modifier_resolver.apply_barrier(t, "all", amount, turns, actor)


func _regen_targets(actor: V2BattleUnit, targets: Array,
	op: Dictionary) -> void:
	"""Apply regeneration effect to targets."""
	if effect_lifecycle == null:
		state.warn("effect_lifecycle not initialized")
		return
	
	var pct := float(op.get("pct", 5.0))
	var turns := int(op.get("turns", 3))
	var resource := str(op.get("resource", "hp"))
	
	for t in targets:
		if t == null or not t.alive:
			continue
		
		if scheduler and resource == "hp":
			effect_lifecycle.schedule_hp_regen(t, actor, pct, turns)
			continue
		# Create regeneration effect
		var params := {
			"heal_pct" if resource == "hp" else "mp_pct": pct,
			"duration": turns
		}
		var opcode_key := "regen_%s" % resource
		var result := effect_lifecycle.apply_effect(t, opcode_key, params, actor, turns)
		if result.get("ok", false):
			state.emit(V2BattleState.EV_REGENERATION, {
				"actor": actor.uid, "target": t.uid,
				"resource": resource, "pct": pct, "turns": turns})


func _dispel_targets(actor: V2BattleUnit, targets: Array,
	op: Dictionary) -> void:
	"""Dispel effects from targets."""
	if effect_lifecycle == null:
		state.warn("effect_lifecycle not initialized")
		return
	
	var dispel_type := str(op.get("dispel_type", "all"))
	
	for t in targets:
		if t == null or not t.alive:
			continue
		var dispelled := effect_lifecycle.dispel_effects(t, dispel_type)
		if not dispelled.is_empty():
			state.emit(V2BattleState.EV_EFFECT_DISPELLED, {
				"actor": actor.uid, "target": t.uid,
				"dispel_type": dispel_type,
				"count": dispelled.size()})


func _gauge_targets(actor: V2BattleUnit, targets: Array,
	op: Dictionary) -> void:
	"""Apply gauge effects to targets."""
	var amount := int(op.get("amount", 0))
	var gauge_type := str(op.get("gauge_type", "lb"))
	
	for t in targets:
		if t == null or not t.alive:
			continue
		
		if gauge_type == "lb":
			t.gain_lb(amount)
			state.emit(V2BattleState.EV_GAUGE_CHANGE, {
				"actor": actor.uid, "target": t.uid,
				"gauge": "lb", "amount": amount, "total": t.lb_gauge})
		elif gauge_type == "ls":
			# Leader skill gauge (future implementation)
			state.emit(V2BattleState.EV_GAUGE_CHANGE, {
				"actor": actor.uid, "target": t.uid,
				"gauge": "ls", "amount": amount, "total": 0})


func _infer_ailment_type(opcode_key: String) -> String:
	"""Infer ailment type from opcode key."""
	var key := opcode_key.to_lower()
	if "poison" in key:
		return "poison"
	elif "blind" in key:
		return "blind"
	elif "sleep" in key:
		return "sleep"
	elif "paralysis" in key or "paralyze" in key:
		return "paralysis"
	elif "confusion" in key or "confuse" in key:
		return "confusion"
	elif "petrification" in key or "petrify" in key:
		return "petrification"
	elif "stop" in key:
		return "stop"
	elif "doom" in key:
		return "doom"
	return "unknown"


# ------------------------------------------------------------------
# Replay / fingerprint
# ------------------------------------------------------------------

## Deterministic fingerprint of the full event log + rng draws.
func battle_fingerprint() -> String:
	var payload := {
		"events": state.events,
		"rng_log": state.rng.log if state.rng else [],
		"result": state.result,
	}
	var txt := JSON.stringify(payload)
	return "%x" % txt.hash()


func event_log() -> Array:
	return state.events.duplicate(true)


func rng_log() -> Array:
	return state.rng.log.duplicate(true) if state.rng else []


func snapshot() -> Dictionary:
	return state.snapshot() if state else {}
