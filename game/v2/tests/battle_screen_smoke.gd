extends SceneTree
## V2.12D.2 battle SCREEN smoke test (headless).
##
## Regression guard for the "gray battle screen" failure: the battle
## screen script must compile, instantiate, mount its presenter and
## start a real battle — and every shipped screen script must at
## least load (a parse error in any screen silently blanks the
## viewport because goto_screen fails before mounting).
##
## Run: godot --headless --path game -s res://v2/tests/battle_screen_smoke.gd

var _failures := 0
var _checks := 0

const SCEN_DIR := "res://v2/tests/fixtures/battle_scenarios"
const ENGINE_FIXTURE := "res://v2/tests/fixtures/combat_engine"
const SCREENS_DIR := "res://v2/screens"


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, name: String) -> void:
	_checks += 1
	if cond:
		print("PASS  %s" % name)
	else:
		_failures += 1
		printerr("FAIL  %s" % name)


func _run() -> void:
	await process_frame
	_test_all_screen_scripts_load()
	await _test_battle_screen_battle()
	print("----")
	print("battle_screen_smoke: %d checks, %d failures"
		% [_checks, _failures])
	quit(1 if _failures > 0 else 0)


## Every *_screen.gd must parse+compile — catches enum/typo
## regressions like PRESET_BOTTOM_CENTER that only appear when the
## screen is actually routed to.
func _test_all_screen_scripts_load() -> void:
	var d := DirAccess.open(SCREENS_DIR)
	_check(d != null, "screens dir opens")
	if d == null:
		return
	var loaded := 0
	var bad: Array = []
	for fn in d.get_files():
		if not fn.ends_with("_screen.gd"):
			continue
		var path := SCREENS_DIR.path_join(fn)
		var scr = load(path)
		if scr == null:
			bad.append(fn)
			continue
		loaded += 1
	_check(loaded > 0, "screen scripts discovered (%d)" % loaded)
	_check(bad.is_empty(), "all screen scripts load %s" % str(bad))


func _test_battle_screen_battle() -> void:
	var scr = load("res://v2/screens/battle_screen.gd")
	_check(scr != null, "battle_screen.gd loads")
	if scr == null:
		return
	var screen: Control = scr.new()
	root.add_child(screen)
	await process_frame
	await process_frame
	_check(screen.presenter == null, "presenter lazy until battle")

	# drive the real entry path with a synthetic-fixture scenario;
	# inject the fixture adapter (screen reuses a preset _adapter)
	var path := ProjectSettings.globalize_path(SCEN_DIR) \
		.path_join("synthetic_basic.json")
	_check(FileAccess.file_exists(path), "fixture scenario exists")
	screen._adapter = V2CombatDataAdapter.new(
		ProjectSettings.globalize_path(ENGINE_FIXTURE))
	screen._auto_mode = true
	screen._start_path(path)
	await process_frame
	await process_frame

	_check(screen.presenter != null, "presenter created")
	if screen.presenter == null:
		screen.queue_free()
		return
	var p = screen.presenter
	_check(p.state != null, "battle state initialized")
	_check(p.adapter != null and p.adapter.is_ready(),
		"combat adapter ready")
	_check(p.bg_rect != null and p.bg_rect.texture != null,
		"background texture loaded")
	_check(not p._views.is_empty(), "actor views created")
	_check(p.actor_layer != null and p.actor_layer.visible,
		"actor layer visible")
	# every actor view must have a valid anim view child
	var anims_ok := true
	for v in p._views.values():
		if v.anim == null:
			anims_ok = false
	_check(anims_ok, "all actor views have V2AnimView")
	# let the battle run a few frames — must not error or stall
	for i in 30:
		await process_frame
	_check(p.state != null, "battle still alive after 30 frames")
	screen.queue_free()
	await process_frame
