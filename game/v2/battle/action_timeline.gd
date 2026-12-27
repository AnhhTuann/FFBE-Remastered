class_name V2ActionTimeline
extends RefCounted
## Original profiles in integer 1/30 s units. Source frames remain metadata.
const RATE := 30
const DAMAGE := ["power_phys", "power_mag", "fixed_damage"]
const EFFECTS := ["heal", "mp", "buff_atk", "buff_def", "buff_mag", "buff_spr",
	"debuff_atk", "debuff_def", "debuff_mag", "debuff_spr", "barrier_hp",
	"mitigate_all", "status_stop_chance", "status_ailment_chance", "status_inflict",
	"status_cure", "regen_hp_steps", "gauge_lb"]
const POINTS := ["ON_ACTION_START", "ON_FIRST_HIT", "ON_FINAL_HIT", "ON_ACTION_COMPLETE"]


static func integer(v: Variant, low: int, high: int) -> bool:
	return (v is int or v is float) and v >= low and v <= high and v == int(v)


static func valid(config: Variant) -> bool:
	if not config is Dictionary or config.get("mode") not in ["serial", "overlap"]:
		return false
	if not integer(config.get("gap", 6), 0, 600) or not config.get("interrupt", false) is bool:
		return false
	if not config.get("choose_actor",false) is bool:
		return false
	for key in ["priority", "delay", "profiles"]:
		if not config.get(key, {}) is Dictionary:
			return false
	for value in config.get("priority", {}).values():
		if not integer(value, -1000, 1000):
			return false
	for value in config.get("delay", {}).values():
		if not integer(value, 0, 600):
			return false
	for p in config.get("profiles", {}).values():
		if not p is Dictionary or not p.get("hits", []) is Array:
			return false
		for key in ["commit", "recovery", "finish"]:
			if not integer(p.get(key, 1), 1, 600):
				return false
		if p.has("apply") and p.apply not in POINTS and p.apply != "ON_EACH_HIT":
			return false
		if p.has("special"):
			var spec: Variant = p.special
			if not spec is Dictionary or not integer(spec.get("cost"),1,100000):
				return false
			if p.get("hits",[]).is_empty() or not integer(p.hits[0],2,3600):
				return false
			if not integer(spec.get("launch"),p.get("commit",4)+1,p.hits[0]-1):
				return false
			if spec.get("area") not in ["single","all"] or spec.get("pose") not in ["magic","limit","attack"]:
				return false
			if spec.get("side") not in ["ally","enemy"] or not spec.get("element","") is String:
				return false
			if not spec.get("spark") is String or not spec.get("charge") is String:
				return false
		var previous := int(p.get("commit", 4))
		if p.get("hits", []).size() > 64:
			return false
		for offset in p.get("hits", []):
			if not integer(offset, previous + 1, 3600):
				return false
			previous = int(offset)
	return true


static func resolve(plan: Dictionary, profile: Dictionary) -> Dictionary:
	var kind: String = plan.ops[0].op
	var damage := kind in DAMAGE
	if not damage and kind not in EFFECTS:
		return {}
	var point: String = profile.get("apply", "ON_EACH_HIT" if damage else "ON_FIRST_HIT")
	if damage != (point == "ON_EACH_HIT"):
		return {}
	if not plan.get("hit_sequence", {}) is Dictionary:
		return {}
	var seq: Dictionary = plan.get("hit_sequence", {})
	var raw: Variant = seq.get("weights", seq.get("attack_damage_raw", []))
	if not raw is Array:
		return {}
	var weights: Array = raw
	if not weights.is_empty() and weights[0] is Array:
		if weights.size() != 1:
			return {}
		weights = weights[0]
	var count: Variant = seq.get("count", seq.get("hit_count", maxi(1, weights.size())))
	if not integer(count, 1, 64):
		return {}
	var source_frames: Variant = seq.get("frames", seq.get("attack_frames_raw", []))
	if not source_frames is Array:
		return {}
	if not seq.has("frames") and not source_frames.is_empty() and source_frames[0] is Array:
		if source_frames.size() != 1:
			return {}
		source_frames = source_frames[0]
	var offsets := []
	for value in profile.get("hits", []):
		offsets.append(int(value))
	var fallback := offsets.is_empty()
	var commit := int(profile.get("commit", 4))
	if fallback:
		for i in int(count):
			offsets.append(maxi(commit + 1, 12) + 6 * i)
	if damage and offsets.size() != int(count):
		return {}
	for weight in weights:
		if not (weight is int or weight is float) or weight < 0 or not is_finite(weight):
			return {}
	if not weights.is_empty() and weights.size() != int(count):
		return {}
	return {"offsets":offsets, "commit":commit, "apply":point, "fallback":fallback,
		"recovery":int(profile.get("recovery", 12)), "finish":int(profile.get("finish", 6)),
		"sequence":{"count":int(count), "weights":weights.duplicate(),
			"frames":source_frames.duplicate(true)}}
