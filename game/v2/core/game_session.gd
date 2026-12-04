class_name V2Session
extends RefCounted
## Mutable player-session state (separate from immutable pack content).
## Foundation only: slot binding, playtime, minimal synthetic roster.

var slot := 0
var is_new_game := false
var playtime := 0.0
var roster: Array = []        # synthetic unit ids owned
var started := false


func new_game(slot_id: int) -> void:
	slot = slot_id
	is_new_game = true
	playtime = 0.0
	roster = ["syn_unit_ember", "syn_unit_veil"]
	started = true


func continue_game(slot_id: int, save_data: Dictionary) -> void:
	slot = slot_id
	is_new_game = false
	var player: Dictionary = save_data.get("player", {})
	playtime = float(player.get("playtime", 0.0))
	roster = player.get("roster", [])
	started = true


func serialize() -> Dictionary:
	return {"playtime": playtime, "roster": roster.duplicate()}


func tick(delta: float) -> void:
	if started:
		playtime += delta
