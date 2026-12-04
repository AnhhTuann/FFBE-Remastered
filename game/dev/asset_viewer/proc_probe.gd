extends SceneTree
## Probe OS.create_process exactly as asset_viewer does: python3 + script
## argv, poll /proc/<pid>/stat + /proc/<pid>/cmdline.

func _proc_stat(pid: int) -> String:
	var f := FileAccess.open("/proc/%d/stat" % pid, FileAccess.READ)
	return f.get_as_text() if f else "<no file>"


func _proc_cmdline(pid: int) -> String:
	var f := FileAccess.open("/proc/%d/cmdline" % pid, FileAccess.READ)
	if f == null:
		return "<none>"
	var b := f.get_buffer(f.get_length())
	var parts := []
	for i in b.size():
		if b[i] == 0:
			parts.append("|")
		else:
			parts.append(char(b[i]))
	return "".join(parts)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var repo := ProjectSettings.globalize_path("res://").path_join("..") \
		.simplify_path()
	var worker := repo.path_join("tools/assets/bake_worker.py")
	var report := ProjectSettings.globalize_path("user://") \
		.path_join("probe_report_%d.json" % Time.get_ticks_usec())
	var args := PackedStringArray([worker, repo, "bake",
		"--key", "unitform:310000305", "--report", report,
		"--anims", "idle", "--variant", "main"])
	print("ARGS: ", args)
	print("python3 which: ", OS.execute("which", ["python3"],
		[], true))
	var t0 := Time.get_ticks_msec()
	var pid := OS.create_process("python3", args)
	print("pid=", pid)
	for i in 600:
		await process_frame
		var st := _proc_stat(pid) if pid > 0 else ""
		var state := "?"
		var rp := st.rfind(")")
		if rp >= 0 and rp + 2 < st.length():
			state = st[rp + 2]
		if i % 20 == 0 or state == "Z" or st == "<no file>":
			print("t=%dms state=%s exists=%s cmd=%s" % [
				Time.get_ticks_msec() - t0, state,
				FileAccess.file_exists("/proc/%d" % pid),
				_proc_cmdline(pid).left(160)])
		if FileAccess.file_exists(report):
			print("REPORT APPEARED at t=%dms" %
				(Time.get_ticks_msec() - t0))
			break
		if st == "<no file>" and i > 100:
			print("PROC GONE at t=%dms" % (Time.get_ticks_msec() - t0))
			break
	print("report_exists=", FileAccess.file_exists(report))
	if FileAccess.file_exists(report + ".log"):
		var lf := FileAccess.open(report + ".log", FileAccess.READ)
		var lines := lf.get_as_text().strip_edges().split("\n")
		for i in range(maxi(0, lines.size() - 20), lines.size()):
			print("LOG| ", lines[i])
	quit(0)
