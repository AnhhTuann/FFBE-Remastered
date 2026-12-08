extends SceneTree
## V2.11.2 promotion gate — pixel-level proof that the dev-only effect
## overlay composites VISIBLY during CKR 100044837's intentional
## ~3.03 s sprite-invisible window (main:limit_atk frame idx 5,
## delay=182 ticks @60 fps).
##
## This is NOT just "frames loaded" or "node visible": the test seeks
## the viewer's own playback clocks into the invisible window, lets the
## real _process apply frames, then verifies (a) the sprite AtlasTexture
## region is the invisible frame, (b) the effect AtlasTexture region
## contains opaque pixels, and (c) an offscreen alpha composite of the
## exact displayed regions yields visible output.
##
##   FFBE_CACHE_ROOT=<ssd cache> DISPLAY=:0 godot --path game \
##     -s res://dev/asset_viewer/v2112_ckr_composite_test.gd -- \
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


func _opaque_count(img: Image, rect: Rect2i) -> int:
	var n := 0
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if img.get_pixel(x, y).a > 0.5:
				n += 1
	return n


func _atlas_region(tex: Texture2D) -> Rect2:
	if tex is AtlasTexture:
		return (tex as AtlasTexture).region
	return Rect2()


func _frame_index_for_region(frames: Array, region: Rect2) -> int:
	for i in frames.size():
		var fr: Dictionary = frames[i]
		if Rect2(fr["x"], fr["y"], fr["w"], fr["h"]).is_equal_approx(region):
			return i
	return -1


## Extract a frame region and fit it into a box canvas preserving
## aspect ratio, centered — mirrors TextureRect
## STRETCH_KEEP_ASPECT_CENTERED used by preview/eff rects.
func _fit_region(img: Image, rect: Rect2i, box: Vector2i) -> Image:
	if rect.size.x <= 0 or rect.size.y <= 0:
		return null
	var region := img.get_region(rect)
	var scale := minf(float(box.x) / rect.size.x,
		float(box.y) / rect.size.y)
	var nw := maxi(1, int(round(rect.size.x * scale)))
	var nh := maxi(1, int(round(rect.size.y * scale)))
	region.resize(nw, nh, Image.INTERPOLATE_NEAREST)
	var canvas := Image.create(box.x, box.y, false, Image.FORMAT_RGBA8)
	canvas.fill(Color(0, 0, 0, 0))
	var ox := (box.x - nw) / 2
	var oy := (box.y - nh) / 2
	canvas.blend_rect(region, Rect2i(0, 0, nw, nh),
		Vector2i(ox, oy))
	return canvas


## Replicates the viewer's accumulation logic to find which frame index
## is displayed at time t.
func _index_at_time(frames: Array, meta: Dictionary, t: float) -> int:
	var fps: float = meta.get("fps", 60.0)
	var acc := 0.0
	var idx := 0
	for i in frames.size():
		var dur: float = frames[i].get("delay", 1) / fps
		if acc + dur > t:
			idx = i
			break
		acc += dur
		idx = i
	return idx


func _run() -> void:
	var waited := 0
	while viewer.subjects.is_empty() and waited < 600:
		await process_frame
		waited += 1
	_check(not viewer.subjects.is_empty(), "manifest loaded")

	var ckr := _find_subject("unitform:100044837")
	_check(not ckr.is_empty(), "CKR 100044837 subject present")
	if ckr.is_empty():
		print("SUMMARY checks=%d fails=%d" % [checks, fails])
		quit(1)
		return

	viewer._select_subject(ckr)
	var idx: int = viewer.anim_names_map.find("main:limit_atk")
	_check(idx >= 0, "main:limit_atk selectable")
	viewer._on_anim_selected(idx)
	await process_frame

	# locate the intentional invisible frame: longest-delay frame whose
	# strip region is fully transparent
	var inv_i := -1
	var inv_delay := 0.0
	for i in viewer.anim_frames.size():
		var fr: Dictionary = viewer.anim_frames[i]
		var pg := int(fr.get("page", 0))
		if pg < 0 or pg >= viewer.anim_texs.size():
			continue
		var img: Image = viewer.anim_texs[pg].get_image()
		if img == null:
			continue
		var rect := Rect2i(int(fr["x"]), int(fr["y"]),
			int(fr["w"]), int(fr["h"]))
		if _opaque_count(img, rect) == 0 \
				and float(fr.get("delay", 0)) > inv_delay:
			inv_i = i
			inv_delay = float(fr.get("delay", 0))
	_check(inv_i >= 0, "invisible frame located (idx=%d delay=%s)"
		% [inv_i, inv_delay])
	_check(inv_i == 5 and inv_delay == 182.0,
		"invisible window matches audit: idx5 delay=182 (~3.03s)")
	if inv_i < 0:
		print("SUMMARY checks=%d fails=%d" % [checks, fails])
		quit(1)
		return

	# effect overlay must be active for this clip
	_check(viewer.eff_anim_key != "", "effect overlay active")
	_check(not viewer.eff_frames.is_empty(), "effect frames loaded")
	if viewer.eff_frames.is_empty():
		print("SUMMARY checks=%d fails=%d" % [checks, fails])
		quit(1)
		return

	# compute the invisible window in clip time
	var fps: float = viewer.anim_meta.get("fps", 60.0)
	var t0 := 0.0
	for i in inv_i:
		t0 += float(viewer.anim_frames[i].get("delay", 1)) / fps
	var t1 := t0 + inv_delay / fps
	var tmid := (t0 + t1) * 0.5
	print("INVISIBLE_WINDOW t=[%.3f, %.3f] mid=%.3f" % [t0, t1, tmid])

	# seek both clocks into the window and let the real _process apply
	viewer.playing = true
	viewer.anim_time = tmid
	viewer.eff_time = tmid
	await process_frame
	await process_frame

	# (a) sprite applied frame must be the invisible one
	var sregion := _atlas_region(viewer.preview_rect.texture)
	var sidx := _frame_index_for_region(viewer.anim_frames, sregion)
	_check(sidx == inv_i,
		"sprite displays invisible frame idx=%d (got %d)" % [inv_i, sidx])

	# (b) effect overlay applied a frame with real pixels
	var eregion := _atlas_region(viewer.eff_rect.texture)
	var eidx := _frame_index_for_region(viewer.eff_frames, eregion)
	_check(eidx >= 0, "effect frame applied (idx=%d)" % eidx)
	var epg := int(viewer.eff_frames[eidx].get("page", 0)) \
		if eidx >= 0 else -1
	var eopaque := 0
	if eidx >= 0 and epg >= 0 and epg < viewer.eff_texs.size():
		var eimg: Image = viewer.eff_texs[epg].get_image()
		if eimg != null:
			var er := Rect2i(int(viewer.eff_frames[eidx]["x"]),
				int(viewer.eff_frames[eidx]["y"]),
				int(viewer.eff_frames[eidx]["w"]),
				int(viewer.eff_frames[eidx]["h"]))
			eopaque = _opaque_count(eimg, er)
	_check(eopaque > 100,
		"effect frame has visible pixels (opaque=%d)" % eopaque)

	# (c) display-space composite: both TextureRects use
	# STRETCH_KEEP_ASPECT_CENTERED over the same full rect, so each
	# frame is fit-to-box and centered. Reproduce that transform:
	# scale each frame region into a common 256x192 canvas, then blend
	# effect over sprite — must yield visible output while the sprite
	# region alone is fully transparent.
	var composite_visible := false
	if sidx == inv_i and eidx >= 0 and epg >= 0 \
			and epg < viewer.eff_texs.size():
		var spg := int(viewer.anim_frames[inv_i].get("page", 0))
		if spg >= 0 and spg < viewer.anim_texs.size():
			var simg: Image = viewer.anim_texs[spg].get_image()
			var eimg: Image = viewer.eff_texs[epg].get_image()
			if simg != null and eimg != null:
				var srect := Rect2i(int(viewer.anim_frames[inv_i]["x"]),
					int(viewer.anim_frames[inv_i]["y"]),
					int(viewer.anim_frames[inv_i]["w"]),
					int(viewer.anim_frames[inv_i]["h"]))
				var erect := Rect2i(int(viewer.eff_frames[eidx]["x"]),
					int(viewer.eff_frames[eidx]["y"]),
					int(viewer.eff_frames[eidx]["w"]),
					int(viewer.eff_frames[eidx]["h"]))
				const BOX := Vector2i(256, 192)
				var comp := Image.create(BOX.x, BOX.y, false,
					Image.FORMAT_RGBA8)
				comp.fill(Color(0, 0, 0, 0))
				var sscaled := _fit_region(simg, srect, BOX)
				var escaled := _fit_region(eimg, erect, BOX)
				if sscaled != null and escaled != null:
					for y in range(BOX.y):
						for x in range(BOX.x):
							var sp: Color = sscaled.get_pixel(x, y)
							var ep: Color = escaled.get_pixel(x, y)
							comp.set_pixel(x, y, ep.blend(sp))
					var vis := 0
					for y in range(BOX.y):
						for x in range(BOX.x):
							if comp.get_pixel(x, y).a > 0.5:
								vis += 1
					composite_visible = vis > 100
					print("COMPOSITE display-space visible_px=%d" % vis)
	_check(composite_visible,
		"display-space composite of displayed frames is visible")

	# (d) draw order: effect rect must be above sprite rect
	var ph: Node = viewer.preview_holder
	var kids := ph.get_children()
	var pi := kids.find(viewer.preview_rect)
	var ei := kids.find(viewer.eff_rect)
	_check(pi >= 0 and ei > pi,
		"effect rect drawn above sprite (order %d<%d)" % [pi, ei])
	_check(viewer.eff_rect.visible, "effect rect visible during window")

	# (e) rendered viewport capture when a real display is available —
	# headless runs use the dummy renderer and skip this honestly.
	var shot := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot = a.trim_prefix("--shot=")
	if shot != "" and DisplayServer.get_name() != "headless":
		await process_frame
		await process_frame
		var vp_img := root.get_texture().get_image()
		if vp_img != null:
			var err := vp_img.save_png(shot)
			_check(err == OK, "viewport capture saved (%s)" % shot)
		else:
			_check(false, "viewport capture unavailable")

	viewer.playing = false
	print("SUMMARY checks=%d fails=%d" % [checks, fails])
	quit(1 if fails > 0 else 0)
