class_name V2Authorization
extends RefCounted
## V2 authorization service — fail-closed rights enforcement.
## Registry contract v1 (shared with tools/data_architecture/packs.py):
##   data/canonical/authorizations.json -> {"authorizations": [
##     {"id"|"reference"|"pack_id"|"pack": <key>,
##      "grants": {"<permission>": "authorized"|...},
##      "expires": "YYYY-MM-DD" (optional),
##      "evidence": {...}}]}
## A permission is active only when grants[permission] == "authorized"
## and the entry is unexpired. Lists, flat keys, "blocked"/unknown
## values, malformed or expired entries all fail closed.
## Project-owned packs are only auto-authorized inside the trusted
## built-in pack directory; everywhere else a registry grant is required.

const PROJECT_OWNED := "project_owned"
const GRANT_KEYS := ["id", "reference", "pack_id", "pack"]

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


func _grant_keys_of(grant: Dictionary) -> Array:
	var out: Array = []
	for k in GRANT_KEYS:
		var v = grant.get(k)
		if v != null and str(v) != "":
			out.append(str(v))
	return out


func _grant_for(pack_id: String) -> Dictionary:
	for g in grants:
		if not (g is Dictionary):
			continue
		if pack_id in _grant_keys_of(g):
			return g
	return {}


func _permission_status(grant: Dictionary, permission: String) -> String:
	## Returns "authorized" only for an active grant; otherwise a
	## fail-closed status string for diagnostics.
	var g = grant.get("grants")
	if not (g is Dictionary):
		return "BLOCKED"  # missing/malformed grants container
	var value = g.get(permission)
	if value == null:
		return "BLOCKED"  # permission not granted
	if str(value) != "authorized":
		return str(value)  # e.g. "blocked", "denied", "pending"
	var expires = grant.get("expires")
	if expires != null and str(expires) != "":
		var exp := str(expires).substr(0, 10)
		if exp.length() != 10 or exp[4] != "-" or exp[7] != "-":
			return "BLOCKED"  # malformed expiry fails closed
		var d := Time.get_date_dict_from_system()
		var today := "%04d-%02d-%02d" % [d.year, d.month, d.day]
		if exp < today:
			return "expired"
	return "authorized"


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
	var usage := _permission_status(grant, "runtime_usage")
	if usage != "authorized":
		return {"allowed": false, "runtime_usage": usage,
			"reason": "grant exists but runtime_usage=%s" % usage}
	return {"allowed": true, "runtime_usage": "authorized",
		"reason": "authorized by registry grant"}
