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
## V2.12A.4 — top-level viewer mode: sprite browser / audio library /
## CG cinematic library (full-rect overlays toggled by _mode_opt)
var _mode_opt: OptionButton = null
var _main_root: Control = null
var _audio_view: Control = null
var _cg_view: Control = null
var filtered: Array = []
var current := -1
var active_subject: Dictionary = {}
var current_anim := ""
var anim_frames: Array = []
var anim_meta: Dictionary = {}
var anim_tex: Texture2D = null
var anim_texs: Array = []
var anim_time := 0.0
## Dev-only composite preview (V2.11.2 phase D PoC): when the selected
## clip has a baked companion effect track (e.g. limit_atk ->
## limit_atkeff), it is rendered in eff_rect on top of the sprite.
## Effect clips run on their own timeline — sync is approximate and
## labelled as such; this is NOT the V2.13 battle-effects engine.
var eff_frames: Array = []
var eff_texs: Array = []
var eff_meta: Dictionary = {}
var eff_time := 0.0
var eff_rect: TextureRect = null
var eff_anim_key := ""
## FX display mode: 0=composite, 1=sprite only, 2=effect only.
## Diagnostics only — never alters clip data.
var fx_mode := 0
var fx_mode_opt: OptionButton = null
## View mode: 0=Fit Sprite (per-clip fit, legacy), 1=Fit Composite
## (stable union of sprite+effect source bounds), 2=Lock Scale
## (fixed source-pixel scale + pivot anchor + zoom/pan).
var view_mode := 2
var view_mode_opt: OptionButton = null
var view_zoom := 1.0
var view_pan := Vector2.ZERO
var _panning := false
var _pan_last := Vector2.ZERO
var origin_check: CheckBox = null
var origin_marker: ColorRect = null
## index of the frame currently shown (for per-frame pivot lookups)
var cur_frame := 0
var cur_eff_frame := 0
var playing := false
var speed := 1.0
var loop_anim := true
var pending_image := ""
var anim_names_map: Array = []
## Exact manifest anim key ("<variant>:<anim>") of the CURRENT selection,
## set by _on_anim_selected regardless of baked status. Bake/Rebuild and
## transport gating use this — never the OptionButton index, which can
## drift if the option list is rebuilt (V2.11.1b race hardening).
var selected_anim_key := ""
var bake_btn: Button
var rebuild_btn: Button
var cancel_btn: Button
var bake_pid := -1
var bake_busy := false
var bake_cancelled := false
var bake_started_msec := 0
var bake_report_path := ""
var bake_pending := {}
var bake_dead_since := -1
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
var prev_btn: Button
var next_btn: Button
var rebuild_all_btn: Button
var group_check: CheckBox
var page_label: Label
var page_prev_btn: Button
var page_next_btn: Button
var list_page := 0
## collapsed group_ids for the collapsible family browser
var _collapsed_groups := {}
## parallel row model for the subject list: "subject" rows reference
## filtered indices; "header" rows are group toggles (not selectable)
var _list_rows: Array = []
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

# ---- Asset Manager (V2.11.1a) ----
var mgr_layer: Control
var mgr_open := false
## V2.12A.4 — per-subject audio/CG panel state
var _audio_mgr: V2AudioManager = null
var audio_info_label: Label = null
var se_preview_btn: Button = null
var cg_open_btn: Button = null
var _unit_sound_assets: Array = []
var sync_se_check: CheckBox = null
var _sync_sound_player: AudioStreamPlayer = null
var _sync_sound_clip := ""
var _prev_anim_time := 0.0
var job_pid := -1
var job_tag := ""
var job_dead_since := -1
var job_started_msec := 0
var job_msec := 0.0
var scope_opt: OptionButton
var run_limit_opt: OptionButton
var run_limit_edit: LineEdit
var run_confirm: ConfirmationDialog
var mgr_stats: RichTextLabel
var mgr_progress: Label
var mgr_current: Label
var start_btn: Button
var pause_btn: Button
var resume_btn: Button
var cancelq_btn: Button
var scan_btn: Button
var build_btn: Button
var repair_btn: Button
var retry_btn: Button
var job_status_cache := {}
var scan_summary_cache := {}
var _last_manifest_refresh := 0

## Manifest anim statuses that mean "source data ready, cache absent or
## invalid" — the only states Reconstruct may act on (V2.11.1b §6)
const _RECONSTRUCTABLE := ["ready", "stale_cache", "corrupt_cache"]

## Anim statuses hidden by default (V2.11.1c §2): slots whose source
## timing/graphic data does not exist for this subject. Everything else
## (baked/ready/stale/corrupt/failed/unknown) stays visible.
const _STATUS_HIDDEN := ["no_timing_data", "missing_cgs", "missing_cgg",
	"missing_sheet", "invalid_frame_bounds", "unsupported",
	"unsupported_variant"]

## Readable labels for the animation dropdown (V2.11.1c §3). Raw codes
## remain visible in the Details panel.
const _STATUS_LABEL := {
	"baked": "Playable",
	"ready": "Ready to reconstruct",
	"stale_cache": "Rebuild required",
	"corrupt_cache": "Repair required",
	"no_timing_data": "Animation unavailable",
	"gif_only": "Provider GIF source",
	"missing_cgs": "Timing data missing",
	"missing_cgg": "Graphics data missing",
	"missing_sheet": "Sprite sheet missing",
	"invalid_frame_bounds": "Source frame validation failed",
	"unsupported": "Unsupported format",
	"unsupported_variant": "Unsupported format",
	"failed": "Failed",
}


var show_unavail_check: CheckBox


## Persisted viewer preference (machine-local config.json, gitignored).
func _pref_show_unavailable() -> bool:
	var cfg_path := "res://dev/asset_viewer/config.json"
	if FileAccess.file_exists(cfg_path):
		var f := FileAccess.open(cfg_path, FileAccess.READ)
		if f:
			var cfg = JSON.parse_string(f.get_as_text())
			if cfg is Dictionary:
				return bool(cfg.get("show_unavailable_anims", false))
	return false


func _on_show_unavail_toggled(on: bool) -> void:
	var cfg_path := "res://dev/asset_viewer/config.json"
	var cfg := {}
	if FileAccess.file_exists(cfg_path):
		var f := FileAccess.open(cfg_path, FileAccess.READ)
		if f:
			var parsed = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				cfg = parsed
	cfg["show_unavailable_anims"] = on
	var out := FileAccess.open(cfg_path, FileAccess.WRITE)
	if out:
		out.store_string(JSON.stringify(cfg, "  "))
		out.close()
	# rebuild the current subject's anim list; the exact selected key is
	# preserved when it remains visible, otherwise a valid clip is picked
	# (V2.11.1c §2)
	if not active_subject.is_empty():
		_rebuild_anim_options(active_subject, selected_anim_key)


func _status_label(st: String) -> String:
	return str(_STATUS_LABEL.get(st, st if st != "" else "unknown"))


func _anim_visible(st: String) -> bool:
	return not _STATUS_HIDDEN.has(st)


## Per-character animation summary for the Details panel (V2.11.1c §3).
func _anim_summary(s: Dictionary) -> String:
	var anims: Dictionary = s.get("anims", {})
	var playable := 0
	var ready := 0
	var repair := 0
	var unavail := 0
	for k in anims.keys():
		match str(anims[k].get("status", "")):
			"baked":
				playable += 1
			"ready":
				ready += 1
			"stale_cache", "corrupt_cache":
				repair += 1
			_:
				if _STATUS_HIDDEN.has(str(anims[k].get("status", ""))):
					unavail += 1
	return "Playable: %d · Ready: %d · Needs repair: %d · Unavailable: %d" \
		% [playable, ready, repair, unavail]


## Raw diagnostic codes for the Details panel (V2.11.1c §3) — the
## dropdown shows readable labels; exact codes stay available here.
func _anim_status_detail(s: Dictionary) -> String:
	var anims: Dictionary = s.get("anims", {})
	var counts := {}
	for k in anims.keys():
		var st := str(anims[k].get("status", "?"))
		counts[st] = int(counts.get(st, 0)) + 1
	var parts := []
	for st in counts.keys():
		parts.append("%s×%d" % [st, counts[st]])
	parts.sort()
	return ", ".join(parts) if not parts.is_empty() else "none"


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
		# procfs reports st_size=0, so get_as_text()/get_buffer(len)
		# return "" — must stream a line instead (V2.11.1b root cause:
		# empty stat made every live worker look dead -> worker_exit)
		var stat := f.get_line()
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
	if job_pid > 0 and _pid_running(job_pid):
		OS.kill(job_pid)
	job_pid = -1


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
	# isolated test/QA dirs: honor the same env overrides as
	# _viewer_dir()/storage.viewer_dir() so baked paths, manifest
	# rebuilds and the python worker always agree (V2.11.1d)
	if OS.get_environment("FFBE_CACHE_ROOT") != "" or \
			OS.get_environment("FFBE_VIEWER_DIR") != "":
		return _viewer_dir()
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
	if select_key == "":
		_auto_select_first()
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
	root.name = "SpriteView"
	_main_root = root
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

	_mode_opt = OptionButton.new()
	for m in ["Sprites", "Audio Library", "CG Library"]:
		_mode_opt.add_item(m)
	_mode_opt.item_selected.connect(_on_mode_selected)
	lv.add_child(_mode_opt)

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
	# default to Unit Forms — the primary browsing experience (V2.11.1b §9)
	kind_opt.selected = 1
	kind_opt.item_selected.connect(func(_i): _refill_list())
	lv.add_child(kind_opt)

	group_check = CheckBox.new()
	group_check.text = "Group by family"
	group_check.button_pressed = true
	group_check.toggled.connect(func(_on): _refill_list())
	lv.add_child(group_check)

	subject_list = ItemList.new()
	subject_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	subject_list.item_selected.connect(_on_subject_selected)
	lv.add_child(subject_list)

	# pagination — the full catalog stays reachable, never silently
	# truncated at an arbitrary cap (V2.11.1b §9)
	var prow := HBoxContainer.new()
	lv.add_child(prow)
	page_prev_btn = Button.new()
	page_prev_btn.text = "◀"
	page_prev_btn.tooltip_text = "Previous page"
	page_prev_btn.pressed.connect(func(): _change_page(-1))
	prow.add_child(page_prev_btn)
	page_label = Label.new()
	page_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prow.add_child(page_label)
	page_next_btn = Button.new()
	page_next_btn.text = "▶"
	page_next_btn.tooltip_text = "Next page"
	page_next_btn.pressed.connect(func(): _change_page(1))
	prow.add_child(page_next_btn)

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
	# effect overlay — dev-only composite PoC (V2.11.2 fidelity fix:
	# positioned in the clips' shared SOURCE coordinate space via
	# src_min, not independently centered; falls back to centered
	# approx when src_min is absent)
	eff_rect = TextureRect.new()
	eff_rect.set_anchors_preset(Control.PRESET_TOP_LEFT)
	eff_rect.stretch_mode = TextureRect.STRETCH_SCALE
	eff_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	eff_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	eff_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	eff_rect.visible = false
	preview_holder.add_child(eff_rect)

	# shared source-origin marker (diagnostic overlay)
	origin_marker = ColorRect.new()
	origin_marker.color = Color(0.8, 0.55, 0.42, 0.9)  # crimson copper
	origin_marker.size = Vector2(14, 14)
	origin_marker.visible = false
	origin_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_holder.add_child(origin_marker)
	preview_holder.gui_input.connect(_on_holder_gui_input)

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
	rebuild_btn.tooltip_text = "Reconstruct the SELECTED animation " \
		+ "(replaces its cache after validation)"
	rebuild_btn.pressed.connect(_on_rebuild_pressed)
	anim_row.add_child(rebuild_btn)

	rebuild_all_btn = Button.new()
	rebuild_all_btn.text = "Rebuild All"
	rebuild_all_btn.tooltip_text = "Reconstruct EVERY ready animation " \
		+ "of the selected character (whole-character operation)"
	rebuild_all_btn.pressed.connect(_on_rebuild_all_pressed)
	anim_row.add_child(rebuild_all_btn)

	cancel_btn = Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.visible = false
	cancel_btn.pressed.connect(_on_cancel_pressed)
	anim_row.add_child(cancel_btn)

	play_btn = Button.new()
	play_btn.text = "Play"
	play_btn.pressed.connect(_toggle_play)
	anim_row.add_child(play_btn)

	prev_btn = Button.new()
	prev_btn.text = "◀"
	prev_btn.pressed.connect(func(): _step_frame(-1))
	anim_row.add_child(prev_btn)
	next_btn = Button.new()
	next_btn.text = "▶"
	next_btn.pressed.connect(func(): _step_frame(1))
	anim_row.add_child(next_btn)

	loop_check = CheckBox.new()
	loop_check.text = "Loop"
	loop_check.button_pressed = true
	loop_check.toggled.connect(func(on): loop_anim = on)
	anim_row.add_child(loop_check)

	# V2.12A.5 — verified action-level SE sync. Original frame timing
	# is unavailable in the acquired tables, so this plays the bound
	# SE once at clip start and is labelled accordingly.
	sync_se_check = CheckBox.new()
	sync_se_check.text = "Sync SE"
	sync_se_check.button_pressed = true
	sync_se_check.tooltip_text = "Play the verified Limit Burst sound " \
		+ "once when a limit animation starts. Action-level binding " \
		+ "only — original per-frame timing is unverified."
	anim_row.add_child(sync_se_check)

	speed_opt = OptionButton.new()
	for s in ["0.25×", "0.5×", "1×", "2×", "4×"]:
		speed_opt.add_item(s)
	speed_opt.selected = 2
	speed_opt.item_selected.connect(func(i):
		speed = [0.25, 0.5, 1.0, 2.0, 4.0][i])
	anim_row.add_child(speed_opt)

	fx_mode_opt = OptionButton.new()
	for m in ["FX: Composite", "FX: Sprite", "FX: Effect"]:
		fx_mode_opt.add_item(m)
	fx_mode_opt.selected = 0
	fx_mode_opt.item_selected.connect(_on_fx_mode)
	anim_row.add_child(fx_mode_opt)

	view_mode_opt = OptionButton.new()
	for m in ["View: Fit Sprite", "View: Fit Composite",
			"View: Lock Scale"]:
		view_mode_opt.add_item(m)
	view_mode_opt.selected = view_mode
	view_mode_opt.item_selected.connect(_on_view_mode)
	anim_row.add_child(view_mode_opt)

	origin_check = CheckBox.new()
	origin_check.text = "Origin"
	origin_check.tooltip_text = "Show shared source-coordinate " \
		+ "origin (0,0) marker — requires src_min metadata"
	origin_check.toggled.connect(func(_on): pass)
	anim_row.add_child(origin_check)

	bg_opt = OptionButton.new()
	bg_opt.add_item("Checker")
	bg_opt.add_item("Black")
	bg_opt.add_item("White")
	bg_opt.item_selected.connect(_on_bg_selected)
	anim_row.add_child(bg_opt)

	# V2.11.1c §2 — hide unavailable anim slots by default; the choice
	# persists in the machine-local viewer config.json
	var filter_row := HBoxContainer.new()
	cv.add_child(filter_row)
	show_unavail_check = CheckBox.new()
	show_unavail_check.text = "Show Unavailable Animations"
	show_unavail_check.tooltip_text = "Show animation slots whose " \
		+ "timing/graphic source data does not exist (diagnostic view)"
	show_unavail_check.button_pressed = _pref_show_unavailable()
	show_unavail_check.toggled.connect(_on_show_unavail_toggled)
	filter_row.add_child(show_unavail_check)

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

	# V2.12A.4 — original audio / CG quick access (verified bindings only)
	audio_info_label = Label.new()
	audio_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	audio_info_label.add_theme_color_override("font_color",
		Color(0.85, 0.75, 0.65))
	rv.add_child(audio_info_label)
	var arow := HBoxContainer.new()
	rv.add_child(arow)
	se_preview_btn = Button.new()
	se_preview_btn.text = "Preview LB Sound"
	se_preview_btn.tooltip_text = "Play first verified Limit Burst " \
		+ "sound bound to this unitform (action-level timing, " \
		+ "UNVERIFIED frame sync)"
	se_preview_btn.pressed.connect(_on_se_preview)
	se_preview_btn.disabled = true
	arow.add_child(se_preview_btn)
	cg_open_btn = Button.new()
	cg_open_btn.text = "Open CG"
	cg_open_btn.tooltip_text = "Open the CG / Cinematic Library"
	cg_open_btn.pressed.connect(_on_cg_open)
	cg_open_btn.disabled = true
	arow.add_child(cg_open_btn)

	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	# status goes bottom of center panel:
	cv.add_child(status_label)
	meta_label.size_flags_vertical = Control.SIZE_EXPAND_FILL

	# Asset Manager entry point + overlay (built hidden)
	var mgr_btn := Button.new()
	mgr_btn.text = "Asset Manager"
	mgr_btn.tooltip_text = "Scan catalog, batch reconstruction, " \
		+ "cache repair and job control"
	mgr_btn.pressed.connect(func(): _toggle_asset_manager())
	lv.add_child(mgr_btn)
	_build_asset_manager()


const LIST_PAGE_SUBJECTS := 300   ## flat mode page size
const LIST_PAGE_GROUPS := 60      ## grouped mode: top-level families/page


func _on_mode_selected(idx: int) -> void:
	match idx:
		1:
			_ensure_audio_view()
			_show_mode("audio")
		2:
			_ensure_cg_view()
			_show_mode("cg")
		_:
			_show_mode("sprites")


func _show_mode(mode: String) -> void:
	if _main_root:
		_main_root.visible = (mode == "sprites")
	if _audio_view:
		_audio_view.visible = (mode == "audio")
	if _cg_view:
		_cg_view.visible = (mode == "cg")


func _ensure_audio_view() -> void:
	if _audio_view == null:
		_audio_view = V2AudioLibraryView.new()
		_audio_view.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(_audio_view)
		_audio_view.visible = false


func _ensure_cg_view() -> void:
	if _cg_view == null:
		_cg_view = V2CinematicLibraryView.new()
		_cg_view.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(_cg_view)
		_cg_view.visible = false


func _refill_list() -> void:
	filtered = _filter_subjects()
	_icon_tex_cache.clear()
	list_page = 0
	_build_display_rows()
	_paint_list()
	_update_pagination()


## Compose the paged display model. Group mode clusters subjects that
## share evidence-backed group_id; everything else is a singleton.
## Returns nothing — fills _pages (array of arrays of row dicts).
var _pages: Array = []
var _group_names := {}


func _group_key_of(s: Dictionary) -> String:
	var g = s.get("group_id")
	if g is String and g != "" and g != "<null>":
		return "fam:" + g
	return "one:" + str(s.get("key", ""))


func _build_display_rows() -> void:
	_pages.clear()
	if group_check != null and group_check.button_pressed:
		# preserve filtered order; cluster consecutive same-family rows
		var units: Array = []  # [{gid, members:[filtered idx]}]
		var idx_of := {}
		_group_names.clear()
		for i in filtered.size():
			var gk := _group_key_of(filtered[i])
			if not idx_of.has(gk):
				idx_of[gk] = units.size()
				units.append({"gid": gk, "members": []})
				var s0: Dictionary = filtered[i]
				var n0 := _disp_name(s0)
				if n0 == "(unnamed)":
					var g0 = s0.get("group_id")
					n0 = ("Family %s" % g0) if g0 is String and g0 != "" \
						else str(s0.get("master_id", "?"))
				_group_names[gk] = n0
			units[idx_of[gk]]["members"].append(i)
		var cur_page: Array = []
		var groups_on_page := 0
		for u in units:
			if groups_on_page >= LIST_PAGE_GROUPS:
				_pages.append(cur_page)
				cur_page = []
				groups_on_page = 0
			# single-member units render as plain rows — no noisy
			# "Name — 1 form" header for every lone subject
			if u["members"].size() == 1:
				cur_page.append({"type": "subject",
					"idx": u["members"][0],
					"s": filtered[u["members"][0]]})
				groups_on_page += 1
				continue
			var collapsed: bool = _collapsed_groups.has(u["gid"])
			cur_page.append({"type": "header", "gid": u["gid"],
				"count": u["members"].size(), "collapsed": collapsed})
			if not collapsed:
				for mi in u["members"]:
					cur_page.append({"type": "subject",
						"idx": mi, "s": filtered[mi]})
			groups_on_page += 1
		if not cur_page.is_empty():
			_pages.append(cur_page)
	else:
		for start in range(0, filtered.size(), LIST_PAGE_SUBJECTS):
			var page: Array = []
			for i in range(start, mini(start + LIST_PAGE_SUBJECTS,
					filtered.size())):
				page.append({"type": "subject", "idx": i,
					"s": filtered[i]})
			_pages.append(page)
	if _pages.is_empty():
		_pages.append([])


func _paint_list() -> void:
	subject_list.clear()
	_list_rows = _pages[list_page] if list_page < _pages.size() else []
	for row in _list_rows:
		if row["type"] == "header":
			var hidx := subject_list.item_count
			var arrow := "▸" if row["collapsed"] else "▾"
			var hname := _group_display_name(row["gid"])
			subject_list.add_item("%s %s — %d form%s" % [
				arrow, hname, row["count"],
				"" if row["count"] == 1 else "s"])
			subject_list.set_item_disabled(hidx, false)
		else:
			var s: Dictionary = row["s"]
			var label := _list_label(s)
			if group_check != null and \
					group_check.button_pressed and \
					_group_key_of(s).begins_with("fam:"):
				label = "    " + label
			subject_list.add_item(label)
			var icon_tex := _icon_texture(s)
			if icon_tex != null:
				subject_list.set_item_icon(subject_list.item_count - 1,
					icon_tex)


func _group_display_name(gid: String) -> String:
	return str(_group_names.get(gid, gid.trim_prefix("fam:")))


func _change_page(d: int) -> void:
	var np := list_page + d
	if np < 0 or np >= _pages.size():
		return
	list_page = np
	_paint_list()
	_update_pagination()


func _update_pagination() -> void:
	var total := _pages.size()
	page_label.text = "Page %d / %d — %d result%s" % [
		list_page + 1, total, filtered.size(),
		"" if filtered.size() == 1 else "s"]
	page_prev_btn.disabled = list_page <= 0
	page_next_btn.disabled = list_page >= total - 1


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
		# kind-aware placeholder — never a bare "(unnamed)" (V2.11.1b §9)
		var kind_label: String = {
			"unitform": "(unidentified unit)",
			"enemy": "(unknown enemy)",
			"visioncard": "(unidentified vision card)",
			"battlebg": "(unnamed background)",
		}.get(str(s.get("kind", "")), "(unnamed)")
		parts.append("%s [%s]" % [kind_label, reg_text])
	parts.append("#%s" % str(s.get("master_id", "?")))
	var sets = s.get("animation_sets")
	var nsets: int = sets.size() if sets is Array else 0
	if nsets > 1:
		parts.append("%d forms" % nsets)
	var rar = s.get("rarity")
	if rar is int or rar is float:
		parts.append("%d-star" % int(rar))
	if bool(s.get("is_shift_form", false)):
		parts.append("shift-form")
	# explicit type check — GDScript `or` returns a boolean, never a
	# fallback value (V2.11.1b §8). Also guards literal "<null>".
	var gv = s.get("group_id")
	var gid := ""
	if gv is String and gv != "" and gv != "<null>":
		gid = gv
	if gid != "" and gid != str(s.get("master_id", "")):
		parts.append("fam %s" % gid)
	var istatus := str(s.get("identity_status", ""))
	# only unresolved identities earn a list badge — other provenance
	# stays in the Details panel (less technical clutter, §9)
	if istatus == "unresolved_asset_only" or istatus == "unresolved":
		parts.append("[unresolved]")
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
			var hay := "%s %s %s %s %s %s %s" % [
				str(s.get("name", "")), str(s.get("master_id", "")),
				str(s.get("key", "")), str(s.get("alias", "")),
				", ".join(ids.values()),
				str(s.get("group_id", "")),
				str(s.get("family_id", ""))]
			hay = hay.to_lower()
			if not hay.contains(q):
				continue
		out.append(s)
	# cluster evidence-linked forms together (family -> name -> id)
	# NOTE: GDScript `or` returns bool — explicit type checks required
	out.sort_custom(func(a, b):
		var gav = a.get("group_id")
		var gbv = b.get("group_id")
		var ga := str(gav) if gav is String and gav != "" \
			and gav != "<null>" else str(a.get("key", ""))
		var gb := str(gbv) if gbv is String and gbv != "" \
			and gbv != "<null>" else str(b.get("key", ""))
		if ga != gb:
			return ga < gb
		var na := _disp_name(a).to_lower()
		var nb := _disp_name(b).to_lower()
		if na != nb:
			return na < nb
		return str(a.get("master_id")) < str(b.get("master_id")))
	return out


func _on_subject_selected(idx: int) -> void:
	if idx < 0 or idx >= _list_rows.size():
		return
	var row: Dictionary = _list_rows[idx]
	if row.get("type") == "header":
		# group header click toggles collapse — real expand/collapse
		var gid := str(row.get("gid", ""))
		if _collapsed_groups.has(gid):
			_collapsed_groups.erase(gid)
		else:
			_collapsed_groups[gid] = true
		subject_list.deselect(idx)
		_paint_list()
		return
	var s: Dictionary = row.get("s", {})
	if s.is_empty():
		return
	_select_subject(s)


## Pick the first "valid character" (named unitform preferred) for the
## initial auto-selection — called once after manifest load.
func _auto_select_first() -> void:
	if not active_subject.is_empty():
		return
	var fallback := {}
	for s in filtered:
		if str(s.get("kind", "")) == "unitform" and \
				_disp_name(s) != "(unnamed)":
			_select_subject(s)
			return
		if fallback.is_empty():
			fallback = s
	if not fallback.is_empty():
		_select_subject(fallback)


func _subject_by_key(key: String) -> Dictionary:
	for s in subjects:
		if str(s.get("key", "")) == key:
			return s
	return {}


func _select_subject(s: Dictionary) -> void:
	active_subject = s
	selected_anim_key = ""
	anim_time = 0.0
	_clear_effect_overlay()
	playing = false
	play_btn.text = "Play"
	current_anim = ""
	anim_frames = []
	anim_tex = null
	anim_texs.clear()
	preview_rect.texture = null
	# right panel
	meta_label.text = _meta_bbcode(s)
	_refresh_audio_panel(s)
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
	# animation list (filtered by the Show-Unavailable preference)
	_rebuild_anim_options(s)


## Rebuild anim_opt/anim_names_map for subject s. When preserve_key is
## given and still visible, that EXACT anim is reselected; otherwise a
## baked idle is preferred, then any baked clip, then the first entry
## (V2.11.1c §2/§6 — never activate playback without valid frames).
func _rebuild_anim_options(s: Dictionary, preserve_key := "") -> void:
	anim_opt.clear()
	var anims: Dictionary = s.get("anims", {})
	var show_all := show_unavail_check != null and \
		show_unavail_check.button_pressed
	var names := []
	for n in anims.keys():
		if show_all or _anim_visible(str(anims[n].get("status", ""))):
			names.append(n)
	names.sort()
	var added := 0
	anim_names_map.clear()
	for n in names:
		var a: Dictionary = anims[n]
		var st := str(a.get("status", "?"))
		anim_names_map.append(n)
		anim_opt.add_item("%s  (%s)" % [n, _status_label(st)])
		added += 1
	if added == 0:
		anim_opt.add_item("(no animation data)")
		anim_opt.set_item_disabled(0, true)
		selected_anim_key = ""
		_show_diagnostics(s)
		_show_fallback_preview(s, "no animation data")
		return
	var pick := -1
	if preserve_key != "":
		pick = anim_names_map.find(preserve_key)
	if pick < 0:
		# prefer a playable idle, then any playable clip
		for i in anim_names_map.size():
			var nk: String = anim_names_map[i]
			if nk.ends_with(":idle") and str(anims[nk].get(
					"status", "")) == "baked":
				pick = i
				break
		if pick < 0:
			for i in anim_names_map.size():
				if str(anims[anim_names_map[i]].get(
						"status", "")) == "baked":
					pick = i
					break
	if pick < 0:
		pick = 0
	anim_opt.select(pick)
	_on_anim_selected(pick)


# ------------------------------------------------------------ V2.12A.4 audio

func _audio() -> V2AudioManager:
	if _audio_mgr == null:
		var v2 := get_node_or_null("/root/V2")
		if v2 != null:
			var a = v2.get("audio")
			if a is V2AudioManager:
				_audio_mgr = a
	return _audio_mgr


func _assets_for_binding_target(mgr: V2AudioManager,
		target: String) -> Array:
	if target.begins_with("cue:"):
		return mgr.assets_for_cue(target.trim_prefix("cue:"))
	if target.begins_with("acb_name:"):
		return mgr.assets_for_acb(target.trim_prefix("acb_name:"))
	return []


func _refresh_audio_panel(s: Dictionary) -> void:
	if audio_info_label == null:
		return
	_unit_sound_assets.clear()
	var mgr := _audio()
	var uid := str(s.get("master_id", ""))
	var is_unit := str(s.get("kind", "")) == "unitform" and uid != ""
	if mgr == null or not is_unit:
		audio_info_label.text = "Audio: catalog unavailable" \
			if mgr == null else "Audio: n/a (not a unitform)"
		if se_preview_btn:
			se_preview_btn.disabled = true
		if cg_open_btn:
			cg_open_btn.disabled = not is_unit
		return
	if not mgr.load_catalog():
		audio_info_label.text = "Audio: catalog missing (local cache)"
		se_preview_btn.disabled = true
		cg_open_btn.disabled = false
		return
	# --- CG cinematic (VERIFIED_SOURCE cinematic_limitburst bindings)
	var cg_n := 0
	for b in mgr.bindings("cinematic_limitburst"):
		if str(b.get("ref_id")) == uid and \
				str(b.get("confidence")) == "VERIFIED_SOURCE":
			cg_n += 1
	# --- LB / unit sounds (limitburst_sound bindings)
	var se_verified := 0
	var se_prov := 0
	var seen_targets := {}
	for b in mgr.bindings("limitburst_sound"):
		if str(b.get("ref_id")) != uid:
			continue
		var conf := str(b.get("confidence"))
		if conf == "VERIFIED_SOURCE":
			se_verified += 1
		elif conf == "PROVISIONAL":
			se_prov += 1
		var tgt := str(b.get("target", ""))
		if seen_targets.has(tgt):
			continue
		seen_targets[tgt] = true
		for a in _assets_for_binding_target(mgr, tgt):
			if str(a.get("asset_id", "")) != "" and \
					mgr.asset_status(a).begins_with("decoded"):
				_unit_sound_assets.append(a)
				break
	var parts := []
	parts.append("CG cinematic: %s" % (
		"verified (%d)" % cg_n if cg_n > 0 else "none"))
	parts.append("LB sound: %d verified%s" % [
		se_verified,
		", %d provisional" % se_prov if se_prov > 0 else ""])
	parts.append("anim SE sync: action-level (frame timing "
		+ "unverified)")
	audio_info_label.text = "Audio — " + " · ".join(parts)
	se_preview_btn.disabled = _unit_sound_assets.is_empty()
	cg_open_btn.disabled = cg_n == 0


func _on_se_preview() -> void:
	var mgr := _audio()
	if mgr == null or _unit_sound_assets.is_empty():
		return
	var a: Dictionary = _unit_sound_assets[0]
	mgr.play_asset(str(a.get("asset_id")), {"bus": "SFX"})


func _on_cg_open() -> void:
	_ensure_cg_view()
	_show_mode("cg")


func _meta_bbcode(s: Dictionary) -> String:
	var regs: Array = s.get("regions", [])
	var reg_text := ", ".join(regs) if not regs.is_empty() else "UNKNOWN"
	var lines := [
		"[b]%s[/b]" % _disp_name(s),
		"Kind: %s" % s.get("kind", "?"),
		"ID: %s" % s.get("master_id", "?"),
		"Region: %s" % reg_text,
		"Identity: %s" % s.get("identity_status", "?"),
		"Animations: %s" % _anim_summary(s),
		"Anim codes: %s" % _anim_status_detail(s),
	]
	var rar2 = s.get("rarity")
	if rar2 is int or rar2 is float:
		lines.append("Rarity: %d-star (unitform evidence)" % int(rar2))
	var g2v = s.get("group_id")
	var gid2 := str(g2v) if g2v is String and g2v != "" \
		and g2v != "<null>" else ""
	if gid2 != "":
		lines.append("Family unit: %s%s" % [gid2,
			" (brave-shift link)" if bool(s.get("is_shift_form", false))
			else ""])
		lines.append("  [i]grouped by unit_identity_sources.json + "
			+ "normalized unitform records[/i]")
	var ids: Dictionary = s.get("identities", {})
	for r in ids.keys():
		lines.append("  %s id: %s" % [r, ids[r]])
	return "\n".join(lines)


## Fallback preview priority (V2.11.1a §12):
##   1. valid cached idle frame  2. static sprite  3. illustration
##   4. icon  5. labeled placeholder.
## Everything comes from the SAME subject — never another character.
func _show_fallback_preview(s: Dictionary, reason: String) -> void:
	var anims: Dictionary = s.get("anims", {})
	# 1. first baked idle clip's frame 0 as a static preview
	var idle_key := ""
	for k in anims.keys():
		var ks := str(k)
		if ks.ends_with(":idle") and \
				str(anims[k].get("status", "")) == "baked":
			idle_key = ks
			break
	if idle_key == "":
		for k in anims.keys():
			if str(anims[k].get("status", "")) == "baked":
				idle_key = str(k)
				break
	if idle_key != "":
		var t := _first_frame_texture(anims[idle_key])
		if t != null:
			preview_rect.texture = t
			preview_rect.stretch_mode = \
				TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			frame_label.text = "%s — static idle frame" % reason
			return
	# 2-4. subject imagery
	for field in ["static_image", "illustration", "icon"]:
		var raw = s.get(field)
		if raw == null:
			continue
		var p := str(raw)
		if p == "" or p == "<null>":
			continue
		var t2 := _load_any_texture(p)
		if t2 != null:
			preview_rect.texture = t2
			preview_rect.stretch_mode = \
				TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			frame_label.text = "%s — %s fallback" % [reason, field]
			return
	# 5. labeled placeholder
	var img := Image.create(96, 96, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.18, 0.12, 0.14))
	preview_rect.texture = ImageTexture.create_from_image(img)
	preview_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	frame_label.text = "%s — no preview available" % reason


## Load frame 0 of a baked clip as a static texture.
func _first_frame_texture(info: Dictionary) -> Texture2D:
	var png := str(info.get("png", ""))
	var js := str(info.get("json", ""))
	if png == "" or js == "" or not FileAccess.file_exists(js):
		return null
	var jf := FileAccess.open(js, FileAccess.READ)
	var meta = JSON.parse_string(jf.get_as_text()) if jf else null
	if not (meta is Dictionary):
		return null
	var frames: Array = meta.get("frames", [])
	if frames.is_empty():
		return null
	var pfiles: Array = meta.get("page_files", [])
	if pfiles.is_empty():
		pfiles = [png.get_file()]
	var base := js.get_base_dir()
	var page_path := base.path_join(str(pfiles[0]))
	var atlas_tex := _load_any_texture(page_path)
	if atlas_tex == null:
		return null
	var fr: Dictionary = frames[0]
	var at := AtlasTexture.new()
	at.atlas = atlas_tex
	at.region = Rect2(fr["x"], fr["y"], fr["w"], fr["h"])
	return at


## Load a texture from res:// (packaged) or an absolute/relative path.
func _load_any_texture(p: String) -> Texture2D:
	if p.begins_with("res://"):
		var res = ResourceLoader.load(p)
		if res is Texture2D:
			return res
		p = ProjectSettings.globalize_path(p)
	var img := Image.load_from_file(p)
	return ImageTexture.create_from_image(img) if img != null else null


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
	selected_anim_key = n
	_stop_sync_se()
	var st := str(anims[n].get("status", "?"))
	if st != "baked":
		playing = false
		play_btn.text = "Play"
		# drop any previously loaded clip — a static fallback is NOT a
		# playable animation (V2.11.1b §6)
		_clear_effect_overlay()
		current_anim = ""
		anim_frames = []
		anim_texs.clear()
		anim_tex = null
		# meaningful fallback chain — never a blank viewport, never
		# another character's sprite
		_show_fallback_preview(s, "%s — %s" % [n, st])
		return
	current_anim = n
	_load_anim(s, current_anim)
	# honest state: a failed load must not leave current_anim claiming
	# a clip that is not actually playable
	if anim_frames.is_empty() or anim_tex == null:
		current_anim = ""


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


## Candidate companion effect-track keys for a manifest anim key.
## Evidence-based naming (V2.11.2 phase D): limit_atk ->
## limit_atkeff / limit_atk_atkeff, atk -> atkeff, atk2 -> atk2_atkeff.
func _effect_candidates(anim_key: String) -> Array:
	var parts := anim_key.split(":", true, 1)
	if parts.size() != 2:
		return []
	var v := parts[0]
	var a := parts[1]
	var out: Array = []
	for cand in [a + "eff", a + "_atkeff"]:
		var k := "%s:%s" % [v, cand]
		var anims: Dictionary = active_subject.get("anims", {})
		if anims.has(k) and str(anims[k].get("status", "")) == "baked":
			out.append(k)
	return out


func _clear_effect_overlay() -> void:
	eff_frames = []
	eff_texs = []
	eff_meta = {}
	eff_time = 0.0
	eff_anim_key = ""
	if eff_rect:
		eff_rect.visible = false
		eff_rect.texture = null
	_apply_fx_visibility()


func _on_fx_mode(i: int) -> void:
	fx_mode = i
	_apply_fx_visibility()


func _on_view_mode(i: int) -> void:
	view_mode = i
	if view_mode != 0:
		# fresh framing each time a manual mode is entered
		view_pan = Vector2.ZERO
		view_zoom = 1.0
	_update_view_transform()


func _apply_fx_visibility() -> void:
	if eff_rect:
		eff_rect.visible = not eff_frames.is_empty() \
			and fx_mode != 1
	if preview_rect:
		preview_rect.visible = fx_mode != 2


## True when BOTH clips carry src_min — the shared source coordinate
## space needed for a faithful sprite+effect composite is recoverable.
func _eff_source_aligned() -> bool:
	if anim_frames.is_empty() or eff_frames.is_empty():
		return false
	for meta in [anim_meta, eff_meta]:
		var sm = meta.get("src_min")
		var ub = meta.get("union_bounds")
		if not (sm is Dictionary and ub is Dictionary):
			return false
	return true


## Frame-local px -> shared source coords offset for one clip:
##   src = frame_local + A,  A = union_origin + src_min - 8
## Returns Vector2.ZERO when src_min is absent (caller must treat the
## clip as unaligned).
func _clip_src_offset(meta: Dictionary) -> Variant:
	var sm = meta.get("src_min")
	var ub = meta.get("union_bounds")
	if not (sm is Dictionary and ub is Dictionary):
		return null
	return _eff_vec(meta, "union_bounds") + _eff_vec(meta, "src_min") \
		- Vector2(8, 8)


## Atlas metadata stores pivot_x relative to the strip offset.
static func _frame_pivot(fr: Dictionary, width: float, height: float) -> Vector2:
	var x := float(fr.get("x", 0))
	return Vector2(float(fr.get("pivot_x", width * 0.5 - x)) + x,
		float(fr.get("pivot_y", height)))


## Per-layer screen transform for the current view mode.
## Returns {"pos": Vector2, "size": Vector2} for a clip whose frame
## top-left should land at pos with the given pixel size, or {} when
## the layer is not manually positioned (mode 0 sprite keeps the
## FULL_RECT keep-aspect path).
func _layer_transform(clip_kind: String, hs: Vector2) -> Dictionary:
	# clip_kind: "sprite" | "effect"
	var meta: Dictionary = anim_meta if clip_kind == "sprite" \
		else eff_meta
	var frames: Array = anim_frames if clip_kind == "sprite" \
		else eff_frames
	if frames.is_empty():
		return {}
	var fw := maxf(1.0, float(frames[0].get("w", 1)))
	var fh := maxf(1.0, float(frames[0].get("h", 1)))
	var a = _clip_src_offset(meta)
	var fidx := cur_frame if clip_kind == "sprite" \
		else cur_eff_frame
	var fr: Dictionary = frames[posmod(fidx, frames.size())]

	if view_mode == 2:
		# Native Scale: fixed source px -> screen px, anchored on the
		# current frame's pivot (canvas bottom-center ≈ ground point),
		# plus zoom/pan. Works without src_min (pivot is always baked).
		fw = float(fr.get("w", fw))
		fh = float(fr.get("h", fh))
		var z := view_zoom
		var piv := _frame_pivot(fr, fw, fh)
		var anchor := Vector2(hs.x * 0.5, hs.y * 0.9) + view_pan
		var pos := anchor - piv * z
		if clip_kind == "effect":
			var other_a = _clip_src_offset(anim_meta)
			if a != null and other_a != null:
				# effect frame-local q maps to sprite-local
				# p = q + (A_e - A_s)
				pos += (a - other_a) * z
			else:
				# unaligned effect: legacy centered approximation
				var se := minf(hs.x / fw, hs.y / fh)
				return {"pos": Vector2((hs.x - fw * se) * 0.5,
					(hs.y - fh * se) * 0.5),
					"size": Vector2(fw * se, fh * se)}
		return {"pos": pos, "size": Vector2(fw * z, fh * z)}

	if view_mode == 1:
		# Fit Composite: stable union of sprite+effect SOURCE bounds
		# across the WHOLE animation (union_bounds is already the
		# all-frames opaque union — never recomputed per frame).
		var bounds := Rect2()
		var have := false
		for kind in ["sprite", "effect"]:
			var m2: Dictionary = anim_meta if kind == "sprite" \
				else eff_meta
			var f2: Array = anim_frames if kind == "sprite" \
				else eff_frames
			if f2.is_empty():
				continue
			var a2 = _clip_src_offset(m2)
			var u2: Dictionary = m2.get("union_bounds", {})
			if a2 == null:
				continue
			var r := Rect2(a2,
				Vector2(float(u2.get("w", f2[0].get("w", 1))),
					float(u2.get("h", f2[0].get("h", 1)))))
			if not have:
				bounds = r
				have = true
			else:
				bounds = bounds.merge(r)
		if not have:
			return {}
		var margin := 8.0
		var s2 := minf((hs.x - margin * 2) / maxf(1.0, bounds.size.x),
			(hs.y - margin * 2) / maxf(1.0, bounds.size.y))
		var tl := Vector2((hs.x - bounds.size.x * s2) * 0.5,
			(hs.y - bounds.size.y * s2) * 0.5)
		if a == null:
			# clip lacks src_min — cannot place in source space;
			# approximate with centered fit at composite scale
			return {"pos": Vector2((hs.x - fw * s2) * 0.5,
				(hs.y - fh * s2) * 0.5),
				"size": Vector2(fw * s2, fh * s2)}
		return {"pos": tl + (a - bounds.position) * s2,
			"size": Vector2(fw * s2, fh * s2)}

	# view_mode 0 handled by caller (FULL_RECT keep-aspect for sprite;
	# effect uses the src-aligned/legacy path below)
	return {}


## Zoom/pan input on the preview holder — active only in manual view
## modes (Fit Composite / Native Scale).
func _on_holder_gui_input(event: InputEvent) -> void:
	if view_mode == 0:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP \
				and mb.pressed:
			view_zoom = clampf(view_zoom * 1.15, 0.1, 16.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN \
				and mb.pressed:
			view_zoom = clampf(view_zoom / 1.15, 0.1, 16.0)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			_panning = mb.pressed
			_pan_last = mb.position
	elif event is InputEventMouseMotion and _panning:
		var mm := event as InputEventMouseMotion
		view_pan += mm.position - _pan_last
		_pan_last = mm.position


## Position/size the sprite and effect overlays every frame.
##
## Mode 0 (Fit Sprite): sprite keeps FULL_RECT KEEP_ASPECT_CENTERED;
##   effect is drawn in the SAME source coordinate space at the SAME
##   scale when both clips carry src_min — faithful battlefield
##   composite clipped to preview_holder. Without src_min the effect
##   falls back to the legacy centered approximation (labelled).
## Mode 1 (Fit Composite): stable union of sprite+effect source
##   bounds across the whole animation, both layers manual.
## Mode 2 (Native Scale): fixed source-px scale anchored on pivot,
##   zoom/pan enabled.
func _update_eff_transform() -> void:
	if preview_holder == null:
		return
	_update_view_transform()


func _update_view_transform() -> void:
	var hs := preview_holder.size
	if hs.x <= 0.0 or hs.y <= 0.0:
		return
	var manual := view_mode != 0 and not anim_frames.is_empty()
	if manual:
		# both layers become manually positioned TextureRects
		for r in [preview_rect, eff_rect]:
			if r:
				r.set_anchors_preset(Control.PRESET_TOP_LEFT)
				r.stretch_mode = TextureRect.STRETCH_SCALE
				r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	elif not anim_frames.is_empty() and preview_rect:
		# restore the Fit-Sprite path after leaving a manual mode
		preview_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		preview_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# sprite layer
	if manual:
		var st := _layer_transform("sprite", hs)
		if not st.is_empty():
			preview_rect.position = st["pos"]
			preview_rect.size = st["size"]
	# effect layer
	if eff_rect == null or eff_frames.is_empty():
		_update_origin_marker(hs)
		return
	var et := _layer_transform("effect", hs)
	if et.is_empty():
		# mode 0 paths (and unaligned fallback)
		var fw := maxf(1.0, float(anim_frames[0].get("w", 1))) \
			if not anim_frames.is_empty() else 1.0
		var fh := maxf(1.0, float(anim_frames[0].get("h", 1))) \
			if not anim_frames.is_empty() else 1.0
		var s := minf(hs.x / fw, hs.y / fh)
		var s_tl := Vector2((hs.x - fw * s) * 0.5,
			(hs.y - fh * s) * 0.5)
		var ew := maxf(1.0, float(eff_frames[0].get("w", 1)))
		var eh := maxf(1.0, float(eff_frames[0].get("h", 1)))
		if view_mode == 0 and _eff_source_aligned():
			var du: Vector2 = _clip_src_offset(eff_meta) \
				- _clip_src_offset(anim_meta)
			eff_rect.position = s_tl + du * s
			eff_rect.size = Vector2(ew * s, eh * s)
		else:
			# legacy approx: fit the whole effect frame into the
			# holder, centered — matches pre-src_min behaviour
			var se := minf(hs.x / ew, hs.y / eh)
			eff_rect.position = Vector2((hs.x - ew * se) * 0.5,
				(hs.y - eh * se) * 0.5)
			eff_rect.size = Vector2(ew * se, eh * se)
	else:
		eff_rect.position = et["pos"]
		eff_rect.size = et["size"]
	_update_origin_marker(hs)


## Draw the shared source origin (0,0) marker when the sprite clip
## carries src_min — the point where CGS x/y offsets are measured.
func _update_origin_marker(hs: Vector2) -> void:
	if origin_marker == null:
		return
	var show := origin_check != null and origin_check.button_pressed \
		and anim_meta.get("src_min") is Dictionary \
		and not anim_frames.is_empty() and hs.x > 0.0
	origin_marker.visible = show
	if not show:
		return
	# src(0,0) in sprite frame-local coords = -A_s; transform it with
	# the same math as the sprite layer.
	var a = _clip_src_offset(anim_meta)
	if a == null:
		origin_marker.visible = false
		return
	var fr: Dictionary = anim_frames[cur_frame \
		if cur_frame < anim_frames.size() else anim_frames.size() - 1]
	var fw := maxf(1.0, float(fr.get("w", 1)))
	var fh := maxf(1.0, float(fr.get("h", 1)))
	var p0: Vector2 = -a  # frame-local position of source origin
	var sp := Vector2.ZERO
	var sc := 1.0
	if view_mode == 2:
		fw = float(fr.get("w", fw))
		fh = float(fr.get("h", fh))
		var z := view_zoom
		var piv := _frame_pivot(fr, fw, fh)
		var anchor := Vector2(hs.x * 0.5, hs.y * 0.9) + view_pan
		sp = anchor + (p0 - piv) * z
		sc = z
	elif view_mode == 1:
		# recompute composite fit (same as _layer_transform)
		var st := _layer_transform("sprite", hs)
		if st.is_empty():
			origin_marker.visible = false
			return
		sp = st["pos"] + p0 * float(st["size"].x) / fw
		sc = float(st["size"].x) / fw
	else:
		var s := minf(hs.x / fw, hs.y / fh)
		sp = Vector2((hs.x - fw * s) * 0.5,
			(hs.y - fh * s) * 0.5) + p0 * s
		sc = s
	origin_marker.position = sp - origin_marker.size * 0.5
	origin_marker.size = Vector2(14, 14) * maxf(0.6, minf(sc, 4.0))


func _eff_vec(meta: Dictionary, key: String) -> Vector2:
	var d: Dictionary = meta.get(key, {})
	return Vector2(float(d.get("x", 0)), float(d.get("y", 0)))


## Load a baked clip payload without touching the primary preview —
## returns {"meta","frames","texs"} or {} on any validation failure.
## Same strip_sha256 contract as _load_anim.
func _try_load_clip(info: Dictionary) -> Dictionary:
	var png := str(info.get("png", ""))
	var js := str(info.get("json", ""))
	if png == "" or js == "" or not FileAccess.file_exists(png):
		return {}
	var jf := FileAccess.open(js, FileAccess.READ)
	var meta0 = JSON.parse_string(jf.get_as_text()) if jf else {}
	var expected := str(meta0.get("strip_sha256", ""))
	if expected != "":
		var fmt := str(meta0.get("format", ""))
		var pages: Array = meta0.get("page_files", [])
		var ok_hash := false
		if fmt == "ffbe-strip-2" or not pages.is_empty():
			if pages.is_empty():
				pages = [png.get_file()]
			var ctx := HashingContext.new()
			ctx.start(HashingContext.HASH_SHA256)
			var base := png.get_base_dir()
			for pf in pages:
				ctx.update(_sha256_file(base.path_join(str(pf))) \
					.to_utf8_buffer())
			ok_hash = ctx.finish().hex_encode() == expected
		else:
			ok_hash = _sha256_file(png) == expected
		if not ok_hash:
			return {}
	var f2 := FileAccess.open(js, FileAccess.READ)
	var meta = JSON.parse_string(f2.get_as_text()) if f2 else {}
	var frames: Array = meta.get("frames", [])
	var pfiles: Array = meta.get("page_files", [])
	var jdir := js.get_base_dir()
	if pfiles.is_empty():
		pfiles = [png.get_file()]
	var texs: Array = []
	for pf in pfiles:
		var img := Image.load_from_file(jdir.path_join(str(pf)))
		if img == null:
			return {}
		texs.append(ImageTexture.create_from_image(img))
	if frames.is_empty() or texs.is_empty():
		return {}
	return {"meta": meta, "frames": frames, "texs": texs}


func _load_effect_overlay(s: Dictionary, anim_key: String) -> void:
	_clear_effect_overlay()
	var cands := _effect_candidates(anim_key)
	if cands.is_empty():
		return
	var anims: Dictionary = s.get("anims", {})
	for k in cands:
		var clip := _try_load_clip(anims[k])
		if clip.is_empty():
			continue
		eff_meta = clip["meta"]
		eff_frames = clip["frames"]
		eff_texs = clip["texs"]
		eff_anim_key = k
		eff_time = 0.0
		_apply_eff_frame(0)
		_apply_fx_visibility()
		return


## Show the effect frame active at master-clock time `t`. Track
## durations are preserved — a shorter effect clamps on its last
## frame, a longer one simply keeps playing.
func _apply_eff_at(t: float) -> void:
	if eff_frames.is_empty():
		return
	var efps: float = eff_meta.get("fps", 60.0)
	var eacc := 0.0
	var eidx := eff_frames.size() - 1
	for i in eff_frames.size():
		var edur: float = eff_frames[i].get("delay", 1) / efps
		if eacc + edur > t:
			eidx = i
			break
		eacc += edur
	_apply_eff_frame(eidx)


func _apply_eff_frame(i: int) -> void:
	if eff_frames.is_empty() or eff_rect == null:
		return
	i = posmod(i, eff_frames.size())
	cur_eff_frame = i
	var fr: Dictionary = eff_frames[i]
	var pg := int(fr.get("page", 0))
	var atlas_tex: Texture2D = eff_texs[0] if not eff_texs.is_empty() \
		else null
	if pg >= 0 and pg < eff_texs.size():
		atlas_tex = eff_texs[pg]
	if atlas_tex == null:
		return
	var at := AtlasTexture.new()
	at.atlas = atlas_tex
	at.region = Rect2(fr["x"], fr["y"], fr["w"], fr["h"])
	eff_rect.texture = at


func _load_anim(s: Dictionary, anim_key: String) -> void:
	# always start from a clean clip state — a failed load must never
	# leave the previous animation's frames playable
	_clear_effect_overlay()
	anim_frames = []
	anim_texs.clear()
	anim_tex = null
	playing = false
	var info: Dictionary = s["anims"][anim_key]
	var png := str(info.get("png", ""))
	var js := str(info.get("json", ""))
	if png == "" or js == "" or not FileAccess.file_exists(png):
		_show_fallback_preview(s, "cache missing: %s" % anim_key)
		return
	var jf := FileAccess.open(js, FileAccess.READ)
	var meta0 = JSON.parse_string(jf.get_as_text()) if jf else {}
	var expected := str(meta0.get("strip_sha256", ""))
	if expected != "":
		# Version-aware validation, mirroring build_viewer._cache_fragment:
		#   ffbe-strip-2: combined digest = sha256(concat(per-page
		#     sha256(file).hexdigest() as utf8)) over page_files[]
		#   ffbe-strip-1/legacy: strip_sha256 IS the direct sha256 of
		#     the single PNG bytes — the strip-2 digest NEVER matches
		#     and must not be applied (V2.11.1b corrupt-cache fix)
		var fmt := str(meta0.get("format", ""))
		var pages: Array = meta0.get("page_files", [])
		var ok_hash := false
		if fmt == "ffbe-strip-2" or not pages.is_empty():
			if pages.is_empty():
				pages = [png.get_file()]
			var ctx := HashingContext.new()
			ctx.start(HashingContext.HASH_SHA256)
			var base := png.get_base_dir()
			for pf in pages:
				var fp := base.path_join(str(pf))
				ctx.update(_sha256_file(fp).to_utf8_buffer())
			ok_hash = ctx.finish().hex_encode() == expected
		else:
			ok_hash = _sha256_file(png) == expected
		if not ok_hash:
			V2.diagnostics.warn("viewer strip checksum mismatch: %s" % png)
			_show_fallback_preview(s,
				"cache invalid: %s" % anim_key)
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
			anim_frames = []
			_show_fallback_preview(s,
				"decode failed: %s" % anim_key)
			return
		anim_texs.append(ImageTexture.create_from_image(img))
	anim_tex = anim_texs[0] if not anim_texs.is_empty() else null
	preview_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	anim_time = 0.0
	_apply_frame(0)
	var dur: float = anim_meta.get("total_duration", 0.0)
	frame_label.text = "%s — %d frames, %.2fs" % [
		anim_key, anim_frames.size(), dur]
	# V2.12A.2 honest playback labels: single-frame clips are valid
	# static poses in the source (e.g. jump/dead/dying/limit_move are
	# 1-row CGS files for every unit), not broken animations
	if anim_frames.size() == 1:
		frame_label.text += "  [static pose]"
	var prov: Array = anim_meta.get("provisional_fields", [])
	if not prov.is_empty():
		frame_label.text += "  [approx: %s]" % ", ".join(prov)
	# V2.12A.3: every CGG frame is part-less — source-faithful
	# invisible animation, not a playable clip
	if bool(anim_meta.get("all_frames_invisible", false)):
		frame_label.text += "  [invisible animation]"
	if not (anim_meta.get("src_min") is Dictionary):
		frame_label.text += "  [no src_min]"
	# dev-only effect overlay (V2.11.2 phase D PoC)
	_load_effect_overlay(s, anim_key)
	_apply_fx_visibility()
	if eff_anim_key != "":
		var align := "src-aligned" if _eff_source_aligned() \
			else "APPROX-NO-SRC_MIN"
		frame_label.text += "  +FX %s (%s)" % [eff_anim_key, align]


func _apply_frame(i: int) -> void:
	if anim_frames.is_empty() or anim_tex == null:
		return
	i = posmod(i, anim_frames.size())
	cur_frame = i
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
	var tag := ""
	if bool(fr.get("empty", false)):
		tag = "  [invisible frame]"
	frame_label.text = "%s  frame %d/%d  delay %d%s" % [
		current_anim, i + 1, anim_frames.size(),
		int(fr.get("delay", 0)), tag]


func _on_bake_pressed() -> void:
	if active_subject.is_empty() or bake_busy:
		return
	var n := selected_anim_key
	if n == "":
		return
	var anims: Dictionary = active_subject.get("anims", {})
	# only genuinely reconstructable states may start a worker —
	# baked/unsupported/no_timing_data never do (V2.11.1b §6)
	if not _RECONSTRUCTABLE.has(str(anims.get(n, {}).get("status", "?"))):
		return
	_start_bake(str(active_subject.get("key", "")), n)


func _on_rebuild_pressed() -> void:
	# Rebuild = the SELECTED animation only, including an existing
	# cache; the worker validates output before replacing it
	if active_subject.is_empty() or bake_busy:
		return
	var n := selected_anim_key
	if n == "":
		return
	var anims: Dictionary = active_subject.get("anims", {})
	var st := str(anims.get(n, {}).get("status", "?"))
	if not (_RECONSTRUCTABLE.has(st) or st == "baked"):
		return
	_start_bake(str(active_subject.get("key", "")), n)


func _on_rebuild_all_pressed() -> void:
	# explicitly labeled whole-character operation — every ready
	# animation of the selected subject, all variants
	if active_subject.is_empty() or bake_busy:
		return
	if not _subject_has_reconstructable():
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
	bake_dead_since = -1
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
	bake_btn.text = "Baking…" if mode == "busy" else "Reconstruct"
	cancel_btn.visible = mode == "busy" or mode == "cancelling"
	cancel_btn.disabled = mode != "busy"
	# button enabled/disabled states are owned by _sync_transport()


## A playable clip exists only when a baked animation actually loaded
## frames + page textures (V2.11.1b §6 state model).
func _has_clip() -> bool:
	return current_anim != "" and not anim_frames.is_empty() \
		and anim_tex != null


func _subject_has_reconstructable() -> bool:
	if active_subject.is_empty():
		return false
	var anims: Dictionary = active_subject.get("anims", {})
	for n in anims.keys():
		var st := str(anims[n].get("status", ""))
		if _RECONSTRUCTABLE.has(st) or st == "baked":
			return true
	return false


## Single source of truth for Play/Pause/step + Reconstruct/Rebuild
## enabled states — called every frame so no stale state can linger.
func _sync_transport() -> void:
	var ok := _has_clip()
	play_btn.disabled = not ok
	prev_btn.disabled = not ok
	next_btn.disabled = not ok
	if not ok and playing:
		playing = false
	play_btn.text = "Pause" if playing else "Play"
	var sel_status := ""
	if not active_subject.is_empty() and selected_anim_key != "":
		var anims: Dictionary = active_subject.get("anims", {})
		sel_status = str(anims.get(selected_anim_key, {}) \
			.get("status", ""))
	var reconstructable := _RECONSTRUCTABLE.has(sel_status)
	bake_btn.disabled = bake_busy or not reconstructable
	rebuild_btn.disabled = bake_busy or \
		not (reconstructable or sel_status == "baked")
	rebuild_all_btn.disabled = bake_busy or \
		not _subject_has_reconstructable()


func _worker_exit_job() -> Dictionary:
	# worker died without a report — recover whatever diagnostics the
	# worker tee'd to <report>.log instead of a bare worker_exit
	var msg := "bake worker exited without a report"
	var code := "worker_exit"
	if bake_report_path != "":
		var log_path := bake_report_path + ".log"
		if FileAccess.file_exists(log_path):
			var f := FileAccess.open(log_path, FileAccess.READ)
			if f:
				var text := f.get_as_text()
				var lines := text.strip_edges().split("\n")
				var tail := []
				for i in range(maxi(0, lines.size() - 12), lines.size()):
					tail.append(lines[i])
				var diag := " | ".join(tail).right(500)
				if diag != "":
					msg = "worker_exit: " + diag
					code = "worker_exit_diag"
	return {"status": "fail", "error_code": code,
		"error_message": msg}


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
	var now := Time.get_ticks_msec()
	var elapsed := now - bake_started_msec
	if not alive:
		# require SUSTAINED death (>800ms) — a single transient
		# /proc read glitch on a live worker must not kill the job
		if bake_dead_since < 0:
			bake_dead_since = now
		elif now - bake_dead_since > 800:
			bake_pid = -1
			if bake_cancelled:
				_finish_bake({"status": "cancel",
					"error_code": "cancelled",
					"error_message": "bake cancelled by user"})
			else:
				_finish_bake(_worker_exit_job())
		return
	bake_dead_since = -1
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
func _reload_selection(key: String, anim_label: String,
		autoplay := true) -> void:
	# user switched to another subject during the bake — keep their
	# selection; the refreshed manifest data is already loaded
	if str(active_subject.get("key", "")) != key:
		return
	var target := _subject_by_key(key)
	if target.is_empty():
		return
	_select_subject(target)
	# anim_label is the exact manifest key "<variant>:<anim>" captured
	# at bake start. Match it EXACTLY — never a suffix/bare-name guess
	# that could silently load a different variant's clip (V2.11.1b §4).
	var pick := -1
	for i in anim_names_map.size():
		if str(anim_names_map[i]) == anim_label:
			pick = i
			break
	if pick >= 0:
		anim_opt.select(pick)
		_on_anim_selected(pick)
	# only autoplay when the EXACT requested clip actually loaded —
	# a stale current_anim or a fallback must never pretend to play
	if autoplay and current_anim == anim_label and _has_clip():
		playing = true
		play_btn.text = "Pause"
		_maybe_sync_se()


func _reload_after_bake() -> void:
	pass


func _toggle_play() -> void:
	if not _has_clip():
		return
	playing = not playing
	play_btn.text = "Pause" if playing else "Play"
	if playing:
		_maybe_sync_se()
	else:
		_stop_sync_se()


# ------------------------------------------------- V2.12A.5 action-level SE
## Verified limitburst_sound bindings give an ACTION-LEVEL association
## between a unitform's Limit Burst and its SE — the acquired MST/CGS
## tables carry no per-frame sound timing, so the SE fires once at clip
## start (and on each loop wrap) and is labelled unverified.

func _is_limit_clip() -> bool:
	return selected_anim_key.contains("limit")


func _maybe_sync_se() -> void:
	_stop_sync_se()
	if not playing or not _is_limit_clip():
		return
	if sync_se_check == null or not sync_se_check.button_pressed:
		return
	if _unit_sound_assets.is_empty():
		return
	var mgr := _audio()
	if mgr == null:
		return
	var a: Dictionary = _unit_sound_assets[0]
	_sync_sound_player = mgr.play_asset(
		str(a.get("asset_id")), {"bus": "SFX"})
	_sync_sound_clip = selected_anim_key


func _stop_sync_se() -> void:
	if _sync_sound_player != null and \
			is_instance_valid(_sync_sound_player):
		_sync_sound_player.stop()
	_sync_sound_player = null
	_sync_sound_clip = ""


func _step_frame(d: int) -> void:
	if not _has_clip():
		return
	playing = false
	play_btn.text = "Play"
	_stop_sync_se()
	var idx := 0
	# find current frame index by matching region
	for i in anim_frames.size():
		if preview_rect.texture is AtlasTexture and \
			(preview_rect.texture as AtlasTexture).region == \
			Rect2(anim_frames[i]["x"], anim_frames[i]["y"],
				anim_frames[i]["w"], anim_frames[i]["h"]):
			idx = i
			break
	var ni := posmod(idx + d, anim_frames.size())
	_apply_frame(ni)
	# keep both clocks on the stepped frame's timeline position
	var fps: float = anim_meta.get("fps", 60.0)
	var t := 0.0
	for i in mini(ni, anim_frames.size()):
		t += float(anim_frames[i].get("delay", 1)) / fps
	anim_time = t
	if not eff_frames.is_empty():
		eff_time = t
		_apply_eff_at(t)


func _process(delta: float) -> void:
	_poll_bake()
	_poll_job_mgr(delta)
	_sync_transport()
	_update_eff_transform()
	if not playing or anim_frames.is_empty():
		return
	var prev_t := anim_time
	anim_time += delta * speed
	# loop wrap on a synced limit clip retriggers the action-level SE
	if playing and _is_limit_clip() and sync_se_check != null and \
			sync_se_check.button_pressed and \
			anim_time < prev_t:
		_maybe_sync_se()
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
	# companion effect track shares the sprite's master clock:
	# each track keeps its OWN frame delays/durations, but there is
	# no independent drift — when the sprite loops or one-shot ends,
	# the effect follows the same timeline (clamped at its last
	# frame if it is shorter, restarted with the sprite if longer).
	if not eff_frames.is_empty():
		eff_time = anim_time
		_apply_eff_at(anim_time)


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


# ================= Asset Manager (V2.11.1a) =================
## Persistent batch job manager UI. All heavy work runs in the
## tools/assets/asset_jobs.py worker (SQLite queue + bounded thread
## pool); this panel only launches it, polls status files and refreshes
## the manifest when a batch finishes.

## Mirror of tools/assets/storage.py viewer_dir() resolution so the
## panel reads jobs.db / scan_summary.json from the SAME directory the
## python worker writes to.
func _viewer_dir() -> String:
	var env_cache := OS.get_environment("FFBE_CACHE_ROOT")
	var env_vdir := OS.get_environment("FFBE_VIEWER_DIR")
	if env_cache != "":
		return env_cache.path_join("viewer")
	if env_vdir != "":
		var vd := env_vdir.simplify_path()
		if FileAccess.file_exists(vd.path_join("manifest.json")):
			return vd
		return vd.path_join("viewer")
	var repo := ProjectSettings.globalize_path("res://") \
		.path_join("..").simplify_path()
	var cfg_path := repo.path_join("cache_config.json")
	if FileAccess.file_exists(cfg_path):
		var f := FileAccess.open(cfg_path, FileAccess.READ)
		var c = JSON.parse_string(f.get_as_text()) if f else null
		if c is Dictionary and str(c.get("cache_root", "")) != "":
			return str(c["cache_root"]).path_join("viewer")
	return repo.path_join("content-local/viewer")


func _build_asset_manager() -> void:
	mgr_layer = Control.new()
	mgr_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	mgr_layer.visible = false
	mgr_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(mgr_layer)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.05, 0.03, 0.04, 0.82)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	mgr_layer.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	mgr_layer.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(860, 620)
	center.add_child(panel)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 8)
	panel.add_child(pv)

	var head := HBoxContainer.new()
	pv.add_child(head)
	var t := Label.new()
	t.text = "ASSET MANAGER"
	t.add_theme_font_size_override("font_size", 18)
	head.add_child(t)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.pressed.connect(func(): _toggle_asset_manager())
	head.add_child(close_btn)

	mgr_stats = RichTextLabel.new()
	mgr_stats.bbcode_enabled = true
	mgr_stats.custom_minimum_size = Vector2(0, 150)
	mgr_stats.fit_content = false
	pv.add_child(mgr_stats)

	var scope_row := HBoxContainer.new()
	pv.add_child(scope_row)
	var sl := Label.new()
	sl.text = "Batch scope:"
	scope_row.add_child(sl)
	scope_opt = OptionButton.new()
	scope_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for s in ["Entire eligible catalog", "Selected subject",
			"Selected region", "Selected asset kind",
			"Selected animation"]:
		scope_opt.add_item(s)
	scope_row.add_child(scope_opt)

	var row1 := HBoxContainer.new()
	pv.add_child(row1)
	scan_btn = _mgr_btn(row1, "Scan Assets",
		"Read-only scan of the complete catalog")
	scan_btn.pressed.connect(_on_scan_pressed)
	build_btn = _mgr_btn(row1, "Build Missing",
		"Queue all eligible unbaked animations")
	build_btn.pressed.connect(_on_build_missing)
	repair_btn = _mgr_btn(row1, "Repair Cache",
		"Queue stale/corrupt cache entries for rebuild")
	repair_btn.pressed.connect(_on_repair_cache)
	retry_btn = _mgr_btn(row1, "Retry Failed",
		"Requeue failed jobs (bounded attempts)")
	retry_btn.pressed.connect(_on_retry_failed)

	var row2 := HBoxContainer.new()
	pv.add_child(row2)
	var rl := Label.new()
	rl.text = "Run limit:"
	row2.add_child(rl)
	run_limit_opt = OptionButton.new()
	for s in ["10 jobs", "50 jobs", "100 jobs", "500 jobs",
			"Custom…", "Entire eligible queue"]:
		run_limit_opt.add_item(s)
	run_limit_opt.selected = 2  # 100 jobs — bounded by default (V2.11.1c §8)
	run_limit_opt.item_selected.connect(func(_i):
		run_limit_edit.visible = run_limit_opt.selected == 4)
	row2.add_child(run_limit_opt)
	run_limit_edit = LineEdit.new()
	run_limit_edit.placeholder_text = "job count"
	run_limit_edit.custom_minimum_size = Vector2(90, 0)
	run_limit_edit.visible = false
	row2.add_child(run_limit_edit)
	start_btn = _mgr_btn(row2, "Start Queue",
		"Run pending jobs up to the selected limit")
	start_btn.pressed.connect(_on_start_queue)
	pause_btn = _mgr_btn(row2, "Pause",
		"Stop scheduling new jobs (active job finishes)")
	pause_btn.pressed.connect(func(): _job_flag("pause"))
	resume_btn = _mgr_btn(row2, "Resume",
		"Resume a paused/cancelled queue")
	resume_btn.pressed.connect(func(): _job_flag("resume"))
	cancelq_btn = _mgr_btn(row2, "Cancel Queue",
		"Cancel queued jobs; running job finishes")
	cancelq_btn.pressed.connect(func(): _job_flag("cancel"))

	var row3 := HBoxContainer.new()
	pv.add_child(row3)
	var ex := _mgr_btn(row3, "Export Report",
		"Write job diagnostics JSON")
	ex.pressed.connect(_on_export_report)
	var oc := _mgr_btn(row3, "Open Cache",
		"Open the cache folder in the file manager")
	oc.pressed.connect(func(): OS.shell_open(_viewer_dir()))
	var cs := _mgr_btn(row3, "Cache Settings",
		"Show cache root / config location")
	cs.pressed.connect(_on_cache_settings)

	mgr_progress = Label.new()
	mgr_progress.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pv.add_child(mgr_progress)
	mgr_current = Label.new()
	mgr_current.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mgr_current.add_theme_color_override("font_color",
		Color(0.85, 0.65, 0.55))
	pv.add_child(mgr_current)
	_refresh_mgr_ui()

	# "Entire eligible queue" is the only unbounded execution path —
	# it always requires explicit owner confirmation (V2.11.1c §8)
	run_confirm = ConfirmationDialog.new()
	run_confirm.title = "Run entire eligible queue?"
	run_confirm.dialog_text = "This will reconstruct EVERY pending job " \
		+ "in the queue (tens of thousands of clips). Continue?"
	run_confirm.ok_button_text = "Run All Pending"
	run_confirm.cancel_button_text = "Cancel"
	run_confirm.confirmed.connect(_on_start_queue_confirmed)
	mgr_layer.add_child(run_confirm)


func _mgr_btn(parent: Container, text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	parent.add_child(b)
	return b


func _toggle_asset_manager() -> void:
	mgr_open = not mgr_open
	mgr_layer.visible = mgr_open
	if mgr_open:
		_refresh_mgr_ui()


func _job_args(extra: PackedStringArray) -> PackedStringArray:
	var repo := ProjectSettings.globalize_path("res://") \
		.path_join("..").simplify_path()
	var worker := repo.path_join("tools/assets/bake_worker.py")
	var args := PackedStringArray([worker, repo, "jobs"])
	args.append_array(extra)
	# --catalog is only valid for `scan`; enqueue/run resolve the
	# catalog through the job DB meta written by scan+enqueue
	return args


## Launch a jobs worker (scan/enqueue/run). Control flags
## (pause/resume/cancel/status/report) go through _job_flag/_job_once.
func _start_job(tag: String, extra: PackedStringArray) -> bool:
	if job_pid > 0 and _pid_running(job_pid):
		mgr_current.text = "A job worker is already running."
		return false
	var repo := ProjectSettings.globalize_path("res://") \
		.path_join("..").simplify_path()
	var worker := repo.path_join("tools/assets/bake_worker.py")
	if not FileAccess.file_exists(worker):
		mgr_current.text = "Job worker missing: %s" % worker
		return false
	var args := _job_args(extra)
	# tee worker output for diagnostics
	var old_log := OS.get_environment("FFBE_JOB_LOG")
	var log_path := ProjectSettings.globalize_path("user://") \
		.path_join("asset_job_%s.log" % tag)
	OS.set_environment("FFBE_JOB_LOG", log_path)
	var pid := OS.create_process(bake_python, args)
	OS.set_environment("FFBE_JOB_LOG", old_log)
	if pid <= 0:
		mgr_current.text = "Failed to launch job worker " \
			+ "(is python3 on PATH?)"
		return false
	job_pid = pid
	job_tag = tag
	job_dead_since = -1
	job_started_msec = Time.get_ticks_msec()
	job_msec = 0.0
	mgr_current.text = "Job worker started (pid %d)…" % pid
	return true


## Instant control command (pause/resume/cancel/status/report).
func _job_flag(flag: String) -> void:
	var repo := ProjectSettings.globalize_path("res://") \
		.path_join("..").simplify_path()
	var worker := repo.path_join("tools/assets/bake_worker.py")
	var args := PackedStringArray([worker, repo, "jobs", flag])
	var out: Array = []
	OS.execute(bake_python, args, out, true)
	_refresh_mgr_ui()


func _scope_args() -> PackedStringArray:
	var a := PackedStringArray()
	match scope_opt.selected:
		1:  # selected subject
			if not active_subject.is_empty():
				a.append_array(["--key", str(active_subject.get("key",""))])
		2:  # selected region — first region of active subject, else filter
			var regs: Array = active_subject.get("regions", []) \
				if not active_subject.is_empty() else []
			if not regs.is_empty():
				a.append_array(["--region", str(regs[0])])
		3:  # selected asset kind
			if not active_subject.is_empty():
				a.append_array(["--kind",
					str(active_subject.get("kind",""))])
		4:  # selected animation (bare name)
			if current_anim != "":
				a.append_array(["--anim",
					current_anim.split(":", true, 1)[-1]])
	return a


func _on_scan_pressed() -> void:
	var extra := PackedStringArray(["scan"])
	if catalog_path != "":
		extra.append_array(["--catalog", catalog_path])
	_start_job("scan", extra)


func _on_build_missing() -> void:
	var extra := PackedStringArray(["enqueue", "--scope", "all"])
	extra.append_array(_scope_args())
	_start_job("enqueue", extra)


func _on_repair_cache() -> void:
	var extra := PackedStringArray(["enqueue", "--scope", "repair"])
	extra.append_array(_scope_args())
	_start_job("enqueue_repair", extra)


func _on_retry_failed() -> void:
	var extra := PackedStringArray(["enqueue", "--scope", "retry"])
	_start_job("enqueue_retry", extra)


func _on_start_queue() -> void:
	# bounded execution: the run limit caps how many queued jobs THIS
	# invocation processes; it never deletes or skips queue entries —
	# remaining pending jobs stay queued for a later run (V2.11.1c §8)
	match run_limit_opt.selected:
		5:
			var pend := int(job_status_cache.get("pending", 0))
			run_confirm.dialog_text = \
				"This will reconstruct ALL %d pending jobs " % pend \
				+ "(tens of thousands of clips, many hours). Continue?"
			run_confirm.popup_centered()
			return
		4:
			var txt := run_limit_edit.text.strip_edges()
			var n := txt.to_int()
			if n <= 0:
				mgr_current.text = "Enter a positive job count " \
					+ "for the custom run limit."
				return
			_start_job("run", PackedStringArray(
				["run", "--workers", "2", "--limit", str(n)]))
			return
		_:
			var sel := clampi(run_limit_opt.selected, 0, 3)
			var lim: int = [10, 50, 100, 500][sel]
			_start_job("run", PackedStringArray(
				["run", "--workers", "2", "--limit", str(lim)]))


func _on_start_queue_confirmed() -> void:
	# explicit owner confirmation for the unbounded path
	_start_job("run", PackedStringArray(["run", "--workers", "2"]))


func _on_export_report() -> void:
	var repo := ProjectSettings.globalize_path("res://") \
		.path_join("..").simplify_path()
	var worker := repo.path_join("tools/assets/bake_worker.py")
	var out := []
	OS.execute(bake_python,
		PackedStringArray([worker, repo, "jobs", "report"]), out, true)
	mgr_current.text = "Report written to %s/job_report.json" % \
		_viewer_dir()


func _on_cache_settings() -> void:
	var repo := ProjectSettings.globalize_path("res://") \
		.path_join("..").simplify_path()
	var cfg := repo.path_join("cache_config.json")
	mgr_current.text = "Cache root: %s\nConfig: %s%s" % [
		_viewer_dir(),
		cfg if FileAccess.file_exists(cfg) else "(none — default)",
		"\nSet: python3 -m tools.assets.storage set <path>"]


func _read_json_file(path: String) -> Dictionary:
	if path == "" or not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


func _refresh_mgr_ui() -> void:
	job_status_cache = _read_json_file(
		_viewer_dir().path_join("job_status.json"))
	scan_summary_cache = _read_json_file(
		_viewer_dir().path_join("scan_summary.json"))
	var lines := []
	var sc: Dictionary = scan_summary_cache
	if not sc.is_empty():
		var counts: Dictionary = sc.get("counts", {})
		lines.append("[b]Scan[/b] (%d subjects, %d animations, %s):" % [
			int(sc.get("catalog_subjects", 0)),
			int(sc.get("total_animations", 0)),
			_time_ago(float(sc.get("generated_at", 0)))])
		for cat in counts.keys():
			lines.append("  %s: %d" % [cat, int(counts[cat])])
		lines.append("Unresolved identities: %d" % int(
			sc.get("unresolved_identities", 0)))
	else:
		lines.append("[b]Scan[/b]: not run yet — press Scan Assets")
	# stale-scan indicator: cache writes or queue changes after the
	# scan mean the counts above may be outdated (V2.11.1c §8)
	if not sc.is_empty() and _scan_is_stale(sc):
		lines.append("[color=#CD8E6C]Scan may be stale — cache/queue "
			+ "changed since scan; rerun Scan Assets for exact "
			+ "counts[/color]")
	var js: Dictionary = job_status_cache
	if not js.is_empty():
		lines.append("")
		lines.append("[b]Job queue[/b] (%s):" % str(js.get("state","?")))
		lines.append(("  total %d · done %d · failed %d · pending %d · "
			+ "running %d · cancelled %d") % [
			int(js.get("total",0)), int(js.get("done",0)),
			int(js.get("failed",0)), int(js.get("pending",0)),
			int(js.get("running",0)), int(js.get("cancelled",0))])
		var total := int(js.get("total", 0))
		if total > 0:
			lines.append("  progress: %.1f%% (%d/%d)" % [
				100.0 * int(js.get("done", 0)) / total,
				int(js.get("done", 0)), total])
		var wk := int(js.get("workers", 0))
		if wk > 0:
			lines.append("  workers: %d" % wk)
		# throughput: prefer the current run's average; the instantaneous
		# rate_per_s is kept as a fallback. Both are labelled estimates.
		var avg_rate := float(js.get("avg_rate_per_s", 0.0))
		var inst_rate := float(js.get("rate_per_s", 0.0))
		var rate := avg_rate if avg_rate > 0.0 else inst_rate
		if rate > 0.0:
			var remain := int(js.get("pending",0)) / rate
			lines.append("  (est.) %.1f jobs/min · remaining ~%s" % [
				rate * 60.0, _fmt_duration(remain)])
	# storage block: measured cache size + free space + rough estimate
	# for the remaining queue (V2.11.1c §8 — always labelled estimate)
	var cs := _cache_stats()
	if int(cs.get("bytes", 0)) >= 0:
		lines.append("")
		lines.append("[b]Storage[/b]")
		lines.append("  cache size: %s (%d clips)" % [
			_fmt_bytes(int(cs.get("bytes", 0))),
			int(cs.get("clips", 0))])
		var free_b := int(cs.get("free", -1))
		if free_b >= 0:
			lines.append("  destination free: %s" % _fmt_bytes(free_b))
		var pend := int(js.get("pending", 0)) if not js.is_empty() \
			else 0
		var avg_clip := float(cs.get("avg_clip", 0.0))
		if pend > 0 and avg_clip > 0.0:
			lines.append(("  (est.) remaining queue needs ~%s "
				+ "(%d pending × ~%s/clip — rough)") % [
				_fmt_bytes(int(pend * avg_clip)), pend,
				_fmt_bytes(int(avg_clip))])
	mgr_stats.text = "\n".join(lines)
	var st := str(js.get("state", "idle"))
	var busy := job_pid > 0 and _pid_running(job_pid)
	var running := st == "running"
	start_btn.disabled = busy or running
	pause_btn.disabled = not running
	resume_btn.disabled = not (st == "paused" or st == "cancelled")
	cancelq_btn.disabled = not (running or
		int(js.get("pending",0)) > 0)
	scan_btn.disabled = busy
	build_btn.disabled = busy
	repair_btn.disabled = busy
	retry_btn.disabled = busy
	if busy:
		var el := (Time.get_ticks_msec() - job_started_msec) / 1000
		mgr_progress.text = "%s worker running — %ds elapsed" % [
			job_tag, el]
	elif st != "" and st != "idle":
		mgr_progress.text = "Queue state: %s — %d/%d done, %d failed" % [
			st, int(js.get("done",0)), int(js.get("total",0)),
			int(js.get("failed",0))]
	else:
		mgr_progress.text = ""
	mgr_current.text = str(js.get("current","")) \
		if str(js.get("current","")) != "" else mgr_current.text


func _time_ago(ts: float) -> String:
	if ts <= 0.0:
		return "never"
	var d := int(Time.get_unix_time_from_system() - ts)
	if d < 60:
		return "%ds ago" % d
	if d < 3600:
		return "%dm ago" % (d / 60)
	return "%dh ago" % (d / 3600)


func _fmt_duration(sec: float) -> String:
	var s := int(sec)
	if s < 60:
		return "%ds" % s
	if s < 3600:
		return "%dm%02ds" % [s / 60, s % 60]
	return "%dh%02dm" % [s / 3600, (s % 3600) / 60]


func _fmt_bytes(b: int) -> String:
	if b < 0:
		return "unknown"
	if b < (1 << 30):
		return "%.0f MiB" % (b / float(1 << 20))
	return "%.2f GiB" % (b / float(1 << 30))


## Scan staleness (V2.11.1c §8): the scan is stale when the job queue
## was modified after it, or when any baked clip is newer than it.
func _scan_is_stale(sc: Dictionary) -> bool:
	var scan_ts := float(sc.get("generated_at", 0.0))
	if scan_ts <= 0.0:
		return false
	var db := _viewer_dir().path_join("jobs.db")
	if FileAccess.file_exists(db) and \
			FileAccess.get_modified_time(db) > scan_ts + 1.0:
		return true
	var cs := _cache_stats()
	return float(cs.get("max_mtime", 0.0)) > scan_ts + 1.0


var _cache_stat_cache := {"t": -999999, "bytes": -1, "clips": 0,
	"free": -1, "avg_clip": 0.0, "max_mtime": 0.0}


## Measured cache stats — total bytes / clip count / newest mtime of
## the baked dir plus free space on the destination volume. Refreshed
## at most every 15 s so the directory walk stays cheap (V2.11.1c §8).
func _cache_stats() -> Dictionary:
	var now := Time.get_ticks_msec()
	if now - int(_cache_stat_cache.get("t", -999999)) < 15000:
		return _cache_stat_cache
	var vd := _viewer_dir()
	var stats := {"bytes": 0, "clips": 0, "max_mtime": 0.0}
	_walk_dir_stats(vd.path_join("baked"), stats)
	var free := -1
	var d := DirAccess.open(vd)
	if d != null:
		free = d.get_space_left()
	var avg := 0.0
	if int(stats["clips"]) > 0:
		avg = float(stats["bytes"]) / float(stats["clips"])
	_cache_stat_cache = {"t": now, "bytes": int(stats["bytes"]),
		"clips": int(stats["clips"]), "free": free,
		"avg_clip": avg, "max_mtime": float(stats["max_mtime"])}
	return _cache_stat_cache


func _walk_dir_stats(dir_path: String, stats: Dictionary) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	for fn in d.get_files():
		var p := dir_path.path_join(fn)
		stats["bytes"] = int(stats["bytes"]) + _file_size(p)
		if fn.ends_with(".json"):
			stats["clips"] = int(stats["clips"]) + 1
		var mt := float(FileAccess.get_modified_time(p))
		if mt > float(stats["max_mtime"]):
			stats["max_mtime"] = mt
	for sub in d.get_directories():
		_walk_dir_stats(dir_path.path_join(sub), stats)


func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 0
	var sz := f.get_length()
	f.close()
	return sz


## Poll the asset-job worker + queue status. On batch completion,
## refresh the manifest once — preserving selection, filters, search
## and scroll — never rebuilding the UI per completed job.
func _poll_job_mgr(delta: float) -> void:
	job_msec += delta
	if job_pid > 0:
		var alive := _pid_running(job_pid)
		if alive:
			job_dead_since = -1
		else:
			if job_dead_since < 0:
				job_dead_since = Time.get_ticks_msec()
			elif Time.get_ticks_msec() - job_dead_since > 800:
				job_pid = -1
				_on_job_worker_done()
	elif mgr_open and job_msec >= 0.5:
		job_msec = 0.0
		_refresh_mgr_ui()


func _on_job_worker_done() -> void:
	var tag := job_tag
	# read final status before refresh
	job_status_cache = _read_json_file(
		_viewer_dir().path_join("job_status.json"))
	scan_summary_cache = _read_json_file(
		_viewer_dir().path_join("scan_summary.json"))
	var st := str(job_status_cache.get("state", ""))
	if tag == "scan":
		mgr_current.text = "Scan finished — %d animations indexed" % \
			int(scan_summary_cache.get("total_animations", 0)) \
			if not scan_summary_cache.is_empty() else \
			"Scan finished (no summary written)"
	elif tag == "run" and st != "" and st != "idle":
		# batch finished/paused/cancelled — refresh manifest data so
		# newly baked clips appear without restarting the viewer
		_load_manifest_preserve()
		mgr_current.text = "Batch %s — manifest refreshed" % st
	elif tag.begins_with("enqueue"):
		mgr_current.text = "Queue updated — press Start Queue to run"
	_refresh_mgr_ui()


## Reload manifest while preserving subject/anim selection, search,
## filters and list scroll position.
func _load_manifest_preserve(autoplay := false) -> void:
	var key := str(active_subject.get("key", ""))
	# restore the exact SELECTED anim key (works for ready/non-baked
	# selections too — current_anim is only set for loaded clips)
	var anim := selected_anim_key
	var scroll := 0
	if subject_list.get_v_scroll_bar() != null:
		scroll = int(subject_list.get_v_scroll_bar().value)
	_load_manifest()
	if key != "":
		_reload_selection(key, anim, autoplay)
	if subject_list.get_v_scroll_bar() != null:
		subject_list.get_v_scroll_bar().value = scroll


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
