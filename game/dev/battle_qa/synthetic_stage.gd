extends SceneTree
## Run only in a disposable project prepared by tools/combat/synthetic_stage.py.

var failed := false


func _init() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL ", label)
		failed = true


func _run() -> void:
	await process_frame
	if not FileAccess.file_exists(V2BattleAssets.cache_root().path_join("synthetic.flag")):
		printerr("Missing isolated synthetic fixture")
		quit(1)
		return
	V2BattleAssets.directory_aliases = {"enemy:QA:999@base": "900101"}
	check(V2BattleAssets.clip_dir_for("enemy:QA:999@base").ends_with("enemy__900101/main"), "explicit alias")
	V2BattleAssets.directory_aliases["enemy:QA:998@base"] = "900101"
	check(V2BattleAssets.clip_dir_for("enemy:QA:999@base") == "", "collision refused")
	check(V2BattleAssets.clip_dir_for("enemy:QA:90010100@base") == "", "no prefix fallback")
	V2BattleAssets.directory_aliases.clear()
	var viewer = load("res://dev/asset_viewer/asset_viewer.gd").new()
	viewer.view_zoom = 2.0
	viewer.view_pan = Vector2(8, 4)
	for w in [48, 120, 240]:
		viewer.anim_frames = [{"w":w, "h":60, "x":w, "pivot_x":24-w, "pivot_y":52}]
		var rect: Dictionary = viewer._layer_transform("sprite", Vector2(600, 400))
		check(rect.size.x == w * 2 and rect.pos == Vector2(260, 260), "locked scale and anchor")
	viewer.free()
	var sc := V2BattleScenario.load("res://v2/tests/fixtures/battle_scenarios/synthetic_multi.json")
	for i in 4:
		sc.allies().append(sc.allies()[0].duplicate(true))
	for i in 2:
		sc.enemies().append(sc.enemies()[0].duplicate(true))
	for foe in sc.enemies():
		foe.stats.hp = 450
	if "--duel" in OS.get_cmdline_user_args():
		sc.data.allies.resize(2)
		sc.data.enemies.resize(1)
	var ad := V2CombatDataAdapter.new(ProjectSettings.globalize_path("res://v2/tests/fixtures/combat_engine"))
	var p := V2BattlePresenter.new(ad)
	root.add_child(p)
	p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	print("stage ", p.size)
	AudioServer.set_bus_mute(AudioServer.get_bus_index("BGM"), true)
	p.command_needed.connect(func(uid):
		var result := p.issue_command(uid, "attack")
		if result.get("reason") == "target_required":
			p.pick_target(result.candidates[0]))
	if not p.start_battle(sc):
		quit(1)
		return
	p.set_speed(1.4 if "--fast" in OS.get_cmdline_user_args() else 1.0)
	for v in p._views.values():
		check(v.anim.has_clip("idle"), "idle loaded")
		var tex: AtlasTexture = v.anim._view.texture
		check(tex.filter_clip and tex.region.size.is_equal_approx(Vector2(48, 52)), "atlas region")
		check(not v.anim.has_clip("outside"), "invalid atlas rejected")
		var image := tex.get_image()
		check(image.get_pixel(0, 0).a == 0 and image.get_pixel(20, 28).a == 1, "alpha")
		check(v.hp_bar.get_rect().end.y < v.mp_bar.position.y, "HP MP spacing")
		check(v.lb_bar.get_rect().end.y < v.hp_bar.position.y, "LB spacing")
		check(v.anim.material == null, "normal transparent blend")
	for i in 2200:
		await process_frame
		if p.is_battle_finished():
			break
	check(p.battle_result() == "victory" and p.is_battle_finished(), "victory")
	for u in p.state.units:
		if u.is_enemy:
			check(not p._views[u.uid].visible, "enemy retirement")
	var events := {}
	for record in p.audio_report().trace:
		print(JSON.stringify(record))
		if record.result == "started":
			check(record.active and record.bus == "SFX" and not record.muted, "SFX playback")
			events[record.event] = true
	check(events.has("action_start") and events.has("hit"), "dispatch")
	await create_timer(0.5).timeout
	print("synthetic stage ", "FAIL" if failed else "PASS")
	p.queue_free()
	await process_frame
	ad.close()
	quit(1 if failed else 0)
