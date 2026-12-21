class_name V2EnemyAIProfile
extends RefCounted
## Original utility weights. Absent roles are disabled.
const WEIGHTS := {
	"BASIC_OFFENSIVE":{"physical":35, "magic":35},
	"AGGRESSIVE":{"physical":70, "magic":70},
	"DEFENSIVE":{"heal":110, "guard":85, "physical":30},
	"SUPPORT":{"heal":110, "cure":155, "guard":70},
	"MAGIC_OFFENSIVE":{"magic":75},
	"BOSS_PHASED":{"physical":55, "magic":55, "guard":45, "heal":70, "status":45},
	"MIXED_TACTICAL":{"physical":45, "magic":45, "heal":90, "guard":55, "status":65, "cure":110}
}
const PHASES := [{"at":70,"weights":{"physical":75,"guard":90}},
	{"at":30,"exclusive":true,"weights":{"magic":100,"heal":120}}]

var config: Dictionary
var name: String
var phase := 0
var actions := 0
var uses := {}
var ready := {}


func configure(data: Dictionary) -> bool:
	config = data.duplicate(true)
	name = str(config.get("profile", ""))
	if not WEIGHTS.has(name) or not config.get("rules", {}) is Dictionary:
		return false
	if not config.get("phases", []) is Array or not _valid_weights(config):
		return false
	if not _percent(config.get("threshold", 60)) or not config.get("reversible", false) is bool:
		return false
	if not config.get("opening", "") is String:
		return false
	var last := 101.0
	for entry in phases():
		if not entry is Dictionary or not _valid_weights(entry):
			return false
		if not _percent(entry.get("at")) or not entry.get("exclusive", false) is bool:
			return false
		var at := float(entry.at)
		if at >= last:
			return false
		last = at
	for key in config.get("rules", {}):
		var rule = config.rules[key]
		if not rule is Dictionary or not _percent(rule.get("max_hp", 100)):
			return false
		if not rule.get("once", false) is bool:
			return false
		if not _integer(rule.get("cooldown", 0), 0) or not _integer(rule.get("min_phase", 1), 1):
			return false
	return true


func _percent(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value <= 100


func _integer(value: Variant, minimum: int) -> bool:
	return (value is int or value is float) and value >= minimum and value < 1000000 and value == int(value)


func _valid_weights(data: Dictionary) -> bool:
	if not data.get("weights", {}) is Dictionary:
		return false
	for value in data.get("weights", {}).values():
		if not _integer(value, 0):
			return false
	return true


func phases() -> Array:
	return config.get("phases", PHASES if name == "BOSS_PHASED" else [])


func update_phase(actor: V2BattleUnit) -> void:
	var next := 0
	for entry in phases():
		var limit := float(entry.at) * actor.hp_max
		if actor.hp * 100 < limit or (actor.hp * 100 == limit and not entry.get("exclusive", false)):
			next += 1
	phase = next if config.get("reversible", false) else maxi(next, phase)


func weights() -> Dictionary:
	var out: Dictionary = WEIGHTS[name].duplicate()
	out.merge(config.get("weights", {}), true)
	if phase > 0:
		out.merge(phases()[phase - 1].get("weights", {}), true)
	return out


func restriction(id: String, actor: V2BattleUnit) -> String:
	var rule: Dictionary = config.get("rules", {}).get(id, {})
	if phase + 1 < int(rule.get("min_phase", 1)):
		return "phase locked"
	if actor.hp * 100 > float(rule.get("max_hp", 100)) * actor.hp_max:
		return "HP condition"
	if rule.get("once", false) and uses.has(id):
		return "already used"
	if actions < int(ready.get(id, 0)):
		return "cooldown"
	return ""


func executed(id: String) -> void:
	actions += 1
	uses[id] = int(uses.get(id, 0)) + 1
	ready[id] = actions + int(config.get("rules", {}).get(id, {}).get("cooldown", 0))
