extends SceneTree

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var pid := OS.create_process("python3",
		PackedStringArray(["-c", "import time;time.sleep(15)"]))
	await process_frame
	await process_frame
	var path := "/proc/%d/stat" % pid
	var f := FileAccess.open(path, FileAccess.READ)
	print("open=", f != null, " len=", f.get_length() if f else -1)
	if f:
		print("as_text='", f.get_as_text().left(60), "'")
	var f2 := FileAccess.open(path, FileAccess.READ)
	if f2:
		var line := f2.get_line()
		print("get_line='", line.left(60), "'")
	# dir check
	print("dir_exists=", DirAccess.dir_exists_absolute(
		"/proc/%d" % pid))
	# OS.execute cat
	var out := []
	OS.execute("cat", [path], out, true)
	print("cat='", str(out).left(60), "'")
	quit(0)
