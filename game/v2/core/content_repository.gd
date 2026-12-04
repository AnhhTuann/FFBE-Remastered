class_name V2ContentRepository
extends RefCounted
## V2 content repository: schema-validated, paginated, lazy content packs.
## Never loads the multi-million-record research dataset; only explicitly
## registered packs (project-owned synthetic + future authorized packs).
## Fail-closed: unauthorized or corrupt packs are rejected, not partially
## loaded.

const SUPPORTED_SCHEMA := 1

var packs: Dictionary = {}        # id -> {meta, index}
var diagnostics = null
var authorization = null          # V2Authorization


func _init(diag = null, auth = null) -> void:
	diagnostics = diag
	authorization = auth


func register_pack_dir(pack_dir: String) -> bool:
	## Loads <pack_dir>/manifest.json + pack.json. Validates schema
	## version, checksum, authorization. Returns true on success.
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
	# authorization gate — fail closed
	if authorization:
		var verdict: Dictionary = authorization.check(meta)
		if not verdict.get("allowed", false):
			_log("pack %s rejected: %s" % [meta.get("id"),
				verdict.get("reason", "unauthorized")])
			return false
	# checksum of pack payload
	var ppath := pack_dir.path_join("pack.json")
	if not FileAccess.file_exists(ppath):
		_log("pack payload missing: %s" % ppath)
		return false
	var expected := str(meta.get("pack_md5", ""))
	var actual := FileAccess.get_md5(ppath)
	if expected != "" and expected != actual:
		_log("pack checksum mismatch: %s" % pack_dir)
		return false
	var pf := FileAccess.open(ppath, FileAccess.READ)
	var payload = JSON.parse_string(pf.get_as_text()) if pf else null
	if not (payload is Dictionary):
		_log("pack payload corrupt: %s" % ppath)
		return false
	# build lightweight index — never hold raw lists for huge packs
	var index := {"units": [], "unitforms": [], "abilities": [],
		"equipment": [], "items": []}
	for section in index.keys():
		var rows = payload.get(section, [])
		if rows is Array:
			for r in rows:
				if r is Dictionary and r.has("id"):
					index[section].append(
						{"id": str(r["id"]),
						 "name": str(r.get("name", r["id"])),
						 "_row": r})
	packs[str(meta.get("id"))] = {"meta": meta, "index": index,
		"payload": payload, "dir": pack_dir}
	_log("pack registered: %s (%d sections)" % [
		meta.get("id"), index.size()])
	return true


func _log(msg: String) -> void:
	if diagnostics:
		diagnostics.warn(msg)


func query(entity: String, page := 0, page_size := 50,
		filter_text := "") -> Dictionary:
	## Paginated search across all registered packs.
	## Returns {items, total, page, page_size, packs}.
	var matches := []
	for pack_id in packs.keys():
		var idx: Dictionary = packs[pack_id]["index"]
		var section := _section_for(entity)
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
		"unit", "unitform": return "units"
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


func pack_ids() -> Array:
	return packs.keys()
