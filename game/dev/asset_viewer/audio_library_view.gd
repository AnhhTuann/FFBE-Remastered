class_name V2AudioLibraryView
extends Control
## Audio Library panel for the Asset Viewer (V2.12A.4).
##
## Browses the canonical audio catalog produced by
## tools/audio/build_catalog.py (local-only, external cache). Supports
## search, category/status/region/provider filters, lazy paginated
## lists, and full playback controls through V2AudioManager.
## Nothing is preloaded; streams load on demand.

const PAGE_SIZE := 200

var _mgr: V2AudioManager = null
var _catalog_ok := false

var _search: LineEdit
var _cat_opt: OptionButton
var _tag_opt: OptionButton
var _status_opt: OptionButton
var _region_opt: OptionButton
var _prov_opt: OptionButton
var _map_opt: OptionButton
var _list: ItemList
var _detail: RichTextLabel
var _status: Label
var _page_label: Label
var _page := 0
var _filtered: Array = []
var _current: Dictionary = {}
var _player: AudioStreamPlayer = null
var _seek_slider: HSlider
var _vol_slider: HSlider
var _loop_check: CheckBox
var _play_btn: Button
var _rows_meta: Array = []
var _bind_by_stem := {}


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var v2 := get_node_or_null("/root/V2")
	if v2 != null:
		var a = v2.get("audio")
		if a is V2AudioManager:
			_mgr = a
	if _mgr == null:
		_mgr = V2AudioManager.new(null, null)
		add_child(_mgr)
	_catalog_ok = _mgr.load_catalog()
	_build_ui()
	_refill()


func _build_ui() -> void:
	var root := HBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	# ---------- left: filters + list ----------
	var left := PanelContainer.new()
	left.custom_minimum_size = Vector2(430, 0)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(left)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 4)
	left.add_child(lv)

	var t := Label.new()
	t.text = "AUDIO LIBRARY"
	t.add_theme_font_size_override("font_size", 16)
	lv.add_child(t)

	_search = LineEdit.new()
	_search.placeholder_text = "Search name / cue / asset id…"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_x): _refill())
	lv.add_child(_search)

	var frow := GridContainer.new()
	frow.columns = 2
	frow.add_theme_constant_override("h_separation", 6)
	frow.add_theme_constant_override("v_separation", 4)
	lv.add_child(frow)

	_cat_opt = _filter_opt(["All categories", "bgm", "sfx", "voice",
		"cinematic", "ambient", "ui", "system", "unknown"])
	_cat_opt.item_selected.connect(func(_i): _refill())
	frow.add_child(_lbl("Category"))
	frow.add_child(_cat_opt)

	# V2.12A.5 — descriptive sub-category tags (limitburst, esper,
	# magic, ui, ambient, ...) harvested from source stream naming.
	# Items are populated lazily by _tag_values() once the catalog
	# is loaded (same pattern as region/provider filters).
	_tag_opt = _filter_opt(["All tags"])
	_tag_opt.item_selected.connect(func(_i): _refill())
	frow.add_child(_lbl("Tag"))
	frow.add_child(_tag_opt)

	_status_opt = _filter_opt(["All statuses", "decoded",
		"decoded_dedup", "pending", "missing", "unsupported"])
	_status_opt.item_selected.connect(func(_i): _refill())
	frow.add_child(_lbl("Status"))
	frow.add_child(_status_opt)

	_region_opt = _filter_opt(["All regions"])
	_region_opt.item_selected.connect(func(_i): _refill())
	frow.add_child(_lbl("Region"))
	frow.add_child(_region_opt)

	_prov_opt = _filter_opt(["All providers"])
	_prov_opt.item_selected.connect(func(_i): _refill())
	frow.add_child(_lbl("Provider"))
	frow.add_child(_prov_opt)

	_map_opt = _filter_opt(["All mapping states",
		"mapped", "unmapped", "missing"])
	_map_opt.item_selected.connect(func(_i): _refill())
	frow.add_child(_lbl("Mapping"))
	frow.add_child(_map_opt)

	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.fixed_icon_size = Vector2i(0, 0)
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

	# ---------- right: detail + transport ----------
	var right := PanelContainer.new()
	right.custom_minimum_size = Vector2(360, 0)
	right.size_flags_stretch_ratio = 1.0
	root.add_child(right)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	right.add_child(rv)

	var rt := Label.new()
	rt.text = "DETAIL / PLAYBACK"
	rt.add_theme_font_size_override("font_size", 16)
	rv.add_child(rt)

	var trow := HBoxContainer.new()
	rv.add_child(trow)
	_play_btn = Button.new()
	_play_btn.text = "Play"
	_play_btn.pressed.connect(_toggle_play)
	trow.add_child(_play_btn)
	var stop_b := Button.new()
	stop_b.text = "Stop"
	stop_b.pressed.connect(_stop)
	trow.add_child(stop_b)
	_loop_check = CheckBox.new()
	_loop_check.text = "Loop"
	trow.add_child(_loop_check)

	_seek_slider = HSlider.new()
	_seek_slider.min_value = 0
	_seek_slider.max_value = 1
	_seek_slider.step = 0.1
	_seek_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seek_slider.drag_ended.connect(func(_c): _seek())
	rv.add_child(_seek_slider)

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
	_vol_slider.value_changed.connect(func(v): _set_vol(v))
	vrow.add_child(_vol_slider)

	_detail = RichTextLabel.new()
	_detail.bbcode_enabled = true
	_detail.fit_content = true
	_detail.scroll_active = true
	_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(_detail)

	if not _catalog_ok:
		_detail.text = "[color=#CD8E6C]audio catalog not found — " \
			+ "run tools/audio/build_catalog.py[/color]"


func _lbl(t: String) -> Label:
	var l := Label.new()
	l.text = t
	return l


func _filter_opt(items: Array) -> OptionButton:
	var o := OptionButton.new()
	for i in items:
		o.add_item(i)
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return o


# ------------------------------------------------------------------ data

func _bind_index() -> void:
	if not _bind_by_stem.is_empty() or _mgr == null:
		return
	for b in _mgr.bindings():
		var tgt := str(b.get("target", ""))
		if tgt.begins_with("acb_name:"):
			_bind_by_stem.get_or_add(tgt.trim_prefix("acb_name:"),
				[]).append(b)


func _bindings_for_asset(a: Dictionary) -> Array:
	if _mgr == null:
		return []
	_bind_index()
	var acb := str(a.get("acb", ""))
	var stem := acb.get_file().get_basename() if acb != "" else ""
	return _bind_by_stem.get(stem, [])


func _mapped(a: Dictionary) -> String:
	var bs := _bindings_for_asset(a)
	if not bs.is_empty():
		var conf := str(bs[0].get("confidence", ""))
		return "mapped (%s, %d refs)" % [conf, bs.size()]
	return "unmapped"


func _refill() -> void:
	_page = 0
	_filtered = _collect()
	_paint()


func _collect() -> Array:
	if _mgr == null or not _catalog_ok:
		return []
	var q := _search.text.strip_edges().to_lower()
	var cat := _cat_opt.selected - 1
	var st := _status_opt.selected - 1
	var region := _region_opt.selected - 1
	var prov := _prov_opt.selected - 1
	var mapf := _map_opt.selected - 1
	var tagf := _tag_opt.selected - 1
	var tag_names := _tag_values()
	var cats := ["bgm", "sfx", "voice", "cinematic", "ambient", "ui",
		"system", "unknown"]
	var stats := ["decoded", "decoded_dedup", "pending", "missing",
		"unsupported"]
	var out := []
	for a in _mgr.all_assets():
		var name := str(a.get("cue_name", ""))
		var aid := str(a.get("asset_id", ""))
		if q != "" and not (q in name.to_lower()
				or q in aid.to_lower()):
			continue
		if cat >= 0 and str(a.get("category")) != cats[cat]:
			continue
		if tagf >= 0:
			var tags: Array = a.get("tags", [])
			if tag_names[tagf] not in tags:
				continue
		var status := _mgr.asset_status(a)
		if st >= 0:
			var want: String = stats[st]
			if want == "decoded" and not status.begins_with("decoded"):
				continue
			if want != "decoded" and status != want:
				continue
		if region >= 0:
			var regions := _region_values()
			if str(a.get("region")) != regions[region]:
				continue
		if prov >= 0:
			var provs := _prov_values()
			if str(a.get("provider")) != provs[prov]:
				continue
		if mapf >= 0:
			var mapped := _mapped(a)
			var state := "mapped" if mapped.begins_with("mapped") else \
				("missing" if "MISSING" in mapped else "unmapped")
			var mf: String = ["mapped", "unmapped", "missing"][mapf]
			if state != mf:
				continue
		out.append(a)
	return out


var _region_cache := []
var _prov_cache := []
var _tag_cache := []


func _tag_values() -> Array:
	if _tag_cache.is_empty() and _mgr != null:
		var s := {}
		for a in _mgr.all_assets():
			for t in a.get("tags", []):
				s[str(t)] = true
		_tag_cache = s.keys()
		_tag_cache.sort()
		if _tag_opt != null:
			_tag_opt.clear()
			_tag_opt.add_item("All tags")
			for t in _tag_cache:
				_tag_opt.add_item(t)
	return _tag_cache


func _region_values() -> Array:
	if _region_cache.is_empty() and _mgr != null:
		var s := {}
		for a in _mgr.all_assets():
			s[str(a.get("region", "?"))] = true
		_region_cache = s.keys()
		_region_cache.sort()
		_region_opt.clear()
		_region_opt.add_item("All regions")
		for r in _region_cache:
			_region_opt.add_item(r)
	return _region_cache


func _prov_values() -> Array:
	if _prov_cache.is_empty() and _mgr != null:
		var s := {}
		for a in _mgr.all_assets():
			s[str(a.get("provider", "?"))] = true
		_prov_cache = s.keys()
		_prov_cache.sort()
		_prov_opt.clear()
		_prov_opt.add_item("All providers")
		for p in _prov_cache:
			_prov_opt.add_item(p)
	return _prov_cache


func _paint() -> void:
	_list.clear()
	_rows_meta.clear()
	var pages := int(ceil(float(_filtered.size()) / PAGE_SIZE))
	var start := _page * PAGE_SIZE
	var end := mini(start + PAGE_SIZE, _filtered.size())
	_page_label.text = "Page %d/%d — %d items" % [
		_page + 1, maxi(pages, 1), _filtered.size()]
	for i in range(start, end):
		var a: Dictionary = _filtered[i]
		var st := _mgr.asset_status(a)
		var mark := "●" if st.begins_with("decoded") else "○"
		var label := "%s %s  [%s] %.1fs %dch" % [
			mark, _disp_cue(a),
			a.get("category", "?"), float(a.get("duration_s", 0.0)),
			int(a.get("channels", 0))]
		_list.add_item(label)
		_rows_meta.append(a)
	_status.text = "%d assets — %s" % [_filtered.size(),
		("catalog ok" if _catalog_ok else "catalog MISSING")]


func _change_page(d: int) -> void:
	var pages := int(ceil(float(_filtered.size()) / PAGE_SIZE))
	_page = clampi(_page + d, 0, maxi(pages - 1, 0))
	_paint()


func _on_select(idx: int) -> void:
	if idx < 0 or idx >= _rows_meta.size():
		return
	_current = _rows_meta[idx]
	_show_detail(_current)


func _disp_cue(a: Dictionary) -> String:
	var cn := str(a.get("cue_name", ""))
	return cn if cn != "" else str(a.get("asset_id", ""))


func _show_detail(a: Dictionary) -> void:
	var lines := []
	lines.append("[b]%s[/b]" % _disp_cue(a))
	lines.append("asset_id: %s" % a.get("asset_id"))
	lines.append("category/bus: %s / %s" % [
		a.get("category"), a.get("bus")])
	lines.append("codec: %s  %sHz  %dch  %s" % [
		a.get("codec"), a.get("sample_rate"), a.get("channels"),
		_mgr.asset_status(a)])
	lines.append("duration: %.2fs  samples: %s" % [
		float(a.get("duration_s", 0.0)), a.get("num_samples")])
	if a.get("loop_start_sample") != null:
		lines.append("loop: samples %s..%s" % [
			a.get("loop_start_sample"), a.get("loop_end_sample")])
	lines.append("bank: %s" % a.get("bank_id"))
	var prov = a.get("provenance")
	var src := str(prov.get("source_file", "?")) \
		if prov is Dictionary else "?"
	lines.append("source: %s" % src)
	lines.append("region/provider: %s / %s rev %s" % [
		a.get("region"), a.get("provider"), a.get("source_revision")])
	lines.append("mapping: %s" % _mapped(a))
	var bs := _bindings_for_asset(a)
	for b in bs.slice(0, 8):
		lines.append("  ↳ %s %s → %s [%s]" % [
			b.get("kind"), b.get("ref_id"), b.get("target"),
			b.get("confidence")])
	if bs.size() > 8:
		lines.append("  ↳ … +%d more refs" % (bs.size() - 8))
	_detail.text = "\n".join(lines)


# ---------------------------------------------------------------- playback

func _toggle_play() -> void:
	if _player != null and _player.playing:
		_player.stream_paused = not _player.stream_paused
		_play_btn.text = "Resume" if _player.stream_paused else "Pause"
		return
	var a := _current
	if a.is_empty():
		return
	var cue := str(a.get("cue_name", ""))
	var p := _mgr.play_cue(cue, {"bus": str(a.get("bus", "SFX"))})
	if p == null:
		# fall back to direct asset play (dedup assets may share cue)
		p = _mgr.play_asset(str(a.get("asset_id")),
			{"bus": str(a.get("bus", "SFX"))})
	_player = p
	_play_btn.text = "Pause" if p != null else "Play"
	if p != null and not p.finished.is_connected(_on_finished_once):
		p.finished.connect(_on_finished_once)


func _on_finished_once() -> void:
	if _player != null and _loop_check.button_pressed:
		_player.play()
	else:
		_play_btn.text = "Play"
		_player = null


func _stop() -> void:
	if _player != null:
		_player.stop()
	_player = null
	_play_btn.text = "Play"
	_seek_slider.value = 0


func _seek() -> void:
	if _player == null or _player.stream == null:
		return
	var len := _player.stream.get_length()
	if len <= 0.0:
		return
	var pos := _seek_slider.value / 100.0 * len
	var pb = _player.get_stream_playback()
	if pb != null and pb.has_method("seek"):
		pb.seek(pos)


func _set_vol(db: float) -> void:
	if _player != null:
		_player.volume_db = db


func _process(_delta: float) -> void:
	if _player != null and _player.playing \
			and _player.stream != null:
		var len := _player.stream.get_length()
		if len > 0.0:
			_seek_slider.value = \
				_player.get_playback_position() / len * 100.0
