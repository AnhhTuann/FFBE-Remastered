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
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(vb)
	_view = TextureRect.new()
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	vb.add_child(_view)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 11)
	_status.add_theme_color_override("font_color",
		Color(0.7, 0.65, 0.62))
	vb.add_child(_status)


func set_clip_dir(dir: String) -> void:
	clip_dir = dir
	clips.clear()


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
	var texs: Array = []
	var pfiles: Array = meta.get("page_files", [])
	var jdir := jp.get_base_dir()
	if pfiles.is_empty():
		# ffbe-strip-1: single png next to json
		var stem := jp.get_basename()
		pfiles = [stem.get_file() + ".png"]
	for pf in pfiles:
		var fp: String = jdir.path_join(str(pf))
		if fp.begins_with("res://"):
			fp = ProjectSettings.globalize_path(fp)
		var img := Image.load_from_file(fp)
		if img == null:
			return false
		texs.append(ImageTexture.create_from_image(img))
	if texs.is_empty():
		return false
	clips[state] = {"frames": frames, "textures": texs,
		"duration": float(meta.get("total_duration", 0.0)),
		"fps": float(meta.get("fps", 60.0))}
	return true


# ---------------- playback ----------------

func play(state: StringName, restart := true) -> bool:
	if state == _state and not restart and _playing:
		return true
	if not _load_clip(state):
		_show_fallback(str(state))
		return false
	var old := _state
	_state = state
	_frame = 0
	_acc = 0.0
	_playing = true
	_loop = LOOPING.has(state)
	_apply_frame()
	state_changed.emit(old, state)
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
	var atlas_tex: Texture2D = texs[pg] if pg < texs.size() else texs[0]
	var at := AtlasTexture.new()
	at.atlas = atlas_tex
	at.region = Rect2(fr["x"], fr["y"], fr["w"], fr["h"])
	# pivot alignment: place pivot at view bottom-center
	var pivot_x := float(fr.get("pivot_x", fr["w"] * 0.5))
	var pivot_y := float(fr.get("pivot_y", fr["h"]))
	_view.texture = at
	_view.set_meta("pivot", Vector2(pivot_x, pivot_y))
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
