class_name V2Authorization
extends RefCounted
## V2 authorization service — fail-closed rights enforcement.
## Independent registry: data/canonical/authorizations.json (project file).
## Project-owned synthetic packs carry rights.owner="project" and are the
## only content allowed in normal game scenes until grants exist.

const PROJECT_OWNED := "project_owned"

var grants: Array = []
var diagnostics = null


func _init(diag = null) -> void:
	diagnostics = diag
	_load_registry()


func _load_registry() -> void:
	var path := ProjectSettings.globalize_path("res://") \
		.path_join("../data/canonical/authorizations.json")
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		grants = parsed.get("grants", [])
	elif parsed is Array:
		grants = parsed


func _grant_for(pack_id: String) -> Dictionary:
	for g in grants:
		if g is Dictionary and str(g.get("pack", g.get("id", ""))) == pack_id:
			return g
	return {}


func check(pack_meta: Dictionary) -> Dictionary:
	## Returns {allowed: bool, runtime_usage: String, reason: String}
	var owner := str(pack_meta.get("rights", {}).get("owner", ""))
	var pack_id := str(pack_meta.get("id", ""))
	if owner == PROJECT_OWNED:
		return {"allowed": true, "runtime_usage": "authorized",
			"reason": "project-owned synthetic content"}
	var grant := _grant_for(pack_id)
	if grant.is_empty():
		return {"allowed": false, "runtime_usage": "BLOCKED",
			"reason": "no authorization grant for pack '%s'" % pack_id}
	var usage := str(grant.get("runtime_usage", "BLOCKED"))
	if usage != "authorized":
		return {"allowed": false, "runtime_usage": usage,
			"reason": "grant exists but runtime_usage=%s" % usage}
	return {"allowed": true, "runtime_usage": "authorized",
		"reason": "authorized by grant"}
