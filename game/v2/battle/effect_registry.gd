class_name V2EffectRegistry
extends RefCounted
## Effect registry for V2.12C Status & Effect Engine.
##
## Loads and indexes effect semantics from tools/combat/effect_registry.json.
## Provides lookup, classification, and evidence tracking for all effect opcodes.
##
## Confidence classes (preserved from source):
## - VERIFIED_SOURCE: direct source evidence
## - VERIFIED_CROSS_SOURCE: multiple independent sources agree
## - COMMUNITY_DERIVED: community-derived but not source-verified
## - PROVISIONAL: provisional interpretation
## - UNKNOWN: unknown/unsupported

const CONFIDENCE_VERIFIED_SOURCE := "VERIFIED_SOURCE"
const CONFIDENCE_VERIFIED_CROSS_SOURCE := "VERIFIED_CROSS_SOURCE"
const CONFIDENCE_COMMUNITY_DERIVED := "COMMUNITY_DERIVED"
const CONFIDENCE_PROVISIONAL := "PROVISIONAL"
const CONFIDENCE_UNKNOWN := "UNKNOWN"

# Effect categories
const CATEGORY_BUFF := "buff"
const CATEGORY_DEBUFF := "debuff"
const CATEGORY_STAT_MOD := "stat_mod"
const CATEGORY_ELEMENTAL := "elemental"
const CATEGORY_STATUS := "status"
const CATEGORY_ADVANCED := "advanced"
const CATEGORY_GAUGE := "gauge"
const CATEGORY_DISPEL := "dispel"
const CATEGORY_UNSUPPORTED := "unsupported"

var _opcodes := {}
var _semantics_index := {}  # semantic -> [opcode_keys]
var _loaded := false
var _registry_path := ""
var diagnostics: Array = []


func _init(p_registry_path: String = "") -> void:
	_registry_path = p_registry_path if p_registry_path != "" \
		else _find_registry_path()
	if _registry_path == "":
		diagnostics.append("effect_registry.json not found")
		return
	_load_registry()


static func _find_registry_path() -> String:
	var env := OS.get_environment("FFBE_EFFECT_REGISTRY")
	if env != "" and FileAccess.file_exists(env):
		return env
	# walk up from res:// (game/) looking for tools/combat/effect_registry.json
	var base := ProjectSettings.globalize_path("res://")
	for _i in range(6):
		var cand := base.path_join("tools/combat/effect_registry.json")
		if FileAccess.file_exists(cand):
			return cand
		base = base.get_base_dir()
	return ""


func _load_registry() -> void:
	var f := FileAccess.open(_registry_path, FileAccess.READ)
	if f == null:
		diagnostics.append("cannot open %s" % _registry_path)
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY \
			or not parsed.has("opcodes"):
		diagnostics.append("effect_registry.json malformed")
		return
	_opcodes = parsed["opcodes"]
	_build_semantics_index()
	_loaded = true


func _build_semantics_index() -> void:
	_semantics_index.clear()
	for key in _opcodes.keys():
		var entry: Dictionary = _opcodes[key]
		for sem in entry.get("semantics", []):
			if not _semantics_index.has(sem):
				_semantics_index[sem] = []
			_semantics_index[sem].append(key)


func is_ready() -> bool:
	return _loaded


## Get opcode entry by key (t1,t2,effect_id format)
func get_opcode(opcode_key: String) -> Dictionary:
	return _opcodes.get(opcode_key, {})


## Get all semantics for an opcode
func get_semantics(opcode_key: String) -> Array:
	var entry := get_opcode(opcode_key)
	return entry.get("semantics", [])


## Get confidence class for an opcode
func get_confidence(opcode_key: String) -> String:
	var entry := get_opcode(opcode_key)
	return entry.get("confidence", CONFIDENCE_UNKNOWN)


## Get target hint for an opcode
func get_target_hint(opcode_key: String) -> Dictionary:
	var entry := get_opcode(opcode_key)
	var hint: Variant = entry.get("target_hint", {})
	return hint if hint is Dictionary else {}


## Get evidence for an opcode
func get_evidence(opcode_key: String) -> Dictionary:
	var entry := get_opcode(opcode_key)
	return entry.get("evidence", {})


## Get known ambiguities for an opcode
func get_ambiguities(opcode_key: String) -> String:
	var entry := get_opcode(opcode_key)
	return entry.get("known_ambiguities", "")


## Find all opcodes with a specific semantic
func find_by_semantic(semantic: String) -> Array:
	return _semantics_index.get(semantic, [])


## Get all unique semantics
func all_semantics() -> Array:
	return _semantics_index.keys()


## Get all opcodes
func all_opcodes() -> Array:
	return _opcodes.keys()


## Classify effect category based on semantics
func classify_category(semantics: Array) -> String:
	if semantics.is_empty():
		return CATEGORY_UNSUPPORTED
	
	var sem_text := " ".join(semantics).to_lower()
	
	# Status ailments
	if _has_any(sem_text, ["poison", "blind", "sleep", "paralysis", 
			"confusion", "petrification", "stop", "doom", "ailment"]):
		return CATEGORY_STATUS
	
	# Dispel effects
	if _has_any(sem_text, ["dispel", "cure ailments", "remove debuffs"]):
		return CATEGORY_DISPEL
	
	# Advanced effects
	if _has_any(sem_text, ["barrier", "regen", "mitigation", 
			"reduce damage", "cover", "provoke", "reflect"]):
		return CATEGORY_ADVANCED
	
	# Gauge effects
	if _has_any(sem_text, ["lb gauge", "mp gauge", "change lb"]):
		return CATEGORY_GAUGE
	
	# Stat modifiers (buffs/debuffs)
	if _has_any(sem_text, ["buff%", "debuff%", "mod%"]):
		if _has_any(sem_text, ["atk", "def", "mag", "spr", "hp", "mp"]):
			return CATEGORY_STAT_MOD
		return CATEGORY_BUFF if "buff" in sem_text else CATEGORY_DEBUFF
	
	# Elemental
	if _has_any(sem_text, ["element", "resist", "weak", "imperil", "absorb"]):
		return CATEGORY_ELEMENTAL
	
	return CATEGORY_UNSUPPORTED


## Check if semantic text contains any of the keywords
func _has_any(text: String, keywords: Array) -> bool:
	for kw in keywords:
		if kw in text:
			return true
	return false


## Get all opcodes by category
func get_by_category(category: String) -> Array:
	var result := []
	for key in _opcodes.keys():
		var entry: Dictionary = _opcodes[key]
		var sems: Array = entry.get("semantics", [])
		var cat := classify_category(sems)
		if cat == category:
			result.append(key)
	return result


## Get statistics about the registry
func get_stats() -> Dictionary:
	var stats := {
		"total_opcodes": _opcodes.size(),
		"total_semantics": _semantics_index.size(),
		"by_category": {},
		"by_confidence": {},
	}
	
	for key in _opcodes.keys():
		var entry: Dictionary = _opcodes[key]
		var sems: Array = entry.get("semantics", [])
		var cat := classify_category(sems)
		var conf: String = entry.get("confidence", CONFIDENCE_UNKNOWN)
		
		if not stats["by_category"].has(cat):
			stats["by_category"][cat] = 0
		stats["by_category"][cat] += 1
		
		if not stats["by_confidence"].has(conf):
			stats["by_confidence"][conf] = 0
		stats["by_confidence"][conf] += 1
	
	return stats


## Validate opcode for engine use
func validate_opcode(opcode_key: String) -> Dictionary:
	var entry := get_opcode(opcode_key)
	if entry.is_empty():
		return {"ok": false, "reason": "unknown_opcode"}
	
	var status: String = entry.get("status", "unknown")
	var confidence: String = entry.get("confidence", CONFIDENCE_UNKNOWN)
	
	# Reject unknown opcodes
	if status == "unknown" or confidence == CONFIDENCE_UNKNOWN:
		return {"ok": false, "reason": "unknown_or_unsupported"}
	
	# Check for decoded status
	if status == "decoded" or confidence in [
		CONFIDENCE_VERIFIED_SOURCE, 
		CONFIDENCE_VERIFIED_CROSS_SOURCE,
		CONFIDENCE_COMMUNITY_DERIVED]:
		return {"ok": true, "confidence": confidence, 
			"category": classify_category(entry.get("semantics", []))}
	
	# Provisional can be used with warnings
	if confidence == CONFIDENCE_PROVISIONAL:
		return {"ok": true, "confidence": confidence, 
			"category": classify_category(entry.get("semantics", [])),
			"warning": "provisional_semantics"}
	
	return {"ok": false, "reason": "unsupported_confidence"}
