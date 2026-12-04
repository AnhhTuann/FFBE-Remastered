class_name V2CharacterService
extends RefCounted
## Character domain: immutable definitions (content packs) vs owned
## instances (session state). Canonical ids: kind:REGION:native_id[@form].
## GL and JP identities are never merged. Stats contract: HP MP ATK DEF
## MAG SPR — base/growth/displayed kept distinct; displayed == base until
## progression modifiers exist (provisional, no invented formulas).

const CORE_STATS := ["hp", "mp", "atk", "def", "mag", "spr"]
const PARTY_SIZE := 5
const KNOWN_REGIONS := ["GL", "JP", "UNKNOWN", "CUSTOM"]

var content = null      # V2ContentRepository
var session = null      # V2Session
var diagnostics = null


func _init(content_repo = null, sess = null, diag = null) -> void:
	content = content_repo
	session = sess
	diagnostics = diag


static func parse_canonical(id: String) -> Dictionary:
	## "unit:GL:100000102@base" -> {kind, region, native, form}
	var parts := id.split(":", false, 3)
	if parts.size() < 3:
		return {}
	var native_form := parts[2].split("@", true, 1)
	return {"kind": parts[0], "region": parts[1],
		"native": native_form[0],
		"form": native_form[1] if native_form.size() == 2 else ""}


static func valid_canonical(id: String) -> bool:
	var p := parse_canonical(id)
	return not p.is_empty() and p["kind"] != "" \
		and KNOWN_REGIONS.has(p["region"]) \
		and p["native"] != ""


# ---------------- definitions ----------------

func unit_definitions(filter_text := "", region := "",
		rarity := -1, role := "", element := "") -> Array:
	## Encyclopedia query over registered packs. Returns rows (defs).
	var out := []
	var res: Dictionary = content.query("unit", 0, 100000, filter_text)
	for item in res["items"]:
		var u: Dictionary = item["row"]
		if region != "" and str(u.get("region", "")) != region:
			continue
		if rarity >= 0 and int(u.get("rarity", 0)) != rarity:
			continue
		if role != "" and not (u.get("roles", []) as Array).has(role):
			continue
		if element != "" and str(u.get("element", "")) != element:
			continue
		out.append(u)
	out.sort_custom(func(a, b): return str(a.get("name", "")) \
		< str(b.get("name", "")))
	return out


func forms_for(unit_id: String) -> Array:
	var out := []
	for fid in _unit(unit_id).get("forms", []):
		var hit = content.find_by_id("unitform", str(fid))
		if hit != null:
			out.append(hit["row"])
	return out


func form_definition(form_id: String):
	var hit = content.find_by_id("unitform", form_id)
	return hit["row"] if hit != null else null


func abilities_for(unit_id: String) -> Dictionary:
	## {active:[], magic:[], leader:[]} from unit.abilities refs.
	var groups := {"active": [], "magic": [], "heal": [],
		"leader": [], "passive": []}
	for aid in _unit(unit_id).get("abilities", []):
		var hit = content.find_by_id("ability", str(aid))
		if hit == null:
			continue
		var a: Dictionary = hit["row"]
		var t := str(a.get("type", "active"))
		if groups.has(t):
			groups[t].append(a)
		else:
			groups["active"].append(a)
	return groups


func _unit(unit_id: String) -> Dictionary:
	var hit = content.find_by_id("unit", unit_id)
	return hit["row"] if hit != null else {}


func display_stats(form_row: Dictionary, level := 1) -> Dictionary:
	## Displayed stats = base + growth*(level-1). Provisional linear model,
	## clearly project-defined; original formulas not claimed.
	var base: Dictionary = form_row.get("stats", {})
	var growth: Dictionary = form_row.get("growth", {})
	var out := {}
	for k in CORE_STATS:
		out[k] = int(base.get(k, 0)) \
			+ int(growth.get(k, 0)) * maxi(level - 1, 0)
	return out


# ---------------- owned instances ----------------

func grant_unit(unit_id: String, form_id := "") -> Dictionary:
	## Adds an owned instance (duplicates allowed as separate instances).
	if session == null:
		return {}
	if _unit(unit_id).is_empty():
		return {}  # refuse to grant instances of unknown units
	var forms := forms_for(unit_id)
	if form_id == "" and not forms.is_empty():
		form_id = str(forms[0].get("id", ""))
	if form_id != "":
		var ok := false
		for fm in forms:
			if str(fm.get("id")) == form_id:
				ok = true
		if not ok:
			return {}  # form must belong to this unit
	var inst := {
		"instance_id": "inst_%d" % session.next_instance_id,
		"unit_id": unit_id,
		"form_id": form_id,
		"level": 1,
		"favorite": false,
		"locked": false,
	}
	session.next_instance_id += 1
	session.owned.append(inst)
	return inst


func collection() -> Array:
	return session.owned if session else []


func instance(instance_id: String) -> Dictionary:
	for inst in collection():
		if str(inst.get("instance_id")) == instance_id:
			return inst
	return {}


func remove_instance(instance_id: String) -> bool:
	if session == null:
		return false
	for i in session.owned.size():
		if str(session.owned[i].get("instance_id")) == instance_id:
			session.owned.remove_at(i)
			_remove_from_party(instance_id)
			return true
	return false


func set_favorite(instance_id: String, fav: bool) -> void:
	var inst := instance(instance_id)
	if not inst.is_empty():
		inst["favorite"] = fav


func set_form(instance_id: String, form_id: String) -> bool:
	var inst := instance(instance_id)
	if inst.is_empty():
		return false
	var forms := forms_for(str(inst["unit_id"]))
	for f in forms:
		if str(f.get("id")) == form_id:
			inst["form_id"] = form_id
			return true
	return false


func unit_of(inst: Dictionary) -> Dictionary:
	return _unit(str(inst.get("unit_id", "")))


func form_of(inst: Dictionary) -> Dictionary:
	var f = form_definition(str(inst.get("form_id", "")))
	return f if f is Dictionary else {}


# ---------------- party ----------------

func party() -> Dictionary:
	return session.party if session else {"slots": [], "leader": -1}


func assign_to_party(instance_id: String, slot := -1) -> bool:
	## Returns false on duplicate-instance or invalid reference.
	if session == null or instance(instance_id).is_empty():
		return false
	var slots: Array = session.party["slots"]
	if slots.has(instance_id):
		return false  # same copy cannot fill two slots
	if slot < 0 or slot >= PARTY_SIZE:
		# first empty slot
		for i in PARTY_SIZE:
			if slots[i] == "":
				slot = i
				break
		if slot < 0:
			return false
	slots[slot] = instance_id
	if int(session.party.get("leader", -1)) < 0:
		session.party["leader"] = slot
	return true


func remove_from_party(instance_id: String) -> void:
	_remove_from_party(instance_id)


func _remove_from_party(instance_id: String) -> void:
	if session == null:
		return
	var slots: Array = session.party["slots"]
	for i in slots.size():
		if slots[i] == instance_id:
			slots[i] = ""
	var leader := int(session.party.get("leader", -1))
	if leader >= 0 and slots[leader] == "":
		var new_leader := -1
		for i in slots.size():
			if slots[i] != "":
				new_leader = i
				break
		session.party["leader"] = new_leader


func set_leader(slot: int) -> bool:
	if session == null or slot < 0 or slot >= PARTY_SIZE:
		return false
	if str(session.party["slots"][slot]) == "":
		return false
	session.party["leader"] = slot
	return true


func party_valid() -> bool:
	if session == null:
		return false
	var slots: Array = session.party["slots"]
	if slots.size() != PARTY_SIZE:
		return false
	var leader := int(session.party.get("leader", -1))
	if leader != -1 and (leader < 0 or leader >= PARTY_SIZE
			or str(slots[leader]) == ""):
		return false
	var seen := {}
	for sid in slots:
		if sid == "":
			continue
		if seen.has(sid) or instance(str(sid)).is_empty():
			return false
		seen[sid] = true
	return true
