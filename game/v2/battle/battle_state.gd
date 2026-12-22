class_name V2BattleState
extends RefCounted
## Mutable battle simulation state (V2.12B).
##
## Single owner of turn counter, unit roster, RNG, event log and
## result. All mutations flow through V2BattleEngine; this object is
## the serializable snapshot for replay verification.

const RESULT_ONGOING := "ongoing"
const RESULT_VICTORY := "victory"
const RESULT_DEFEAT := "defeat"
const RESULT_ABORTED := "aborted"

# presentation contract event types (consumed by V2.12D/V2.13)
const EV_BATTLE_START := "battle_start"
const EV_TURN_START := "turn_start"
const EV_TURN_END := "turn_end"
const EV_COMMAND := "command"
const EV_ACTION_START := "action_start"
const EV_ACTION_END := "action_end"
const EV_HIT := "hit"
const EV_DAMAGE := "damage"
const EV_HEAL := "heal"
const EV_BUFF := "buff"
const EV_MP := "mp"
const EV_DEFEAT := "unit_defeat"
const EV_UNIT_DEFEAT := "unit_defeat"
const EV_VICTORY := "victory"
const EV_DEFEAT_BATTLE := "defeat"
const EV_UNSUPPORTED := "unsupported_action"
const EV_REJECT := "action_rejected"
const EV_CHAIN := "chain"

# V2.12C: Effect system event types
const EV_EFFECT_APPLIED := "effect_applied"
const EV_EFFECT_EXPIRED := "effect_expired"
const EV_EFFECT_DISPELLED := "effect_dispelled"
const EV_EFFECT_REMOVED := "effect_removed"
const EV_EFFECT_RESISTED := "effect_resisted"
const EV_STATUS_APPLIED := "status_applied"
const EV_STATUS_REFRESHED := "status_refreshed"
const EV_STATUS_RESISTED := "status_resisted"
const EV_STATUS_CURED := "status_cured"
const EV_STATUS_DAMAGE := "status_damage"
const EV_STATUS_DEATH := "status_death"
const EV_MODIFIER_APPLIED := "modifier_applied"
const EV_MODIFIER_CLEARED := "modifier_cleared"
const EV_BARRIER_ABSORB := "barrier_absorb"
const EV_REGENERATION := "regeneration"
const EV_MP_REGEN := "mp_regen"
const EV_GAUGE_CHANGE := "gauge_change"
const EV_STATUS_BLOCKED := "status_blocked"

var rng: V2BattleRNG = null
var units: Array = []               # V2BattleUnit, uid order
var turn_number := 0
var phase := "init"                 # init/command/enemy/result
var result := RESULT_ONGOING
var result_reason := ""
var ruleset_id := ""
var scenario_meta := {}
var schedule_stamp := {} # Empty in legacy mode. Copied into every emitted event.
var events: Array = []
var warnings: Array = []
var max_turns := 0                  # 0 = unlimited
var chain: V2BattleChainTracker = null

var _next_uid := 1
var _next_effect := 0


func assign_effect_id(effect: V2EffectInstance) -> void:
	_next_effect += 1
	effect.effect_id = "%s_%d_%d" % [effect.opcode_key.replace(",", "_"), effect.target_uid, _next_effect]


func _init() -> void:
	chain = V2BattleChainTracker.new()


func add_unit(unit: V2BattleUnit) -> V2BattleUnit:
	unit.uid = _next_uid
	_next_uid += 1
	units.append(unit)
	return unit


func allies() -> Array:
	return units.filter(func(u): return u.side == V2BattleUnit.SIDE_ALLY)


func enemies() -> Array:
	return units.filter(func(u): return u.side == V2BattleUnit.SIDE_ENEMY)


func unit_by_uid(uid: int) -> V2BattleUnit:
	for u in units:
		if u.uid == uid:
			return u
	return null


func living(side: String) -> Array:
	return units.filter(
		func(u): return u.side == side and u.alive)


func emit(ev_type: String, data: Dictionary = {}) -> Dictionary:
	var ev := {
		"seq": events.size(),
		"type": ev_type,
		"turn": turn_number,
		"data": data,
	}
	ev.merge(schedule_stamp)
	events.append(ev)
	return ev


## Emit EV_UNIT_DEFEAT exactly once per alive->dead transition.
## All defeat sources (direct damage, percent-HP ops, status ticks,
## lifecycle ticks, simultaneous kills) funnel through here so the
## presentation layer sees one defeat event and one defeat cue per
## legitimate death. A revival re-arms the latch on the unit, so a
## subsequent death notifies again. `extra` is merged into data.
## Returns the emitted event, or {} when suppressed.
func emit_unit_defeat(unit: V2BattleUnit,
		extra: Dictionary = {}) -> Dictionary:
	if unit == null or unit.alive or unit.defeat_reported:
		return {}
	unit.defeat_reported = true
	var d := {"unit": unit.uid, "name": unit.display_name}
	d.merge(extra)
	return emit(EV_UNIT_DEFEAT, d)


func warn(msg: String) -> void:
	warnings.append({"turn": turn_number, "msg": msg})


func check_result() -> String:
	if result != RESULT_ONGOING:
		return result
	if enemies().is_empty() or living(V2BattleUnit.SIDE_ENEMY).is_empty():
		_set_result(RESULT_VICTORY, "all enemies defeated")
	elif allies().is_empty() or living(V2BattleUnit.SIDE_ALLY).is_empty():
		_set_result(RESULT_DEFEAT, "all allies defeated")
	elif max_turns > 0 and turn_number >= max_turns:
		_set_result(RESULT_ABORTED, "turn limit reached")
	return result


func _set_result(r: String, reason: String) -> void:
	if result == RESULT_ONGOING:
		result = r
		result_reason = reason
		if r == RESULT_VICTORY:
			emit(EV_VICTORY, {"reason": reason})
		elif r == RESULT_DEFEAT:
			emit(EV_DEFEAT_BATTLE, {"reason": reason})
		else:
			emit("battle_aborted", {"reason": reason})


func begin_turn() -> void:
	turn_number += 1
	phase = "command"
	for u in units:
		u.acted_this_turn = false
	emit(EV_TURN_START, {"turn": turn_number})


func end_turn() -> void:
	for u in units:
		u.tick_buffs()
	phase = "result" if result != RESULT_ONGOING else "command"
	emit(EV_TURN_END, {"turn": turn_number})


## Serializable snapshot for replay/audit.
func snapshot() -> Dictionary:
	return {
		"turn": turn_number, "phase": phase, "result": result,
		"result_reason": result_reason,
		"ruleset_id": ruleset_id,
		"rng_state": {"seed": rng.seed if rng else 0,
			"counter": rng._counter if rng else 0},
		"units": units.map(func(u): return u.to_dict()),
		"events_size": events.size(),
		"warnings": warnings.duplicate(true),
	}


func to_dict() -> Dictionary:
	return snapshot()


static func event_types() -> Array:
	return [EV_BATTLE_START, EV_TURN_START, EV_TURN_END, EV_COMMAND,
		EV_ACTION_START, EV_ACTION_END, EV_HIT, EV_DAMAGE, EV_HEAL,
		EV_BUFF, EV_MP, EV_DEFEAT, EV_VICTORY, EV_DEFEAT_BATTLE,
		EV_UNSUPPORTED, EV_REJECT, EV_CHAIN,
		# V2.12C effect system events
		EV_EFFECT_APPLIED, EV_EFFECT_EXPIRED, EV_EFFECT_DISPELLED,
		EV_EFFECT_REMOVED, EV_EFFECT_RESISTED, EV_STATUS_APPLIED,
		EV_STATUS_REFRESHED, EV_STATUS_RESISTED, EV_STATUS_CURED,
		EV_STATUS_DAMAGE, EV_STATUS_DEATH, EV_MODIFIER_APPLIED,
		EV_MODIFIER_CLEARED, EV_BARRIER_ABSORB, EV_REGENERATION,
		EV_MP_REGEN, EV_GAUGE_CHANGE, EV_STATUS_BLOCKED]
