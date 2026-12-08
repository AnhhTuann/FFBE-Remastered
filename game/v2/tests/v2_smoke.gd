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
		{"id": "p", "rights": {"owner": "project_owned"}}, true)
	_check(own.get("allowed", false),
		"project-owned allowed in trusted dir")
	var own_bad = V2.authorization.check(
		{"id": "p", "rights": {"owner": "project_owned"}}, false)
	_check(not own_bad.get("allowed", true),
		"project-owned outside trusted dir rejected")

	# --- authorization contract v1 (synthetic fixtures) ---
	# Mirrors data/canonical/fixtures/authorizations_synthetic.json.
	# Only grants[permission] == "authorized" on an unexpired, well-formed
	# dict entry authorizes; everything else fails closed.
	var saved_grants: Array = V2.authorization.grants.duplicate(true)
	V2.authorization.grants = [
		{"id": "syn-ok", "pack_id": "syn_pack_ok",
		 "grants": {"runtime_usage": "authorized"}},
		{"id": "syn-blocked", "pack_id": "syn_pack_blocked",
		 "grants": {"runtime_usage": "blocked"}},
		{"id": "syn-expired", "pack_id": "syn_pack_expired",
		 "grants": {"runtime_usage": "authorized"},
		 "expires": "2000-01-01"},
		{"id": "syn-future", "pack_id": "syn_pack_future",
		 "grants": {"runtime_usage": "authorized"},
		 "expires": "2999-01-01"},
		{"id": "syn-list", "pack_id": "syn_pack_list",
		 "grants": ["runtime_usage"]},
		{"id": "syn-flat", "pack_id": "syn_pack_flat",
		 "runtime_usage": "authorized"},
		"not-a-dict",
	]
	var _ext := func(id: String) -> Dictionary:
		return {"id": id, "rights": {"owner": "external"}}
	_check(V2.authorization.check(_ext.call("syn_pack_ok")).get("allowed", false),
		"dict grant runtime_usage=authorized allowed (pack_id match)")
	_check(V2.authorization.check(
		{"id": "syn-ok", "rights": {"owner": "external"}}).get("allowed", false),
		"dict grant allowed (id match)")
	_check(V2.authorization.check(
		{"id": "syn_pack_future",
		 "rights": {"owner": "external"}}).get("allowed", false),
		"unexpired grant allowed")
	_check(not V2.authorization.check(_ext.call("syn_pack_blocked")).get("allowed", true),
		"blocked grant value rejected")
	_check(not V2.authorization.check(_ext.call("syn_pack_expired")).get("allowed", true),
		"expired grant rejected")
	_check(not V2.authorization.check(_ext.call("syn_pack_list")).get("allowed", true),
		"list-form grants malformed -> rejected")
	_check(not V2.authorization.check(_ext.call("syn_pack_flat")).get("allowed", true),
		"flat self-declared grant key -> rejected")
	# self-declared pack rights never substitute for a registry grant
	V2.authorization.grants = []
	var self_declared = V2.authorization.check(
		{"id": "syn_pack_ok",
		 "rights": {"owner": "external", "runtime_usage": "authorized"}},
		false)
	_check(not self_declared.get("allowed", true),
		"self-declared pack rights cannot authorize")
	V2.authorization.grants = saved_grants

	# --- content repository ---
	_check(V2.content.pack_ids().has("ffbe-v2-synthetic-demo"),
		"synthetic pack registered")
	var q = V2.content.query("unit", 0, 10)
	_check(int(q.get("total", 0)) == 2, "unit query total=2")
	var rec = V2.content.get_record(
		"ffbe-v2-synthetic-demo", "unit", "unit:CUSTOM:ember")
	_check(rec != null and str(rec.get("name")) == "Ember Vanguard",
		"canonical record lookup")
	_check(V2.content.get_record(
		"ffbe-v2-synthetic-demo", "unitform",
		"unitform:CUSTOM:ember@7") != null,
		"unitform section indexed")
	_check(V2.content.get_record(
		"ffbe-v2-synthetic-demo", "unit", "syn_unit_ember") == null,
		"legacy id rejected")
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
		and V2.current_screen.has_method("screen_id")
		and V2.current_screen.screen_id() == "title",
		"title screen mounted")
	V2.goto_screen("res://v2/screens/home_screen.gd", "home")
	await process_frame
	_check(V2.current_screen != null, "home screen mounted")
	V2.goto_screen("res://v2/screens/settings_screen.gd", "settings")
	await process_frame
	_check(V2.current_screen != null, "settings screen mounted")
	V2.back()
	await process_frame
	_check(V2.current_screen != null
		and V2.current_screen.has_method("screen_id")
		and V2.current_screen.screen_id() == "home",
		"back() returns home")

	# --- V2.10 character domain ---
	V2.session.new_game(9)
	var ember = V2.characters.grant_unit("unit:CUSTOM:ember")
	_check(not ember.is_empty(), "grant_unit returns instance")
	var dawn = V2.characters.grant_unit("unit:CUSTOM:dawn")
	var defs = V2.characters.unit_definitions()
	_check(defs.size() == 2, "encyclopedia definitions=2")
	var forms = V2.characters.forms_for("unit:CUSTOM:ember")
	_check(forms.size() == 2, "ember has 2 forms")
	var stats = V2.characters.display_stats(forms[1], 50)
	_check(int(stats.get("hp", 0)) == 3400 + 70 * 49
		and int(stats.get("mp", 0)) == 96 + 3 * 49,
		"display_stats base+growth Lv50")
	var iid1 := str(ember["instance_id"])
	var iid2 := str(dawn["instance_id"])
	_check(V2.characters.assign_to_party(iid1, 0), "party assign slot0")
	_check(V2.characters.assign_to_party(iid2, 1), "party assign slot1")
	_check(not V2.characters.assign_to_party(iid1, 2),
		"duplicate instance rejected in party")
	_check(V2.characters.party_valid(), "party_valid")
	_check(V2.characters.set_leader(1), "set leader slot1")
	_check(V2.characters.party()["leader"] == 1, "leader persisted")
	V2.characters.set_form(iid1, "unitform:CUSTOM:ember@7")
	_check(str(V2.characters.instance(iid1)["form_id"])
		== "unitform:CUSTOM:ember@7", "form switch valid")
	_check(not V2.characters.set_form(iid1, "unitform:CUSTOM:dawn@4"),
		"cross-unit form rejected")
	_check(V2.characters.remove_instance(iid2), "remove instance")
	_check(V2.characters.party()["slots"][1] == "",
		"party slot cleared on remove")
	# save roundtrip with owned+party
	V2.persist_session()
	var sv = V2.saves.read_slot(9)
	_check(sv != null and (sv["player"].get("owned", []) as Array).size() == 1,
		"session persists owned instances")
	V2.saves.delete_slot(9)
	V2.session.new_game(10)  # reset for screen checks

	# --- V2.11 animation view ---
	var av := V2AnimView.new()
	av.clip_dir = "res://v2/data/synthetic_pack/anim/ember"
	get_root().add_child(av)
	_check(av.has_clip(&"idle"), "anim clip idle loads")
	_check(av.play(&"idle"), "anim play idle")
	_check(av.play(&"attack"), "anim play attack")
	_check(not av.play(&"nonexistent_state"),
		"missing anim falls back")
	av.set_speed(2.0)
	av.step_frame(1)
	# V2.11.1: a missing clip enters an explicit fallback state — the
	# previous playback must NOT silently stay active
	_check(av.current_state() == &"nonexistent_state"
		and not av.is_playing(),
		"missing anim -> explicit fallback, no stale playback")
	av.queue_free()
	# canonical region whitelist
	_check(V2CharacterService.valid_canonical("unit:GL:1@x"),
		"canonical GL id valid")
	_check(not V2CharacterService.valid_canonical("unit:XX:1@x"),
		"unknown region rejected")

	# --- characters screen mounts ---
	V2.goto_screen("res://v2/screens/characters_screen.gd", "characters")
	await process_frame
	_check(V2.current_screen != null
		and V2.current_screen.has_method("screen_id")
		and V2.current_screen.screen_id() == "characters",
		"characters screen mounts")

	print("=== V2 SMOKE: %s (%d failures) ===" % [
		"PASS" if _failures == 0 else "FAIL", _failures])
	quit(1 if _failures > 0 else 0)
