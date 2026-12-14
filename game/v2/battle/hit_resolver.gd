class_name V2BattleHitResolver
extends RefCounted
## Hit-sequence expansion (V2.12B).
##
## Uses original attack_count / attack_damage_raw / attack_frames_raw
## from unitform and ability records. Produces deterministic per-hit
## specs: {hit_index, weight_pct, frame_offset, damage_share}.
##
## IMPORTANT: this reconstructs hit *sequencing* from source arrays.
## It is NOT a claim of full original FFBE chain behavior — chain
## eligibility/state lives in V2BattleChainTracker and advanced
## elemental/spark chaining remains unsupported.


## Expand a damage action into per-hit specs.
##   total_amount: damage computed for the whole action (per target)
##   hit_seq: normalized sequence from adapter.hit_sequence_of()
##   rng: for weight normalization edge cases
## Returns Array of {index, weight_pct, frame, share} where share is
## the fraction of total_amount applied at that hit (weights are
## normalized to sum 1).
static func expand(total_amount: int, hit_seq: Dictionary) -> Array:
	var count: int = int(hit_seq.get("count", 0))
	var weights: Array = hit_seq.get("weights", [])
	var frames: Array = hit_seq.get("frames", [])
	if count <= 0:
		count = weights.size() if not weights.is_empty() else 1
	if count <= 0:
		return [{"index": 0, "weight_pct": 100.0, "frame": 0,
			"share": 1.0}]
	# normalize weights to fractions; missing/short weights split evenly
	var w: Array = []
	var wsum := 0.0
	for i in range(count):
		var v := float(weights[i]) if i < weights.size() \
			and (typeof(weights[i]) == TYPE_INT \
			or typeof(weights[i]) == TYPE_FLOAT) else 0.0
		w.append(v)
		wsum += v
	var hits := []
	var assigned := 0
	for i in range(count):
		var share: float = (w[i] / wsum) if wsum > 0.0 else 1.0 / count
		var frame := int(frames[i]) if i < frames.size() else 0
		hits.append({"index": i, "weight_pct": w[i],
			"frame": frame, "share": share})
	# distribute integer remainder deterministically: largest-share
	# hits absorb rounding remainder first (stable, documented).
	var base_sum := 0
	for h in hits:
		base_sum += int(floor(total_amount * h["share"]))
	var rem := total_amount - base_sum
	var order := hits.duplicate()
	order.sort_custom(func(a, b): return a["share"] > b["share"])
	for i in range(rem):
		order[i % order.size()]["remainder"] = \
			int(order[i % order.size()].get("remainder", 0)) + 1
	return hits


## Per-hit integer damage amounts (share * total, remainder spread).
static func hit_amounts(total_amount: int, hit_seq: Dictionary) -> Array:
	var hits := expand(total_amount, hit_seq)
	var out := []
	for h in hits:
		var amt := int(floor(total_amount * h["share"])) \
			+ int(h.get("remainder", 0))
		out.append({"index": h["index"], "frame": h["frame"],
			"weight_pct": h["weight_pct"], "amount": amt})
	return out
