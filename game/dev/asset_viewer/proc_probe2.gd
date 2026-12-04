extends SceneTree
## Does /proc/<pid> exist for a process spawned by OS.create_process?

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# control: a long-lived child
	var pid := OS.create_process("python3",
		PackedStringArray(["-c", "import time;time.sleep(20)"]))
	print("sleep pid=", pid)
	await process_frame
	await process_frame
	var f := FileAccess.open("/proc/%d/stat" % pid, FileAccess.READ)
	print("stat open: ", f != null)
	if f:
		var s := f.get_as_text()
		var rp := s.rfind(")")
		print("state char: '", s[rp+2] if rp+2 < s.length() else "?", "'")
	# cross-check via shell
	var out := []
	OS.execute("ls", ["/proc/%d" % pid], out, true)
	print("ls rc out: ", out)
	var out2 := []
	var rc := OS.execute("cat", ["/proc/%d/cmdline" % pid], out2, true)
	print("cat rc=", rc, " out=", out2)
	# also test FileAccess on /proc/self
	var sf := FileAccess.open("/proc/self/stat", FileAccess.READ)
	print("self stat: ", sf != null)
	quit(0)
