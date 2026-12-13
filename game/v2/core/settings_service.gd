class_name V2Settings
extends RefCounted
## V2 settings service: versioned, atomic persistence.
## Store: user://v2/settings.json — completely separate from V1 saves.

const PATH := "user://v2/settings.json"
const VERSION := 1

var data := {}


func _init() -> void:
	data = _defaults()
	load_settings()


static func _defaults() -> Dictionary:
	return {
		"version": VERSION,
		"display": {
			"resolution": "1280x720",
			"window_mode": "windowed",  # windowed|fullscreen|borderless
			"ui_scale": 1.0,
		},
		"audio": {
			"master": 1.0, "music": 0.8, "sfx": 1.0,
			"voice": 1.0, "cinematic": 1.0, "ambient": 0.8,
		},
		"game": {
			"language": "en",
			"reduced_motion": false,
		},
		"input": {},
	}


func load_settings() -> bool:
	if not FileAccess.file_exists(PATH):
		return false
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return false
	var parsed = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		return false  # corrupt -> keep defaults
	var ver: int = int(parsed.get("version", 0))
	if ver != VERSION:
		return false  # unsupported version -> defaults
	_merge(parsed)
	return true


func _merge(src: Dictionary) -> void:
	for k in src.keys():
		if data.has(k) and src[k] is Dictionary and data[k] is Dictionary:
			_merge_into(data[k], src[k])
		else:
			data[k] = src[k]


func _merge_into(dst: Dictionary, src: Dictionary) -> void:
	for k in src.keys():
		dst[k] = src[k]


func save_settings() -> bool:
	data["version"] = VERSION
	var dir := "user://v2"
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var tmp := PATH + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	return DirAccess.rename_absolute(
		ProjectSettings.globalize_path(tmp),
		ProjectSettings.globalize_path(PATH)) == OK


func get_value(path: Array, fallback = null):
	var node = data
	for k in path:
		if not (node is Dictionary) or not node.has(k):
			return fallback
		node = node[k]
	return node


func set_value(path: Array, value) -> void:
	var node = data
	for i in range(path.size() - 1):
		var k = path[i]
		if not node.has(k) or not (node[k] is Dictionary):
			node[k] = {}
		node = node[k]
	node[path[path.size() - 1]] = value


func apply_display() -> void:
	var mode: String = get_value(["display", "window_mode"], "windowed")
	var w := Window.new()
	# apply to the root window of the running scene tree when available
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	var win := tree.root
	match mode:
		"fullscreen":
			win.mode = Window.MODE_FULLSCREEN
		"borderless":
			win.mode = Window.MODE_EXCLUSIVE_FULLSCREEN
		_:
			win.mode = Window.MODE_WINDOWED
	var res: String = get_value(["display", "resolution"], "1280x720")
	var parts := res.split("x")
	if parts.size() == 2:
		win.size = Vector2i(int(parts[0]), int(parts[1]))
	win.min_size = Vector2i(1280, 720)
