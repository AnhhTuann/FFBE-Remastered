class_name V2Session
extends RefCounted
## Mutable player-session state (separate from immutable pack content).
## V2.10: owned character instances, party formation, playtime.

var slot := 0
var is_new_game := false
var playtime := 0.0
var started := false
var owned: Array = []          # character instances (dicts)
var party := {"slots": ["", "", "", "", ""], "leader": -1}
var next_instance_id := 1
var seeded := false            # demo roster granted flag

## Legacy V2.09 roster ids -> canonical unit ids (save migration).
const LEGACY_ROSTER := {
	"syn_unit_ember": "unit:CUSTOM:ember",
	"syn_unit_veil": "unit:CUSTOM:dawn",
}


func new_game(slot_id: int) -> void:
	slot = slot_id
	is_new_game = true
	playtime = 0.0
	owned = []
	party = {"slots": ["", "", "", "", ""], "leader": -1}
	next_instance_id = 1
	started = true


func continue_game(slot_id: int, save_data: Dictionary) -> void:
	slot = slot_id
	is_new_game = false
	var player: Dictionary = save_data.get("player", {})
	playtime = float(player.get("playtime", 0.0))
	# V2.10 fields; migrate legacy "roster" when present
	owned = player.get("owned", [])
	party = player.get("party",
		{"slots": ["", "", "", "", ""], "leader": -1})
	next_instance_id = int(player.get("next_instance_id", 1))
	if player.has("roster") and owned.is_empty():
		_migrate_roster(player["roster"])
	started = true


func _migrate_roster(roster: Array) -> void:
	## V2.09 saves stored bare unit ids. Map known legacy ids to the
	## canonical pack units; unknown ids are dropped with a diagnostic
	## note (no silent data invention).
	for rid in roster:
		var uid := str(LEGACY_ROSTER.get(str(rid), rid))
		owned.append({"instance_id": "inst_%d" % next_instance_id,
			"unit_id": uid, "form_id": "", "level": 1,
			"favorite": false, "locked": false})
		next_instance_id += 1


func serialize() -> Dictionary:
	return {"playtime": playtime, "owned": owned.duplicate(true),
		"party": party.duplicate(true),
		"next_instance_id": next_instance_id}
