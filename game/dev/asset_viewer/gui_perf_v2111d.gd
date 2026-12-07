extends SceneTree
## V2.11.1d — Asset Viewer performance measurements against the fully
## populated cache (52k+ baked clips, manifest ~10.7k subjects).
##
## Measures: cold start -> manifest ready, search response, subject
## selection, animation selection, texture/strip load (incl. a large
## multi-page clip), playback frame stability, rapid-switch behavior
## and static memory growth. Rendered (windowed) run:
##
##   DISPLAY=:0 godot --path game \
##     -s res://dev/asset_viewer/gui_perf_v2111d.gd -- \
##     --manifest=<abs manifest.json> --res=1600x900

var viewer: Control = null
var _started := false
var t0 := 0
var manifest_ready_ms := -1
var results := {}


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		t0 = Time.get_ticks_msec()
		# optional --res=WxH for the 3-resolution measurement runs
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--res="):
				var wh := a.trim_prefix("--res=").split("x")
				if wh.size() == 2:
					root.size = Vector2i(int(wh[0]), int(wh[1]))
		viewer = load("res://dev/asset_viewer/asset_viewer.tscn") \
			.instantiate()
		root.add_child(viewer)
		_poll_manifest.call_deferred()
	return false


func _poll_manifest() -> void:
	while viewer.subjects.is_empty() and \
			Time.get_ticks_msec() - t0 < 120000:
		await process_frame
	manifest_ready_ms = Time.get_ticks_msec() - t0
	print("manifest_ready_ms=", manifest_ready_ms,
		" subjects=", viewer.subjects.size())
	_run.call_deferred()


func _ms(callable: Callable, frames_settle: int = 2) -> int:
	var a := Time.get_ticks_msec()
	callable.call()
	for i in frames_settle:
		await process_frame
	return Time.get_ticks_msec() - a


func _select_subject(s: Dictionary) -> void:
	viewer._select_subject(s)


func _run() -> void:
	for i in 10:
		await process_frame
	if viewer.subjects.is_empty():
		printerr("FAIL: manifest never loaded")
		quit(1)
		return

	# ---------- search response ----------
	var times := []
	for q in ["rain", "fina", "100042017", "zzzznomatch", "lasswell"]:
		var ms: int = await _ms(func():
			viewer.search_edit.text = q
			viewer._refill_list(), 3)
		times.append(ms)
	results["search_ms"] = times
	viewer.search_edit.text = ""
	viewer._refill_list()
	for i in 3:
		await process_frame

	# ---------- subject selection (stride across catalog) ----------
	var n: int = viewer.subjects.size()
	var sel_times := []
	var stride := int(n / 15.0)
	for i in range(0, n, stride):
		if sel_times.size() >= 15:
			break
		var s: Dictionary = viewer.subjects[i]
		if s.get("kind") == "battlebg":
			continue
		var ms: int = await _ms(func(): _select_subject(s), 2)
		sel_times.append(ms)
	results["subject_select_ms"] = sel_times

	# ---------- animation selection on a baked-heavy subject ----------
	var target := {}
	for s in viewer.subjects:
		if str(s.get("master_id", "")) == "343000117":
			target = s
			break
	if target.is_empty():
		for s in viewer.subjects:
			if str(s.get("key", "")) == "unitform:100042017":
				target = s
				break
	var anim_times := []
	var tex_ms := -1
	if not target.is_empty():
		_select_subject(target)
		for i in 5:
			await process_frame
		var keys := []
		for k in target.get("anims", {}).keys():
			if str(target["anims"][k].get("status", "")) == "baked":
				keys.append(str(k))
		keys.sort()
		# pick the multi-page limit_atk for texture-load timing
		var big := ""
		for k in keys:
			if str(k).ends_with(":limit_atk"):
				big = k
				break
		var ordered := ([big] if big != "" else []) + \
			keys.filter(func(k): return k != big)
		for k in ordered.slice(0, 12):
			var kk: String = k
			var ms: int = await _ms(func():
				for i in viewer.anim_names_map.size():
					if viewer.anim_names_map[i] == kk:
						viewer.anim_opt.select(i)
						viewer._on_anim_selected(i)
						break, 3)
			anim_times.append(ms)
			if kk == big:
				tex_ms = ms
	results["anim_select_ms"] = anim_times
	results["large_clip_load_ms"] = tex_ms

	# ---------- playback frame stability ----------
	var play_subject := {}
	for s in viewer.subjects:
		if str(s.get("master_id", "")) == "100023205":
			play_subject = s
			break
	var frames_ok := false
	var labels := {}
	if not play_subject.is_empty():
		_select_subject(play_subject)
		for i in 4:
			await process_frame
		for i in viewer.anim_names_map.size():
			if str(viewer.anim_names_map[i]).ends_with(":idle") or \
					str(viewer.anim_names_map[i]).ends_with(":atk"):
				viewer.anim_opt.select(i)
				viewer._on_anim_selected(i)
				break
		for i in 4:
			await process_frame
		if viewer._has_clip():
			frames_ok = true
			viewer.playing = true
			viewer.play_btn.text = "Pause"
			var t_start := Time.get_ticks_msec()
			var last_label := ""
			var changes := 0
			for f in 180:
				await process_frame
				if viewer.frame_label.text != last_label:
					changes += 1
					last_label = viewer.frame_label.text
				labels[last_label] = true
			var elapsed := Time.get_ticks_msec() - t_start
			viewer.playing = false
			viewer.play_btn.text = "Play"
			results["playback"] = {
				"frames": 180, "wall_ms": elapsed,
				"label_changes": changes,
				"distinct_labels": labels.size(),
				"engine_fps": Engine.get_frames_per_second()}
	results["playback_ok"] = frames_ok

	# ---------- rapid switching (30 subject+anim hops) ----------
	var hops := 0
	var hop_t0 := Time.get_ticks_msec()
	var hop_stride := int(n / 30.0)
	for i in range(0, n, hop_stride):
		if hops >= 30:
			break
		_select_subject(viewer.subjects[i])
		hops += 1
	for i in 10:
		await process_frame
	results["rapid_switch_30_ms"] = Time.get_ticks_msec() - hop_t0

	# ---------- memory ----------
	results["mem_static_mb"] = snappedf(
		OS.get_static_memory_usage() / 1048576.0, 0.1)

	# ---------- report ----------
	print("PERF ", JSON.stringify(results))
	var fails := 0
	# sanity gates (generous — this is a measurement run)
	if manifest_ready_ms < 0 or manifest_ready_ms > 60000:
		fails += 1
		printerr("FAIL: manifest load ", manifest_ready_ms, "ms")
	for t in results.get("subject_select_ms", []):
		if t > 250:
			fails += 1
			printerr("FAIL: slow subject select ", t, "ms")
	for t in results.get("anim_select_ms", []):
		if t > 500:
			fails += 1
			printerr("FAIL: slow anim select ", t, "ms")
	if not frames_ok:
		fails += 1
		printerr("FAIL: playback clip did not load")
	print("PERF_SUMMARY fails=", fails)
	quit(1 if fails > 0 else 0)
