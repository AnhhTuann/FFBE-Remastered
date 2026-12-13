class_name V2CinematicLibraryView
extends Control
## CG / Cinematic Library panel for the Asset Viewer (V2.12A.4).
##
## Browses original FFBE cinematics from the V2.12B inventory +
## USM->OGV conversion output (<cache>/cinematics/cinematic_files.jsonl).
## Playback uses VideoStreamTheora (.ogv) — original USM payloads are
## never modified. Missing/unsupported assets are labelled, never
## fabricated.

const PAGE_SIZE := 120

var _records: Array = []
var _index_path := ""
var _media_root := ""

var _search: LineEdit
var _cat_opt: OptionButton
var _status_opt: OptionButton
var _list: ItemList
var _detail: RichTextLabel
var _page_label: Label
var _page := 0
var _filtered: Array = []
var _rows_meta: Array = []
var _current: Dictionary = {}

var _video: VideoStreamPlayer
var _play_btn: Button
var _pause_btn: Button
var _stop_btn: Button
var _replay_btn: Button
var _skip_btn: Button
var _seek_slider: HSlider
var _vol_slider: HSlider
var _audio_check: CheckBox
var _status: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_media_root = _resolve_media_root()
	_index_path = _media_root.path_join("cinematics/cinematic_files.jsonl")
	_load_records()
	_build_ui()
	_refill()


func _resolve_media_root() -> String:
	var root := OS.get_environment("FFBE_CACHE_ROOT")
	if root == "":
		var cc := ProjectSettings.globalize_path(
			"res://../cache_config.json")
		if FileAccess.file_exists(cc):
			var f := FileAccess.open(cc, FileAccess.READ)
			if f:
				var c = JSON.parse_string(f.get_as_text())
				if c is Dictionary:
					root = str(c.get("cache_root", ""))
	if root == "":
		root = ProjectSettings.globalize_path(
			"res://..").path_join("content-local")
	return root


func _load_records() -> void:
	_records.clear()
	if not FileAccess.file_exists(_index_path):
		return
	var f := FileAccess.open(_index_path, FileAccess.READ)
	if f == null:
		return
	while not f.eof_reached():
		var line := f.get_line()
		if line.strip_edges() == "":
			continue
		var r = JSON.parse_string(line)
		if r is Dictionary:
			r["_unit_name"] = _unit_name_of(r)
			r["_beast_name"] = _beast_name_of(r)
			_records.append(r)


func _dict(v) -> Dictionary:
	return v if v is Dictionary else {}


func _str(v, fallback := "") -> String:
	return str(v) if v != null else fallback


func _unit_name_of(r: Dictionary) -> String:
	var j := _dict(r.get("joins"))
	for key in ["limitburst", "limitburst_by_usm", "limitburst_unit_only"]:
		var rows = j.get(key)
		if rows is Array and not rows.is_empty():
			var u := _dict(_dict(rows[0]).get("unit"))
			return _str(u.get("name_jp", ""))
	return ""


func _beast_name_of(r: Dictionary) -> String:
	var j := _dict(r.get("joins"))
	var rows = j.get("beast_skill")
	if rows is Array and not rows.is_empty():
		var b := _dict(_dict(rows[0]).get("beast"))
		return _str(b.get("name_jp", ""))
	return ""


func _build_ui() -> void:
	var root := HBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	# ---------- left ----------
	var left := PanelContainer.new()
	left.custom_minimum_size = Vector2(430, 0)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(left)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 4)
	left.add_child(lv)

	var t := Label.new()
	t.text = "CG / CINEMATIC LIBRARY"
	t.add_theme_font_size_override("font_size", 16)
	lv.add_child(t)

	_search = LineEdit.new()
	_search.placeholder_text = "Search unit / beast / movie / id…"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_x): _refill())
	lv.add_child(_search)

	var frow := HBoxContainer.new()
	lv.add_child(frow)
	_cat_opt = OptionButton.new()
	_cat_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for c in ["All categories", "lb_cinematic", "esper_summon",
			"story_movie", "event_embedded", "standalone"]:
		_cat_opt.add_item(c)
	_cat_opt.item_selected.connect(func(_i): _refill())
	frow.add_child(_cat_opt)

	_status_opt = OptionButton.new()
	_status_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for s in ["All statuses", "decoded", "pending_conversion",
			"failed_or_missing", "missing"]:
		_status_opt.add_item(s)
	_status_opt.item_selected.connect(func(_i): _refill())
	frow.add_child(_status_opt)

	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_on_select)
	lv.add_child(_list)

	var prow := HBoxContainer.new()
	lv.add_child(prow)
	var prev := Button.new()
	prev.text = "◀"
	prev.pressed.connect(func(): _change_page(-1))
	prow.add_child(prev)
	_page_label = Label.new()
	_page_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prow.add_child(_page_label)
	var nxt := Button.new()
	nxt.text = "▶"
	nxt.pressed.connect(func(): _change_page(1))
	prow.add_child(nxt)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	lv.add_child(_status)

	# ---------- right: video + transport ----------
	var right := PanelContainer.new()
	right.custom_minimum_size = Vector2(520, 0)
	right.size_flags_stretch_ratio = 1.4
	root.add_child(right)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	right.add_child(rv)

	_video = VideoStreamPlayer.new()
	_video.expand = true
	_video.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_video.custom_minimum_size = Vector2(0, 320)
	rv.add_child(_video)

	var trow := HBoxContainer.new()
	rv.add_child(trow)
	_play_btn = Button.new()
	_play_btn.text = "Play"
	_play_btn.pressed.connect(_play)
	trow.add_child(_play_btn)
	_pause_btn = Button.new()
	_pause_btn.text = "Pause"
	_pause_btn.pressed.connect(_pause)
	trow.add_child(_pause_btn)
	_stop_btn = Button.new()
	_stop_btn.text = "Stop"
	_stop_btn.pressed.connect(_stop)
	trow.add_child(_stop_btn)
	_replay_btn = Button.new()
	_replay_btn.text = "Replay"
	_replay_btn.pressed.connect(_replay)
	trow.add_child(_replay_btn)
	_skip_btn = Button.new()
	_skip_btn.text = "Skip"
	_skip_btn.pressed.connect(_skip)
	trow.add_child(_skip_btn)

	var vrow := HBoxContainer.new()
	rv.add_child(vrow)
	var vl := Label.new()
	vl.text = "Vol"
	vrow.add_child(vl)
	_vol_slider = HSlider.new()
	_vol_slider.min_value = -40.0
	_vol_slider.max_value = 6.0
	_vol_slider.value = 0.0
	_vol_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vol_slider.value_changed.connect(func(v):
		_video.volume_db = v)
	vrow.add_child(_vol_slider)
	_audio_check = CheckBox.new()
	_audio_check.text = "Audio"
	_audio_check.button_pressed = true
	_audio_check.toggled.connect(func(on):
		if on:
			_video.volume_db = 0.0
		else:
			_video.volume_db = -80.0)
	vrow.add_child(_audio_check)

	_seek_slider = HSlider.new()
	_seek_slider.min_value = 0
	_seek_slider.max_value = 1000
	_seek_slider.step = 0.1
	_seek_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seek_slider.drag_ended.connect(func(_c): _seek())
	rv.add_child(_seek_slider)

	_detail = RichTextLabel.new()
	_detail.bbcode_enabled = true
	_detail.fit_content = true
	_detail.scroll_active = true
	_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(_detail)

	if _records.is_empty():
		_detail.text = "[color=#CD8E6C]no cinematic index — run " \
			+ "tools/assets/cinematic_convert.py[/color]"


# ------------------------------------------------------------------ data

func _ogv_abs(r: Dictionary) -> String:
	var rel := str(r.get("ogv", ""))
	if rel == "":
		return ""
	# cinematic_files.jsonl stores paths relative to the cache root
	# (e.g. "cinematics/ogv/<sha>.ogv")
	return _media_root.path_join(rel)


func _refill() -> void:
	_page = 0
	_filtered = _collect()
	_paint()


func _collect() -> Array:
	var q := _search.text.strip_edges().to_lower()
	var cat := _cat_opt.selected - 1
	var st := _status_opt.selected - 1
	var cats := ["lb_cinematic", "esper_summon", "story_movie",
		"event_embedded", "standalone"]
	var stats := ["decoded", "pending_conversion", "failed_or_missing",
		"missing"]
	var out := []
	for r in _records:
		var hay := "%s %s %s %s %s" % [
			r.get("member", ""), r.get("cpk", ""), r.get("_unit_name", ""),
			r.get("_beast_name", ""), str(r.get("sha256", ""))]
		if q != "" and q not in hay.to_lower():
			continue
		if cat >= 0 and str(r.get("category")) != cats[cat]:
			continue
		if st >= 0 and str(r.get("status")) != stats[st]:
			continue
		out.append(r)
	return out


func _paint() -> void:
	_list.clear()
	_rows_meta.clear()
	var pages := int(ceil(float(_filtered.size()) / PAGE_SIZE))
	var start := _page * PAGE_SIZE
	var end := mini(start + PAGE_SIZE, _filtered.size())
	_page_label.text = "Page %d/%d — %d items" % [
		_page + 1, maxi(pages, 1), _filtered.size()]
	for i in range(start, end):
		var r: Dictionary = _filtered[i]
		var mark := "●" if r.get("status") == "decoded" else "○"
		var who := _str(r.get("_unit_name"))
		if who == "":
			who = _str(r.get("_beast_name"))
		var dur := _dict(r.get("probe"))
		var label := "%s %s %s  %s %.1fs" % [
			mark, r.get("category", "?"), r.get("member", "?"),
			who.left(28), float(dur.get("duration_s", 0.0))]
		_list.add_item(label)
		_rows_meta.append(r)
	var dec := _records.filter(func(r): return r.get("status") == "decoded")
	_status.text = "%d shown / %d total — %d decoded" % [
		_filtered.size(), _records.size(), dec.size()]


func _change_page(d: int) -> void:
	var pages := int(ceil(float(_filtered.size()) / PAGE_SIZE))
	_page = clampi(_page + d, 0, maxi(pages - 1, 0))
	_paint()


func _on_select(idx: int) -> void:
	if idx < 0 or idx >= _rows_meta.size():
		return
	_current = _rows_meta[idx]
	_show_detail(_current)


func _show_detail(r: Dictionary) -> void:
	_stop()
	var lines := []
	lines.append("[b]%s[/b]  (%s)" % [r.get("member"), r.get("category")])
	var who := _str(r.get("_unit_name"))
	if who != "":
		lines.append("unit: %s" % who)
	var bn := _str(r.get("_beast_name"))
	if bn != "":
		lines.append("esper: %s" % bn)
	var p := _dict(r.get("probe"))
	var v := _dict(p.get("video"))
	var a := _dict(p.get("audio"))
	var res_txt := "res: %sx%s  dur: %.2fs  audio: %s" % [
		_str(v.get("width", "?")), _str(v.get("height", "?")),
		float(p.get("duration_s", 0.0)), _str(a.get("codec", "?"))]
	lines.append(res_txt)
	var sha := _str(r.get("sha256", ""))
	lines.append("sha256: %s" % sha.substr(0, 16))
	lines.append("source: %s" % _str(r.get("cpk", "standalone")))
	lines.append("status: %s" % r.get("status"))
	var j := _dict(r.get("joins"))
	for key in j.keys():
		lines.append("join %s: %s" % [key,
			JSON.stringify(j[key]).left(160)])
	_detail.text = "\n".join(lines)
	var path := _ogv_abs(r)
	if r.get("status") == "decoded" and path != "" \
			and FileAccess.file_exists(path):
		_video.stream = load(path)
	else:
		_video.stream = null
		_detail.text += "\n\n[color=#CD8E6C]%s[/color]" % (
			"MISSING — referenced but not present in acquired sources"
			if r.get("status") == "missing" else
			"NOT CONVERTED — run tools/assets/cinematic_convert.py")


# ------------------------------------------------------------------ transport

func _play() -> void:
	if _video.stream == null:
		return
	_video.play()
	_play_btn.text = "Playing"


func _pause() -> void:
	_video.paused = not _video.paused
	_pause_btn.text = "Resume" if _video.paused else "Pause"


func _stop() -> void:
	_video.stop()
	_play_btn.text = "Play"
	_pause_btn.text = "Pause"
	_seek_slider.value = 0


func _replay() -> void:
	if _video.stream != null:
		_video.play()


func _skip() -> void:
	_stop()


func _seek() -> void:
	if _video.stream == null:
		return
	var len: float = _video.stream.get_length()
	if len <= 0.0:
		return
	_video.stream_position = _seek_slider.value / 1000.0 * len


func _process(_delta: float) -> void:
	if _video.stream != null and _video.is_playing():
		var len: float = _video.stream.get_length()
		if len > 0.0:
			_seek_slider.value = \
				_video.stream_position / len * 1000.0
