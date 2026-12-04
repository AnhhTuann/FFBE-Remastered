class_name V2SaveRepository
extends RefCounted
## V2 save-slot repository. Store: user://v2/saves/slot_<n>.json
## Versioned, atomic writes, corrupt/missing handled gracefully.
## Completely separate from V1 SaveManager storage.

const SAVE_DIR := "user://v2/saves"
const VERSION := 1
const MAX_SLOTS := 6

var diagnostics = null  # optional V2Diagnostics


func _slot_path(slot: int) -> String:
	return "%s/slot_%d.json" % [SAVE_DIR, slot]


func _ensure_dir() -> void:
	if not DirAccess.dir_exists_absolute(SAVE_DIR):
		DirAccess.make_dir_recursive_absolute(
			ProjectSettings.globalize_path(SAVE_DIR))


func slot_exists(slot: int) -> bool:
	return FileAccess.file_exists(_slot_path(slot))


func list_slots() -> Array:
	## Returns [{slot, playtime, timestamp, label, valid}]
	_ensure_dir()
	var out := []
	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		return out
	for i in range(1, MAX_SLOTS + 1):
		var info := {"slot": i, "valid": false, "label": "",
			"playtime": 0.0, "timestamp": 0}
		if slot_exists(i):
			var data = read_slot(i)
			if data != null:
				info["valid"] = true
				info["label"] = str(data.get("label", "Save %d" % i))
				info["playtime"] = float(data.get("playtime", 0.0))
				info["timestamp"] = int(data.get("timestamp", 0))
			elif diagnostics:
				diagnostics.warn("corrupt V2 save slot %d" % i)
		out.append(info)
	return out


func has_any_valid() -> bool:
	for s in list_slots():
		if s["valid"]:
			return true
	return false


func read_slot(slot: int):
	var path := _slot_path(slot)
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var parsed = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		return null
	if int(parsed.get("version", -1)) != VERSION:
		return null
	if not parsed.has("player") or not (parsed["player"] is Dictionary):
		return null
	return parsed


func write_slot(slot: int, player_state: Dictionary,
		label := "") -> bool:
	_ensure_dir()
	var payload := {
		"version": VERSION,
		"slot": slot,
		"label": label if label != "" else "Save %d" % slot,
		"timestamp": int(Time.get_unix_time_from_system()),
		"playtime": float(player_state.get("playtime", 0.0)),
		"player": player_state,
	}
	var tmp := _slot_path(slot) + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(payload))
	f.close()
	return DirAccess.rename_absolute(
		ProjectSettings.globalize_path(tmp),
		ProjectSettings.globalize_path(_slot_path(slot))) == OK


func delete_slot(slot: int) -> bool:
	var path := ProjectSettings.globalize_path(_slot_path(slot))
	if not FileAccess.file_exists(_slot_path(slot)):
		return false
	return DirAccess.remove_absolute(path) == OK
