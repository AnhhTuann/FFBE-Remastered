class_name V2CombatDataAdapter
extends RefCounted
## Read-only access to the V2.12A engine-ready combat profile.
##
## Data layout (local-only, gitignored):
##   <repo>/content-local/combat/engine/battle_index.json
##     {"records": {id: {"f": file, "o": byte_offset, "e": entity}}}
##   <repo>/content-local/combat/engine/Combat<Entity>.jsonl
##     one canonical record per line
##
## The adapter resolves ids lazily: seek to the byte offset, read one
## line, JSON-parse, cache. It never mutates source data and rejects
## engine-ineligible/missing records with actionable diagnostics.
##
## Region isolation: ids embed the region (:GL:, :JP:, ...). A battle
## scenario declares a region; cross-region refs are rejected.

const INDEX_NAME := "battle_index.json"

static func _as_array(v: Variant) -> Array:
	return v if v is Array else []


static func _as_dict(v: Variant) -> Dictionary:
	return v if v is Dictionary else {}




var engine_dir := ""
var index := {}
var _files := {}          # filename -> FileAccess (kept open)
var _cache := {}          # id -> record dict
var _failed := {}         # id -> reason
var diagnostics: Array = []


func _init(p_engine_dir: String = "") -> void:
	engine_dir = p_engine_dir if p_engine_dir != "" \
		else _find_engine_dir()
	if engine_dir == "":
		diagnostics.append("combat engine dir not found")
		return
	var idx_path := engine_dir.path_join(INDEX_NAME)
	if not FileAccess.file_exists(idx_path):
		diagnostics.append("battle_index.json missing: %s" % idx_path)
		return
	var f := FileAccess.open(idx_path, FileAccess.READ)
	if f == null:
		diagnostics.append("cannot read %s" % idx_path)
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY \
			or not parsed.has("records"):
		diagnostics.append("battle_index.json malformed")
		return
	index = parsed["records"]


static func _find_engine_dir() -> String:
	var env := OS.get_environment("FFBE_COMBAT_ENGINE_DIR")
	if env != "" and DirAccess.dir_exists_absolute(env):
		return env
	# walk up from res:// (game/) looking for content-local/combat/engine
	var base := ProjectSettings.globalize_path("res://")
	for _i in range(6):
		var cand := base.path_join("content-local/combat/engine")
		if DirAccess.dir_exists_absolute(cand) \
				and FileAccess.file_exists(cand.path_join(INDEX_NAME)):
			return cand
		base = base.get_base_dir()
	return ""


func is_ready() -> bool:
	return engine_dir != "" and not index.is_empty()


func record_count() -> int:
	return index.size()


## Returns the canonical record dict or null; reason in last_error().
func get_record(id: String) -> Variant:
	if _cache.has(id):
		return _cache[id]
	if _failed.has(id):
		return null
	var ent: Variant = index.get(id)
	if ent == null:
		_failed[id] = "unknown record id"
		return null
	var fh: FileAccess = _files.get(ent["f"])
	if fh == null:
		var path := engine_dir.path_join(ent["f"])
		fh = FileAccess.open(path, FileAccess.READ)
		if fh == null:
			_failed[id] = "cannot open %s" % ent["f"]
			return null
		_files[ent["f"]] = fh
	fh.seek(int(ent["o"]))
	var line := fh.get_line()
	var rec: Variant = JSON.parse_string(line)
	if typeof(rec) != TYPE_DICTIONARY or rec.get("id") != id:
		_failed[id] = "record decode failed at offset"
		return null
	if rec.get("engine", {}).get("eligible") == false:
		_failed[id] = "engine-ineligible: %s" % str(
			rec.get("engine", {}).get("rejection_reasons"))
		return null
	_cache[id] = rec
	return rec


func last_error(id: String) -> String:
	return _failed.get(id, "")


func has_record(id: String) -> bool:
	return index.has(id)


# ------------------------------------------------------------------
# Typed resolvers — all return null + diagnostic on failure.
# ------------------------------------------------------------------

func resolve_unit_form(form_id: String) -> Variant:
	return get_record(form_id)


func resolve_unit(unit_id: String) -> Variant:
	return get_record(unit_id)


func resolve_stats_for_form(form_id: String) -> Variant:
	# unitstats:<region>:<unit_id>@base — derive from form id
	# unitform:GL:100044807@base -> unitstats:GL:100044807@base
	var parts := form_id.split(":")
	if parts.size() >= 3:
		var sid := "unitstats:%s:%s@%s" % [
			parts[1], parts[2].split("@")[0],
			parts[2].split("@")[1] if "@" in parts[2] else "base"]
		var rec = get_record(sid)
		if rec != null:
			return rec
	# fallback: scan form_ref in stats is impractical; try direct id
	return null


func resolve_ability(ability_id: String) -> Variant:
	return get_record(ability_id)


func resolve_enemy(enemy_id: String) -> Variant:
	return get_record(enemy_id)


func resolve_limitburst(lb_id: String) -> Variant:
	return get_record(lb_id)


func region_of(id: String) -> String:
	var parts := id.split(":")
	return parts[1] if parts.size() > 1 else ""


# ------------------------------------------------------------------
# Record interpretation helpers
# ------------------------------------------------------------------

## Normalized ability execution description. Returns {ok, ...} —
## callers must check ok; unsupported effects are listed, never
## silently dropped.
func describe_ability(rec: Dictionary) -> Dictionary:
	var out := {
		"ok": true, "ability_id": rec.get("id", ""),
		"name": rec.get("native_fields", {}).get("name", ""),
		"kind": rec.get("combat", {}).get("kind", ""),
		"attack_type": rec.get("native_fields", {}).get(
			"attack_type",
			rec.get("combat", {}).get("damage", {}).get(
				"attack_type", "None")),
		"damage_family": rec.get("combat", {}).get(
			"damage", {}).get("family", "none"),
		"mp_cost": _mp_cost(rec),
		"element_inflict": rec.get("native_fields", {}).get(
			"element_inflict"),
		"effects": [],
		"hit_sequence": rec.get("combat", {}).get(
			"hit_sequence", {}),
		"multihit": rec.get("combat", {}).get("multihit", 0),
		"unsupported": [],
		"warnings": [],
		"region": rec.get("region", ""),
	}
	var effs: Array = rec.get("decoder", {}).get("effects", {}) \
		.get("effects", [])
	for e in effs:
		out["effects"].append({
			"opcode_key": e.get("opcode_key", ""),
			"params": e.get("params", []),
			"semantics": _as_array(e.get("semantics", [])),
			"status": e.get("status", "unknown"),
		})
	# Unknown opcodes are hard failures — never no-op them.
	var unknown: Array = rec.get("engine", {}).get("unknown_opcodes", [])
	if not unknown.is_empty():
		out["ok"] = false
		out["unsupported"].append({
			"reason": "unknown_opcode",
			"opcodes": unknown,
		})
	return out


func _mp_cost(rec: Dictionary) -> int:
	var c: Variant = rec.get("combat", {}).get("mp_cost")
	if c is int or c is float:
		return int(c)
	var cost: Variant = rec.get("native_fields", {}).get("cost")
	if cost is Dictionary:
		return int(cost.get("MP", cost.get("mp", 0)))
	return 0


## Hit sequence normalized to {count, weights, frames}.
## weights are per-hit percent distribution (raw source arrays).
func hit_sequence_of(container: Dictionary) -> Dictionary:
	var hs: Dictionary = container.get("combat", {}) \
		.get("attack", {}).get("hit_sequence", {})
	if hs.is_empty():
		hs = container.get("combat", {}).get("hit_sequence", {})
	if hs.is_empty():
		return {}
	var frames: Array = _as_array(hs.get("attack_frames_raw", []))
	var dmg: Array = _as_array(hs.get("attack_damage_raw", []))
	var count: int = hs.get("hit_count", frames.size())
	var weights: Array = []
	if dmg.size() > 0 and dmg[0] is Array:
		weights = dmg[0]
	elif dmg.size() > 0:
		weights = dmg
	return {
		"count": count,
		"weights": weights,
		"frames": frames,
		"effect_frames": _as_array(hs.get("effect_frames_raw", [])),
		"confidence": hs.get("confidence", "UNKNOWN"),
		"status": hs.get("status", ""),
	}


## Unit form -> {element, categories, stats_override, refs}.
func describe_unit_form(rec: Dictionary) -> Dictionary:
	var nf: Dictionary = rec.get("native_fields", {})
	var combat: Dictionary = rec.get("combat", {})
	var cats: Array = _as_array(nf.get("categories",
		combat.get("stats_override", {}).get("categories", [])))
	return {
		"form_id": rec.get("id", ""),
		"unit_ref": combat.get("unit_ref", ""),
		"name": nf.get("name", ""),
		"categories": cats,
		# first elemental category is the unit's attack element
		"element_name": _element_of(cats),
		"magic_affinity": nf.get("magic_affinity", []),
		"element_resist": nf.get("element_resist", []),
		"attack": hit_sequence_of(rec),
		"brave_shift_ref": combat.get("brave_shift_ref", ""),
		"leader_skill_ref": combat.get("leader_skill_ref", ""),
		"limitburst_ref": combat.get("limitburst_ref", ""),
		"ability_slots": nf.get("ability_slots", 0),
		"region": rec.get("region", ""),
	}


static func _element_of(categories: Array) -> String:
	for e in ["Fire", "Ice", "Lightning", "Water", "Earth", "Wind",
			"Light", "Dark"]:
		if categories.has(e):
			return e
	return ""


## Stats record -> {values per stat} for level interpolation.
func describe_stats(rec: Dictionary) -> Dictionary:
	var stats: Dictionary = rec.get("combat", {}).get("stats", {})
	var out := {}
	for key in stats.keys():
		var v: Dictionary = stats[key]
		out[key.to_lower()] = v.get("values", [])
	return {"form_ref": rec.get("combat", {}).get("form_ref", ""),
		"values": out}


## Enemy record -> {name, skillset_refs, native skill ids}.
func describe_enemy(rec: Dictionary) -> Dictionary:
	var combat: Dictionary = rec.get("combat", {})
	return {
		"enemy_id": rec.get("id", ""),
		"name": combat.get("name", combat.get("monster", "")),
		"monster": combat.get("monster", ""),
		"skillset_refs": _as_array(combat.get("skillset_refs", [])),
		"native_skills": _as_array(rec.get("native_fields", {}).get(
			"skills", [])),
		"region": rec.get("region", ""),
	}


func close() -> void:
	for fh in _files.values():
		fh.close()
	_files.clear()


# ------------------------------------------------------------------
# Effect opcode -> target hints (tools/combat/effect_registry.json).
# target_hint is the dominant observed pairing — PROVISIONAL, never
# guaranteed (registry known_ambiguities).
# ------------------------------------------------------------------

var _hints := {}
var _hints_loaded := false


func effect_hints() -> Dictionary:
	if _hints_loaded:
		return _hints
	_hints_loaded = true
	# registry lives in the repo at tools/combat/effect_registry.json;
	# resolve relative to the project root (res:// is game/)
	var candidates := [
		ProjectSettings.globalize_path("res://").path_join(
			"../tools/combat/effect_registry.json"),
		"res://../tools/combat/effect_registry.json",
	]
	for path in candidates:
		if not FileAccess.file_exists(path):
			continue
		var f := FileAccess.open(path, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(f.get_as_text())
		if typeof(parsed) == TYPE_DICTIONARY \
				and parsed.has("opcodes"):
			for key in parsed["opcodes"].keys():
				var th: Variant = parsed["opcodes"][key].get(
					"target_hint")
				if th is Dictionary:
					_hints[key] = {
						"side": th.get("side", ""),
						"area": th.get("area", "")}
			return _hints
	return _hints


func hint_for_opcode(opcode_key: String) -> Dictionary:
	return effect_hints().get(opcode_key, {})
