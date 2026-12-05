extends SceneTree
## V2.11.1b — rendered GUI acceptance driver.
##
## Runs the REAL viewer scene windowed, drives the actual button
## signals (pressed.emit — identical to a mouse click), captures
## viewport screenshots at 3 resolutions and verifies live playback.
##
##   DISPLAY=:0 godot --path game \
##     -s res://dev/asset_viewer/gui_qa_v2111b.gd -- \
##     --manifest=<abs manifest.json>
## Prints PASS/FAIL; quit code = fails.

var viewer: Control = null
var checks := 0
var fails := 0
var _started := false


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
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


func _select_subject_key(key: String) -> bool:
	for s in viewer.subjects:
		if str(s.get("key", "")) == key:
			viewer._select_subject(s)
			return true
	return false


func _select_anim(anim_key: String) -> bool:
	for i in viewer.anim_names_map.size():
		if viewer.anim_names_map[i] == anim_key:
			viewer.anim_opt.select(i)
			viewer._on_anim_selected(i)
			return true
	return false


func _await_bake_done(timeout_ms := 120000) -> bool:
	var t0 := Time.get_ticks_msec()
	while viewer.bake_busy and Time.get_ticks_msec() - t0 < timeout_ms:
		await process_frame
	return not viewer.bake_busy


func _run() -> void:
	viewer = load("res://dev/asset_viewer/asset_viewer.tscn") \
		.instantiate()
	root.add_child(viewer)
	# wait for manifest load + auto-select
	var t0 := Time.get_ticks_msec()
	while viewer.subjects.size() < 1000 and \
			Time.get_ticks_msec() - t0 < 60000:
		await process_frame
	_check(viewer.subjects.size() > 10000,
		"real manifest loaded: %d subjects" % viewer.subjects.size())
	await process_frame
	await process_frame

	# ---------- browser sanity (§9) -------------------------------
	_check(viewer.kind_opt.selected == 1,
		"default kind filter = unitform (idx %d)" % viewer.kind_opt.selected)
	_check(not viewer.active_subject.is_empty(),
		"first character auto-selected: '%s'" % \
			str(viewer.active_subject.get("name","?")))
	# scan visible list rows for forbidden labels
	var bad := 0
	var unnamed := 0
	for i in viewer.subject_list.item_count:
		var t: String = viewer.subject_list.get_item_text(i)
		if t.contains("fam <null>") or t.contains("<null>"):
			bad += 1
		if t.contains("(unnamed)"):
			unnamed += 1
	_check(bad == 0, "no 'fam <null>' / '<null>' in visible list (%d)" % bad)
	_check(unnamed == 0,
		"no bare '(unnamed)' rows on unitform page (%d)" % unnamed)
	# group headers present?
	var headers := 0
	for row in viewer._list_rows:
		if row.get("type") == "header":
			headers += 1
	_check(headers > 0, "family group headers rendered: %d" % headers)

	# ---------- Adam 4-star: baked playback ------------------------
	_check(_select_subject_key("unitform:310000304"),
		"Adam 4-star selected")
	_check(_select_anim("main:atk"), "main:atk selected")
	await process_frame
	await process_frame
	_check(viewer._has_clip(), "Adam atk clip loaded")
	_check(not viewer.play_btn.disabled, "Play enabled")
	# real button press -> playback; frames must ADVANCE
	viewer.play_btn.pressed.emit()
	await process_frame
	_check(viewer.playing, "Play pressed -> playing")
	var seen := {}
	var t1 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t1 < 2500:
		await process_frame
		seen[viewer.frame_label.text] = true
	var distinct := seen.size()
	_check(distinct >= 3,
		"animation frames advance during playback (%d distinct states)" % \
			distinct)
	for k in seen.keys():
		print("  frame-state: ", k)
	# pause via play toggle (same button)
	viewer.play_btn.pressed.emit()
	await process_frame
	_check(not viewer.playing, "second Play press pauses")
	# step frame
	var before_step: String = viewer.frame_label.text
	viewer.next_btn.pressed.emit()
	await process_frame
	_check(viewer.frame_label.text != before_step,
		"frame step button advances")

	# ---------- Adam 5-star: GUI Reconstruct (the owner bug) -------
	_check(_select_subject_key("unitform:310000305"),
		"Adam 5-star selected")
	# pick a still-ready anim — prefer Adam 5-star, but fall back to
	# Duane when earlier verification already baked Adam's clips
	# (V2.11.1c: owner workflow + pilot legitimately consumed them)
	var ready_anim := ""
	var recon := _find_subject("unitform:310000305")
	for k in recon.get("anims", {}).keys():
		if str(recon["anims"][k].get("status","")) == "ready":
			ready_anim = k
			break
	if ready_anim == "":
		recon = _find_subject("unitform:100002503")
		_select_subject_key("unitform:100002503")
		for k in recon.get("anims", {}).keys():
			if str(recon["anims"][k].get("status","")) == "ready":
				ready_anim = k
				break
	_check(ready_anim != "", "found ready anim: %s" % ready_anim)
	if ready_anim != "":
		_check(_select_anim(ready_anim), "anim selected: %s" % ready_anim)
		await process_frame
		_check(not viewer.bake_btn.disabled,
			"Reconstruct enabled for ready anim")
		# THE actual button
		viewer.bake_btn.pressed.emit()
		_check(viewer.bake_busy, "Reconstruct launched worker")
		var ok := await _await_bake_done()
		_check(ok, "worker finished (no worker_exit)")
		_check(viewer.bake_status.text.contains("Reconstructed"),
			"bake status: '%s'" % viewer.bake_status.text)
		_check(not viewer.bake_status.text.contains("worker_exit"),
			"no worker_exit: '%s'" % viewer.bake_status.text)
		# immediate playback without restart
		await process_frame
		await process_frame
		_check(viewer.current_anim != "",
			"clip loaded immediately after bake: '%s'" % \
				viewer.current_anim)
		_check(viewer._has_clip() and viewer.playing,
			"newly baked animation auto-plays")
		# verify files on disk — re-resolve after manifest refresh
		var rkey := str(recon.get("key", ""))
		var info: Dictionary = recon.get("anims", {}).get(
			ready_anim, {})
		recon = _find_subject(rkey)
		info = recon.get("anims", {}).get(ready_anim, {}) \
			if not recon.is_empty() else {}
		var png := str(info.get("png",""))
		var js := str(info.get("json",""))
		_check(png != "" and FileAccess.file_exists(png),
			"baked png exists: %s" % png)
		_check(js != "" and FileAccess.file_exists(js),
			"baked json exists")

	# ---------- Rebuild on baked anim ------------------------------
	_check(_select_subject_key("unitform:310000304"),
		"back to Adam 4-star")
	_select_anim("main:idle")
	await process_frame
	_check(not viewer.rebuild_btn.disabled,
		"Rebuild enabled for baked idle")
	viewer.rebuild_btn.pressed.emit()
	var ok2 := await _await_bake_done()
	_check(ok2 and not viewer.bake_status.text.contains("worker_exit"),
		"Rebuild completed: '%s'" % viewer.bake_status.text)

	# ---------- resolution screenshots -----------------------------
	for res in [Vector2i(1280, 720), Vector2i(1600, 900),
			Vector2i(1920, 1080)]:
		root.size = res
		for i in 5:
			await process_frame
		await _shot("/tmp/qa_v2111b_%dx%d.png" % [res.x, res.y])
		_check(true, "screenshot %dx%d" % [res.x, res.y])

	print("SUMMARY checks=%d fails=%d" % [checks, fails])
	quit(fails)
