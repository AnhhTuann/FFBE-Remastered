class_name V2Audio
extends RefCounted
## V2 audio foundation: bus volumes driven by V2Settings.
## No audio assets yet — structure only, fail-soft.

var settings = null


func _init(s = null) -> void:
	settings = s
	_apply_volumes()


func _ensure_buses() -> void:
	for bus_name in ["Music", "SFX", "UI"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")


func _apply_volumes() -> void:
	if settings == null:
		return
	_ensure_buses()
	var master := float(settings.get_value(["audio", "master"], 1.0))
	AudioServer.set_bus_volume_db(0,
		linear_to_db(maxf(master, 0.0001)))
	for pair in [["Music", "music"], ["SFX", "sfx"], ["UI", "sfx"]]:
		var idx := AudioServer.get_bus_index(pair[0])
		if idx >= 0:
			var v := float(settings.get_value(
				["audio", pair[1]], 1.0)) * master
			AudioServer.set_bus_volume_db(idx,
				linear_to_db(maxf(v, 0.0001)))


func refresh() -> void:
	_apply_volumes()
