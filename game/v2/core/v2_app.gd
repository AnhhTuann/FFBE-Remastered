extends Node
## V2 application root (autoload "V2").
## Owns all V2 services and the scene router. V1 autoloads remain for the
## archived prototype and are not used by V2 screens.

var diagnostics: V2Diagnostics
var settings: V2Settings
var saves: V2SaveRepository
var authorization: V2Authorization
var content: V2ContentRepository
var session: V2Session
var characters: V2CharacterService
var audio: V2AudioManager
var locale: V2Locale

var current_screen: Control = null
var screen_stack: Array = []      # [{scene, screen_id}] back stack
var router_args := {}
var _screens_root: Control = null


func _ready() -> void:
	diagnostics = V2Diagnostics.new("user://v2/diagnostics.log")
	settings = V2Settings.new()
	saves = V2SaveRepository.new()
	saves.diagnostics = diagnostics
	authorization = V2Authorization.new(diagnostics)
	content = V2ContentRepository.new(diagnostics, authorization)
	session = V2Session.new()
	locale = V2Locale.new(settings)
	characters = V2CharacterService.new(content, session, diagnostics)
	audio = V2AudioManager.new(settings, diagnostics)
	add_child(audio)
	_register_synthetic_pack()
	diagnostics.info("V2 services ready")


func _register_synthetic_pack() -> void:
	var pack_dir := "res://v2/data/synthetic_pack"
	if DirAccess.dir_exists_absolute(pack_dir):
		content.register_pack_dir(pack_dir)


func t(key: String) -> String:
	return locale.t(key)


func set_screen_root(root: Control) -> void:
	_screens_root = root


func goto_screen(scene_path: String, screen_id := "",
		args := {}, record_history := true) -> void:
	if _screens_root == null:
		return
	router_args = args
	diagnostics.info("nav -> %s" % (screen_id if screen_id != ""
		else scene_path))
	if record_history and current_screen != null \
			and screen_id != "":
		# remember where we came from for back()
		var cur_id := ""
		if current_screen.has_method("screen_id"):
			cur_id = str(current_screen.screen_id())
		if cur_id != "":
			screen_stack.append({"id": cur_id})
	for c in _screens_root.get_children():
		c.queue_free()
	current_screen = null
	var packed = load(scene_path)
	if packed == null:
		diagnostics.error("scene load failed: %s" % scene_path)
		return
	var inst = packed.new() if packed is GDScript else packed.instantiate()
	if inst is Control:
		inst.set_anchors_preset(Control.PRESET_FULL_RECT)
	_screens_root.add_child(inst)
	current_screen = inst
	if inst.has_method("on_enter"):
		inst.on_enter()


func back() -> void:
	if screen_stack.is_empty():
		goto_screen("res://v2/screens/home_screen.gd", "home",
			{}, false)
		return
	var prev: Dictionary = screen_stack.pop_back()
	goto_screen("res://v2/screens/%s_screen.gd" % prev["id"],
		str(prev["id"]), {}, false)


func persist_session() -> bool:
	## Writes current session state to the bound save slot, if any.
	if session == null or session.slot <= 0:
		return false
	return saves.write_slot(session.slot, session.serialize(),
		"Save %d" % session.slot)
