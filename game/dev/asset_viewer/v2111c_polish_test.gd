extends SceneTree
## V2.11.1c — Asset Viewer polish regression driver.
##
## Covers: Show-Unavailable-Anims filter (default OFF), preference
## persistence, exact-key selection preservation across filter changes,
## honest fallback when the selected clip becomes hidden, readable
## status labels and the per-character animation summary.
##
##   godot --headless --path game \
##     -s res://dev/asset_viewer/v2111c_polish_test.gd -- \
##     --manifest=<abs fixture_manifest.json>

var viewer: Control = null
var checks := 0
var fails := 0
var _started := false
const CONFIG_PATH := "res://dev/asset_viewer/config.json"
var _saved_config := ""


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		# preserve any existing viewer config — the toggle test writes it
		if FileAccess.file_exists(CONFIG_PATH):
			var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
			if f:
				_saved_config = f.get_as_text()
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


func _find_subject(key: String) -> Dictionary:
	for s in viewer.subjects:
		if str(s.get("key", "")) == key:
			return s
	return {}


func _select_anim(anim_key: String) -> void:
	for i in viewer.anim_names_map.size():
		if viewer.anim_names_map[i] == anim_key:
			viewer.anim_opt.select(i)
			viewer._on_anim_selected(i)
			return


func _visible_keys(s: Dictionary) -> Array:
	var out := []
	for k in s.get("anims", {}).keys():
		if viewer._anim_visible(str(s["anims"][k].get("status", ""))):
			out.append(k)
	return out


func _run() -> void:
	for i in 15:
		await process_frame
	_check(viewer != null and viewer.subjects.size() >= 1,
		"viewer loaded (%d subjects)" % viewer.subjects.size())

	var knight := _find_subject("fixture:knight")
	_check(not knight.is_empty(), "fixture:knight present")
	viewer._select_subject(knight)
	await process_frame

	# ---------- 1. filter default OFF --------------------------------
	_check(viewer.show_unavail_check != null,
		"Show Unavailable checkbox exists")
	_check(not viewer.show_unavail_check.button_pressed,
		"filter defaults OFF")
	var vis := _visible_keys(knight)
	var total: int = knight.get("anims", {}).size()
	_check(vis.size() < total,
		"unavailable slots hidden by default (%d/%d)" % [vis.size(), total])
	_check(not vis.has("main:standby") and not vis.has("main:dying"),
		"no_timing_data slots excluded")
	_check(vis.has("main:idle") and vis.has("main:limit"),
		"baked + ready slots remain visible")
	# every visible map entry must be an eligible status
	var bad := 0
	for k in viewer.anim_names_map:
		if not viewer._anim_visible(str(
				knight["anims"][k].get("status", ""))):
			bad += 1
	_check(bad == 0, "anim_names_map contains only visible slots")

	# ---------- 2. readable labels ------------------------------------
	var labels := []
	for i in viewer.anim_opt.item_count:
		labels.append(viewer.anim_opt.get_item_text(i))
	var joined := " | ".join(labels)
	_check(joined.contains("Ready to reconstruct"),
		"ready anim shows readable label")
	_check(joined.contains("Playable"),
		"baked anim shows 'Playable'")
	_check(not joined.contains("no_timing_data") \
		and not joined.contains("ready)"),
		"raw status codes not in dropdown labels")
	_check(viewer._status_label("stale_cache") == "Rebuild required",
		"stale_cache label")
	_check(viewer._status_label("corrupt_cache") == "Repair required",
		"corrupt_cache label")
	_check(viewer._status_label("invalid_frame_bounds") \
		== "Source frame validation failed", "invalid_frame_bounds label")
	_check(viewer._status_label("no_timing_data") \
		== "Animation unavailable", "no_timing_data label")

	# ---------- 3. per-character summary ------------------------------
	var summary: String = viewer._anim_summary(knight)
	_check(summary.contains("Playable:") \
		and summary.contains("Ready:") \
		and summary.contains("Needs repair:") \
		and summary.contains("Unavailable:"),
		"anim summary has all four buckets: %s" % summary)
	_check(viewer._meta_bbcode(knight).contains("Playable:"),
		"summary shown in Details panel")

	# ---------- 4. toggle ON preserves selection ----------------------
	_select_anim("main:limit")  # ready, visible in both modes
	await process_frame
	_check(viewer.selected_anim_key == "main:limit",
		"precondition: main:limit selected")
	viewer.show_unavail_check.button_pressed = true
	viewer._on_show_unavail_toggled(true)
	await process_frame
	_check(viewer.selected_anim_key == "main:limit",
		"exact key preserved when filter widened")
	_check(viewer.anim_names_map.size() == total,
		"all %d slots shown when enabled" % total)
	# pick a normally-hidden slot and confirm it is now selectable
	_select_anim("main:dying")
	await process_frame
	_check(viewer.selected_anim_key == "main:dying",
		"hidden-status slot selectable while filter ON")

	# ---------- 5. hidden selection falls back honestly ---------------
	viewer.show_unavail_check.button_pressed = false
	viewer._on_show_unavail_toggled(false)
	await process_frame
	_check(viewer.selected_anim_key != "main:dying",
		"hidden selection replaced (got %s)" % viewer.selected_anim_key)
	var anims: Dictionary = knight.get("anims", {})
	var newst := str(anims.get(viewer.selected_anim_key, {}) \
		.get("status", ""))
	_check(viewer._anim_visible(newst),
		"fallback selection is visible (%s)" % newst)
	# fallback must prefer baked idle, never auto-play invalid frames
	_check(viewer.selected_anim_key == "main:idle" \
		or str(anims.get(viewer.selected_anim_key, {}).get(
			"status", "")) == "baked",
		"fallback lands on playable clip")
	_check(not viewer.playing,
		"no playback activated on fallback")

	# ---------- 6. persistence ------------------------------------------
	var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	var cfg = JSON.parse_string(f.get_as_text()) if f else {}
	_check(cfg is Dictionary \
		and bool(cfg.get("show_unavailable_anims", true)) == false,
		"filter preference persisted to config.json")
	# simulate restart: fresh read must reflect last toggle (OFF)
	_check(viewer._pref_show_unavailable() == false,
		"_pref_show_unavailable reads persisted value")

	# ---------- 7. mage: mostly-unavailable subject --------------------
	var mage := _find_subject("fixture:mage")
	viewer._select_subject(mage)
	await process_frame
	_check(viewer.anim_names_map.size() == 1,
		"mage shows only its single visible slot (%d)" \
		% viewer.anim_names_map.size())
	_check(str(viewer.anim_names_map[0]) == "main:attack",
		"mage fallback is its baked attack")

	# ---------- cleanup: restore config -------------------------------
	var out := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if out:
		out.store_string(_saved_config)
		out.close()

	print("SUMMARY checks=%d fails=%d" % [checks, fails])
	quit(1 if fails > 0 else 0)
