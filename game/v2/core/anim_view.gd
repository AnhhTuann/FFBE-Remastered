class_name V2AnimView
extends Control
## Reusable runtime animation view + controller (V2.11).
## Loads ffbe-strip-1/2 clips (JSON atlas + page PNGs) and plays them with
## FFBE states. Presentation only — never a source of truth for battle
## simulation. Independent instances per actor.
##
## States: idle ready move attack magic damage guard knock victory limit.
## Loop policy (project-defined, configurable): idle/ready/move loop;
## others one-shot -> return to `return_state` (default idle) on finish.

signal anim_finished(state: StringName)
signal state_changed(from_state: StringName, to_state: StringName)

const STATES := ["idle", "ready", "move", "attack", "magic",
	"damage", "guard", "knock", "victory", "limit"]
const LOOPING := ["idle", "ready", "move"]

var clip_dir := ""            # directory containing <anim>.json + pages
var clips := {}               # state -> {frames, textures, duration, fps}
var fallback_texture: Texture2D = null
var return_state := &"idle"
var reduced_motion := false
## V2.12D.2: when > 0, frames are drawn at this many screen pixels per
## SOURCE pixel (clip canvas units) instead of fit-to-view. A single
## value preserves authored relative sizes across every clip of every
## actor — fit-to-view rescaled each clip independently, which made
## attack/limit animations shrink relative to idle. <= 0 keeps the
## legacy fit-to-view behaviour (viewer/showcase).
var source_scale := -1.0
## V2.12D.3 facing: when true the frame is mirrored horizontally
## around the ground anchor (pivot line), not the view centre, so the
## authored stand point stays planted. Battle allies use this — FFBE
## unit art is authored facing screen-left (verified via shared
## source-space attack trajectories); enemies are not flipped.
var flip_h := false
## V2.12D.3 vertical anchor: transparent rows below the lowest opaque
## pixel at the frame bottom, in SOURCE px, measured once per subject
## from its idle clip. >= 0 pins that feet line to the ground anchor
## across every clip, removing per-frame bottom jitter. < 0 keeps the
## legacy frame-bottom anchor.
var foot_lift_src := -1.0
## Show the small state/frame debug label. Battle presentation
## disables it (debug text over sprites); viewer keeps it.
var show_status := true

var _state := &""
var _frame := 0
var _acc := 0.0           # elapsed delay-units on current frame
var _playing := false
var _loop := true
var _speed := 1.0
var _tex: Texture2D = null
var _view: TextureRect = null
var _status: Label = null
var _fallback_plate: PanelContainer = null
var _fallback_label: Label = null
## V2.12D.4: last untransformed draw rect in this view's local
## space (the vis/frame rect _apply_frame computed). _apply_flip
## MUST use this — Control.get_rect() returns the POST-transform
## rect once scale/pivot are applied, so reading it fed the flip
## transform back into itself and flung mirrored sprites off-screen
## (the V2.12D.3 "missing player sprites" regression).
var _draw_rect := Rect2()


func _init() -> void:
	custom_minimum_size = Vector2(160, 160)
	# _view is positioned manually each frame (pivot-anchored); it must
	# NOT live inside a container or the container would fight the
	# per-frame offsets. V2.12D.4: TOP_LEFT anchors — with FULL_RECT
	# anchors offset_right/bottom were interpreted relative to the
	# parent's far edges, so the draw rect came out parent_size +
	# vis_size and STRETCH_SCALE distorted every sprite ~2x.
	_view = TextureRect.new()
	_view.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_view.stretch_mode = TextureRect.STRETCH_SCALE
	add_child(_view)
	_status = Label.new()
	_status.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_status.offset_left = 4
	_status.offset_top = -18
	_status.offset_right = -4
	_status.offset_bottom = -2
	_status.add_theme_font_size_override("font_size", 11)
	_status.add_theme_color_override("font_color",
		Color(0.7, 0.65, 0.62))
	_status.visible = show_status
	add_child(_status)

	# V2.12D.2: labeled fallback plate — replaces the old solid
	# mauve 32x32 placeholder. Shown only when a requested clip is
	# genuinely missing; verified-invisible clips stay clean.
	_fallback_plate = PanelContainer.new()
	_fallback_plate.set_anchors_preset(Control.PRESET_CENTER)
	_fallback_plate.offset_left = -90
	_fallback_plate.offset_right = 90
	_fallback_plate.offset_top = -18
	_fallback_plate.offset_bottom = 18
	_fallback_plate.visible = false
	_fallback_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.10, 0.07, 0.08, 0.88)
	psb.border_color = Color(0.72, 0.45, 0.42)
	psb.set_border_width_all(1)
	psb.set_corner_radius_all(4)
	psb.content_margin_left = 8
	psb.content_margin_right = 8
	psb.content_margin_top = 2
	psb.content_margin_bottom = 2
	_fallback_plate.add_theme_stylebox_override("panel", psb)
	_fallback_label = Label.new()
	_fallback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fallback_label.add_theme_font_size_override("font_size", 11)
	_fallback_label.add_theme_color_override("font_color",
		Color(0.85, 0.72, 0.68))
	_fallback_plate.add_child(_fallback_label)
	add_child(_fallback_plate)


## Ground anchor: pivot of every frame is pinned to this view-space
## point so switching clips never moves the actor vertically/horizontally.
func _ground_anchor() -> Vector2:
	return Vector2(size.x * 0.5, size.y * 0.96)


func set_clip_dir(dir: String) -> void:
	clip_dir = dir
	clips.clear()
	# drop stale playback state from the previous clip set
	if not _state.is_empty() and not clips.has(_state):
		_playing = false
		_frame = 0
		_show_fallback("")


func has_clip(state: StringName) -> bool:
	return clips.has(state) or _load_clip(state)


func _clip_path(state: StringName) -> String:
	return clip_dir.path_join("%s.json" % state)


func _load_clip(state: StringName) -> bool:
	if clips.has(state):
		return true
	if clip_dir == "":
		return false
	var jp := _clip_path(state)
	if not FileAccess.file_exists(jp):
		return false
	var f := FileAccess.open(jp, FileAccess.READ)
	var meta = JSON.parse_string(f.get_as_text()) if f else null
	if not (meta is Dictionary) or not meta.has("frames"):
		return false
	var frames: Array = meta["frames"]
	if frames.is_empty():
		return false
	# strict frame validation — reject empty/invalid metadata up front
	for fr in frames:
		if not (fr is Dictionary):
			return false
		for k in ["x", "y", "w", "h"]:
			if not (fr.get(k) is float or fr.get(k) is int):
				return false
		if float(fr.get("w", 0)) <= 0 or float(fr.get("h", 0)) <= 0:
			return false
	var texs: Array = []
	var pfiles: Array = meta.get("page_files", [])
	var jdir := jp.get_base_dir()
	if pfiles.is_empty():
		# ffbe-strip-1: single png next to json
		var stem := jp.get_basename()
		pfiles = [stem.get_file() + ".png"]
	for pf in pfiles:
		var fp: String = jdir.path_join(str(pf))
		var tex := _load_page_texture(fp)
		if tex == null:
			return false
		texs.append(tex)
	if texs.is_empty():
		return false
	# every frame's atlas page index must be in range
	for fr in frames:
		var pg := int(fr.get("page", 0))
		if pg < 0 or pg >= texs.size():
			return false
		var region := Rect2i(fr.get("x", -1), fr.get("y", -1), fr.get("w", 0), fr.get("h", 0))
		if not region.has_area() or not Rect2i(Vector2i.ZERO, texs[pg].get_size()).encloses(region):
			return false
	# V2.12A.3: clips whose every CGS row references part-less CGG
	# frames bake as verified-invisible (all_frames_invisible or
	# every frame flagged empty). They still "play" for timing but
	# render nothing — never a placeholder.
	var invisible := bool(meta.get("all_frames_invisible", false))
	if not invisible:
		invisible = true
		for fr in frames:
			if not bool(fr.get("empty", false)):
				invisible = false
				break
	clips[state] = {"frames": frames, "textures": texs,
		"duration": float(meta.get("total_duration", 0.0)),
		"fps": float(meta.get("fps", 60.0)),
		"invisible": invisible,
		"canvas": meta.get("canvas", {}),
		"union_bounds": meta.get("union_bounds", {})}
	return true


## Load one atlas page. Handles res:// packaged resources (export) as
## well as loose files on disk.
func _load_page_texture(fp: String) -> Texture2D:
	if fp.begins_with("res://"):
		var res = ResourceLoader.load(fp)
		if res is Texture2D:
			return res
		var g := ProjectSettings.globalize_path(fp)
		var img := Image.load_from_file(g)
		return ImageTexture.create_from_image(img) if img else null
	var img2 := Image.load_from_file(fp)
	return ImageTexture.create_from_image(img2) if img2 else null


# ---------------- playback ----------------

## `p_loop`: -1 = auto (LOOPING list), 0 = force one-shot,
## 1 = force loop. Battle presentation uses this to keep
## standby/ready/move clips looping even though their basenames
## are not in LOOPING.
func play(state: StringName, restart := true, p_loop := -1) -> bool:
	if state == _state and not restart and _playing:
		return true
	if not _load_clip(state):
		# missing clip: enter an explicit fallback state instead of
		# leaving whatever was playing before active
		var old := _state
		_state = state
		_frame = 0
		_acc = 0.0
		_playing = false
		_apply_frame()
		_show_fallback(str(state))
		state_changed.emit(old, state)
		return false
	var old := _state
	_state = state
	_frame = 0
	_acc = 0.0
	_loop = (LOOPING.has(state) if p_loop < 0 else p_loop == 1)
	# verified-invisible clip: advance timing, draw nothing
	if bool(clips[state].get("invisible", false)):
		_view.texture = null
		_fallback_plate.visible = false
		_status.text = "invisible (verified empty)"
		_status.visible = show_status
		_playing = true
		state_changed.emit(old, state)
		return true
	_apply_frame()
	_fallback_plate.visible = false
	state_changed.emit(old, state)
	if reduced_motion:
		# reduced motion: hold the first frame statically; one-shot
		# states still complete so presentation sequences never stall
		_playing = false
		if not _loop:
			anim_finished.emit(state)
			if return_state != &"" and has_clip(return_state):
				play(return_state)
		return true
	_playing = true
	return true


func stop() -> void:
	_playing = false
	_state = &""
	_draw_rect = Rect2()
	_view.texture = null
	_apply_flip()
	_fallback_plate.visible = false


func pause() -> void:
	_playing = false


func resume() -> void:
	if not _state.is_empty() and _load_clip(_state):
		_playing = true


func restart() -> void:
	if not _state.is_empty():
		play(_state, true)


func set_speed(s: float) -> void:
	_speed = maxf(s, 0.05)


func step_frame(d: int) -> void:
	if _state.is_empty() or not clips.has(_state):
		return
	_playing = false
	var n: int = clips[_state]["frames"].size()
	_frame = posmod(_frame + d, n)
	_apply_frame()


func current_state() -> StringName:
	return _state


func is_playing() -> bool:
	return _playing


func _show_fallback(label := "") -> void:
	# V2.12D.2: no synthetic art — clear the view and show a small
	# labeled plate so a missing clip is visibly "no data", never a
	# fake sprite.
	_view.texture = fallback_texture
	if fallback_texture == null:
		_view.texture = null
	_draw_rect = Rect2()
	_apply_flip()
	_fallback_label.text = "no clip: %s" % label \
		if label != "" else "no animation"
	_fallback_plate.visible = true
	_status.text = label if label != "" else "no animation"
	_status.visible = show_status


func _apply_frame() -> void:
	var clip: Dictionary = clips.get(_state, {})
	var frames: Array = clip.get("frames", [])
	if frames.is_empty():
		return
	_frame = posmod(_frame, frames.size())
	var fr: Dictionary = frames[_frame]
	var pg := int(fr.get("page", 0))
	var texs: Array = clip["textures"]
	if pg < 0 or pg >= texs.size():
		pg = 0
	var atlas_tex: Texture2D = texs[pg]
	var at := AtlasTexture.new()
	at.filter_clip = true
	at.atlas = atlas_tex
	at.region = Rect2(fr["x"], fr["y"], fr["w"], fr["h"])
	_view.texture = at
	if fallback_texture == null:
		_fallback_plate.visible = false
	# pivot alignment: pivot_x is stored relative to the frame's strip
	# offset, so frame-local pivot = pivot_x + frame.x. The pivot is
	# pinned to _ground_anchor() — feet stay planted across clips.
	var vs := size
	if vs.x > 1.0 and vs.y > 1.0:
		var fw := maxf(float(fr.get("w", 1)), 1.0)
		var fh := maxf(float(fr.get("h", 1)), 1.0)
		var fit := source_scale if source_scale > 0.0 \
			else minf(vs.x / fw, vs.y / fh)
		var dw := fw * fit
		var dh := fh * fit
		var pivot: Vector2
		if source_scale > 0.0:
			# V2.12D.2 battle mode: the baked pivot is the bottom-center
			# of each clip's *canvas*, which sits a variable margin
			# BELOW the union-cropped frame's lowest opaque pixel —
			# the actual feet. Pinning the canvas pivot to the ground
			# line made every sprite float by that margin. Instead
			# anchor horizontally on the canvas-center pivot_x (the
			# authored stand point) and vertically on the feet line:
			# frame bottom minus the subject's measured foot_lift
			# (transparent margin under the lowest opaque pixel),
			# so feet land on the shared ground line without jitter.
			var foot := fh
			if foot_lift_src >= 0.0:
				foot = maxf(fh - foot_lift_src, fh * 0.5)
			pivot = Vector2(
				(float(fr.get("pivot_x", fw * 0.5)) + float(fr.get("x", 0)))
					* fit,
				foot * fit)
		else:
			pivot = Vector2(
				(float(fr.get("pivot_x", fw * 0.5)) + float(fr.get("x", 0)))
					* fit,
				float(fr.get("pivot_y", fh)) * fit)
		var anchor := _ground_anchor()
		var frame_rect := Rect2(anchor.x - pivot.x, anchor.y - pivot.y,
			dw, dh)
		if source_scale > 0.0:
			# battle mode: source-space frames can be huge (limit
			# clips bake 1000+px canvases whose union covers the
			# whole attack path). Clip the drawn region to the
			# SCREEN — not the view — so lunging sprites stay
			# visible while travelling, and shrink the atlas
			# region to match (no full-screen transparent quad).
			var g := get_global_rect()
			var vp := get_viewport().get_visible_rect().size
			var screen_local := Rect2(-g.position, vp)
			# Clip in pre-mirror coordinates so an asymmetric frame near
			# the edge keeps the pixels that face into the viewport.
			if flip_h:
				screen_local.position.x = 2 * anchor.x - screen_local.end.x
			var vis := screen_local.intersection(frame_rect)
			if vis.size.x <= 1.0 or vis.size.y <= 1.0:
				_draw_rect = Rect2()
				_view.offset_left = 0
				_view.offset_top = 0
				_view.offset_right = 0
				_view.offset_bottom = 0
				_apply_flip()
				return
			var sx0 := (vis.position.x - frame_rect.position.x) / fit
			var sy0 := (vis.position.y - frame_rect.position.y) / fit
			if not screen_local.encloses(frame_rect):
				at.region = Rect2(float(fr["x"]) + sx0,
					float(fr["y"]) + sy0,
					vis.size.x / fit, vis.size.y / fit)
			_view.offset_left = vis.position.x
			_view.offset_top = vis.position.y
			_view.offset_right = vis.position.x + vis.size.x
			_view.offset_bottom = vis.position.y + vis.size.y
			_draw_rect = vis
		else:
			_view.offset_left = frame_rect.position.x
			_view.offset_top = frame_rect.position.y
			_view.offset_right = frame_rect.position.x + dw
			_view.offset_bottom = frame_rect.position.y + dh
			_draw_rect = frame_rect
	else:
		_draw_rect = Rect2()
		_view.offset_left = 0
		_view.offset_top = 0
		_view.offset_right = 0
		_view.offset_bottom = 0
	_apply_flip()
	_status.text = "%s  %d/%d" % [_state, _frame + 1, frames.size()]
	_status.visible = show_status


## Mirror the drawn frame horizontally around the ground-anchor
## vertical line (the authored stand point), keeping the anchor
## planted. Uses _draw_rect — the UNTRANSFORMED rect computed by
## _apply_frame — never get_rect(), which already includes the
## pivot/scale transform and would feed the flip back into itself.
func _apply_flip() -> void:
	if not flip_h or _draw_rect.size.x <= 0.0:
		_view.scale.x = 1.0
		_view.pivot_offset = Vector2.ZERO
		return
	# pivot is relative to _view's own top-left (= _draw_rect pos);
	# the anchor line sits at _ground_anchor().x in this view's
	# local space, so its local x inside _view is the difference.
	_view.pivot_offset = Vector2(
		_ground_anchor().x - _draw_rect.position.x, 0.0)
	_view.scale.x = -1.0


func _process(delta: float) -> void:
	if not _playing or _state.is_empty() or reduced_motion:
		return
	if not clips.has(_state):
		return
	var clip: Dictionary = clips[_state]
	var frames: Array = clip["frames"]
	_acc += delta * _speed * float(clip.get("fps", 60.0))
	var guard := 0
	while _acc >= float(frames[_frame].get("delay", 1)):
		_acc -= float(frames[_frame].get("delay", 1))
		if _loop:
			_frame = posmod(_frame + 1, frames.size())
		elif _frame < frames.size() - 1:
			_frame += 1
		else:
			# one-shot finished
			_playing = false
			var done := _state
			anim_finished.emit(done)
			_apply_frame()
			if return_state != &"" and has_clip(return_state):
				play(return_state)
			return
		_apply_frame()
		guard += 1
		if guard > frames.size() * 4:
			break
