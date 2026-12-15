extends SceneTree
## V2.12D battle QA runner — drives V2BattlePresenter headful and
## captures viewport screenshots + an audio/event report.
##
## Usage:
##   godot --path game -s res://dev/battle_qa/battle_qa.gd -- \
##       --scenario=<abs path.json> [--mode=auto|play] \
##       [--shots=2,8,20] [--outdir=/tmp/battle_qa] [--seed=N] \
##       [--bg=<stem|battlebg:key|file>] [--size=WxH]
##
## --mode=auto uses scenario.commands (scripted allies); --mode=play
## makes the harness issue Attack+first-target for every ally prompt.
## Screenshots are taken at the given seconds after battle start.

var _presenter: V2BattlePresenter = null
var _adapter: V2CombatDataAdapter = null
var _scenario_path := ""
var _mode := "auto"
var _bg := ""
var _shots: Array = [3.0, 10.0]
var _outdir := "/tmp/battle_qa"
var _bgdiff := false   # also capture bg-only frame for sprite diffing
var _mute_bgm := false # V2.12D.4 isolated-audio QA: mute BGM bus
var _mute_sfx := false # V2.12D.4 isolated-audio QA: mute SFX bus
var _t0 := 0.0
var _shot_idx := 0
var _play_commands := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--scenario="):
			_scenario_path = a.trim_prefix("--scenario=")
		elif a.begins_with("--mode="):
			_mode = a.trim_prefix("--mode=")
		elif a.begins_with("--shots="):
			_shots = []
			for s in a.trim_prefix("--shots=").split(","):
				_shots.append(float(s))
		elif a.begins_with("--size="):
			var wh := a.trim_prefix("--size=").split("x")
			if wh.size() == 2:
				root.size = Vector2i(int(wh[0]), int(wh[1]))
		elif a.begins_with("--bg="):
			_bg = a.trim_prefix("--bg=")
		elif a.begins_with("--outdir="):
			_outdir = a.trim_prefix("--outdir=")
		elif a == "--bgdiff":
			_bgdiff = true
		elif a == "--mute-bgm":
			_mute_bgm = true
		elif a == "--mute-sfx":
			_mute_sfx = true
	DirAccess.make_dir_recursive_absolute(_outdir)
	if _scenario_path == "":
		# default: first real-data scenario
		var dir := ProjectSettings.globalize_path("res://") \
			.path_join("../content-local/combat/scenarios")
		for fn in DirAccess.get_files_at(dir):
			if fn.ends_with(".json"):
				_scenario_path = dir.path_join(fn)
				break
	if _scenario_path == "":
		printerr("no scenario")
		quit(2)
		return
	var sc := V2BattleScenario.load(_scenario_path)
	if not sc.is_valid():
		printerr("scenario invalid: %s" % str(sc.errors))
		quit(2)
		return
	_adapter = V2CombatDataAdapter.new()
	if not _adapter.is_ready():
		printerr("adapter not ready")
		quit(2)
		return
	_presenter = V2BattlePresenter.new()
	_presenter.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(_presenter)
	_presenter.adapter = _adapter
	_presenter.command_needed.connect(_on_command_needed)
	_presenter.battle_finished.connect(_on_finished)
	if not _presenter.start_battle(sc, _bg):
		printerr("start_battle failed")
		quit(2)
		return
	# V2.12D.4: isolated audio QA — mute whole buses so recordings can
	# prove BGM-only / SFX-only / mixed playback independently.
	if _mute_bgm:
		var bi := AudioServer.get_bus_index("BGM")
		if bi >= 0:
			AudioServer.set_bus_mute(bi, true)
	if _mute_sfx:
		var si := AudioServer.get_bus_index("SFX")
		if si >= 0:
			AudioServer.set_bus_mute(si, true)
		# battle SFX also route through UI/Voice rarely — mute Voice
		# too so "SFX disabled" is truly silent except UI blips
		var vi := AudioServer.get_bus_index("Voice")
		if vi >= 0:
			AudioServer.set_bus_mute(vi, true)
	_t0 = Time.get_ticks_msec() / 1000.0
	print("QA battle started: %s mode=%s shots=%s" % [
		_scenario_path.get_file(), _mode, str(_shots)])


func _process(_delta: float) -> bool:
	if _presenter == null:
		return false
	var now := Time.get_ticks_msec() / 1000.0 - _t0
	# screenshots at scheduled times
	while _shot_idx < _shots.size() \
			and now >= float(_shots[_shot_idx]):
		_capture("shot_%02d_t%04.1f" % [_shot_idx, now])
		_shot_idx += 1
	# play mode: auto-issue attack on each command prompt
	if _mode == "play" and _presenter.engine:
		var u = _presenter.engine.awaiting_actor()
		if u != null:
			var res: Dictionary = _presenter.issue_command(
				u.uid, "attack")
			if str(res.get("reason", "")) == "target_required":
				var c: Array = res.get("candidates", [])
				if not c.is_empty():
					_presenter.pick_target(int(c[0]))
					_play_commands += 1
			elif res.get("ok", false):
				_play_commands += 1
	# timeout guard
	if now > 240.0:
		printerr("QA timeout")
		_report()
		quit(3)
	return false


func _on_command_needed(_uid: int) -> void:
	pass   # handled in _process polling


func _on_finished(result: String, _st) -> void:
	# drain remaining events then capture final frame
	var frames := 0
	while frames < 1200 and not _presenter.is_battle_finished():
		await process_frame
		frames += 1
	_capture("final_%s" % result)
	_report()
	quit(0 if result == "victory" or result == "defeat" else 1)


func _capture(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img == null or img.is_empty():
		print("capture failed (headless?)")
		return
	var path := _outdir.path_join(name + ".png")
	var err := img.save_png(path)
	print("capture %s -> %s (err=%d)" % [name, path, err])
	if _bgdiff and _presenter != null \
			and _presenter.actor_layer != null:
		# bg-only twin frame: hide actors and FREEZE the tree so
		# animations/tweens cannot advance between the two captures —
		# otherwise a mid-swing sprite diffs against its own next
		# frame and smears into bogus blobs. SceneTree._process keeps
		# running; only node processing pauses.
		paused = true
		_presenter.actor_layer.visible = false
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var img2 := root.get_texture().get_image()
		if img2 != null and not img2.is_empty():
			var p2 := _outdir.path_join(name + "_bgonly.png")
			var e2 := img2.save_png(p2)
			print("capture %s -> %s (err=%d)" % [name + "_bgonly", p2, e2])
		_presenter.actor_layer.visible = true
		paused = false


func _report() -> void:
	if _presenter == null:
		return
	var st = _presenter.state
	print("== QA REPORT ==")
	print("scenario: %s" % _scenario_path)
	print("bg_override: %s" % (_bg if _bg != "" else "(scenario/default)"))
	if _presenter.bg_rect and _presenter.bg_rect.texture:
		print("bg_resolved: %s" % str(
			_presenter.bg_rect.tooltip_text))
	print("mode: %s  play_commands=%d" % [_mode, _play_commands])
	if st:
		print("result: %s (%s) turns=%d events=%d warnings=%d"
			% [st.result, st.result_reason, st.turn_number,
				st.events.size(), st.warnings.size()])
		var counts := {}
		for e in st.events:
			counts[e["type"]] = int(counts.get(e["type"], 0)) + 1
		print("event_counts: %s" % JSON.stringify(counts))
		for u in st.units:
			print("  unit uid=" + str(u.uid) + " " + str(u.display_name)
				+ " side=" + str(u.side) + " alive=" + str(u.alive)
				+ " hp=" + str(u.hp) + "/" + str(u.hp_max)
				+ " mp=" + str(u.mp) + "/" + str(u.mp_max)
				+ " fx=" + str(u.active_effects.size())
				+ " buffs=" + str(u.buffs.size())
				+ " lb=" + str(u.lb_gauge))
	var ar := _presenter.audio_report()
	print("audio stats: %s" % JSON.stringify(ar.get("stats", {})))
	var missing: Dictionary = ar.get("missing", {})
	if not missing.is_empty():
		print("audio missing: %s" % JSON.stringify(missing))
	# clip resolution report per unit
	for uid in _presenter._views.keys():
		var v = _presenter._views[uid]
		var clips := V2BattleAssets.available_clips(v.clip_dir)
		print("  view uid=%d real=%s clips=%d first=%s" % [
			uid, v.real_asset, clips.size(),
			str(clips.slice(0, mini(6, clips.size())))])
	# layout metrics — sprite rect, feet position vs shared ground line
	for row in _presenter.layout_report():
		var feet_ok := absf(float(row.feet_y) - float(row.ground_y)) < 24.0
		print("  layout uid=%d %s side=%s rect=%s feet_y=%s ground_y=%s scale=%s real=%s sem=%s %s"
			% [row.uid, row.name, row.side, str(row.rect), row.feet_y,
				row.ground_y, row.scale, row.real, str(row.sem),
				"OK" if feet_ok else "OFF-GROUND"])
