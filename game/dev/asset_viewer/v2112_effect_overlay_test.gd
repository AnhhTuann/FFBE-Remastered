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

		# --- V2.11.2 fidelity: source-space composite alignment ---
		_check(viewer.anim_meta.get("src_min") is Dictionary,
			"sprite clip carries src_min")
		_check(viewer.eff_meta.get("src_min") is Dictionary,
			"effect clip carries src_min")
		_check(viewer._eff_source_aligned(),
			"composite uses shared source coordinate space")
		# transform must place eff_rect at sprite_tl + delta*s —
		# nonzero offset proves it is NOT the legacy centered mode
		if viewer.preview_holder.size.x > 0:
			viewer._update_eff_transform()
			var hs: Vector2 = viewer.preview_holder.size
			var fw: float = float(viewer.anim_frames[0].get("w", 1))
			var fh: float = float(viewer.anim_frames[0].get("h", 1))
			var s: float = minf(hs.x / fw, hs.y / fh)
			var du: Vector2 = (viewer._eff_vec(viewer.eff_meta,
				"union_bounds")
				+ viewer._eff_vec(viewer.eff_meta, "src_min")) \
				- (viewer._eff_vec(viewer.anim_meta,
				"union_bounds")
				+ viewer._eff_vec(viewer.anim_meta, "src_min"))
			var want: Vector2 = Vector2((hs.x - fw * s) * 0.5,
				(hs.y - fh * s) * 0.5) + du * s
			_check(viewer.eff_rect.position.distance_to(want) < 0.5,
				"eff_rect positioned in source space "
				+ "(got %s want %s)" % [viewer.eff_rect.position,
					want])
		# FX mode diagnostics must not alter clip data
		var nf: int = viewer.eff_frames.size()
		viewer._on_fx_mode(1)
		_check(not viewer.eff_rect.visible,
			"FX sprite-only hides effect")
		_check(viewer.preview_rect.visible,
			"FX sprite-only keeps sprite")
		viewer._on_fx_mode(2)
		_check(not viewer.preview_rect.visible,
			"FX effect-only hides sprite")
		viewer._on_fx_mode(0)
		_check(viewer.eff_rect.visible and viewer.preview_rect.visible,
			"FX composite restores both layers")
		_check(viewer.eff_frames.size() == nf,
			"FX mode does not alter effect frames")

		# --- V2.11.2 final gate: view modes + shared timeline ---
		# Fit Composite must position BOTH layers manually from the
		# stable all-frames source union
		viewer._on_view_mode(1)
		_check(viewer.preview_rect.stretch_mode == \
			TextureRect.STRETCH_SCALE,
			"Fit Composite: sprite manual scale")
		_check(viewer.preview_rect.position != Vector2.ZERO \
			or viewer.preview_rect.size.x > 0,
			"Fit Composite: sprite positioned")
		# Native Scale: fixed zoom, pivot anchor
		viewer._on_view_mode(2)
		viewer.view_zoom = 2.0
		viewer._update_view_transform()
		var want_w: float = float(viewer.anim_frames[0].get("w", 1)) * 2.0
		_check(absf(viewer.preview_rect.size.x - want_w) < 0.5,
			"Native Scale: sprite at 2x source px")
		var pos_before: Vector2 = viewer.preview_rect.position
		viewer.view_pan = Vector2(30, -10)
		viewer._update_view_transform()
		_check(viewer.preview_rect.position != pos_before,
			"Native Scale: pan moves sprite")
		# back to Fit Sprite restores keep-aspect path
		viewer._on_view_mode(0)
		_check(viewer.preview_rect.stretch_mode == \
			TextureRect.STRETCH_KEEP_ASPECT_CENTERED,
			"Fit Sprite restored after manual modes")
		# shared master clock: effect follows anim_time, not own wrap
		viewer.playing = true
		viewer.anim_time = 1.0
		viewer._process(0.0)
		_check(viewer.eff_time == viewer.anim_time,
			"effect shares sprite master clock")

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
