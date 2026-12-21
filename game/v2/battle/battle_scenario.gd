class_name V2BattleScenario
extends RefCounted
## Battle scenario loader (V2.12B).
##
## Schema "ffbe-battle-scenario/1":
## {
##   "schema": "ffbe-battle-scenario/1",
##   "id": "...", "region": "GL",
##   "ruleset": "ffbe-provisional-1",
##   "seed": 12345, "max_turns": 100,
##   "allies": [{
##     "kind": "unitform", "id": "unitform:GL:...@base",
##     "level": 100,
##     "abilities": ["ability:GL:...@base"],   # explicit loadout —
##       # unit->ability learnset linkage is research-class data,
##       # scenarios declare the loadout (documented limitation)
##     "stats": {"hp":..,"mp":..,"atk":..,...}, # optional override
##     "element": "fire"                        # optional override
##   }],
##   "enemies": [{
##     "kind": "enemy", "id": "enemy:GL:...@base",
##     "level": 1,
##     "stats": {...},        # REQUIRED — enemy stats are
##       # encounter-scoped in source data (no canonical enemy stat
##       # table exists); scenario supplies them, labeled encounter
##       # data, not canonical unit stats
##     "element": "fire",
##     "abilities": ["ability:GL:..."],        # optional
##     "ai": "attack" | "cycle" | {"profile":"BOSS_PHASED","phases":[{"at":70},{"at":30}]}
##   }],
##   "commands": [ ... ]      # optional ally command script:
##     # {"actor_uid"|"actor_index","type":"attack"|"ability",
##     #  "ability_id","target_uid"|"target_index","side","area"}
## }
##
## "commands" entries without actor match apply in order to each
## ally unit per round (round-robin). Missing commands default to
## "attack".

const SCHEMA := "ffbe-battle-scenario/1"

var data := {}
var path := ""
var errors: Array = []


static func load(path: String) -> V2BattleScenario:
	var sc := V2BattleScenario.new()
	sc.path = path
	if not FileAccess.file_exists(path):
		sc.errors.append("scenario file not found: %s" % path)
		return sc
	var f := FileAccess.open(path, FileAccess.READ)
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		sc.errors.append("scenario JSON malformed: %s" % path)
		return sc
	if parsed.get("schema") != SCHEMA:
		sc.errors.append("unsupported schema '%s' (want %s)"
			% [str(parsed.get("schema")), SCHEMA])
		return sc
	for key in ["allies", "enemies"]:
		if not parsed.get(key) is Array \
				or parsed[key].is_empty():
			sc.errors.append("scenario missing/empty '%s'" % key)
	sc.data = parsed
	return sc


func is_valid() -> bool:
	return errors.is_empty()


func region() -> String:
	return str(data.get("region", "GL"))


func ruleset() -> String:
	return str(data.get("ruleset", "ffbe-provisional-1"))


func battle_seed() -> int:
	return int(data.get("seed", 0))


func max_turns() -> int:
	return int(data.get("max_turns", 0))


func allies() -> Array:
	return data.get("allies", [])


func enemies() -> Array:
	return data.get("enemies", [])


func commands() -> Array:
	return data.get("commands", [])


## Optional battle background key/stem ("battle_bg_0001_01" or
## "battlebg:battle_bg_0001_01"). Presentation-only hint — no combat
## semantics. Empty = presenter default.
func battle_bg() -> String:
	return str(data.get("battle_bg", ""))


func describe() -> Dictionary:
	return {"id": data.get("id", ""), "region": region(),
		"ruleset": ruleset(), "seed": battle_seed(),
		"allies": allies().size(), "enemies": enemies().size(),
		"commands": commands().size()}
