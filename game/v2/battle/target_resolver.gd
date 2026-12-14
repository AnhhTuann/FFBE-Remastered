class_name V2BattleTargetResolver
extends RefCounted
## Target resolution (V2.12B).
##
## Supports the source-documented target shapes: single enemy, all
## enemies, single ally, all allies, self, random enemy. Anything
## else is rejected — never guessed. Cover/provoke/redirection are
## prepared as hooks but NOT implemented (V2.12C+).

const SIDE_ENEMY := "enemy"
const SIDE_ALLY := "ally"
const AREA_SINGLE := "single"
const AREA_ALL := "all"
const AREA_RANDOM := "random"


## Resolve targets for an action.
##   state: V2BattleState
##   actor: V2BattleUnit
##   spec: {side, area, target_uid?}
##     side: "enemy" | "ally" | "self" | "any"
##     area: "single" | "all" | "random"
##     target_uid: explicit unit uid (player selection) — must be
##       alive and on the requested side.
##   rng: V2BattleRNG (required for area=random)
## Returns {ok, targets: [V2BattleUnit], reason}
static func resolve(state: V2BattleState, actor: V2BattleUnit,
		spec: Dictionary, rng: V2BattleRNG = null) -> Dictionary:
	var side: String = spec.get("side", "enemy")
	var area: String = spec.get("area", "single")
	var target_uid: int = int(spec.get("target_uid", -1))

	if side == "self":
		if not actor.alive:
			return _fail("self target not alive")
		return {"ok": true, "targets": [actor], "reason": ""}

	var pool: Array
	match side:
		"enemy":
			pool = state.living(V2BattleUnit.SIDE_ENEMY) \
				if actor.side == V2BattleUnit.SIDE_ALLY \
				else state.living(V2BattleUnit.SIDE_ALLY)
		"ally":
			pool = state.living(actor.side)
		"any":
			# "any" = all living units on both sides (registry hint
			# is ambiguous; explicit target_uid disambiguates)
			pool = state.units.filter(
				func(u): return u.alive)
		_:
			return _fail("unsupported side '%s'" % side)

	if pool.is_empty():
		return _fail("no valid %s targets" % side)

	if area == AREA_ALL:
		return {"ok": true, "targets": pool.duplicate(),
			"reason": ""}
	if area == AREA_RANDOM:
		if rng == null:
			return _fail("random targeting requires rng")
		return {"ok": true,
			"targets": [rng.pick(pool, "target_random")],
			"reason": ""}
	if area != AREA_SINGLE:
		return _fail("unsupported area '%s'" % area)

	if target_uid >= 0:
		var t := state.unit_by_uid(target_uid)
		if t == null or not t.alive or not pool.has(t):
			return _fail("explicit target invalid for side '%s'"
				% side)
		return {"ok": true, "targets": [t], "reason": ""}

	# single with no explicit pick: deterministic first valid target.
	# (UI/scenario layer supplies target_uid for player choice.)
	return {"ok": true, "targets": [pool[0]], "reason": ""}


## Validate a player-supplied target selection early (command phase).
static func validate_selection(state: V2BattleState,
		target_uid: int, side: String) -> Dictionary:
	var t := state.unit_by_uid(target_uid)
	if t == null:
		return _fail("unknown target uid")
	if not t.alive:
		return _fail("target defeated")
	if side != "any" and t.side != side:
		return _fail("target on wrong side")
	return {"ok": true, "target": t, "reason": ""}


static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "targets": [], "reason": reason}
