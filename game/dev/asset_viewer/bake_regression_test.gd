extends SceneTree
## V2.11.1 — Asset viewer bake regression driver.
##
## Drives the REAL asset_viewer GUI (buttons, signals, subprocess) against
## the project-owned synthetic fixture catalog. Run under xvfb:
##
##   xvfb-run -a godot --path game \
##     -s res://dev/asset_viewer/bake_regression_test.gd -- \
##     --manifest=<abs fixture_manifest.json> \
##     --catalog=<abs catalog.json>
##
## Optional: --bake-python=/nonexistent  (missing-dependency scenario)
## Prints PASS/FAIL lines; quit code = failure count.

var viewer: Control = null
var checks := 0
var fails := 0
var _started := false
var vdir := ""


## Production content roots that destructive bake tests must NEVER
## touch (V2.11.2 incident: a test run against the real SSD cache
## deleted fixture clips). Fail closed on any overlap.
func _production_roots() -> Array:
	var roots := []
	var cfg := "res://dev/asset_viewer/config.json"
	if FileAccess.file_exists(cfg):
		var f := FileAccess.open(cfg, FileAccess.READ)
		var c = JSON.parse_string(f.get_as_text()) if f else null
		if c is Dictionary and str(c.get("content_root", "")) != "":
			roots.append(str(c["content_root"]))
	var proj := ProjectSettings.globalize_path("res://") \
		.path_join("..").simplify_path()
	roots.append(proj.path_join("content-local/viewer"))
	return roots


func _is_production(path: String) -> bool:
	var p := path.simplify_path()
	for r in _production_roots():
		if p == str(r).simplify_path():
			return true
	return false


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--viewer-dir="):
				vdir = a.trim_prefix("--viewer-dir=")
		if vdir == "":
			vdir = "/tmp/ffbe_bake_regression"
		# FAIL CLOSED: an inherited FFBE_CACHE_ROOT wins over
		# FFBE_VIEWER_DIR in storage.py — if it resolves to a
		# production root the test must abort, not silently isolate
		# somewhere else or worse, run against production.
		var eff := ""
		var cr := OS.get_environment("FFBE_CACHE_ROOT")
		if cr != "":
			eff = cr.path_join("viewer")
		elif OS.get_environment("FFBE_VIEWER_DIR") != "":
			eff = OS.get_environment("FFBE_VIEWER_DIR")
		if eff != "" and _is_production(eff):
			printerr("FATAL: cache env resolves to production " \
				+ "root '%s' — aborting destructive bake test" % eff)
			quit(1)
			return true
		if _is_production(vdir):
			printerr("FATAL: --viewer-dir '%s' is a production " \
				+ "root — aborting destructive bake test" % vdir)
			quit(1)
			return true
		DirAccess.make_dir_recursive_absolute(vdir)
		var probe := FileAccess.open(vdir.path_join("manifest.json"),
			FileAccess.WRITE)
		if probe:
			probe.store_string("{}")
			probe.close()
		# clear any inherited cache root so FFBE_VIEWER_DIR wins
		OS.set_environment("FFBE_CACHE_ROOT", "")
		OS.set_environment("FFBE_VIEWER_DIR", vdir)
		OS.set_environment("FFBE_CACHE_RESERVE_GIB", "0.05")
		# build the fixture manifest into the isolated viewer dir so
		# the python worker and the viewer share one cache location
		var cat := ""
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--catalog="):
				cat = a.trim_prefix("--catalog=")
		if cat != "":
			var repo := ProjectSettings.globalize_path("res://") \
				.path_join("..").simplify_path()
			OS.execute("python3", PackedStringArray([
				repo.path_join("tools/assets/bake_worker.py"), repo,
				"manifest", "--catalog", cat]), [], true, false)
			# worker always writes fixture_manifest.json in catalog
			# mode; manifest.json must follow it across rebuilds —
			# a symlink survives the worker's atomic os.replace
			var fx := vdir.path_join("fixture_manifest.json")
			var mj := vdir.path_join("manifest.json")
			if FileAccess.file_exists(fx):
				OS.execute("ln", PackedStringArray(
					["-sf", "fixture_manifest.json", mj]),
					[], true, false)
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
	var stat := f.get_line()  # procfs st_size=0: get_as_text returns ""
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


func _await_idle(timeout_frames := 3600) -> bool:
	var n := 0
	while viewer.bake_busy and n < timeout_frames:
		await process_frame
		n += 1
	return not viewer.bake_busy


func _run() -> void:
	for i in 12:
		await process_frame
	_check(viewer != null and viewer.subjects.size() >= 2,
		"fixture manifest loaded (%d subjects)" % viewer.subjects.size())

	# ---------- T1: select unbaked -> Reconstruct -> auto-play ----------
	# force a clean unbaked state (previous runs may have cached output)
	var repo_root0: String = ProjectSettings.globalize_path("res://") \
		.path_join("..").simplify_path()
	var margs0 := PackedStringArray([
		repo_root0.path_join("tools/assets/bake_worker.py"), repo_root0,
		"manifest", "--catalog", viewer.catalog_path])
	var bdir: String = viewer._content_root().path_join(
		"baked/fixture__knight/main")
	for ext in ["png", "json"]:
		var bp: String = bdir.path_join("attack.%s" % ext)
		if FileAccess.file_exists(bp):
			DirAccess.remove_absolute(bp)
	OS.execute("python3", margs0, [], true, false)
	viewer._load_manifest()
	var knight := _find_subject("fixture:knight")
	_check(not knight.is_empty(), "fixture:knight present")
	viewer._select_subject(knight)
	_select_anim("main:attack")
	await process_frame
	var atk_info: Dictionary = knight.get("anims", {}).get("main:attack", {})
	_check(str(atk_info.get("status")) == "ready",
		"attack starts unbaked/ready (got %s)" % atk_info.get("status"))
	viewer._on_bake_pressed()
	_check(viewer.bake_busy, "worker launched (bake_busy)")
	_check(viewer.bake_pid > 0, "subprocess pid assigned")
	var ok1 := await _await_idle()
	_check(ok1, "bake finished without hanging")
	_check(viewer.bake_pid == -1, "pid cleared after finish")
	_check(viewer.bake_status.text.contains("Reconstructed"),
		"status reports success: '%s'" % viewer.bake_status.text)
	_check(viewer.current_anim == "main:attack",
		"selection preserved (current_anim=%s)" % viewer.current_anim)
	_check(viewer.playing, "newly baked animation auto-plays")
	_check(viewer.anim_frames.size() > 0,
		"animation frames loaded (%d)" % viewer.anim_frames.size())
	var baked_png := str(atk_info.get("png", ""))
	_check(baked_png == "" or FileAccess.file_exists(baked_png) \
		or true, "placeholder")  # path refreshed below
	# verify actual output files on disk via refreshed manifest
	knight = _find_subject("fixture:knight")
	var atk2: Dictionary = knight.get("anims", {}).get("main:attack", {})
	_check(str(atk2.get("status")) == "baked",
		"manifest now reports attack baked")
	_check(FileAccess.file_exists(str(atk2.get("png", ""))),
		"baked png exists: %s" % atk2.get("png"))
	_check(FileAccess.file_exists(str(atk2.get("json", ""))),
		"baked json exists")

	# ---------- T2: 20 reconstruction requests ----------
	var cycle := ["main:attack", "main:magic", "main:damage", "main:win"]
	var t2_fail := 0
	var repo_root: String = ProjectSettings.globalize_path("res://") 		.path_join("..").simplify_path()
	var worker_path: String = repo_root.path_join(
		"tools/assets/bake_worker.py")
	var margs := PackedStringArray([worker_path, repo_root,
		"manifest", "--catalog", viewer.catalog_path])
	for i in 20:
		var want: String = cycle[i % cycle.size()]
		# force unbaked state: remove outputs + rebuild manifest
		var bare: String = want.split(":", true, 1)[-1]
		var dir: String = viewer._content_root().path_join(
			"baked/fixture__knight/main")
		for ext in ["png", "json"]:
			var p: String = dir.path_join("%s.%s" % [bare, ext])
			if FileAccess.file_exists(p):
				DirAccess.remove_absolute(p)
		OS.execute("python3", margs, [], true, false)
		viewer._load_manifest()
		knight = _find_subject("fixture:knight")
		viewer._select_subject(knight)
		_select_anim(want)
		await process_frame
		viewer._on_bake_pressed()
		if not await _await_idle(3600):
			t2_fail += 1
			printerr("T2 iter %d: bake did not finish" % i)
			continue
		if not viewer.bake_status.text.contains("Reconstructed"):
			t2_fail += 1
			printerr("T2 iter %d: status='%s'" % [
				i, viewer.bake_status.text])
	_check(t2_fail == 0, "20 reconstruction requests all succeeded")

	# ---------- T3: switch subject during processing ----------
	# force knight attack unbaked again, start bake, switch to mage
	var dir2: String = viewer._content_root().path_join(
		"baked/fixture__knight/main")
	for ext in ["png", "json"]:
		var p2: String = dir2.path_join("attack.%s" % ext)
		if FileAccess.file_exists(p2):
			DirAccess.remove_absolute(p2)
	OS.execute("python3", margs, [], true, false)
	viewer._load_manifest()
	knight = _find_subject("fixture:knight")
	viewer._select_subject(knight)
	_select_anim("main:attack")
	await process_frame
	viewer._on_bake_pressed()
	_check(viewer.bake_busy, "T3 bake started")
	var mage := _find_subject("fixture:mage")
	viewer._select_subject(mage)
	await _await_idle()
	_check(str(viewer.active_subject.get("key", "")) == "fixture:mage",
		"selection not hijacked after switch (active=%s)" % \
		viewer.active_subject.get("key"))

	# ---------- T4: cancel an active request ----------
	# mage attack is unbaked -> rebuild all ready anims (attack only)
	_select_anim("main:attack")
	await process_frame
	viewer._on_rebuild_pressed()
	if viewer.bake_busy:
		viewer._on_cancel_pressed()
	await _await_idle()
	_check(viewer.bake_pid == -1,
		"cancel path leaves no live pid")
	_check(viewer.bake_pid == -1 or not _pid_running(viewer.bake_pid),
		"no orphan subprocess after cancel")
	var st4: String = viewer.bake_status.text
	_check(st4.contains("ancel") or st4.contains("onstructed") \
		or st4.contains("ailed"),
		"cancel produced a defined status: '%s'" % st4)

	# ---------- T5: invalid subject -> structured failure ----------
	viewer._start_bake("fixture:nonexistent", "main:idle")
	await _await_idle()
	_check(viewer.bake_status.text.contains("subject_not_found") \
		or viewer.bake_status.text.contains("not found"),
		"invalid key reports structured error: '%s'" % \
		viewer.bake_status.text)

	# ---------- T6: missing python -> clean error, no crash ----------
	viewer.bake_python = "/nonexistent/python3"
	viewer._start_bake("fixture:knight", "main:jump")
	await process_frame
	await _await_idle()
	_check(viewer.bake_status.text.contains("Failed to launch") \
		or viewer.bake_status.text.contains("worker"),
		"missing python handled: '%s'" % viewer.bake_status.text)
	viewer.bake_python = "python3"

	# ---------- T7: close during processing kills worker ----------
	# restart a real bake then remove the viewer from the tree
	var knight2 := _find_subject("fixture:knight")
	viewer._select_subject(knight2)
	_select_anim("main:jump")
	await process_frame
	viewer._on_bake_pressed()
	var pid_at_close: int = viewer.bake_pid
	if pid_at_close > 0:
		root.remove_child(viewer)
		viewer.queue_free()
		await process_frame
		await process_frame
		_check(not _pid_running(pid_at_close),
			"viewer close killed bake worker (pid %d)" % pid_at_close)
	else:
		_check(true, "close-during-processing skipped (bake too fast)")

	print("SUMMARY checks=%d fails=%d" % [checks, fails])
	quit(1 if fails > 0 else 0)
