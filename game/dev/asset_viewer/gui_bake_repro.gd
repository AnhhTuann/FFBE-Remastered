extends SceneTree
## V2.11.1b — reproduce the REAL GUI Reconstruct path against the real
## manifest (no fixture). Drives viewer._on_bake_pressed exactly like
## the on-screen button.
##
##   godot --path game -s res://dev/asset_viewer/gui_bake_repro.gd -- \
##     --manifest=<abs manifest.json> --select=unitform:310000305 \
##     --anim=main:idle --shot=/tmp/repro.png --quit

var viewer: Control = null
var _started := false


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_run.call_deferred()
	return false


func _pid_running(pid: int) -> bool:
	if pid <= 0:
		return false
	var f := FileAccess.open("/proc/%d/stat" % pid, FileAccess.READ)
	if f == null:
		print("  /proc open err=", FileAccess.get_open_error(),
			" path=/proc/%d/stat" % pid)
		return false
	var stat := f.get_as_text()
	var rp := stat.rfind(")")
	if rp < 0 or rp + 2 >= stat.length():
		return false
	return stat[rp + 2] != "Z"


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--manifest="):
			pass
	viewer = load("res://dev/asset_viewer/asset_viewer.tscn") \
		.instantiate()
	root.add_child(viewer)
	for i in 30:
		await process_frame
	print("subjects=", viewer.subjects.size())

	var target := {}
	var want_key := ""
	var want_anim := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--select="):
			want_key = a.trim_prefix("--select=")
		elif a.begins_with("--anim="):
			want_anim = a.trim_prefix("--anim=")
	for s in viewer.subjects:
		if str(s.get("key","")) == want_key:
			target = s
			break
	print("target=", target.get("key"), " name=", target.get("name"))
	if target.is_empty():
		print("REPRO: subject not found")
		quit(2)
		return
	viewer._select_subject(target)
	await process_frame
	# pick the requested anim
	var idx := -1
	for i in viewer.anim_names_map.size():
		if viewer.anim_names_map[i] == want_anim:
			idx = i
			break
	if idx < 0:
		# fall back to first ready
		for i in viewer.anim_names_map.size():
			var n: String = viewer.anim_names_map[i]
			var st := str(target.get("anims",{}).get(n,{}).get("status",""))
			if st == "ready":
				idx = i
				break
	print("anim idx=", idx, " name=", viewer.anim_names_map[idx] \
		if idx >= 0 else "?", " play_enabled_state=")
	if idx >= 0:
		viewer.anim_opt.select(idx)
		viewer._on_anim_selected(idx)
		await process_frame
	print("before bake: bake_busy=", viewer.bake_busy,
		" status='", viewer.bake_status.text, "'")
	# THE actual GUI path:
	viewer._on_bake_pressed()
	print("after press: bake_busy=", viewer.bake_busy,
		" pid=", viewer.bake_pid)
	var t0 := Time.get_ticks_msec()
	var last := -1
	while viewer.bake_busy and Time.get_ticks_msec() - t0 < 120000:
		await process_frame
		if Time.get_ticks_msec() - last > 1000:
			last = Time.get_ticks_msec()
			var raw := ""
			var sf := FileAccess.open("/proc/%d/stat" % viewer.bake_pid,
				FileAccess.READ)
			if sf:
				raw = sf.get_as_text().right(80)
			print("  t=", (last-t0)/1000, "s pid=", viewer.bake_pid,
				" alive=", _pid_running(viewer.bake_pid),
				" stat='", raw, "'",
				" status='", viewer.bake_status.text, "'")
	print("FINAL bake_busy=", viewer.bake_busy,
		" status='", viewer.bake_status.text, "'")
	print("current_anim=", viewer.current_anim,
		" frames=", viewer.anim_frames.size(),
		" playing=", viewer.playing)
	# report/log diagnostics
	var rp: String = viewer.bake_report_path
	print("report_path=", rp)
	if rp != "" :
		print("report_exists=", FileAccess.file_exists(rp),
			" log_exists=", FileAccess.file_exists(rp + ".log"))
		if FileAccess.file_exists(rp + ".log"):
			var lf := FileAccess.open(rp + ".log", FileAccess.READ)
			var txt := lf.get_as_text() if lf else ""
			var lines := txt.strip_edges().split("\n")
			for i in range(maxi(0, lines.size()-15), lines.size()):
				print("LOG| ", lines[i])
	await process_frame
	await process_frame
	quit(0)
