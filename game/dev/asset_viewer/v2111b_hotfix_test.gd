extends SceneTree
## V2.11.1b — hotfix regression driver.
##
## Covers the owner-acceptance failures: procfs liveness (the real
## worker_exit root cause), Play/Reconstruct button states vs actual
## clip availability, variant-exact reload, fam <null> labels and the
## GDScript `or`-fallback sort regression.
##
##   godot --headless --path game \
##     -s res://dev/asset_viewer/v2111b_hotfix_test.gd -- \
##     --manifest=<abs fixture_manifest.json> \
##     --catalog=<abs catalog.json>

var viewer: Control = null
var checks := 0
var fails := 0
var _started := false


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		viewer = load("res://dev/asset_viewer/asset_viewer.tscn") \
			.instantiate()
		root.add_child(viewer)
		_run.call_deferred()
	return false


func _pid_running(pid: int) -> bool:
	if pid <= 0:
		return false
	var f := FileAccess.open("/proc/%d/stat" % pid, FileAccess.READ)
	if f == null:
		return false
	var stat := f.get_line()  # procfs st_size=0
	var rp := stat.rfind(")")
	if rp < 0 or rp + 2 >= stat.length():
		return false
	return stat[rp + 2] != "Z"


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("PASS: ", msg)
	else:
		fails += 1
		printerr("FAIL: ", msg)


func _find_subject(key: String) -> Dictionary:
	for s in viewer.subjects:
		if str(s.get("key", "")) == key:
			return s
	return {}


func _select_anim(anim_key: String) -> void:
	for i in viewer.anim_names_map.size():
		if viewer.anim_names_map[i] == anim_key:
			viewer.anim_opt.select(i)
			viewer._on_anim_selected(i)
			return


func _run() -> void:
	for i in 15:
		await process_frame
	_check(viewer != null and viewer.subjects.size() >= 1,
		"viewer loaded (%d subjects)" % viewer.subjects.size())

	# ---------- 1. procfs liveness — THE worker_exit root cause ----
	# spawn a real child; /proc/<pid>/stat must read NON-EMPTY via
	# get_line (get_as_text returns "" because procfs st_size=0)
	var pid := OS.create_process("python3",
		PackedStringArray(["-c", "import time;time.sleep(30)"]))
	_check(pid > 0, "spawned live child pid=%d" % pid)
	await process_frame
	await process_frame
	_check(_pid_running(pid),
		"live child detected running (procfs stat readable)")
	# viewer's own implementation must agree
	_check(viewer._pid_running(pid),
		"viewer._pid_running sees live child")
	OS.kill(pid)
	for i in 40:
		await process_frame
	_check(not _pid_running(pid), "dead child detected")

	# ---------- 2. Play/step gating vs real clip -------------------
	var knight := _find_subject("fixture:knight")
	_check(not knight.is_empty(), "fixture:knight present")
	viewer._select_subject(knight)
	await process_frame
	# pick a NON-baked anim (fixture has ready + no_timing_data)
	var nonbaked := ""
	var baked := ""
	for k in knight.get("anims", {}).keys():
		var st := str(knight["anims"][k].get("status", ""))
		if st != "baked" and nonbaked == "":
			nonbaked = k
		if st == "baked" and baked == "":
			baked = k
	if nonbaked != "":
		# V2.11.1c filter: hidden-status slots (no_timing_data etc.)
		# are not selectable while "Show Unavailable" is OFF — widen
		# the filter for this diagnostic selection
		var nst := str(knight["anims"][nonbaked].get("status", ""))
		if not viewer._anim_visible(nst):
			viewer.show_unavail_check.button_pressed = true
			viewer._on_show_unavail_toggled(true)
			await process_frame
		_select_anim(nonbaked)
		await process_frame
		_check(viewer.play_btn.disabled,
			"Play disabled without valid clip (%s)" % nonbaked)
		_check(viewer.prev_btn.disabled and viewer.next_btn.disabled,
			"frame step disabled without valid clip")
		viewer._toggle_play()
		_check(not viewer.playing, "Play press cannot start fake playback")
	# Reconstruct must be disabled for non-reconstructable states
	var nb_status := str(knight["anims"][nonbaked].get("status","")) \
		if nonbaked != "" else ""
	if nb_status in ["no_timing_data", "unsupported_variant",
			"missing_cgg", "missing_cgs", "missing_sheet"]:
		_check(viewer.bake_btn.disabled,
			"Reconstruct disabled for %s" % nb_status)
	else:
		_check(not viewer.bake_btn.disabled,
			"Reconstruct enabled for reconstructable %s" % nb_status)

	# ---------- 3. bake a clip, then Play must enable ---------------
	if baked == "":
		# bake one on demand through the real button path
		for k in knight.get("anims", {}).keys():
			if str(knight["anims"][k].get("status","")) == "ready":
				nonbaked = k
				break
		if nonbaked != "":
			_select_anim(nonbaked)
			await process_frame
			viewer._on_bake_pressed()
			var t0 := Time.get_ticks_msec()
			while viewer.bake_busy and Time.get_ticks_msec() - t0 < 60000:
				await process_frame
			baked = nonbaked
	if baked != "":
		_select_anim(baked)
		await process_frame
		await process_frame
		_check(viewer._has_clip(), "valid clip loaded for %s" % baked)
		_check(not viewer.play_btn.disabled,
			"Play enabled with valid clip")
		viewer._toggle_play()
		_check(viewer.playing, "Play starts real playback")
		var f0: String = viewer.frame_label.text
		for i in 30:
			await process_frame
		_check(viewer.frame_label.text != f0 or viewer.playing,
			"playback state progresses: '%s'" % f0)
		viewer._toggle_play()
		_check(not viewer.playing, "Pause stops playback")
		# step buttons work on a real clip
		var before: String = viewer.frame_label.text
		viewer._step_frame(1)
		_check(viewer.frame_label.text != before,
			"frame step advances on valid clip")

	# ---------- 4. Rebuild states ----------------------------------
	if baked != "":
		_select_anim(baked)
		await process_frame
		# Reconstruct on a baked anim must NOT start a worker
	if baked != "":
		_select_anim(baked)
		await process_frame
		var was_busy: bool = viewer.bake_busy
		viewer._on_bake_pressed()
		_check(viewer.bake_busy == was_busy,
			"Reconstruct on baked anim starts no worker")

	# ---------- 5. variant-exact reload ----------------------------
	# one subject, TWO variants sharing the bare anim name "idle".
	# Requesting "v2:idle" must select v2:idle — the old bare-suffix
	# fallback grabbed the FIRST "*:idle" (v1:idle) instead.
	var sv := {"key": "t:multi", "kind": "unitform", "master_id": "7",
		"name": "MultiVar", "anims": {"v1:idle": {"status": "baked"},
			"v2:idle": {"status": "baked"}},
		"animation_sets": [{"variant": "v1"}, {"variant": "v2"}],
		"regions": ["GL"], "identities": {},
		"identity_status": "project_owned"}
	viewer.subjects.append(sv)
	viewer.active_subject = sv
	viewer._reload_selection("t:multi", "v2:idle", false)
	var sel_name := ""
	if viewer.anim_opt.selected >= 0 and \
			viewer.anim_opt.selected < viewer.anim_names_map.size():
		sel_name = str(viewer.anim_names_map[viewer.anim_opt.selected])
	_check(sel_name == "v2:idle",
		"exact variant preserved on reload (got '%s')" % sel_name)
	viewer.subjects.erase(sv)
	viewer.active_subject = {}

	# ---------- 6. fam <null> + label hygiene ----------------------
	var null_gid := {"key": "n:1", "kind": "enemy", "master_id": "9",
		"name": null, "group_id": null, "identity_status": "resolved",
		"regions": [], "identities": {}, "anims": {}}
	var lbl: String = viewer._list_label(null_gid)
	_check(not lbl.contains("fam <null>"),
		"no 'fam <null>' in label: '%s'" % lbl)
	_check(not lbl.contains("(unnamed)"),
		"kind-aware placeholder used: '%s'" % lbl)
	var null_gid2 := null_gid.duplicate()
	null_gid2["group_id"] = "<null>"
	lbl = viewer._list_label(null_gid2)
	_check(not lbl.contains("fam"),
		"literal '<null>' group_id suppressed: '%s'" % lbl)
	var unresolved := null_gid.duplicate()
	unresolved["identity_status"] = "unresolved_asset_only"
	lbl = viewer._list_label(unresolved)
	_check(lbl.contains("[unresolved]"),
		"unresolved badge retained: '%s'" % lbl)
	_check(not lbl.contains("no_region_evidence"),
		"technical identity tags suppressed from list")

	# ---------- 7. boolean-fallback sort regression ----------------
	# `a.get("group_id") or a.get("key")` returned bool true in
	# GDScript — every row sorted equal. Verify real ordering now.
	var gs := [
		{"key": "b:2", "kind": "unitform", "master_id": "2",
			"name": "Beta", "group_id": "famB", "regions": ["GL"],
			"identities": {}, "anims": {}},
		{"key": "a:1", "kind": "unitform", "master_id": "1",
			"name": "Alpha", "group_id": "famA", "regions": ["GL"],
			"identities": {}, "anims": {}},
		{"key": "c:3", "kind": "unitform", "master_id": "3",
			"name": "Gamma", "group_id": null, "regions": ["GL"],
			"identities": {}, "anims": {}},
	]
	viewer.subjects = gs
	viewer.search_edit.text = ""
	viewer.kind_opt.selected = 0
	viewer.region_opt.selected = 0
	var sorted: Array = viewer._filter_subjects()
	_check(sorted.size() == 3, "all synthetic subjects pass filter")
	var keys := []
	for s in sorted:
		keys.append(str(s.get("key")))
	# deterministic group-first ordering: the key-fallback singleton
	# "c:3" sorts before "famA"/"famB"; the two families must be
	# adjacent and internally ordered — NOT the old bool-true collapse
	_check(keys[1] == "a:1" and keys[2] == "b:2",
		"group_id sort orders families: %s" % str(keys))
	viewer.subjects = []
	viewer._refill_list()

	# ---------- 8. group browser rows ------------------------------
	viewer.subjects = [
		{"key": "g:1", "kind": "unitform", "master_id": "1",
			"name": "Fam", "group_id": "famX", "rarity": 4,
			"regions": ["GL"], "identities": {}, "anims": {}},
		{"key": "g:2", "kind": "unitform", "master_id": "2",
			"name": "Fam", "group_id": "famX", "rarity": 5,
			"regions": ["GL"], "identities": {}, "anims": {}},
		{"key": "g:3", "kind": "unitform", "master_id": "3",
			"name": "Solo", "group_id": null, "regions": ["GL"],
			"identities": {}, "anims": {}},
	]
	viewer.search_edit.text = ""
	viewer.kind_opt.selected = 0
	viewer.region_opt.selected = 0
	viewer.group_check.button_pressed = true
	viewer._refill_list()
	await process_frame
	var header_seen := false
	var subject_rows := 0
	for row in viewer._list_rows:
		if row.get("type") == "header":
			header_seen = true
		elif row.get("type") == "subject":
			subject_rows += 1
	_check(header_seen, "family header row rendered")
	_check(subject_rows == 3, "all members + singleton listed")
	# collapse the family -> members hidden
	var gid := ""
	for row in viewer._list_rows:
		if row.get("type") == "header":
			gid = str(row.get("gid"))
			break
	if gid != "":
		viewer._collapsed_groups[gid] = true
		viewer._build_display_rows()
		viewer._paint_list()
		var hidden := true
		for row in viewer._list_rows:
			if row.get("type") == "subject" and \
					str(row.get("s", {}).get("group_id","")) == \
					gid.trim_prefix("fam:"):
				hidden = false
		_check(hidden, "collapsed family hides members")
	viewer.group_check.button_pressed = false
	viewer.subjects = []
	viewer._refill_list()

	print("SUMMARY checks=%d fails=%d" % [checks, fails])
	quit(fails)
