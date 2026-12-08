extends SceneTree
## V2.11.2 phase D — dev-only composite effect-overlay PoC regression.
##
## Verifies that selecting a clip with a baked companion effect track
## (e.g. unitform:100044837 main:limit_atk -> main:limit_atkeff)
## loads the effect clip into the overlay layer, and that clips
## without companions leave the overlay empty.
##
##   FFBE_CACHE_ROOT=<ssd cache> godot --headless --path game \
##     -s res://dev/asset_viewer/v2112_effect_overlay_test.gd -- \
##     --manifest=<abs SSD manifest.json>

var viewer: Control = null
var checks := 0
var fails := 0
var _started := false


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
		print("FAIL: ", msg)


func _find_subject(key: String) -> Dictionary:
	for s in viewer.subjects:
		if str(s.get("key", "")) == key:
			return s
	return {}


func _select_anim(anim_key: String) -> bool:
	var idx: int = viewer.anim_names_map.find(anim_key)
	if idx < 0:
		return false
	viewer._on_anim_selected(idx)
	return true


func _run() -> void:
	# wait for manifest load
	var waited := 0
	while viewer.subjects.is_empty() and waited < 600:
		await process_frame
		waited += 1
	_check(not viewer.subjects.is_empty(), "manifest loaded")

	# --- CKR brave shift: limit_atk has companion limit_atkeff ---
	var ckr := _find_subject("unitform:100044837")
	_check(not ckr.is_empty(), "CKR 100044837 subject present")
	if not ckr.is_empty():
		viewer._select_subject(ckr)
		var ok := _select_anim("main:limit_atk")
		_check(ok, "main:limit_atk selectable")
		_check(viewer.current_anim == "main:limit_atk",
			"limit_atk clip loaded")
		_check(viewer.eff_anim_key != "",
			"effect overlay activated (got '%s')" % viewer.eff_anim_key)
		_check(viewer.eff_frames.size() > 0,
			"effect frames loaded (%d)" % viewer.eff_frames.size())
		_check(viewer.eff_rect != null and viewer.eff_rect.visible,
			"effect rect visible")
		_check(viewer.eff_anim_key == "main:limit_atkeff"
			or viewer.eff_anim_key == "main:limit_atk_atkeff",
			"effect key is a known companion")

	# --- same subject, anim without companion -> overlay cleared ---
	if not ckr.is_empty():
		_select_anim("main:idle")
		_check(viewer.eff_anim_key == "",
			"idle leaves overlay empty (got '%s')" % viewer.eff_anim_key)
		_check(viewer.eff_frames.is_empty(), "idle eff frames cleared")
		if viewer.eff_rect:
			_check(not viewer.eff_rect.visible, "eff rect hidden")

	# --- subject with no effect tracks at all ---
	var plain := _find_subject("unitform:100044827")
	if not plain.is_empty():
		viewer._select_subject(plain)
		_select_anim("main:limit_atk")
		# 100044827 has no eff track -> overlay must stay empty
		_check(viewer.eff_anim_key == "",
			"CKR normal form: no eff companion (got '%s')"
			% viewer.eff_anim_key)

	print("SUMMARY checks=%d fails=%d" % [checks, fails])
	quit(1 if fails > 0 else 0)
