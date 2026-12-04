extends SceneTree
## V2 headless smoke test: services, routing, saves, content, rights.
## Run: godot --headless --path game -s res://v2/tests/v2_smoke.gd

var _failures := 0
var V2 = null


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, name: String) -> void:
	if cond:
		print("PASS  %s" % name)
	else:
		_failures += 1
		printerr("FAIL  %s" % name)


func _run() -> void:
	await process_frame
	V2 = get_root().get_node_or_null("V2")
	_check(V2 != null, "V2 autoload present")
	_check(V2.diagnostics != null, "diagnostics service")
	_check(V2.settings != null, "settings service")
	_check(V2.saves != null, "save repository")
	_check(V2.authorization != null, "authorization service")
	_check(V2.content != null, "content repository")
	_check(V2.session != null, "game session")

	# --- settings roundtrip ---
	V2.settings.set_value(["display", "ui_scale"], 1.25)
	V2.settings.set_value(["audio", "master"], 0.5)
	_check(V2.settings.save_settings(), "settings save")
	var fresh := V2Settings.new()
	_check(is_equal_approx(
		float(fresh.get_value(["display", "ui_scale"], 0.0)), 1.25),
		"settings persist ui_scale")
	_check(is_equal_approx(
		float(fresh.get_value(["audio", "master"], 0.0)), 0.5),
		"settings persist master volume")

	# --- save repository ---
	_check(V2.saves.MAX_SLOTS >= 1, "save slots defined")
	_check(not V2.saves.slot_exists(5), "slot 5 initially empty")
	V2.session.new_game(2)
	V2.session.playtime = 12.5
	_check(V2.saves.write_slot(2, V2.session.serialize(), "Test"),
		"save slot write")
	var rd = V2.saves.read_slot(2)
	_check(rd != null and int(rd.get("version", -1)) == 1,
		"save slot read+version")
	_check(V2.saves.has_any_valid(), "has_any_valid true")
	# corrupt save handling
	var bad_path := "user://v2/saves/slot_3.json"
	DirAccess.make_dir_recursive_absolute(
		ProjectSettings.globalize_path("user://v2/saves"))
	var bf := FileAccess.open(bad_path, FileAccess.WRITE)
	bf.store_string("{not json")
	bf.close()
	_check(V2.saves.read_slot(3) == null, "corrupt save rejected")
	V2.saves.delete_slot(2)
	V2.saves.delete_slot(3)

	# --- authorization fail-closed ---
	var verdict = V2.authorization.check(
		{"id": "third-party-x", "rights": {"owner": "external"}})
	_check(not verdict.get("allowed", true),
		"unauthorized pack rejected")
	_check(verdict.get("runtime_usage") == "BLOCKED",
		"runtime_usage BLOCKED without grant")
	var own = V2.authorization.check(
		{"id": "p", "rights": {"owner": "project_owned"}})
	_check(own.get("allowed", false), "project-owned allowed")

	# --- content repository ---
	_check(V2.content.pack_ids().has("ffbe-v2-synthetic-demo"),
		"synthetic pack registered")
	var q = V2.content.query("unit", 0, 10)
	_check(int(q.get("total", 0)) == 2, "unit query total=2")
	var rec = V2.content.get_record(
		"ffbe-v2-synthetic-demo", "unit", "syn_unit_ember")
	_check(rec != null and str(rec.get("name")) == "Ember Vanguard",
		"canonical record lookup")
	var q2 = V2.content.query("unit", 0, 1)
	_check((q2.get("items", []) as Array).size() == 1,
		"pagination page_size=1")

	# --- router ---
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.name = "ScreenRoot"
	get_root().add_child(root)
	V2.set_screen_root(root)
	V2.goto_screen("res://v2/screens/title_screen.gd", "title")
	await process_frame
	_check(V2.current_screen != null
		and V2.current_screen.name != "", "title screen mounted")
	V2.goto_screen("res://v2/screens/home_screen.gd", "home")
	await process_frame
	_check(V2.current_screen != null, "home screen mounted")
	V2.goto_screen("res://v2/screens/settings_screen.gd", "settings")
	await process_frame
	_check(V2.current_screen != null, "settings screen mounted")

	print("=== V2 SMOKE: %s (%d failures) ===" % [
		"PASS" if _failures == 0 else "FAIL", _failures])
	quit(1 if _failures > 0 else 0)
