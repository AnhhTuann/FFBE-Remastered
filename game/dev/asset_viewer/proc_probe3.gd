extends SceneTree
## Cross-check: spawn the real bake worker via OS.create_process, then
## find the real python pid via pgrep and compare with returned pid.

func _initialize() -> void:
	_run.call_deferred()


func _proc_exists(pid: int) -> bool:
	return pid > 0 and DirAccess.dir_exists_absolute("/proc/%d" % pid)


func _run() -> void:
	var repo := ProjectSettings.globalize_path("res://").path_join("..") \
		.simplify_path()
	var worker := repo.path_join("tools/assets/bake_worker.py")
	var report := ProjectSettings.globalize_path("user://") \
		.path_join("probe3_%d.json" % Time.get_ticks_usec())
	var args := PackedStringArray([worker, repo, "bake",
		"--key", "unitform:310000305", "--report", report,
		"--anims", "move", "--variant", "main"])
	var pid := OS.create_process("python3", args)
	print("returned pid=", pid)
	var t0 := Time.get_ticks_msec()
	for i in 300:
		await process_frame
		if i % 30 == 0:
			var out := []
			OS.execute("pgrep", ["-f", "bake_worker.py"], out, true)
			print("t=%d ret_pid=%d proc_exists=%s pgrep=%s report=%s" % [
				Time.get_ticks_msec() - t0, pid,
				_proc_exists(pid), str(out),
				FileAccess.file_exists(report)])
		if FileAccess.file_exists(report):
			print("REPORT at t=%d" % (Time.get_ticks_msec() - t0))
			break
		if Time.get_ticks_msec() - t0 > 60000:
			break
	# final pgrep
	var out := []
	OS.execute("pgrep", ["-af", "bake_worker.py"], out, true)
	print("final pgrep: ", out)
	quit(0)
