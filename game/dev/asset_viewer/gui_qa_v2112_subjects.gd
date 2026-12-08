extends SceneTree
## V2.11.2 — rendered visual QA across >=100 subjects on the
## fully reconstructed cache (52k+ clips).
##
## For every sampled subject the script selects it in the REAL viewer,
## picks a baked animation (idle/atk preferred), verifies the clip
## loads with valid frames/texture, advances playback, and captures a
## screenshot for owner review. Results are classified:
##   verified    — clip loads, frames valid, playback advances
##   partial     — loads but flagged anomaly (multi-page/large canvas)
##   incorrect   — manifest says baked but clip fails to load
##   unverified  — no baked animation available for the subject
##
## Screenshots stay local under content-local/reports/v2.11.2/.
##
##   DISPLAY=:0 godot --path game \
##     -s res://dev/asset_viewer/gui_qa_v2112_subjects.gd -- \
##     --manifest=<abs manifest.json>

var viewer: Control = null
var checks := 0
var fails := 0
var _started := false
var results := []

const SHOT_DIR := "/home/tuan/Documents/FFBE-Remastered/" \
	+ "content-local/reports/v2.11.2"
# deterministic representative set: master_ids spanning regions,
## forms, collabs, large-canvas limit attacks and known-problem units
const NAMED := [
	"100023205",  # Rain (strip-1 legacy cache)
	"100007106",  # Beach Time Fina
	"310000304",  # Adam 4-star family
	"343000117",  # large 2130x2748 limit_atk (multi-page)
	"100042017",  # 1763x2187 limit_atk (multi-page)
	"100024605",  # empty CGG frames — must stay unavailable
	"212002217",  # empty CGG dead — must stay unavailable
	"100041207",  # Rain form w/ LBMovie + big limit_atk
	"401001105",  # dual-defect win_before — must stay unavailable
	"100000703",  # delay=0 repaired atk
	"100044837",  # CKR brave shift — intentional invisible frame + eff overlay
	"100044827",  # CKR normal form
	"100013805",  # Lila — GIF-fallback limit_atk (provider_gif)
	"401001106",  # GIF-fallback win/win_before family
	"339000127",  # no_gif limit_atk — documented gap
]
const V2112_IDS := ["100044837", "100013805"]
const ANIM_PREF := ["idle", "atk", "attack", "win", "win_before",
	"limit_atk", "limit", "move", "standby", "magic_atk", "magic",
	"jump", "dead", "dying"]


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		viewer = load("res://dev/asset_viewer/asset_viewer.tscn") \
			.instantiate()
		root.add_child(viewer)
		_run.call_deferred()
	return false


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("PASS: ", msg)
	else:
		fails += 1
		printerr("FAIL: ", msg)


func _shot(path: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var err := img.save_png(path)
	print("shot: %s (%dx%d err=%d)" % [path, img.get_width(),
		img.get_height(), err])


func _baked_anims(s: Dictionary) -> Array:
	var out := []
	for k in s.get("anims", {}).keys():
		var frag: Dictionary = s["anims"][k]
		if str(frag.get("status", "")) == "baked":
			out.append(str(k))
	return out


func _pick_anim(s: Dictionary) -> String:
	var baked := _baked_anims(s)
	if baked.is_empty():
		return ""
	for pref in ANIM_PREF:
		for k in baked:
			if str(k).ends_with(":" + pref) or \
					str(k).split(":")[-1] == pref:
				return k
	return baked[0]


func _select_anim(anim_key: String) -> bool:
	for i in viewer.anim_names_map.size():
		if viewer.anim_names_map[i] == anim_key:
			viewer.anim_opt.select(i)
			viewer._on_anim_selected(i)
			return true
	return false


func _audit_subject(s: Dictionary, shot: bool) -> Dictionary:
	var res := {"key": s.get("key", "?"), "kind": s.get("kind", "?"),
		"name": s.get("name", "?"), "class": "unverified",
		"anim": "", "frames": 0, "pages": 1, "notes": []}
	var anim_key := _pick_anim(s)
	if anim_key == "":
		res["notes"].append("no baked anim")
		return res
	res["anim"] = anim_key
	viewer._select_subject(s)
	for i in 4:
		await process_frame
	if not _select_anim(anim_key):
		res["class"] = "incorrect"
		res["notes"].append("anim not selectable: " + anim_key)
		return res
	for i in 4:
		await process_frame
	if not viewer._has_clip():
		res["class"] = "incorrect"
		res["notes"].append("clip failed to load")
		return res
	var frames: Array = viewer.anim_frames
	var meta: Dictionary = viewer.anim_meta
	res["frames"] = frames.size()
	res["pages"] = viewer.anim_texs.size()
	var bad_delay := false
	for fr in frames:
		if int(fr.get("delay", 0)) <= 0:
			bad_delay = true
	if frames.is_empty() or bad_delay:
		res["class"] = "incorrect"
		res["notes"].append("bad frame data")
		return res
	# playback advance check
	var label0: String = viewer.frame_label.text
	viewer.playing = true
	viewer.play_btn.text = "Pause"
	for i in 20:
		await process_frame
	var advanced: bool = viewer.frame_label.text != label0 or \
		frames.size() <= 1
	viewer.playing = false
	viewer.play_btn.text = "Play"
	if not advanced and frames.size() > 1:
		res["class"] = "incorrect"
		res["notes"].append("playback did not advance")
		return res
	res["class"] = "verified"
	if res["pages"] > 4:
		res["class"] = "partial"
		res["notes"].append("multi-page strip (%d pages)" % res["pages"])
	if shot:
		await _shot("%s/%s_%s.png" % [SHOT_DIR,
			str(s.get("key", "x")).replace(":", "__"),
			anim_key.replace(":", "_")])
	return res


func _run() -> void:
	for i in 30:
		await process_frame
	var nsub: int = viewer.subjects.size() if viewer != null else 0
	_check(viewer != null and nsub > 1000,
		"viewer loaded real manifest (%d subjects)" % nsub)

	# build the audit set: named ids first, then deterministic stride
	# sampling across kinds until >=30 subjects total
	var audit: Array = []
	var seen := {}
	for mid in NAMED:
		for s in viewer.subjects:
			if str(s.get("master_id", "")) == mid and \
					s.get("kind") != "battlebg":
				if not seen.has(s["key"]):
					seen[s["key"]] = true
					audit.append(s)
				break
	# per-kind stride sampling so enemies / vision cards / unresolved
	# identities are represented, not just the leading unitform block
	var by_kind := {}
	for s in viewer.subjects:
		var k := str(s.get("kind", "?"))
		if k == "battlebg" or seen.has(s.get("key", "")) or \
				_baked_anims(s).is_empty():
			continue
		by_kind.get_or_add(k, []).append(s)
	var pools: Array = by_kind.values()
	var cursors := {}
	for i in pools.size():
		cursors[i] = 0
	var pool_i := 0
	while audit.size() < 110 and not pools.is_empty():
		var pi := pool_i % pools.size()
		pool_i += 1
		var pool: Array = pools[pi]
		if pool.is_empty():
			pools.erase(pool)
			continue
		# evenly spaced cursor -> catalog-wide diversity per kind
		var step := maxi(1, int(pool.size() / 40.0))
		var ci: int = cursors.get(pi, 0)
		cursors[pi] = ci + step
		var cand: Dictionary = pool[ci % pool.size()]
		if seen.has(cand.get("key", "")):
			continue
		seen[cand["key"]] = true
		audit.append(cand)
	print("audit subjects: %d" % audit.size())
	_check(audit.size() >= 100, ">=100 subjects sampled (%d)" %
		audit.size())

	var shot_n := 0
	for s in audit:
		var want_shot := shot_n < 8 or str(s.get("key","")) in [
			"unitform:343000117", "unitform:100042017",
			"unitform:100023205", "unitform:100024605"]
		var res: Dictionary = await _audit_subject(s, want_shot)
		results.append(res)
		shot_n += 1 if want_shot else 0
		print("QA %-28s %-10s %-14s %s frames=%d pages=%d %s" % [
			str(res["key"]).left(28), res["kind"], res["class"],
			str(res["anim"]).left(14), res["frames"], res["pages"],
			", ".join(res["notes"])])
	for i in 5:
		await process_frame

	# explicit check: the two repaired oversized-canvas limit attacks
	# must play as multi-page strips
	for mid in ["343000117", "100042017"]:
		for s in viewer.subjects:
			if str(s.get("master_id", "")) == mid:
				var frag: Dictionary = (s.get("anims", {}) \
					as Dictionary).get("main:limit_atk", {})
				_check(str(frag.get("status", "")) == "baked",
					"%s main:limit_atk baked after canvas fix" % mid)
				if str(frag.get("status", "")) == "baked":
					viewer._select_subject(s)
					for i in 4:
						await process_frame
					_select_anim("main:limit_atk")
					for i in 4:
						await process_frame
					_check(viewer._has_clip() and \
						viewer.anim_texs.size() > 1,
						"%s limit_atk plays multi-page (%d pages)" % [
							mid, viewer.anim_texs.size()])
					var fr: Array = viewer.anim_frames
					_check(fr.size() > 10,
						"%s limit_atk has %d frames" % [mid, fr.size()])
				break

	# summary classification
	var cls := {}
	for r in results:
		cls[r["class"]] = int(cls.get(r["class"], 0)) + 1
	print("CLASSIFICATION: ", cls)
	var n_verified := int(cls.get("verified", 0))
	var n_incorrect := int(cls.get("incorrect", 0))
	_check(n_verified >= 20,
		">=20 subjects verified playable (%d)" % n_verified)
	_check(n_incorrect == 0,
		"no baked clip failed to load (%d incorrect)" % n_incorrect)
	# known-failed animations must remain unavailable — no fabricated
	# clip may appear for them in the manifest
	for pair in [["unitform:100024605", "main:jump"],
			["unitform:212002217", "main:dead"],
			["unitform:339000127", "main:limit_atk"],
			["enemy:2052410", "main:idle"]]:
		var skey: String = pair[0]
		var akey: String = pair[1]
		var ok := false
		for s in viewer.subjects:
			if str(s.get("key", "")) == skey:
				var st := str((s.get("anims", {}) as Dictionary) \
					.get(akey, {}).get("status", "absent"))
				_check(st != "baked",
					"%s %s stays unavailable (status=%s)" % [
						skey, akey, st])
				ok = true
				break
		_check(ok, "%s present in manifest" % skey)

	# ---- V2.11.2 targeted checks ----
	# CKR brave-shift limit_atk: 11 frames, intentional invisible
	# frame idx5 (delay=182) is SOURCE-faithful; companion
	# limit_atkeff overlay must activate in the dev viewer.
	for s in viewer.subjects:
		if str(s.get("key", "")) == "unitform:100044837":
			viewer._select_subject(s)
			for i in 4:
				await process_frame
			_select_anim("main:limit_atk")
			for i in 4:
				await process_frame
			_check(viewer._has_clip(),
				"CKR 837 limit_atk clip loads")
			_check(viewer.anim_frames.size() == 11,
				"CKR 837 limit_atk has 11 frames (got %d)" %
				viewer.anim_frames.size())
			_check(viewer.eff_anim_key == "main:limit_atkeff",
				"CKR eff overlay active (got '%s')" %
				viewer.eff_anim_key)
			_check(viewer.eff_frames.size() == 48,
				"CKR eff track 48 frames (got %d)" %
				viewer.eff_frames.size())
			break
	# GIF-fallback clip must load and play (provider_gif provenance)
	for s in viewer.subjects:
		if str(s.get("key", "")) == "unitform:100013805":
			viewer._select_subject(s)
			for i in 4:
				await process_frame
			_select_anim("main:limit_atk")
			for i in 4:
				await process_frame
			_check(viewer._has_clip(),
				"GIF-fallback limit_atk loads (Lila)")
			_check(viewer.anim_frames.size() > 0,
				"GIF-fallback has frames")
			var gj := str((s.get("anims", {}) as Dictionary) 				.get("main:limit_atk", {}).get("json", ""))
			if gj != "" and FileAccess.file_exists(gj):
				var f := FileAccess.open(gj, FileAccess.READ)
				var gm = JSON.parse_string(f.get_as_text())
				_check(str(gm.get("source_kind", "")) == "provider_gif",
					"GIF clip keeps provider_gif provenance")
			break

	print("SUMMARY checks=%d fails=%d subjects=%d" % [
		checks, fails, results.size()])
	quit(1 if fails > 0 else 0)
