extends SceneTree

func _init() -> void:
	var mgr = V2AudioManager.new(null, null)
	root.add_child(mgr)
	await process_frame
	await process_frame
	var ok = mgr.load_catalog()
	print("catalog_loaded=", ok)
	if not ok:
		print("SKIP: audio catalog not present (local cache only)")
		quit(0)
		return
	var stats = mgr.catalog_stats()
	print("stats=", JSON.stringify(stats))
	var assets = mgr.all_assets()
	var played := 0
	var failed := 0
	for a in assets:
		if str(a.get("category")) != "bgm":
			continue
		if not mgr.asset_status(a).begins_with("decoded"):
			continue
		var p = mgr.play_asset(str(a.get("asset_id")), {"bus": "BGM"})
		if p:
			played += 1
			mgr.stop_bgm()
		else:
			failed += 1
		if played >= 5:
			break
	print("bgm_play played=", played, " failed=", failed)
	# SFX one-shot
	var cues = mgr.search_cues("se_limitburst_gaburasu", 5)
	for c in cues:
		var cn := str(c.get("name", ""))
		var aa := mgr.assets_for_cue(cn)
		for a2 in aa:
			var p2 = mgr.play_asset(str(a2.get("asset_id")), {"bus": "SFX"})
			print("sfx ", cn, " -> ", "OK" if p2 else "FAIL")
			if p2:
				mgr.stop_all_sfx()
			break
	# BGM intro+loop chaining check on first bgm with loop part
	var bgm = mgr._bgm_asset_for("bgm_rsaga_Battle1")
	print("bgm_asset=", bgm.get("cue_name"), " files=",
		JSON.stringify(bgm.get("playback", {}).get("files", {})))
	var ok2 = mgr.play_bgm("bgm_rsaga_Battle1")
	print("play_bgm=", ok2, " playing=", mgr.is_bgm_playing())
	await create_timer(1.0).timeout
	print("after 1s playing=", mgr.is_bgm_playing(),
		" pos=", mgr._bgm_player.get_playback_position())
	quit()
