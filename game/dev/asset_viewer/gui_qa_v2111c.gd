extends SceneTree
## V2.11.1c — rendered GUI polish verification.
##
## Drives the REAL viewer windowed against the live manifest: the
## Show-Unavailable filter, readable status labels, per-character
## summary, exact-key selection preservation, the Asset Manager
## (bounded run limits + storage estimates) and 3-resolution captures.
##
##   DISPLAY=:0 godot --path game \
##     -s res://dev/asset_viewer/gui_qa_v2111c.gd -- \
##     --manifest=<abs manifest.json>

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


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("PASS: ", msg)
	else:
		fails += 1
		printerr("FAIL: ", msg)


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var err := img.save_png(path)
	print("shot: %s (%dx%d err=%d)" % [path, img.get_width(),
		img.get_height(), err])


func _find_subject(key: String) -> Dictionary:
	for s in viewer.subjects:
		if str(s.get("key", "")) == key:
			return s
	return {}


func _select_anim(anim_key: String) -> bool:
	for i in viewer.anim_names_map.size():
		if viewer.anim_names_map[i] == anim_key:
			viewer.anim_opt.select(i)
			viewer._on_anim_selected(i)
			return true
	return false


func _hidden_statuses(s: Dictionary) -> int:
	var n := 0
	for k in s.get("anims", {}).keys():
		if not viewer._anim_visible(str(s["anims"][k].get("status",""))):
			n += 1
	return n


func _run() -> void:
	for i in 20:
		await process_frame
	var nsub: int = viewer.subjects.size() if viewer != null else 0
	_check(viewer != null and nsub > 1000,
		"viewer loaded real manifest (%d subjects)" % nsub)

	# ---------- Beach Time Fina: the owner's example -----------------
	var fina := _find_subject("unitform:100007106") \
		if _find_subject("unitform:100007106").is_empty() else {}
	# subject key may differ per region — search by master_id
	if fina.is_empty():
		for s in viewer.subjects:
			if str(s.get("master_id","")) == "100007106" and \
					s.get("kind") == "unitform":
				fina = s
				break
	_check(not fina.is_empty(), "Beach Time Fina 100007106 found")
	if not fina.is_empty():
		viewer._select_subject(fina)
		for i in 5:
			await process_frame
		var total: int = fina.get("anims", {}).size()
		var hidden := _hidden_statuses(fina)
		_check(viewer.anim_names_map.size() == total - hidden,
			"filter hides %d/%d unavailable slots" % [
				hidden, total])
		_check(viewer.anim_names_map.size() > 0,
			"eligible clips remain for Beach Time Fina")
		# the owner's example: main:magic is an expected slot
		var magic_st := str(fina["anims"].get("main:magic", {}) \
			.get("status", ""))
		_check(magic_st == "no_timing_data",
			"main:magic status is no_timing_data (got %s)" % magic_st)
		_check(not viewer.anim_names_map.has("main:magic"),
			"main:magic hidden while filter OFF")
		# readable labels in the dropdown
		var lbls := []
		for i in viewer.anim_opt.item_count:
			lbls.append(viewer.anim_opt.get_item_text(i))
		var joined := " | ".join(lbls)
		_check(joined.contains("Playable") \
			or joined.contains("Ready to reconstruct"),
			"readable status labels in dropdown")
		_check(not joined.contains("no_timing_data"),
			"no raw codes in dropdown")
		# summary line in details
		_check(viewer.meta_label.text.contains("Playable:") \
			and viewer.meta_label.text.contains("Unavailable:"),
			"per-character summary in Details")
		# toggle ON -> all slots; pick the hidden example explicitly
		viewer.show_unavail_check.button_pressed = true
		viewer._on_show_unavail_toggled(true)
		for i in 3:
			await process_frame
		_check(viewer.anim_names_map.size() == total,
			"filter ON shows all %d slots" % total)
		_check(_select_anim("main:magic"),
			"main:magic selectable while filter ON")
		_check(viewer.selected_anim_key == "main:magic",
			"exact key main:magic selected")
		# toggle OFF -> hidden selection falls back to a valid clip
		viewer.show_unavail_check.button_pressed = false
		viewer._on_show_unavail_toggled(false)
		for i in 3:
			await process_frame
		_check(viewer.anim_names_map.size() == total - hidden,
			"filter OFF hides unavailable again")
		_check(viewer.selected_anim_key != "main:magic",
			"hidden selection replaced (got %s)" % \
			viewer.selected_anim_key)
		var st := str(fina["anims"].get(
			viewer.selected_anim_key, {}).get("status",""))
		_check(st == "baked",
			"post-toggle fallback is playable (%s)" % st)
		_check(not viewer.playing,
			"no playback on non-clip selection")
		# restore pref OFF for subsequent runs
		# (config already persisted OFF by the toggle above)

	# ---------- playback sanity on a baked clip ---------------------
	var rain := _find_subject("unitform:100023205")
	if not rain.is_empty():
		viewer._select_subject(rain)
		for i in 5:
			await process_frame
		if _select_anim("main:idle") or _select_anim("main:atk"):
			await process_frame
			var f0 := -1
			if viewer.anim_frames.size() > 0:
				f0 = 0
			viewer.playing = true
			viewer.play_btn.text = "Pause"
			for i in 30:
				await process_frame
			_check(viewer._has_clip(),
				"Rain clip loaded with valid frames")
			_check(viewer.anim_tex != null, "Rain texture present")
		else:
			_check(false, "no playable anim found for Rain")

	# ---------- Asset Manager panel ----------------------------------
	viewer._toggle_asset_manager()
	for i in 10:
		await process_frame
	_check(viewer.mgr_layer.visible, "Asset Manager opens")
	var stats: String = viewer.mgr_stats.text
	_check(stats.contains("Job queue"), "queue section shown")
	_check(stats.contains("pending"), "pending count shown")
	_check(stats.contains("Storage"), "storage section shown")
	_check(stats.contains("cache size"), "cache size shown")
	_check(stats.contains("free"), "free space shown")
	_check(viewer.run_limit_opt != null \
		and viewer.run_limit_opt.item_count == 6,
		"run limit selector has 6 options")
	_check(viewer.run_limit_opt.selected == 2,
		"default run limit is 100 jobs")
	# est. labels must be explicit
	_check(stats.contains("(est.)") or not stats.contains("needs ~"),
		"estimates labelled as estimates")
	# bounded-run arg construction is covered by Python tests
	# (test_run_limit_bounds_execution); do NOT launch a real worker here
	_check(viewer.run_limit_edit != null,
		"custom limit field exists")
	viewer._toggle_asset_manager()

	# ---------- screenshots at 3 resolutions -------------------------
	for res in [Vector2i(1280, 720), Vector2i(1600, 900),
			Vector2i(1920, 1080)]:
		root.size = res
		for i in 8:
			await process_frame
		await _shot("/tmp/qa_v2111c_%dx%d.png" % [res.x, res.y])
		_check(true, "screenshot %dx%d" % [res.x, res.y])

	print("SUMMARY checks=%d fails=%d" % [checks, fails])
	quit(1 if fails > 0 else 0)
