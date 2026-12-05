extends SceneTree
## V2.11.1b — owner-workflow subject sweep (rendered GUI).
##
## Selects each permitted test record through the REAL viewer, loads a
## baked clip, verifies Play/Pause/frame-step and honest fallbacks.
## Rain 100023205 is the strip-1 regression case (legacy caches must
## validate — the old strip-2-only digest falsely rejected them).
##
##   DISPLAY=:0 godot --path game \
##     -s res://dev/asset_viewer/gui_qa_v2111b_subjects.gd -- \
##     --manifest=<abs manifest.json>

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


## Load anim_key, play ~1.6s, require frame_label to show advancing
## "frame X/Y" states, then pause + step. Returns nothing; checks
## record results.
func _verify_playback(tag: String, anim_key: String) -> void:
	_check(_select_anim(anim_key), "%s: anim %s selected" % [tag, anim_key])
	await process_frame
	await process_frame
	_check(viewer._has_clip(),
		"%s: clip loaded (%s)" % [tag, viewer.current_anim])
	_check(not viewer.play_btn.disabled, "%s: Play enabled" % tag)
	viewer.play_btn.pressed.emit()
	await process_frame
	_check(viewer.playing, "%s: Play starts playback" % tag)
	var seen := {}
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 1600:
		await process_frame
		seen[viewer.frame_label.text] = true
	var frame_states := 0
	for k in seen.keys():
		if str(k).contains("frame "):
			frame_states += 1
	_check(frame_states >= 2,
		"%s: frames advance (%d states)" % [tag, frame_states])
	viewer.play_btn.pressed.emit()
	await process_frame
	_check(not viewer.playing, "%s: Pause stops playback" % tag)
	var before: String = viewer.frame_label.text
	viewer.next_btn.pressed.emit()
	await process_frame
	_check(viewer.frame_label.text != before,
		"%s: frame step advances" % tag)


func _run() -> void:
	viewer = load("res://dev/asset_viewer/asset_viewer.tscn") \
		.instantiate()
	root.add_child(viewer)
	var t0 := Time.get_ticks_msec()
	while viewer.subjects.size() < 1000 and \
			Time.get_ticks_msec() - t0 < 60000:
		await process_frame
	_check(viewer.subjects.size() > 10000,
		"manifest loaded: %d subjects" % viewer.subjects.size())
	await process_frame
	await process_frame

	# ---------- permitted records (§6) ------------------------------
	var cases := [
		["Rain strip-1 regression", "unitform:100023205", "main:atk"],
		["Adam 6-star", "unitform:310000306", "main:atk"],
		["Lasswell", "unitform:100000207", "main:idle"],
		["2B", "unitform:310000105", "main:atk"],
		["2B Neo Vision", "unitform:401013817", "main:brave_shift"],
		["unresolved asset", "unitform:9990196", "main:atk"],
		["monster", "enemy:10000000", "main:idle"],
	]
	for c in cases:
		var tag: String = c[0]
		var key: String = c[1]
		var anim: String = c[2]
		_check(_select_subject_key(key), "%s: subject %s selected" % [tag, key])
		await process_frame
		await _verify_playback(tag, anim)

	# ---------- one more GUI Reconstruct on a remaining ready anim --
	var adam5 := {}
	for s in viewer.subjects:
		if str(s.get("key", "")) == "unitform:310000305":
			adam5 = s
			break
	var ready_anim := ""
	for k in adam5.get("anims", {}).keys():
		if str(adam5["anims"][k].get("status", "")) == "ready":
			ready_anim = k
			break
	if ready_anim != "":
		_select_subject_key("unitform:310000305")
		await process_frame
		_select_anim(ready_anim)
		await process_frame
		viewer.bake_btn.pressed.emit()
		_check(viewer.bake_busy, "Reconstruct launched (%s)" % ready_anim)
		var t1 := Time.get_ticks_msec()
		while viewer.bake_busy and Time.get_ticks_msec() - t1 < 120000:
			await process_frame
		_check(not viewer.bake_busy, "worker finished (no worker_exit)")
		_check(not viewer.bake_status.text.contains("worker_exit"),
			"no worker_exit: '%s'" % viewer.bake_status.text)
		await process_frame
		await process_frame
		_check(viewer.current_anim == ready_anim and viewer._has_clip(),
			"post-bake clip is exact %s" % ready_anim)
		_check(viewer.playing, "post-bake auto-play")
	else:
		print("SKIP: no ready anim left on Adam 5-star")

	print("SUMMARY checks=%d fails=%d" % [checks, fails])
	quit(fails)
