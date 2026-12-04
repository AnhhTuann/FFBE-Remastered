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

var _state := &""
var _frame := 0
var _acc := 0.0           # elapsed delay-units on current frame
var _playing := false
var _loop := true
var _speed := 1.0
var _tex: Texture2D = null
var _view: TextureRect = null
var _status: Label = null


func _init() -> void:
	custom_minimum_size = Vector2(160, 160)
	# _view is positioned manually each frame (pivot-anchored); it must
	# NOT live inside a container or the container would fight the
	# per-frame offsets.
	_view = TextureRect.new()
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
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
	add_child(_status)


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
	clips[state] = {"frames": frames, "textures": texs,
		"duration": float(meta.get("total_duration", 0.0)),
		"fps": float(meta.get("fps", 60.0))}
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

func play(state: StringName, restart := true) -> bool:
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
	_loop = LOOPING.has(state)
	_apply_frame()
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
	_show_fallback("")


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
	if fallback_texture:
		_view.texture = fallback_texture
	elif _view.texture == null:
		var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.35, 0.25, 0.28))
		_view.texture = ImageTexture.create_from_image(img)
	_status.text = label if label != "" else "no animation"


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
	at.atlas = atlas_tex
	at.region = Rect2(fr["x"], fr["y"], fr["w"], fr["h"])
	_view.texture = at
	# pivot alignment: pivot_x is stored relative to the frame's strip
	# offset, so frame-local pivot = pivot_x + frame.x. The pivot is
	# pinned to _ground_anchor() — feet stay planted across clips.
	var vs := size
	if vs.x > 1.0 and vs.y > 1.0:
		var fw := maxf(float(fr.get("w", 1)), 1.0)
		var fh := maxf(float(fr.get("h", 1)), 1.0)
		var fit := minf(vs.x / fw, vs.y / fh)
		var dw := fw * fit
		var dh := fh * fit
		var pivot := Vector2(
			(float(fr.get("pivot_x", fw * 0.5)) + float(fr.get("x", 0)))
				* fit,
			float(fr.get("pivot_y", fh)) * fit)
		var anchor := _ground_anchor()
		_view.offset_left = anchor.x - pivot.x
		_view.offset_top = anchor.y - pivot.y
		_view.offset_right = _view.offset_left + dw
		_view.offset_bottom = _view.offset_top + dh
	else:
		_view.offset_left = 0
		_view.offset_top = 0
		_view.offset_right = 0
		_view.offset_bottom = 0
	_status.text = "%s  %d/%d" % [_state, _frame + 1, frames.size()]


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
