class_name V2BattleRNG
extends RefCounted
## Seeded deterministic RNG for the V2.12B battle simulation.
##
## Wraps Godot's RandomNumberGenerator (PCG32): identical seed +
## identical call sequence => identical outputs on every platform.
## Every draw is appended to `log` so replays and tests can audit
## exactly which random decisions were consumed and in which order.

var seed := 0
var _rng := RandomNumberGenerator.new()
var _counter := 0
var log: Array = []


func _init(p_seed: int = 0) -> void:
	seed = p_seed
	_rng.seed = p_seed


func _draw(kind: String, params: Dictionary = {}) -> int:
	_counter += 1
	var v := _rng.randi()
	log.append({
		"seq": _counter, "kind": kind,
		"params": params.duplicate(), "raw": v,
	})
	return v


## Float in [0, 1).
func next_f01(kind: String = "f01", params: Dictionary = {}) -> float:
	_counter += 1
	var v := _rng.randf()
	log.append({
		"seq": _counter, "kind": kind,
		"params": params.duplicate(), "raw": v,
	})
	return v


## Float in [min_v, max_v].
func rangef(min_v: float, max_v: float,
		kind: String = "rangef") -> float:
	return min_v + next_f01(kind, {"min": min_v, "max": max_v}) \
		* (max_v - min_v)


## Integer in [min_i, max_i] inclusive.
func rangei(min_i: int, max_i: int,
		kind: String = "rangei") -> int:
	if max_i <= min_i:
		return min_i
	_counter += 1
	var v := _rng.randi_range(min_i, max_i)
	log.append({
		"seq": _counter, "kind": kind,
		"params": {"min": min_i, "max": max_i}, "raw": v,
	})
	return v


## True with probability p (0..1).
func chance(p: float, kind: String = "chance") -> bool:
	return next_f01(kind, {"p": p}) < p


## Deterministic pick from a non-empty array.
func pick(arr: Array, kind: String = "pick") -> Variant:
	if arr.is_empty():
		return null
	return arr[rangei(0, arr.size() - 1, kind)]


## Damage variance draw: uniform in [var_min, var_max].
func variance(var_min: float, var_max: float) -> float:
	return rangef(var_min, var_max, "damage_variance")


func log_size() -> int:
	return log.size()


func drain_log() -> Array:
	var out := log.duplicate(true)
	log.clear()
	return out
