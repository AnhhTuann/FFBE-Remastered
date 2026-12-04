extends Control
## V2 boot: mounts the screen root and opens the Crimson Eclipse title.

@onready var _root: Control = $ScreenRoot


func _ready() -> void:
	V2.set_screen_root(_root)
	V2.settings.apply_display()
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with("--v2-winsize="):
			var wh := a.trim_prefix("--v2-winsize=").split("x")
			if wh.size() == 2:
				get_window().size = Vector2i(int(wh[0]), int(wh[1]))
		elif a == "--v2-fs":
			get_window().mode = Window.MODE_FULLSCREEN
	var screen := "res://v2/screens/title_screen.gd"
	var args := {}
	var showcase := false
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a == "--v2-showcase":
			showcase = true
		elif a.begins_with("--v2-screen="):
			var name := a.trim_prefix("--v2-screen=")
			screen = "res://v2/screens/%s_screen.gd" % name
			if name == "save_select":
				args = {"mode": "new"}
	if showcase:
		V2.goto_screen("res://v2/showcase/anim_showcase.tscn", "showcase")
	else:
		V2.goto_screen(screen, "boot", args)
	_bench_if_requested()
	_shot_if_requested()


func _bench_if_requested() -> void:
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with("--v2-bench="):
			var secs := float(a.trim_prefix("--v2-bench="))
			_bench(secs)


func _bench(secs: float) -> void:
	# warmup then measure steady-state fps
	await get_tree().create_timer(1.0).timeout
	var frames0 := Engine.get_process_frames()
	var t0 := Time.get_ticks_msec()
	await get_tree().create_timer(secs).timeout
	var frames1 := Engine.get_process_frames()
	var dt := (Time.get_ticks_msec() - t0) / 1000.0
	print("BENCH %s: %.1f fps over %.1fs, mem=%.1fMB" % [
		get_tree().current_scene.name if get_tree().current_scene
		else "?", (frames1 - frames0) / dt, dt,
		OS.get_static_memory_usage() / 1048576.0])


func _shot_if_requested() -> void:
	var shot := ""
	var do_quit := false
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with("--shot="):
			shot = a.trim_prefix("--shot=")
		elif a == "--quit":
			do_quit = true
	if shot == "":
		return
	for i in 12:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	print("screenshot saved: %s (err=%d) fps=%.1f mem=%.1fMB" % [
		shot, img.save_png(shot), Engine.get_frames_per_second(),
		OS.get_static_memory_usage() / 1048576.0])
	if do_quit:
		get_tree().quit()
