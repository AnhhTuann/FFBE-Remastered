class_name V2Diagnostics
extends RefCounted
## V2 diagnostic logging: ring buffer + optional file mirror.
## Fail-soft: logging never crashes the game.

const MAX_ENTRIES := 400

var entries: Array[String] = []
var log_path := "user://v2/diagnostics.log"


func _init(custom_path := "") -> void:
	if custom_path != "":
		log_path = custom_path


func info(msg: String, level := "INFO") -> void:
	var line := "[%s] %s: %s" % [
		Time.get_datetime_string_from_system(), level, msg]
	entries.append(line)
	if entries.size() > MAX_ENTRIES:
		entries.pop_front()
	print(line)
	var f := FileAccess.open(log_path, FileAccess.READ_WRITE)
	if f == null:
		DirAccess.make_dir_recursive_absolute(
			ProjectSettings.globalize_path("user://v2"))
		f = FileAccess.open(log_path, FileAccess.WRITE)
	if f:
		if f.get_length() > 2_000_000:
			f.store_string("")  # truncate oversized log
		else:
			f.seek_end()
		f.store_line(line)
		f.close()


func warn(msg: String) -> void:
	info(msg, "WARN")


func error(msg: String) -> void:
	info(msg, "ERROR")


func recent(n := 50) -> Array[String]:
	return entries.slice(maxi(0, entries.size() - n))
