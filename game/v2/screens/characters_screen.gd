class_name V2CharactersScreen
extends V2Screen
## V2.10 Character System screen: Collection / Encyclopedia / Party tabs.
## Crimson Eclipse layout: left list+filters, center detail, right panel.

func _init() -> void:
	if V2.router_args.get("tab", "") == "party":
		_tab = "party"
	screen_title = "Characters"
	super()

var _tab := "collection"        # collection | encyclopedia | party
var _tab_buttons := {}
var _list_box: VBoxContainer
var _detail_box: VBoxContainer
var _side_box: VBoxContainer
var _search: LineEdit
var _region_opt: OptionButton
var _rarity_opt: OptionButton
var _status: Label
var _selected_inst := ""        # collection/party selection
var _selected_unit := ""        # encyclopedia selection
var _selected_form := ""
var _ency_entries: Array = []
var _coll_entries: Array = []


func _build() -> void:
	# tab bar
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	_content.add_child(tabs)
	for t in [["collection", "Collection"],
			["encyclopedia", "Encyclopedia"], ["party", "Party"]]:
		var b := Button.new()
		b.text = V2.t(t[1])
		b.toggle_mode = true
		b.button_pressed = t[0] == _tab
		b.pressed.connect(_set_tab.bind(t[0]))
		_tab_buttons[t[0]] = b
		tabs.add_child(b)

	# three-column body
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	_content.add_child(body)

	# LEFT: filters + list
	var left := PanelContainer.new()
	left.custom_minimum_size = Vector2(300, 0)
	body.add_child(left)
	_list_box = VBoxContainer.new()
	_list_box.add_theme_constant_override("separation", 8)
	left.add_child(_list_box)
	_build_filters()

	# CENTER: detail
	var center := PanelContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(center)
	var scroll := ScrollContainer.new()
	center.add_child(scroll)
	_detail_box = VBoxContainer.new()
	_detail_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_box.add_theme_constant_override("separation", 10)
	scroll.add_child(_detail_box)

	# RIGHT: actions + provenance
	var right := PanelContainer.new()
	right.custom_minimum_size = Vector2(280, 0)
	body.add_child(right)
	_side_box = VBoxContainer.new()
	_side_box.add_theme_constant_override("separation", 8)
	right.add_child(_side_box)

	_status = Label.new()
	_status.add_theme_color_override("font_color", CrimsonTheme.TEXT_DIM)
	_status.add_theme_font_size_override("font_size", 13)
	_content.add_child(_status)


func screen_id() -> String:
	return "characters"


func _build_filters() -> void:
	_search = LineEdit.new()
	_search.placeholder_text = V2.t("search")
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t): _refresh_list())
	_list_box.add_child(_search)
	if _tab == "encyclopedia":
		_region_opt = OptionButton.new()
		_region_opt.add_item(V2.t("all"))
		for r in ["CUSTOM", "GL", "JP", "UNKNOWN"]:
			_region_opt.add_item(r)
		_region_opt.item_selected.connect(func(_i): _refresh_list())
		_list_box.add_child(_region_opt)
		_rarity_opt = OptionButton.new()
		_rarity_opt.add_item("%s: %s" % [V2.t("rarity"), V2.t("all")])
		for r in range(1, 8):
			_rarity_opt.add_item("★".repeat(r))
		_rarity_opt.item_selected.connect(func(_i): _refresh_list())
		_list_box.add_child(_rarity_opt)


func _set_tab(t: String) -> void:
	_tab = t
	for k in _tab_buttons:
		_tab_buttons[k].button_pressed = k == t
	_selected_inst = ""
	_selected_unit = ""
	# rebuild left panel contents
	for c in _list_box.get_children():
		c.queue_free()
	_build_filters()
	for c in _detail_box.get_children():
		c.queue_free()
	for c in _side_box.get_children():
		c.queue_free()
	_refresh_list()
	_render_detail()


func on_enter() -> void:
	# seed demo roster once per new game (project-owned synthetic units)
	if V2.session.started and V2.session.is_new_game \
			and not V2.session.seeded:
		V2.session.seeded = true
		V2.characters.grant_unit("unit:CUSTOM:ember")
		V2.characters.grant_unit("unit:CUSTOM:dawn")
		V2.characters.assign_to_party(
			str(V2.session.owned[0]["instance_id"]), 0)
		V2.characters.assign_to_party(
			str(V2.session.owned[1]["instance_id"]), 1)
	_refresh_list()
	super.on_enter()


func _refresh_list() -> void:
	# remove old entry buttons (filters are LineEdit/OptionButton)
	for c in _list_box.get_children():
		if c is Button:
			c.queue_free()
	if _tab == "encyclopedia":
		_ency_entries = V2.characters.unit_definitions(
			_search.text,
			_region_opt.get_item_text(_region_opt.selected) \
				if _region_opt.selected > 0 else "",
			_rarity_opt.selected - 1 if _rarity_opt.selected > 0 else -1)
		if _ency_entries.is_empty():
			_list_box.add_child(_hint(V2.t("no_results")))
		for u in _ency_entries:
			_list_box.add_child(_entry_button(
				_unit_label(u), _unit_sub(u),
				func(): _select_unit(str(u["id"]))))
		if _selected_unit == "" and not _ency_entries.is_empty() \
				and _search.text == "":
			_select_unit(str(_ency_entries[0]["id"]))
	elif _tab == "party":
		var p: Dictionary = V2.characters.party()
		for i in 5:
			var sid := str(p["slots"][i])
			var inst := V2.characters.instance(sid) if sid != "" else {}
			var lbl := V2.t("party") + " %d" % (i + 1)
			if not inst.is_empty():
				lbl = _inst_name(inst) + (" ★" \
					if i == int(p.get("leader", -1)) else "")
			_list_box.add_child(_entry_button(lbl,
				"" if sid == "" else V2.t("remove"),
				func(): _party_slot(i)))
		# assign picker: owned not in party
		var picker := OptionButton.new()
		picker.add_item("+ " + V2.t("assign"))
		var free := []
		for inst in V2.session.owned:
			if not p["slots"].has(str(inst["instance_id"])):
				free.append(inst)
				picker.add_item(_inst_name(inst))
		picker.item_selected.connect(func(idx):
			if idx > 0 and idx - 1 < free.size():
				V2.characters.assign_to_party(
					str(free[idx - 1]["instance_id"])))
		_list_box.add_child(picker)
		var save_b := Button.new()
		save_b.text = V2.t("save")
		save_b.pressed.connect(func():
			_status.text = "saved" if V2.persist_session() else "no slot")
		_list_box.add_child(save_b)
	else:  # collection
		_coll_entries = V2.characters.collection()
		if _coll_entries.is_empty():
			_list_box.add_child(_hint(V2.t("empty_collection")))
		for inst in _coll_entries:
			if _search.text != "" and not _inst_name(inst) \
					.to_lower().contains(_search.text.to_lower()):
				continue
			_list_box.add_child(_entry_button(_inst_name(inst),
				_inst_sub(inst),
				func(): _select_inst(str(inst["instance_id"]))))
		if _selected_inst == "" and not _coll_entries.is_empty() \
				and _search.text == "":
			_select_inst(str(_coll_entries[0]["instance_id"]))


func _hint(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", CrimsonTheme.TEXT_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _entry_button(title: String, sub: String, cb: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 44)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 15)
	t.add_theme_color_override("font_color", CrimsonTheme.TEXT)
	vb.add_child(t)
	if sub != "":
		var s := Label.new()
		s.text = sub
		s.add_theme_font_size_override("font_size", 12)
		s.add_theme_color_override("font_color", CrimsonTheme.TEXT_DIM)
		vb.add_child(s)
	var m := MarginContainer.new()
	for side in ["margin_left", "margin_right"]:
		m.add_theme_constant_override(side, 10)
	m.add_child(vb)
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(m)
	b.pressed.connect(cb)
	return b


func _unit_label(u: Dictionary) -> String:
	return str(u.get("name", u.get("id", "?")))


func _unit_sub(u: Dictionary) -> String:
	var parts := []
	if int(u.get("rarity", 0)) > 0:
		parts.append("★".repeat(int(u["rarity"])))
	parts.append(", ".join(u.get("roles", [])))
	var owned := 0
	for inst in V2.session.owned:
		if str(inst.get("unit_id")) == str(u.get("id")):
			owned += 1
	if owned > 0:
		parts.append("×%d" % owned)
	return " · ".join(parts)


func _inst_name(inst: Dictionary) -> String:
	var u := V2.characters.unit_of(inst)
	var base := _unit_label(u) if not u.is_empty() else "?"
	if bool(inst.get("favorite", false)):
		base = "★ " + base
	return base


func _inst_sub(inst: Dictionary) -> String:
	var f := V2.characters.form_of(inst)
	var parts := ["Lv%d" % int(inst.get("level", 1))]
	if not f.is_empty():
		parts.append("★".repeat(int(f.get("rarity", 0))))
		parts.append(str(f.get("form_kind", "")))
	var uid := str(inst.get("instance_id", ""))
	for i in 5:
		if str(V2.characters.party()["slots"][i]) == uid:
			parts.append(V2.t("party") + " %d" % (i + 1))
			if i == int(V2.characters.party().get("leader", -1)):
				parts.append("LEADER")
	return " · ".join(parts)


# ---------------- selection & detail ----------------

func _select_unit(uid: String) -> void:
	_selected_unit = uid
	_selected_form = ""
	var forms := V2.characters.forms_for(uid)
	if not forms.is_empty():
		_selected_form = str(forms[0].get("id", ""))
	_render_detail()


func _select_inst(iid: String) -> void:
	_selected_inst = iid
	_render_detail()


func _party_slot(i: int) -> void:
	var sid := str(V2.characters.party()["slots"][i])
	if sid != "":
		V2.characters.remove_from_party(sid)
		V2.persist_session()
		_status.text = "party updated"
	else:
		_status.text = "empty slot"
	_refresh_list()
	_render_detail()


func _render_detail() -> void:
	for c in _detail_box.get_children():
		c.queue_free()
	for c in _side_box.get_children():
		c.queue_free()
	var u := {}
	var f := {}
	var inst := {}
	if _tab == "encyclopedia" and _selected_unit != "":
		var hit = V2.content.find_by_id("unit", _selected_unit)
		u = hit["row"] if hit else {}
		var forms := V2.characters.forms_for(_selected_unit)
		for fm in forms:
			if str(fm.get("id")) == _selected_form:
				f = fm
		if f.is_empty() and not forms.is_empty():
			f = forms[0]
			_selected_form = str(f.get("id", ""))
	elif _tab == "collection" and _selected_inst != "":
		inst = V2.characters.instance(_selected_inst)
		u = V2.characters.unit_of(inst)
		f = V2.characters.form_of(inst)
	elif _tab == "party":
		# detail of first occupied slot or selected
		var p: Dictionary = V2.characters.party()
		var idx := int(p.get("leader", 0))
		if idx < 0:
			for i in 5:
				if str(p["slots"][i]) != "":
					idx = i
					break
		if idx >= 0 and str(p["slots"][idx]) != "":
			inst = V2.characters.instance(str(p["slots"][idx]))
			u = V2.characters.unit_of(inst)
			f = V2.characters.form_of(inst)
	if u.is_empty():
		_detail_box.add_child(_hint(V2.t("no_results")
			if _tab == "encyclopedia" else "—"))
		return
	_build_detail(u, f, inst)
	_build_side(u, f, inst)


func _build_detail(u: Dictionary, f: Dictionary, inst: Dictionary) -> void:
	var name := str(u.get("name", "?"))
	var head := Label.new()
	head.text = name
	head.add_theme_font_override("font", CrimsonTheme.font("display", true))
	head.add_theme_font_size_override("font_size", 30)
	head.add_theme_color_override("font_color", CrimsonTheme.TEXT)
	_detail_box.add_child(head)

	var meta := Label.new()
	var bits := []
	if int(u.get("rarity", 0)) > 0:
		bits.append("★".repeat(int(u["rarity"])))
	bits.append(", ".join(u.get("roles", [])))
	bits.append(str(u.get("element", "")))
	if not f.is_empty():
		bits.append(str(f.get("form_kind", "")))
	meta.text = "  ·  ".join(bits)
	meta.add_theme_color_override("font_color", CrimsonTheme.COPPER)
	_detail_box.add_child(meta)

	# form selector (encyclopedia)
	if _tab == "encyclopedia":
		var forms := V2.characters.forms_for(str(u.get("id", "")))
		if forms.size() > 1:
			var fo := OptionButton.new()
			for fm in forms:
				fo.add_item("%s (★%d)" % [fm.get("form_kind", "?"),
					int(fm.get("rarity", 0))])
			for i in forms.size():
				if str(forms[i].get("id")) == _selected_form:
					fo.select(i)
			fo.item_selected.connect(func(i):
				_selected_form = str(forms[i].get("id", ""))
				_render_detail())
			_detail_box.add_child(fo)

	# icon
	var icon_tex := _icon_tex(u, f)
	if icon_tex != null:
		var tr := TextureRect.new()
		tr.custom_minimum_size = Vector2(220, 220)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture = icon_tex
		_detail_box.add_child(tr)
	else:
		_detail_box.add_child(_hint("no icon asset"))

	# animation preview (V2.12D.2): real FFBE baked clips when the
	# unitform exists in the local cache; otherwise the project-owned
	# synthetic demo pack — always labeled, never passed off as
	# original art.
	var uid_str := str(u.get("id", ""))
	var clip_dir := V2BattleAssets.clip_dir_for(uid_str, "unitform")
	var synthetic := false
	if clip_dir == "":
		var native: String = V2CharacterService.parse_canonical(
			uid_str).get("native", "")
		var syn := "res://v2/data/synthetic_pack/anim/" + native
		if DirAccess.dir_exists_absolute(
				ProjectSettings.globalize_path(syn)):
			clip_dir = syn
			synthetic = true
	if clip_dir != "":
		var tag := Label.new()
		tag.text = "DEMO animation — project synthetic, not FFBE art" \
			if synthetic else "FFBE animation (restored clips)"
		tag.add_theme_font_size_override("font_size", 12)
		tag.add_theme_color_override("font_color",
			CrimsonTheme.WARNING if synthetic else CrimsonTheme.TEXT_DIM)
		_detail_box.add_child(tag)
		var av := V2AnimView.new()
		av.clip_dir = clip_dir
		av.fallback_texture = icon_tex
		av.show_status = false
		av.custom_minimum_size = Vector2(0, 220)
		av.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_detail_box.add_child(av)
		var clips := V2BattleAssets.available_clips(clip_dir)
		var ctl := HBoxContainer.new()
		ctl.add_theme_constant_override("separation", 6)
		var state_opt := OptionButton.new()
		for st in clips:
			state_opt.add_item(st)
		if clips.is_empty():
			for st in ["idle", "attack", "damage", "victory"]:
				state_opt.add_item(st)
		state_opt.item_selected.connect(func(i):
			av.play(StringName(state_opt.get_item_text(i))))
		ctl.add_child(state_opt)
		var play_b := Button.new()
		play_b.text = "▶"
		play_b.pressed.connect(func():
			if av.is_playing():
				av.pause()
			else:
				av.resume())
		ctl.add_child(play_b)
		var spd := OptionButton.new()
		for sp in ["0.5", "1.0", "2.0"]:
			spd.add_item(sp)
		spd.select(1)
		spd.item_selected.connect(func(i):
			av.set_speed(spd.get_item_text(i).to_float()))
		ctl.add_child(spd)
		_detail_box.add_child(ctl)
		# start on idle when present, else the first baked clip
		var first := "idle" if clips.has("idle") \
			else (str(clips[0]) if not clips.is_empty() else "idle")
		av.play(StringName(first))

	# stats
	if not f.is_empty():
		var lvl := int(inst.get("level", 1)) if not inst.is_empty() else 1
		var shown := V2.characters.display_stats(f, lvl)
		var base: Dictionary = f.get("stats", {})
		var growth: Dictionary = f.get("growth", {})
		var grid := GridContainer.new()
		grid.columns = 3
		_detail_box.add_child(_lbl("— " + V2.t("stats") + " —",
			CrimsonTheme.COPPER, 18))
		_detail_box.add_child(grid)
		for k in V2CharacterService.CORE_STATS:
			var cell := VBoxContainer.new()
			var k_lbl := Label.new()
			k_lbl.text = V2.t(k)
			k_lbl.add_theme_color_override("font_color",
				CrimsonTheme.TEXT_DIM)
			cell.add_child(k_lbl)
			var v_lbl := Label.new()
			v_lbl.text = "%d" % int(shown.get(k, 0))
			v_lbl.add_theme_font_size_override("font_size", 20)
			v_lbl.add_theme_color_override("font_color",
				CrimsonTheme.TEXT)
			cell.add_child(v_lbl)
			var g_lbl := Label.new()
			g_lbl.text = "+%d/%s  (%d)" % [int(growth.get(k, 0)),
				V2.t("level"), int(base.get(k, 0))]
			g_lbl.add_theme_font_size_override("font_size", 11)
			g_lbl.add_theme_color_override("font_color",
				CrimsonTheme.TEXT_DIM)
			cell.add_child(g_lbl)
			grid.add_child(cell)

	# abilities tabs
	var groups := V2.characters.abilities_for(str(u.get("id", "")))
	var tabs := TabContainer.new()
	tabs.custom_minimum_size = Vector2(0, 220)
	_detail_box.add_child(tabs)
	for key in ["active", "magic", "heal", "leader", "passive"]:
		var rows: Array = groups.get(key, [])
		if rows.is_empty():
			continue
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 4)
		for a in rows:
			var l := Label.new()
			var extra := ""
			if str(a.get("type", "")) == "leader":
				extra = " — %s" % str(a.get("effect", ""))
			l.text = "◆ %s%s" % [str(a.get("name", "?")), extra]
			l.add_theme_color_override("font_color", CrimsonTheme.TEXT)
			vb.add_child(l)
		var scroll := ScrollContainer.new()
		scroll.add_child(vb)
		tabs.add_child(scroll)
		tabs.set_tab_title(tabs.get_tab_count() - 1,
			V2.t(key))


func _build_side(u: Dictionary, f: Dictionary, inst: Dictionary) -> void:
	# actions
	if _tab == "collection" and not inst.is_empty():
		var iid := str(inst["instance_id"])
		var fav := CheckBox.new()
		fav.text = V2.t("favorite")
		fav.button_pressed = bool(inst.get("favorite", false))
		fav.toggled.connect(func(on): V2.characters.set_favorite(iid, on))
		_side_box.add_child(fav)
		var lock := CheckBox.new()
		lock.text = V2.t("lock")
		lock.button_pressed = bool(inst.get("locked", false))
		lock.toggled.connect(func(on): inst["locked"] = on)
		_side_box.add_child(lock)
		var asg := Button.new()
		asg.text = V2.t("assign")
		asg.pressed.connect(func():
			if V2.characters.assign_to_party(iid):
				_status.text = "assigned"
				V2.persist_session()
				_refresh_list())
		_side_box.add_child(asg)
		var rem := Button.new()
		rem.text = V2.t("remove")
		rem.pressed.connect(func():
			V2.characters.remove_instance(iid)
			_selected_inst = ""
			V2.persist_session()
			_refresh_list()
			_render_detail())
		_side_box.add_child(rem)
	if _tab == "party":
		var p: Dictionary = V2.characters.party()
		for i in 5:
			var sid := str(p["slots"][i])
			if sid == "":
				continue
			var inst2 := V2.characters.instance(sid)
			var l := Button.new()
			l.text = "%d. %s" % [i + 1, _inst_name(inst2)]
			if i == int(p.get("leader", -1)):
				l.text += "  (leader)"
			l.pressed.connect(func(idx := i):
				V2.characters.set_leader(idx)
				V2.persist_session()
				_refresh_list()
				_render_detail())
			_side_box.add_child(l)
	# provenance
	_side_box.add_child(CrimsonTheme.make_divider())
	_side_box.add_child(_lbl("— " + V2.t("provenance") + " —",
		CrimsonTheme.COPPER, 14))
	var prov := Label.new()
	prov.text = "pack: %s\nid: %s" % [
		V2.content.find_by_id("unit", str(u.get("id", "")))["pack"]
		if V2.content.find_by_id("unit", str(u.get("id", "")))
		else "?",
		u.get("id", "?")]
	prov.add_theme_font_size_override("font_size", 11)
	prov.add_theme_color_override("font_color", CrimsonTheme.TEXT_DIM)
	prov.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_side_box.add_child(prov)


func _icon_tex(u: Dictionary, f: Dictionary) -> Texture2D:
	var icon_path := ""
	if not f.is_empty() and str(f.get("icon", "")) != "":
		icon_path = str(f["icon"])
	elif str(u.get("icon", "")) != "":
		icon_path = str(u["icon"])
	if icon_path == "":
		return null
	var p := "res://v2/data/synthetic_pack/" + icon_path
	var img := Image.load_from_file(ProjectSettings.globalize_path(p))
	return ImageTexture.create_from_image(img) if img else null


func _lbl(t: String, c: Color, sz: int) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", c)
	l.add_theme_font_size_override("font_size", sz)
	return l
