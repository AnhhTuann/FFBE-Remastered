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
var rebuild_btn: Button
var cancel_btn: Button
var auto_check: CheckBox
var bake_pid := -1
var bake_busy := false
var bake_cancelled := false
var bake_started_msec := 0
var bake_report_path := ""
var bake_pending := {}
var auto_reconstruct := false
var auto_attempted := {}
var catalog_path := ""
var bake_python := "python3"
var bake_deadline_msec := 300000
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
var bake_status: Label


## Liveness check that does not spam engine errors for reaped children.
## On Linux reads /proc/<pid>/stat (state 'Z' = zombie = dead); other
## platforms fall back to OS.is_process_running.
func _pid_running(pid: int) -> bool:
	if pid <= 0:
		return false
	var os_name := OS.get_name()
	if os_name == "Linux" or os_name == "FreeBSD" or \
			os_name == "NetBSD" or os_name == "OpenBSD":
		var f := FileAccess.open("/proc/%d/stat" % pid, FileAccess.READ)
		if f == null:
			return false
		var stat := f.get_as_text()
		var rp := stat.rfind(")")
		if rp < 0 or rp + 2 >= stat.length():
			# empty/teardown read — treat as not running; the poll grace
			# period absorbs transient glitches on live processes
			return false
		return stat[rp + 2] != "Z"
	return OS.is_process_running(pid)


func _exit_tree() -> void:
	# never leave an orphaned python bake worker behind
	if bake_pid > 0 and _pid_running(bake_pid):
		OS.kill(bake_pid)
	bake_pid = -1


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
		elif a.begins_with("--manifest="):
			pass
		elif a.begins_with("--catalog="):
			catalog_path = a.trim_prefix("--catalog=")
		elif a.begins_with("--bake-python="):
			bake_python = a.trim_prefix("--bake-python=")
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
	region_opt.add_item("Both (GL+JP)")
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

	rebuild_btn = Button.new()
	rebuild_btn.text = "Rebuild"
	rebuild_btn.tooltip_text = "Reconstruct all ready animations for " \
		+ "the selected subject"
	rebuild_btn.pressed.connect(_on_rebuild_pressed)
	anim_row.add_child(rebuild_btn)

	cancel_btn = Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.visible = false
	cancel_btn.pressed.connect(_on_cancel_pressed)
	anim_row.add_child(cancel_btn)

	auto_check = CheckBox.new()
	auto_check.text = "Auto Reconstruct"
	auto_check.tooltip_text = "Automatically reconstruct supported " \
		+ "animations when selected (idle first)"
	auto_check.toggled.connect(func(on): auto_reconstruct = on)
	anim_row.add_child(auto_check)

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

	bake_status = Label.new()
	bake_status.text = ""
	bake_status.add_theme_color_override("font_color", Color(0.8, 0.6, 0.5))
	cv.add_child(bake_status)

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
	_icon_tex_cache.clear()
	for i in mini(cap, filtered.size()):
		var s: Dictionary = filtered[i]
		var label := _list_label(s)
		subject_list.add_item(label)
		var icon_tex := _icon_texture(s)
		if icon_tex != null:
			subject_list.set_item_icon(i, icon_tex)
		if filtered.size() > cap and i == cap - 1:
			subject_list.add_item("… %d more — refine search" % (filtered.size() - cap))
			break


## Human-readable list row: display name, regions, native id, form count
## and identity status so regional versions / forms / unresolved records
## are distinguishable instead of looking like duplicates.
func _list_label(s: Dictionary) -> String:
	var name := _disp_name(s)
	var regs: Array = s.get("regions", [])
	var reg_text := ", ".join(regs) if not regs.is_empty() else "?"
	var parts := []
	if name != "(unnamed)":
		parts.append("%s [%s]" % [name, reg_text])
	else:
		parts.append("(unnamed) [%s]" % reg_text)
	parts.append("#%s" % str(s.get("master_id", "?")))
	var sets = s.get("animation_sets")
	var nsets: int = sets.size() if sets is Array else 0
	if nsets > 1:
		parts.append("%d forms" % nsets)
	var istatus := str(s.get("identity_status", ""))
	if istatus == "unresolved_asset_only" or istatus == "unresolved":
		parts.append("[unresolved]")
	elif istatus != "" and istatus != "resolved" and \
			istatus != "shared" and istatus != "regional_only" and \
			istatus != "project_owned":
		parts.append("[%s]" % istatus)
	return "  ".join(parts)


var _icon_tex_cache := {}


func _icon_texture(s: Dictionary) -> Texture2D:
	var raw = s.get("icon")
	if raw == null:
		return null
	var p := str(raw)
	if p == "" or p == "<null>":
		return null
	if _icon_tex_cache.has(p):
		return _icon_tex_cache[p]
	var tex: Texture2D = null
	if p.begins_with("res://"):
		var res = ResourceLoader.load(p)
		if res is Texture2D:
			tex = res
	else:
		var img := Image.load_from_file(p)
		if img != null:
			# thumbnails: cap decode cost for large icons
			if img.get_width() > 64 or img.get_height() > 64:
				img.resize(64, 64, Image.INTERPOLATE_NEAREST)
			tex = ImageTexture.create_from_image(img)
	_icon_tex_cache[p] = tex
	return tex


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
			var regs: Array = s.get("regions", [])
			var has := false
			match reg:
				1: has = regs.has("GL")
				2: has = regs.has("JP")
				3: has = regs.has("GL") and regs.has("JP")
				4: has = regs.is_empty()
			if not has:
				continue
		if q != "":
			var ids: Dictionary = s.get("identities", {})
			var hay := "%s %s %s %s %s" % [str(s.get("name", "")),
				str(s.get("master_id", "")), str(s.get("key", "")),
				str(s.get("alias", "")), ", ".join(ids.values())]
			hay = hay.to_lower()
			if not hay.contains(q):
				continue
		out.append(s)
	return out


func _on_subject_selected(idx: int) -> void:
	# the trailing "… N more" row is not selectable
	if idx < 0 or idx >= mini(400, filtered.size()):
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
		# keep last good preview visible; show honest fallback text
		if anim_frames.is_empty():
			preview_rect.texture = null
		frame_label.text = "%s — %s (not baked)" % [n, st]
		_maybe_auto_reconstruct(s, n, st)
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
	_start_bake(str(active_subject.get("key", "")), n)


func _on_rebuild_pressed() -> void:
	if active_subject.is_empty() or bake_busy:
		return
	_start_bake(str(active_subject.get("key", "")), "")


func _on_cancel_pressed() -> void:
	bake_cancelled = true
	if bake_pid > 0 and _pid_running(bake_pid):
		OS.kill(bake_pid)
	bake_status.text = "Cancelling bake…"


## Launch the python bake worker as a managed subprocess. Never a shell,
## never a Thread — argv is fixed and the worker chdirs to the repo root
## itself (bake_worker.py), so launch cwd does not matter.
func _start_bake(key: String, anim_label: String) -> void:
	var repo := ProjectSettings.globalize_path("res://").path_join("..") \
		.simplify_path()
	var worker := repo.path_join("tools/assets/bake_worker.py")
	if not FileAccess.file_exists(worker):
		_set_bake_state("error", "Bake worker missing: %s" % worker)
		return
	bake_report_path = ProjectSettings.globalize_path("user://") \
		.path_join("bake_report_%d.json" % Time.get_ticks_usec())
	var args := PackedStringArray([worker, repo, "bake",
		"--key", key, "--report", bake_report_path])
	if anim_label != "":
		# manifest keys are "<variant>:<anim>"; "main" is passed
		# explicitly so only that variant is baked
		var parts := anim_label.split(":", true, 1)
		var vname := parts[0] if parts.size() == 2 else "main"
		var aname := parts[1] if parts.size() == 2 else anim_label
		args.append_array(["--anims", aname, "--variant", vname])
	if catalog_path != "":
		args.append_array(["--catalog", catalog_path])
	bake_pending = {"key": key, "anim": anim_label}
	bake_cancelled = false
	bake_busy = true
	bake_started_msec = Time.get_ticks_msec()
	_set_bake_state("busy",
		"Reconstructing %s — worker starting" % \
		(_disp_name(active_subject) if not active_subject.is_empty() else key))
	var pid := OS.create_process(bake_python, args)
	if pid <= 0:
		bake_busy = false
		bake_pid = -1
		_set_bake_state("error",
			"Failed to launch python3 bake worker (is python3 on PATH?)")
		return
	bake_pid = pid


func _set_bake_state(mode: String, text: String) -> void:
	bake_status.text = text
	bake_btn.disabled = mode == "busy"
	bake_btn.text = "Baking…" if mode == "busy" else "Reconstruct"
	rebuild_btn.disabled = mode == "busy"
	cancel_btn.visible = mode == "busy" or mode == "cancelling"
	cancel_btn.disabled = mode != "busy"


func _maybe_auto_reconstruct(s: Dictionary, anim_label: String,
		st: String) -> void:
	if not auto_reconstruct or bake_busy:
		return
	# only attempt statuses the baker may support; unsupported /
	# unauthorized / missing timing data are never retried
	if st != "ready":
		return
	var key := str(s.get("key", ""))
	var dedupe := key + "|" + anim_label
	if auto_attempted.has(dedupe):
		return
	auto_attempted[dedupe] = true
	_start_bake(key, anim_label)


func _read_bake_report() -> Dictionary:
	if bake_report_path == "" or \
			not FileAccess.file_exists(bake_report_path):
		return {}
	var f := FileAccess.open(bake_report_path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		return {"status": "fail", "error_code": "parse_error",
			"error_message": "bake report is not valid JSON"}
	var jobs: Array = parsed.get("bake", {}).get("jobs", []) \
		if parsed.get("bake") is Dictionary else []
	var want_key := str(bake_pending.get("key", ""))
	var want_anim := str(bake_pending.get("anim", ""))
	for j in jobs:
		if j is Dictionary and str(j.get("key", "")) == want_key \
				and str(j.get("anim", "")) == \
				(want_anim.split(":", true, 1)[-1] \
					if want_anim.contains(":") else want_anim):
			return j
	return jobs[0] if not jobs.is_empty() else \
		{"status": "fail", "error_code": "no_jobs",
		 "error_message": "bake produced no job results"}


func _poll_bake() -> void:
	if not bake_busy:
		return
	if bake_report_path != "" and \
			FileAccess.file_exists(bake_report_path):
		var job := _read_bake_report()
		_finish_bake(job)
		return
	var alive := bake_pid > 0 and _pid_running(bake_pid)
	var elapsed := Time.get_ticks_msec() - bake_started_msec
	if not alive:
		# grace period for report flush, then declare worker_exit
		if elapsed > 800:
			bake_pid = -1
			if bake_cancelled:
				_finish_bake({"status": "cancel",
					"error_code": "cancelled",
					"error_message": "bake cancelled by user"})
			else:
				_finish_bake({"status": "fail",
					"error_code": "worker_exit",
					"error_message":
						"bake worker exited without a report"})
		return
	bake_status.text = "Reconstructing… %ds (indeterminate)" % \
		(elapsed / 1000)
	if elapsed > bake_deadline_msec:
		OS.kill(bake_pid)
		bake_pid = -1
		_finish_bake({"status": "timeout", "error_code": "timeout",
			"error_message": "bake exceeded %ds limit" % \
			(bake_deadline_msec / 1000)})


func _finish_bake(job: Dictionary) -> void:
	bake_busy = false
	bake_pid = -1
	bake_cancelled = false
	var st := str(job.get("status", "fail"))
	var key := str(job.get("key", bake_pending.get("key", "")))
	var anim := str(job.get("anim", ""))
	var detail := ""
	match st:
		"ok":
			detail = "Reconstructed %s" % anim
		"partial":
			detail = "Partial bake %s: %s" % [anim,
				str(job.get("error_message", ""))]
		"unsupported":
			detail = "Unsupported %s: %s" % [anim,
				str(job.get("error_message", "unsupported data"))]
		"rights-blocked", "rights_blocked":
			detail = "Rights-blocked %s: %s" % [anim,
				str(job.get("error_message", ""))]
		"cancel":
			detail = "Bake cancelled"
		"timeout":
			detail = "Bake timed out"
		_:
			detail = "Bake failed (%s): %s" % [
				str(job.get("error_code", "error")),
				str(job.get("error_message", ""))]
	# refresh manifest data without disturbing the current preview
	_load_manifest()
	_set_bake_state("idle", detail)
	status_label.text = detail
	if bake_report_path != "":
		DirAccess.remove_absolute(bake_report_path)
		bake_report_path = ""
	if st == "ok" and key != "":
		_reload_selection(key, str(bake_pending.get("anim", "")))


## After a successful bake: reselect the same subject + animation and
## auto-play it — only if that selection is still the active one.
func _reload_selection(key: String, anim_label: String) -> void:
	var target := {}
	for s in subjects:
		if str(s.get("key", "")) == key:
			target = s
			break
	if target.is_empty():
		return
	# user switched to another subject during the bake — keep their
	# selection; the refreshed manifest data is already loaded
	if str(active_subject.get("key", "")) != key:
		return
	_select_subject(target)
	# anim_label is the full manifest key "<variant>:<anim>"; fall back
	# to a bare-name suffix match for robustness
	var bare := anim_label.split(":", true, 1)[-1]
	for i in anim_names_map.size():
		var cand: String = anim_names_map[i]
		if cand == anim_label or cand.split(":", true, 1)[-1] == bare:
			anim_opt.select(i)
			_on_anim_selected(i)
			break
	if current_anim != "":
		playing = true
		play_btn.text = "Pause"


func _reload_after_bake() -> void:
	pass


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
