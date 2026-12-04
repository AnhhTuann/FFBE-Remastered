extends Control
## FFBE Remastered — Developer Asset Viewer (V2.08).
##
## PC landscape 16:9 developer tool for inspecting normalized FFBE asset
## records and reconstructed animations. NOT part of the game runtime and
## excluded from export presets (dev/* filter).
##
## Launch: tools/assets/launch_viewer.sh  (writes config.json content_root)
## CLI args: --shot=<png> --quit --res=WxH --manifest=<abs path>

const MANIFEST_NAME := "manifest.json"
const CHECKER := Color(0.16, 0.16, 0.18)
const CHECKER_ALT := Color(0.24, 0.24, 0.27)

var manifest: Dictionary = {}
var subjects: Array = []
var filtered: Array = []
var current := -1
var active_subject: Dictionary = {}
var current_anim := ""
var anim_frames: Array = []
var anim_meta: Dictionary = {}
var anim_tex: Texture2D = null
var anim_texs: Array = []
var anim_time := 0.0
var playing := false
var speed := 1.0
var loop_anim := true
var pending_image := ""
var anim_names_map: Array = []
var bake_btn: Button
var bake_thread: Thread = null
var bake_busy := false
var bake_result := ""
var _pending_select_key := ""

var search_edit: LineEdit
var region_opt: OptionButton
var kind_opt: OptionButton
var subject_list: ItemList
var anim_opt: OptionButton
var status_label: Label
var preview_holder: Control
var preview_rect: TextureRect
var frame_label: Label
var play_btn: Button
var loop_check: CheckBox
var speed_opt: OptionButton
var bg_opt: OptionButton
var icon_rect: TextureRect
var illus_rect: TextureRect
var meta_label: RichTextLabel
var shot_path := ""
var auto_quit := false
var shot_taken := false
var select_key := ""


func _ready() -> void:
	_parse_args()
	_apply_crimson_theme()
	_build_ui()
	_load_manifest()
	_apply_window_size()
	if shot_path != "":
		# capture after two frames so layout + textures settle
		await get_tree().process_frame
		await get_tree().process_frame
		_take_shot()


func _disp_name(s: Dictionary) -> String:
	var n = s.get("name")
	if n is String and n.strip_edges() != "":
		return n
	return "(unnamed)"


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with("--shot="):
			shot_path = a.trim_prefix("--shot=")
		elif a == "--quit":
			auto_quit = true
		elif a.begins_with("--select="):
			select_key = a.trim_prefix("--select=")
		elif a.begins_with("--res="):
			var wh = a.trim_prefix("--res=").split("x")
			if wh.size() == 2:
				get_window().size = Vector2i(int(wh[0]), int(wh[1]))
		elif a == "--fullscreen":
			get_window().mode = Window.MODE_FULLSCREEN


func _apply_window_size() -> void:
	var w := get_window()
	w.min_size = Vector2i(1280, 720)
	if w.size.x < 1280 or w.size.y < 720:
		w.size = Vector2i(1600, 900)


func _apply_crimson_theme() -> void:
	# V2.09: dev viewer inherits Crimson Eclipse design tokens.
	var ct = load("res://v2/ui/crimson_theme.gd")
	if ct != null:
		ct.apply(self)


func _content_root() -> String:
	var cfg_path := "res://dev/asset_viewer/config.json"
	if FileAccess.file_exists(cfg_path):
		var f := FileAccess.open(cfg_path, FileAccess.READ)
		if f:
			var cfg = JSON.parse_string(f.get_as_text())
			if cfg is Dictionary and str(cfg.get("content_root", "")) != "":
				return str(cfg["content_root"])
	# fallback: repo layout relative to project
	var proj := ProjectSettings.globalize_path("res://")
	return proj.path_join("../content-local/viewer")


func _manifest_path() -> String:
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with("--manifest="):
			return a.trim_prefix("--manifest=")
	return _content_root().path_join(MANIFEST_NAME)


func _load_manifest() -> void:
	status_label.text = "Loading manifest…"
	var path := _manifest_path()
	if not FileAccess.file_exists(path):
		status_label.text = "Manifest not found: %s\nRun tools/assets/launch_viewer.sh" % path
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		status_label.text = "Cannot open manifest: %s" % path
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary) or not parsed.has("subjects"):
		status_label.text = "Manifest parse failed"
		return
	# rights gate: manifest must declare local-research mode; anything
	# claiming runtime authorization is rejected (fail closed).
	var rights: Dictionary = parsed.get("rights", {})
	if str(rights.get("mode", "")) != "local_research_only":
		status_label.text = "Manifest rejected: rights.mode must be " \
			+ "local_research_only (got '%s')" % rights.get("mode", "?")
		return
	if str(rights.get("runtime_usage", "BLOCKED")) == "authorized":
		status_label.text = "Manifest rejected: runtime_usage must " \
			+ "remain BLOCKED for third-party research content"
		return
	manifest = parsed
	subjects = manifest["subjects"]
	_refill_list()
	if select_key != "":
		for i in subjects.size():
			var s: Dictionary = subjects[i]
			if s.get("key") == select_key or \
					str(s.get("master_id")) == select_key:
				current = i
				_select_subject(s)
				break
	var st: Dictionary = manifest.get("stats", {})
	status_label.text = "Ready — %d subjects (%d named)" % [
		st.get("subjects", subjects.size()), st.get("with_name", 0)]


func _build_ui() -> void:
	var root := HBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 6)
	add_child(root)

	# ---------------- LEFT PANEL ----------------
	var left := PanelContainer.new()
	left.custom_minimum_size = Vector2(280, 0)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(left)
	var lv := VBoxContainer.new()
	left.add_child(lv)

	var title := Label.new()
	title.text = "ASSET BROWSER"
	title.add_theme_font_size_override("font_size", 16)
	lv.add_child(title)

	search_edit = LineEdit.new()
	search_edit.placeholder_text = "Search name / ID…  ( / )"
	search_edit.clear_button_enabled = true
	search_edit.text_changed.connect(func(_t): _refill_list())
	lv.add_child(search_edit)

	region_opt = OptionButton.new()
	region_opt.add_item("All regions")
	region_opt.add_item("GL")
	region_opt.add_item("JP")
	region_opt.add_item("Unknown")
	region_opt.item_selected.connect(func(_i): _refill_list())
	lv.add_child(region_opt)

	kind_opt = OptionButton.new()
	for k in ["All kinds", "unitform", "enemy", "visioncard", "battlebg"]:
		kind_opt.add_item(k)
	kind_opt.item_selected.connect(func(_i): _refill_list())
	lv.add_child(kind_opt)

	subject_list = ItemList.new()
	subject_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	subject_list.item_selected.connect(_on_subject_selected)
	lv.add_child(subject_list)

	# ---------------- CENTER PANEL ----------------
	var center := PanelContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_stretch_ratio = 2.0
	root.add_child(center)
	var cv := VBoxContainer.new()
	center.add_child(cv)

	preview_holder = Control.new()
	preview_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_holder.clip_contents = true
	cv.add_child(preview_holder)

	var checker := ColorRect.new()
	checker.set_anchors_preset(Control.PRESET_FULL_RECT)
	checker.color = CHECKER
	checker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_holder.add_child(checker)
	# second offset checker for contrast cells
	var checker2 := ColorRect.new()
	checker2.set_anchors_preset(Control.PRESET_FULL_RECT)
	checker2.color = CHECKER_ALT
	checker2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	checker2.self_modulate = Color(1, 1, 1, 0.35)
	preview_holder.add_child(checker2)

	preview_rect = TextureRect.new()
	preview_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	preview_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	preview_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_holder.add_child(preview_rect)

	var anim_row := HBoxContainer.new()
	cv.add_child(anim_row)
	anim_opt = OptionButton.new()
	anim_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	anim_opt.item_selected.connect(_on_anim_selected)
	anim_row.add_child(anim_opt)
	bake_btn = Button.new()
	bake_btn.text = "Reconstruct"
	bake_btn.tooltip_text = "Bake selected animation on demand (dev tool)"
	bake_btn.pressed.connect(_on_bake_pressed)
	anim_row.add_child(bake_btn)

	play_btn = Button.new()
	play_btn.text = "Play"
	play_btn.pressed.connect(_toggle_play)
	anim_row.add_child(play_btn)

	var prev := Button.new()
	prev.text = "◀"
	prev.pressed.connect(func(): _step_frame(-1))
	anim_row.add_child(prev)
	var next := Button.new()
	next.text = "▶"
	next.pressed.connect(func(): _step_frame(1))
	anim_row.add_child(next)

	loop_check = CheckBox.new()
	loop_check.text = "Loop"
	loop_check.button_pressed = true
	loop_check.toggled.connect(func(on): loop_anim = on)
	anim_row.add_child(loop_check)

	speed_opt = OptionButton.new()
	for s in ["0.25×", "0.5×", "1×", "2×", "4×"]:
		speed_opt.add_item(s)
	speed_opt.selected = 2
	speed_opt.item_selected.connect(func(i):
		speed = [0.25, 0.5, 1.0, 2.0, 4.0][i])
	anim_row.add_child(speed_opt)

	bg_opt = OptionButton.new()
	bg_opt.add_item("Checker")
	bg_opt.add_item("Black")
	bg_opt.add_item("White")
	bg_opt.item_selected.connect(_on_bg_selected)
	anim_row.add_child(bg_opt)

	frame_label = Label.new()
	frame_label.text = "Frame – / –"
	cv.add_child(frame_label)

	# ---------------- RIGHT PANEL ----------------
	var right := PanelContainer.new()
	right.custom_minimum_size = Vector2(300, 0)
	right.size_flags_stretch_ratio = 1.0
	root.add_child(right)
	var rv := VBoxContainer.new()
	right.add_child(rv)

	var rtitle := Label.new()
	rtitle.text = "DETAILS"
	rtitle.add_theme_font_size_override("font_size", 16)
	rv.add_child(rtitle)

	icon_rect = TextureRect.new()
	icon_rect.custom_minimum_size = Vector2(96, 96)
	icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rv.add_child(icon_rect)

	illus_rect = TextureRect.new()
	illus_rect.custom_minimum_size = Vector2(0, 140)
	illus_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	illus_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	illus_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	illus_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rv.add_child(illus_rect)

	meta_label = RichTextLabel.new()
	meta_label.bbcode_enabled = true
	meta_label.fit_content = true
	meta_label.scroll_active = false
	rv.add_child(meta_label)

	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	# status goes bottom of center panel:
	cv.add_child(status_label)
	meta_label.size_flags_vertical = Control.SIZE_EXPAND_FILL


func _refill_list() -> void:
	subject_list.clear()
	filtered = _filter_subjects()
	var cap := 400
	for i in mini(cap, filtered.size()):
		var s: Dictionary = filtered[i]
		var label := "%s  [%s]%s" % [
			_disp_name(s),
			", ".join(s.get("regions", [])) if s.get("regions") else "?",
			"" if _disp_name(s) != "(unnamed)" else "  id:" + str(s.get("master_id"))]
		subject_list.add_item(label)
		if filtered.size() > cap and i == cap - 1:
			subject_list.add_item("… %d more — refine search" % (filtered.size() - cap))
			break


func _filter_subjects() -> Array:
	var q := search_edit.text.strip_edges().to_lower()
	var reg := region_opt.selected
	var kind := kind_opt.selected
	var out := []
	for s in subjects:
		if kind > 0:
			var kinds := ["unitform", "enemy", "visioncard", "battlebg"]
			if s.get("kind") != kinds[kind - 1]:
				continue
		if reg > 0:
			var want: String = ["", "GL", "JP", "?"][reg]
			var regs: Array = s.get("regions", [])
			var has: bool = regs.has(want) if want != "?" else regs.is_empty()
			if not has:
				continue
		if q != "":
			var hay := "%s %s %s" % [str(s.get("name", "")),
				str(s.get("master_id", "")), str(s.get("key", ""))]
			hay = hay.to_lower()
			if not hay.contains(q):
				continue
		out.append(s)
	return out


func _on_subject_selected(idx: int) -> void:
	if idx < 0 or idx >= filtered.size():
		return
	current = filtered.find(filtered[idx])
	_select_subject(filtered[idx])


func _select_subject(s: Dictionary) -> void:
	active_subject = s
	anim_time = 0.0
	playing = false
	play_btn.text = "Play"
	current_anim = ""
	anim_frames = []
	anim_tex = null
	anim_texs.clear()
	preview_rect.texture = null
	# right panel
	meta_label.text = _meta_bbcode(s)
	_set_tex(icon_rect, s.get("icon"))
	_set_tex(illus_rect, s.get("illustration"))
	# static image subjects (battle backgrounds etc.)
	if s.get("static_image") != null and str(s.get("static_image", "")) != "":
		_set_tex(preview_rect, s["static_image"])
		preview_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		anim_opt.clear()
		anim_opt.add_item("(static image)")
		anim_opt.set_item_disabled(0, true)
		frame_label.text = "Static image — no animation data"
		return
	# animation list
	anim_opt.clear()
	var anims: Dictionary = s.get("anims", {})
	var names := anims.keys()
	names.sort()
	var added := 0
	anim_names_map.clear()
	for n in names:
		var a: Dictionary = anims[n]
		var st := str(a.get("status", "?"))
		anim_names_map.append(n)
		if st == "baked":
			anim_opt.add_item(n)
		else:
			anim_opt.add_item("%s  (%s)" % [n, st])
		added += 1
	if added == 0:
		anim_opt.add_item("(no animation data)")
		anim_opt.set_item_disabled(0, true)
		_show_diagnostics(s)
	else:
		anim_opt.select(0)
		_on_anim_selected(0)


func _meta_bbcode(s: Dictionary) -> String:
	var regs: Array = s.get("regions", [])
	var reg_text := ", ".join(regs) if not regs.is_empty() else "UNKNOWN"
	var lines := [
		"[b]%s[/b]" % _disp_name(s),
		"Kind: %s" % s.get("kind", "?"),
		"ID: %s" % s.get("master_id", "?"),
		"Region: %s" % reg_text,
		"Identity: %s" % s.get("identity_status", "?"),
	]
	var ids: Dictionary = s.get("identities", {})
	for r in ids.keys():
		lines.append("  %s id: %s" % [r, ids[r]])
	return "\n".join(lines)


func _show_diagnostics(s: Dictionary) -> void:
	var anims: Dictionary = s.get("anims", {})
	var counts := {}
	for n in anims:
		var st := str(anims[n].get("status", "?"))
		counts[st] = counts.get(st, 0) + 1
	var parts := []
	for st in counts:
		parts.append("%s: %d" % [st, counts[st]])
	frame_label.text = "No baked animation — %s" % ", ".join(parts)


func _on_anim_selected(idx: int) -> void:
	if active_subject.is_empty() or idx < 0:
		return
	var s: Dictionary = active_subject
	if idx < 0 or idx >= anim_names_map.size():
		return
	var anims: Dictionary = s.get("anims", {})
	var n: String = anim_names_map[idx]
	var st := str(anims[n].get("status", "?"))
	if st != "baked":
		playing = false
		play_btn.text = "Play"
		anim_frames = []
		anim_tex = null
		preview_rect.texture = null
		frame_label.text = "%s — %s (not baked)" % [n, st]
		return
	current_anim = n
	_load_anim(s, current_anim)


func _sha256_file(path: String) -> String:
	var ctx := HashingContext.new()
	if ctx.start(HashingContext.HASH_SHA256) != OK:
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	while not f.eof_reached():
		ctx.update(f.get_buffer(1 << 20))
	return ctx.finish().hex_encode()


func _load_anim(s: Dictionary, anim_key: String) -> void:
	var info: Dictionary = s["anims"][anim_key]
	var png := str(info.get("png", ""))
	var js := str(info.get("json", ""))
	if png == "" or js == "" or not FileAccess.file_exists(png):
		frame_label.text = "Missing strip: %s" % anim_key
		return
	var jf := FileAccess.open(js, FileAccess.READ)
	var meta0 = JSON.parse_string(jf.get_as_text()) if jf else {}
	var expected := str(meta0.get("strip_sha256", ""))
	if expected != "":
		# hash covers every page file (concat of per-file sha256 hex)
		var pages: Array = meta0.get("page_files", [])
		if pages.is_empty():
			pages = [png.get_file()]
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		var base := png.get_base_dir()
		for pf in pages:
			var fp := base.path_join(str(pf))
			ctx.update(_sha256_file(fp).to_utf8_buffer())
		if ctx.finish().hex_encode() != expected:
			frame_label.text = "Cache invalid (checksum mismatch): %s" \
				% anim_key
			V2.diagnostics.warn("viewer strip checksum mismatch: %s" % png)
			return
	var f2 := FileAccess.open(js, FileAccess.READ)
	anim_meta = JSON.parse_string(f2.get_as_text()) if f2 else {}
	anim_frames = anim_meta.get("frames", [])
	# load page textures (multi-page strips supported)
	anim_texs.clear()
	var pfiles: Array = anim_meta.get("page_files", [])
	var jdir := js.get_base_dir()
	if pfiles.is_empty():
		pfiles = [png.get_file()]
	for pf in pfiles:
		var fp := jdir.path_join(str(pf))
		var img := Image.load_from_file(fp)
		if img == null:
			frame_label.text = "Cannot decode strip page: %s" % fp
			anim_frames = []
			return
		anim_texs.append(ImageTexture.create_from_image(img))
	anim_tex = anim_texs[0] if not anim_texs.is_empty() else null
	preview_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	anim_time = 0.0
	_apply_frame(0)
	var dur: float = anim_meta.get("total_duration", 0.0)
	frame_label.text = "%s — %d frames, %.2fs" % [
		anim_key, anim_frames.size(), dur]


func _apply_frame(i: int) -> void:
	if anim_frames.is_empty() or anim_tex == null:
		return
	i = posmod(i, anim_frames.size())
	var fr: Dictionary = anim_frames[i]
	var pg := int(fr.get("page", 0))
	var atlas_tex: Texture2D = anim_tex
	if pg >= 0 and pg < anim_texs.size():
		atlas_tex = anim_texs[pg]
	if atlas_tex == null:
		return
	var at := AtlasTexture.new()
	at.atlas = atlas_tex
	at.region = Rect2(fr["x"], fr["y"], fr["w"], fr["h"])
	preview_rect.texture = at
	frame_label.text = "%s  frame %d/%d  delay %d" % [
		current_anim, i + 1, anim_frames.size(), int(fr.get("delay", 0))]


func _on_bake_pressed() -> void:
	if active_subject.is_empty() or bake_busy:
		return
	var idx := anim_opt.selected
	if idx < 0 or idx >= anim_names_map.size():
		return
	var n: String = anim_names_map[idx]
	var anims: Dictionary = active_subject.get("anims", {})
	if str(anims[n].get("status", "?")) == "baked":
		return
	# never pass manifest strings to a shell — fixed argv only
	var repo := ProjectSettings.globalize_path("res://").path_join("..") \
		.simplify_path()
	var parts := n.split(":", true, 1)
	var vname := parts[0] if parts.size() == 2 else ""
	var aname := parts[1] if parts.size() == 2 else n
	var argv := PackedStringArray(["-m", "tools.assets.build_viewer",
		"bake", "--key", str(active_subject.get("key", "")),
		"--anims", aname])
	if vname != "" and vname != "main":
		argv.append_array(["--variant", vname])
	_pending_select_key = str(active_subject.get("key", ""))
	bake_busy = true
	bake_result = ""
	bake_btn.disabled = true
	bake_btn.text = "Baking…"
	status_label.text = "Reconstructing %s/%s — please wait" % [
		_disp_name(active_subject), n]
	var th := Thread.new()
	th.start(Callable(self, "_run_bake").bind(repo, argv))
	bake_thread = th


func _run_bake(repo: String, argv: PackedStringArray) -> void:
	var out := []
	var code := OS.execute("python3", argv, out, true, false)
	bake_result = "exit=%d %s" % [code, " ".join(out).right(300)]


func _poll_bake() -> void:
	if bake_thread != null and not bake_thread.is_alive():
		bake_thread = null
		bake_busy = false
		bake_btn.disabled = false
		bake_btn.text = "Reconstruct"
		status_label.text = "Bake finished: " + bake_result
		_reload_after_bake()


func _reload_after_bake() -> void:
	# rebuild subject list from refreshed manifest, keep selection
	var keep := _pending_select_key
	_load_manifest()
	if keep != "":
		for i in subjects.size():
			if str(subjects[i].get("key", "")) == keep:
				current = i
				_select_subject(subjects[i])
				break


func _toggle_play() -> void:
	playing = not playing
	play_btn.text = "Pause" if playing else "Play"


func _step_frame(d: int) -> void:
	if anim_frames.is_empty():
		return
	playing = false
	play_btn.text = "Play"
	var idx := 0
	# find current frame index by matching region
	for i in anim_frames.size():
		if preview_rect.texture is AtlasTexture and \
			(preview_rect.texture as AtlasTexture).region == \
			Rect2(anim_frames[i]["x"], anim_frames[i]["y"],
				anim_frames[i]["w"], anim_frames[i]["h"]):
			idx = i
			break
	_apply_frame(idx + d)


func _process(delta: float) -> void:
	_poll_bake()
	if not playing or anim_frames.is_empty():
		return
	anim_time += delta * speed
	var fps: float = anim_meta.get("fps", 60.0)
	var acc := 0.0
	var idx := 0
	for i in anim_frames.size():
		var dur: float = anim_frames[i].get("delay", 1) / fps
		if acc + dur > anim_time:
			idx = i
			break
		acc += dur
		idx = i
	if anim_time >= float(anim_meta.get("total_duration", 0.0)):
		if loop_anim:
			anim_time = fmod(anim_time, maxf(anim_meta.get("total_duration", 0.001), 0.001))
		else:
			playing = false
			play_btn.text = "Play"
			anim_time = anim_meta.get("total_duration", 0.0)
	_apply_frame(idx)


func _set_tex(rect: TextureRect, path) -> void:
	if path == null or str(path) == "":
		rect.texture = null
		return
	var p := str(path)
	if p.begins_with("res://"):
		p = ProjectSettings.globalize_path(p)
	var img := Image.load_from_file(p)
	rect.texture = ImageTexture.create_from_image(img) if img else null


func _on_bg_selected(idx: int) -> void:
	# checker is index 0 (default); black/white tint the holder
	match idx:
		0:
			preview_holder.self_modulate = Color.WHITE
		1:
			preview_holder.self_modulate = Color(0, 0, 0)
		2:
			preview_holder.self_modulate = Color(1, 1, 1)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_F11:
				_toggle_fullscreen()
			KEY_SLASH:
				search_edit.grab_focus()
			KEY_LEFT:
				_step_frame(-1)
			KEY_RIGHT:
				_step_frame(1)
			KEY_SPACE:
				if preview_holder.get_global_rect().has_point(
						get_viewport().get_mouse_position()):
					_toggle_play()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_A:
				_toggle_play()
			JOY_BUTTON_X:
				_step_frame(-1)
			JOY_BUTTON_Y:
				_step_frame(1)
			JOY_BUTTON_BACK:
				search_edit.grab_focus()


func _toggle_fullscreen() -> void:
	var w := get_window()
	w.mode = Window.MODE_WINDOWED if \
		w.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN


func _take_shot() -> void:
	if shot_path == "" or shot_taken:
		return
	shot_taken = true
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(shot_path)
	print("screenshot saved: %s (err=%d)" % [shot_path, err])
	if auto_quit:
		get_tree().quit()
