class_name V2Authorization
extends RefCounted
## V2 authorization service — fail-closed rights enforcement.
## Registry contract v1 (shared with tools/data_architecture/packs.py):
##   data/canonical/authorizations.json -> {"authorizations": [
##     {"id"|"reference": ..., "grants": {"runtime_usage": ...}}]}
## Project-owned packs are only auto-authorized inside the trusted
## built-in pack directory; everywhere else a registry grant is required.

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
		# contract v1: "authorizations"; tolerate legacy "grants" array
		grants = parsed.get("authorizations",
			parsed.get("grants", []))
	elif parsed is Array:
		grants = parsed


func _grant_for(pack_id: String) -> Dictionary:
	for g in grants:
		if not (g is Dictionary):
			continue
		var gid := str(g.get("id", g.get("reference", g.get("pack", ""))))
		if gid == pack_id:
			return g
	return {}


func _usage_of(grant: Dictionary) -> String:
	## grants may be a nested dict (contract v1) or flat keys.
	var g = grant.get("grants", grant)
	if g is Dictionary:
		return str(g.get("runtime_usage", "BLOCKED"))
	return "BLOCKED"


func check(pack_meta: Dictionary, trusted_dir := false) -> Dictionary:
	## Returns {allowed: bool, runtime_usage: String, reason: String}
	var rights: Dictionary = pack_meta.get("rights", {})
	var owner := str(rights.get("owner", ""))
	var pack_id := str(pack_meta.get("id", ""))
	if owner == PROJECT_OWNED:
		if trusted_dir:
			return {"allowed": true, "runtime_usage": "authorized",
				"reason": "project-owned content in trusted pack dir"}
		return {"allowed": false, "runtime_usage": "BLOCKED",
			"reason": "project_owned outside trusted pack directory"}
	var grant := _grant_for(pack_id)
	if grant.is_empty():
		return {"allowed": false, "runtime_usage": "BLOCKED",
			"reason": "no authorization grant for pack '%s'" % pack_id}
	var usage := _usage_of(grant)
	if usage != "authorized":
		return {"allowed": false, "runtime_usage": usage,
			"reason": "grant exists but runtime_usage=%s" % usage}
	return {"allowed": true, "runtime_usage": "authorized",
		"reason": "authorized by registry grant"}
