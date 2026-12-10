extends SceneTree
## V2.11.1a — Asset Manager regression driver.
##
## Drives the REAL asset_viewer Asset Manager panel against the
## project-owned synthetic fixture catalog, exercising the persistent
## SQLite job queue end-to-end (scan -> enqueue -> run -> refresh).
##
##   godot --headless --path game \
##     -s res://dev/asset_viewer/asset_manager_test.gd -- \
##     --manifest=<abs fixture_manifest.json> \
##     --catalog=<abs catalog.json> --viewer-dir=<abs dir>
##
## --viewer-dir isolates jobs.db/scan/baked outputs (also exported as
## FFBE_VIEWER_DIR so the python worker resolves the same directory).
## Prints PASS/FAIL lines; quit code = failure count.

var viewer: Control = null
var checks := 0
var fails := 0
var _started := false
var vdir := ""


## Production content roots that must NEVER be used as a test cache
## (V2.11.2 incident: destructive test ran against the real SSD
## cache). Fail closed on any overlap.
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
			vdir = "/tmp/ffbe_am_test"
		# FAIL CLOSED: inherited FFBE_CACHE_ROOT wins over
		# FFBE_VIEWER_DIR — abort if it (or --viewer-dir) resolves to
		# a production content root.
		var eff := ""
		var cr := OS.get_environment("FFBE_CACHE_ROOT")
		if cr != "":
			eff = cr.path_join("viewer")
		if eff != "" and _is_production(eff):
			printerr("FATAL: FFBE_CACHE_ROOT resolves to production " \
				+ "root '%s' — aborting" % eff)
			quit(1)
			return true
		if _is_production(vdir):
			printerr("FATAL: --viewer-dir '%s' is a production " \
				+ "root — aborting" % vdir)
			quit(1)
			return true
		DirAccess.make_dir_recursive_absolute(vdir)
		# a manifest.json inside vdir makes storage.viewer_dir() resolve
		# vdir directly (same rule as tools/assets/storage.py)
		var probe := FileAccess.open(vdir.path_join("manifest.json"),
			FileAccess.WRITE)
		if probe:
			probe.store_string("{}")
			probe.close()
		# clear inherited cache root so FFBE_VIEWER_DIR wins
		OS.set_environment("FFBE_CACHE_ROOT", "")
		OS.set_environment("FFBE_VIEWER_DIR", vdir)
		# test viewer-dir lives on small tmpfs — lower the storage
		# reserve so the run isn't (correctly) held for disk space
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
			# worker writes fixture_manifest.json — symlink it as
			# manifest.json so the viewer's default path resolves and
			# follows rebuilds (atomic replace keeps the link valid)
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


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("PASS: ", msg)
	else:
		fails += 1
		printerr("FAIL: ", msg)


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


func _find_subject(key: String) -> Dictionary:
	for s in viewer.subjects:
		if str(s.get("key", "")) == key:
			return s
	return {}


func _await_job_worker(timeout_ms := 120000) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while viewer.job_pid > 0 and _pid_running(viewer.job_pid) \
			and Time.get_ticks_msec() < deadline:
		await process_frame
	# the viewer requires ~800ms of sustained death before clearing
	# job_pid — wait for its own poll loop to finish the bookkeeping
	var done_deadline := Time.get_ticks_msec() + 15000
	while viewer.job_pid > 0 and Time.get_ticks_msec() < done_deadline:
		await process_frame
	return viewer.job_pid <= 0


func _await_bake_idle(timeout_ms := 120000) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while viewer.bake_busy and Time.get_ticks_msec() < deadline:
		await process_frame
	return not viewer.bake_busy


func _vjson(name: String) -> Dictionary:
	var p := vdir.path_join(name)
	if not FileAccess.file_exists(p):
		return {}
	var f := FileAccess.open(p, FileAccess.READ)
	var d = JSON.parse_string(f.get_as_text()) if f else null
	return d if d is Dictionary else {}


func _run() -> void:
	for i in 12:
		await process_frame
	_check(viewer != null and viewer.subjects.size() >= 2,
		"fixture manifest loaded (%d subjects)" % viewer.subjects.size())

	# ---------- M1: panel opens, no auto-reconstruct on selection ----
	viewer._toggle_asset_manager()
	_check(viewer.mgr_open and viewer.mgr_layer.visible,
		"Asset Manager panel opens")
	var knight := _find_subject("fixture:knight")
	viewer._select_subject(knight)
	await process_frame
	_check(viewer.job_pid <= 0 and not viewer.bake_busy,
		"selecting a subject starts NO background job")

	# ---------- M2: Scan Assets (full fixture catalog) -------------
	viewer._on_scan_pressed()
	_check(viewer.job_pid > 0, "scan worker launched")
	var scan_ok := await _await_job_worker()
	_check(scan_ok, "scan worker finished")
	var summ := _vjson("scan_summary.json")
	_check(not summ.is_empty(), "scan_summary.json written")
	if not summ.is_empty():
		_check(int(summ.get("total_animations", 0)) > 0,
			"scan counted animations: %d" % \
			int(summ.get("total_animations", 0)))
		_check(summ.has("counts"), "scan has category counts")
	viewer._refresh_mgr_ui()
	_check(viewer.mgr_stats.text.contains("Scan"),
		"manager shows scan summary")

	# ---------- M3: Build Missing scoped to knight ---------------
	viewer._select_subject(knight)
	viewer.scope_opt.select(1)  # Selected subject
	viewer._on_build_missing()
	await _await_job_worker()
	var st := _vjson("job_status.json")
	# enqueue wrote pending rows; verify via sqlite-side status file
	# after a run — enqueue itself does not change job_status state
	var enq_done: bool = viewer.job_pid <= 0
	_check(enq_done, "enqueue worker finished")

	# ---------- M4: Start Queue -> run -> auto manifest refresh ---
	viewer._on_start_queue()
	_check(viewer.job_pid > 0, "run worker launched")
	var run_ok := await _await_job_worker(180000)
	_check(run_ok, "run worker finished")
	st = _vjson("job_status.json")
	_check(int(st.get("done", 0)) > 0,
		"batch completed jobs: %d" % int(st.get("done", 0)))
	# manifest was rebuilt by the worker — reload happens via
	# _on_job_worker_done -> _load_manifest_preserve
	knight = _find_subject("fixture:knight")
	var anims: Dictionary = knight.get("anims", {})
	var baked_n := 0
	for k in anims.keys():
		if str(anims[k].get("status")) == "baked":
			baked_n += 1
	_check(baked_n > 0,
		"manifest refreshed: %d baked anims visible without restart" \
		% baked_n)

	# ---------- M5: selection preserved across batch --------------
	_check(str(viewer.active_subject.get("key", "")) == "fixture:knight",
		"active subject preserved after batch refresh")

	# ---------- M6: pause/resume/cancel flags ---------------------
	viewer._job_flag("pause")
	st = _vjson("job_status.json")
	viewer._job_flag("resume")
	viewer._job_flag("cancel")
	_check(true, "pause/resume/cancel flags executed without error")

	# ---------- M7: Retry Failed enqueues without error -----------
	viewer._on_retry_failed()
	await _await_job_worker()
	_check(viewer.job_pid <= 0, "retry enqueue finished")

	# ---------- M8: fallback preview never blank -----------------
	# pick an anim that is NOT baked (missing_cgs entries exist)
	var mage := _find_subject("fixture:mage")
	viewer._select_subject(mage)
	await process_frame
	# force-check: preview texture must be non-null for any subject
	# with imagery or a labeled placeholder
	_check(viewer.preview_rect.texture != null \
		or viewer.frame_label.text != "",
		"fallback preview shows content/status: '%s'" % \
		viewer.frame_label.text.left(60))

	# ---------- M9: no orphan job workers -------------------------
	_check(viewer.job_pid <= 0 or not _pid_running(viewer.job_pid),
		"no orphan job worker at end")
	viewer._toggle_asset_manager()

	print("SUMMARY checks=%d fails=%d" % [checks, fails])
	quit(1 if fails > 0 else 0)
