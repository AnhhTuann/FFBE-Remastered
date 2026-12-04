class_name V2ContentRepository
extends RefCounted
## V2 content repository: schema-validated, paginated, lazy content packs.
## Never loads the multi-million-record research dataset; only explicitly
## registered packs (project-owned synthetic + future authorized packs).
## Fail-closed: unauthorized, corrupt, duplicate or incompatible packs and
## records are rejected, not partially loaded.

const SUPPORTED_SCHEMA := 1
## Canonical identity: kind:REGION:native_id[@form]
const ID_PATTERN := "^[a-z]+:[A-Z0-9]+:[A-Za-z0-9_.-]+(@[A-Za-z0-9_.-]+)?$"
## Sections indexed per pack and their required record fields.
const SECTIONS := {
	"units": ["id", "name"],
	"unitforms": ["id", "unit"],
	"abilities": ["id", "name"],
	"equipment": ["id", "name"],
	"items": ["id", "name"],
}
## Built-in trusted pack location (project-owned content ships in the repo).
const TRUSTED_PACK_ROOT := "res://v2/data/"

var packs: Dictionary = {}        # id -> {meta, index}
var diagnostics = null
var authorization = null          # V2Authorization (required)


func _init(diag = null, auth = null) -> void:
	diagnostics = diag
	authorization = auth


func _sha256_file(path: String) -> String:
	var ctx := HashingContext.new()
	if ctx.start(HashingContext.HASH_SHA256) != OK:
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	while not f.eof_reached():
		ctx.update(f.get_buffer(1 << 20))
	return ctx.finish().hex_encode()


func _is_trusted_dir(pack_dir: String) -> bool:
	var abs := ProjectSettings.globalize_path(pack_dir)
	var root := ProjectSettings.globalize_path(TRUSTED_PACK_ROOT)
	return abs.simplify_path().begins_with(root.simplify_path())


func register_pack_dir(pack_dir: String) -> bool:
	## Loads <pack_dir>/manifest.json + pack.json. Validates schema
	## version, sha256 checksum, authorization and record integrity.
	## Returns true on success.
	if authorization == null:
		_log("pack registration refused: no authorization service")
		return false
	var mpath := pack_dir.path_join("manifest.json")
	if not FileAccess.file_exists(mpath):
		_log("pack manifest missing: %s" % mpath)
		return false
	var f := FileAccess.open(mpath, FileAccess.READ)
	var meta = JSON.parse_string(f.get_as_text()) if f else null
	if not (meta is Dictionary):
		_log("pack manifest corrupt: %s" % mpath)
		return false
	if int(meta.get("schema_version", -1)) != SUPPORTED_SCHEMA:
		_log("unsupported schema_version in %s" % pack_dir)
		return false
	var pack_id := str(meta.get("id", ""))
	if pack_id == "" or packs.has(pack_id):
		_log("pack id missing or duplicate: '%s'" % pack_id)
		return false
	# authorization gate — fail closed. project_owned is only trusted
	# inside the built-in pack directory; elsewhere it needs a grant.
	var trusted := _is_trusted_dir(pack_dir) \
		and bool(meta.get("built_in", false))
	var owner := str(meta.get("rights", {}).get("owner", ""))
	if owner == V2Authorization.PROJECT_OWNED and not trusted:
		_log("project_owned claim outside trusted dir rejected: %s"
			% pack_dir)
		return false
	var verdict: Dictionary = authorization.check(meta, trusted)
	if not verdict.get("allowed", false):
		_log("pack %s rejected: %s" % [pack_id,
			verdict.get("reason", "unauthorized")])
		return false
	# integrity: sha256 of payload is mandatory (no empty-checksum bypass)
	var ppath := pack_dir.path_join("pack.json")
	if not FileAccess.file_exists(ppath):
		_log("pack payload missing: %s" % ppath)
		return false
	var expected := str(meta.get("pack_sha256", ""))
	if expected == "" or expected.length() != 64:
		_log("pack %s rejected: pack_sha256 missing" % pack_id)
		return false
	var actual := _sha256_file(ppath)
	if actual != expected.to_lower():
		_log("pack checksum mismatch: %s" % pack_dir)
		return false
	var pf := FileAccess.open(ppath, FileAccess.READ)
	var payload = JSON.parse_string(pf.get_as_text()) if pf else null
	if not (payload is Dictionary):
		_log("pack payload corrupt: %s" % ppath)
		return false
	# validate + index records; any invalid record rejects the pack
	var index := {}
	var seen := {}
	for section in SECTIONS.keys():
		index[section] = []
		var rows = payload.get(section, [])
		if not (rows is Array):
			_log("pack %s section %s not an array" % [pack_id, section])
			return false
		for r in rows:
			if not _valid_record(section, r):
				_log("pack %s invalid %s record: %s" % [
					pack_id, section, str(r).left(120)])
				return false
			var rid := str(r["id"])
			var dkey := "%s:%s" % [section, rid]
			if seen.has(dkey):
				_log("pack %s duplicate record %s" % [pack_id, dkey])
				return false
			seen[dkey] = true
			index[section].append({"id": rid,
				"name": str(r.get("name", rid)), "_row": r})
	# cross-reference check: unitform.unit and unit.forms must resolve
	var unit_ids := {}
	for e in index["units"]:
		unit_ids[e["id"]] = true
	var form_ids := {}
	for e in index["unitforms"]:
		form_ids[e["id"]] = true
	for e in index["unitforms"]:
		if not unit_ids.has(str(e["_row"].get("unit", ""))):
			_log("pack %s unitform %s references missing unit"
				% [pack_id, e["id"]])
			return false
	for e in index["units"]:
		for fid in e["_row"].get("forms", []):
			if not form_ids.has(str(fid)):
				_log("pack %s unit %s references missing form %s"
					% [pack_id, e["id"], fid])
				return false
	packs[pack_id] = {"meta": meta, "index": index,
		"payload": payload, "dir": pack_dir, "trusted": trusted}
	_log("pack registered: %s (%d records)" % [
		pack_id, seen.size()])
	return true


func _valid_record(section: String, r) -> bool:
	if not (r is Dictionary):
		return false
	for req in SECTIONS[section]:
		if not r.has(req) or not (r[req] is String) \
				or str(r[req]) == "":
			return false
	var rid := str(r["id"])
	if section in ["units", "unitforms", "abilities", "equipment",
			"items"]:
		var re := RegEx.new()
		re.compile(ID_PATTERN)
		if re.search(rid) == null:
			return false
		# kind prefix must match section family
		var prefix := rid.split(":")[0]
		var want: String = {"units": "unit", "unitforms": "unitform",
			"abilities": "ability", "equipment": "equipment",
			"items": "item"}[section]
		if prefix != want:
			return false
	return true


func _log(msg: String) -> void:
	if diagnostics:
		diagnostics.warn(msg)


func query(entity: String, page := 0, page_size := 50,
		filter_text := "") -> Dictionary:
	page_size = clampi(page_size, 1, 200)
	## Paginated search across all registered packs.
	## Returns {items, total, page, page_size, packs}.
	var section := _section_for(entity)
	var matches := []
	for pack_id in packs.keys():
		var idx: Dictionary = packs[pack_id]["index"]
		if not idx.has(section):
			continue
		for entry in idx[section]:
			if filter_text != "":
				var hay := "%s %s" % [entry["id"], entry["name"]]
				if not hay.to_lower().contains(filter_text.to_lower()):
					continue
			matches.append({"pack": pack_id, "entity": entity,
				"row": entry["_row"]})
	var total := matches.size()
	var start := page * page_size
	var items := matches.slice(start, mini(start + page_size, total))
	return {"items": items, "total": total, "page": page,
		"page_size": page_size, "packs": packs.keys()}


static func _section_for(entity: String) -> String:
	match entity:
		"unit": return "units"
		"unitform": return "unitforms"
		"ability", "skill": return "abilities"
		"weapon", "armor", "accessory", "equipment": return "equipment"
		"item", "materia": return "items"
	return entity


func get_record(pack_id: String, entity: String, record_id: String):
	if not packs.has(pack_id):
		return null
	var section := _section_for(entity)
	for entry in packs[pack_id]["index"].get(section, []):
		if entry["id"] == record_id:
			return entry["_row"]
	return null


func find_by_id(entity: String, record_id: String):
	## Lookup across packs; returns {pack, row} or null.
	var section := _section_for(entity)
	for pack_id in packs.keys():
		for entry in packs[pack_id]["index"].get(section, []):
			if entry["id"] == record_id:
				return {"pack": pack_id, "row": entry["_row"]}
	return null


func pack_ids() -> Array:
	return packs.keys()
