class_name V2HomeScreen
extends V2Screen


func screen_id() -> String:
	return "home"
## V2 home shell: navigational entry points for game modules.
## Foundation routes only — unimplemented systems are labeled "Planned".

const MODULES := [
	{"id": "characters", "label": "Characters", "icon": "✦",
		"desc": "Unit roster, forms and stats"},
	{"id": "party", "label": "Party", "icon": "⚔",
		"desc": "Active party setup"},
	{"id": "equipment", "label": "Equipment", "icon": "🛡",
		"desc": "Weapons, armor, accessories"},
	{"id": "inventory", "label": "Inventory", "icon": "◈",
		"desc": "Items and materials"},
	{"id": "story", "label": "Story & World", "icon": "❖",
		"desc": "World map and story progress"},
	{"id": "summon", "label": "Summon Center", "icon": "✧",
		"desc": "Gacha banners"},
	{"id": "events", "label": "Event Center", "icon": "❂",
		"desc": "Events and collabs"},
	{"id": "trials", "label": "Trials & Endgame", "icon": "♜",
		"desc": "Endgame content"},
	{"id": "battle", "label": "Battle", "icon": "⚔",
		"desc": "Original battle presentation (V2.12D)"},
	{"id": "shop", "label": "Shop & Exchange", "icon": "⚖",
		"desc": "Shops and token exchange"},
]

var _grid: GridContainer
var _status: Label


func _init() -> void:
	screen_title = "Home"
	super()


func _build() -> void:
	_status = Label.new()
	_status.add_theme_color_override("font_color", CrimsonTheme.TEXT_DIM)
	var sess := "New Game" if V2.session.is_new_game else "Continue"
	_status.text = "%s · slot %d · %.1f min played" % [
		sess, V2.session.slot, V2.session.playtime / 60.0]
	_content.add_child(_status)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 14)
	_grid.add_theme_constant_override("v_separation", 14)
	scroll.add_child(_grid)

	for m in MODULES:
		var cb := Callable()
		var planned := true
		match str(m["id"]):
			"characters":
				cb = func(): V2.goto_screen(
					"res://v2/screens/characters_screen.gd", "characters")
				planned = false
			"party":
				cb = func(): V2.goto_screen(
					"res://v2/screens/characters_screen.gd", "characters",
					{"tab": "party"})
				planned = false
			"battle":
				cb = func(): V2.goto_screen(
					"res://v2/screens/battle_screen.gd", "battle")
				planned = false
		_grid.add_child(_module_card(m, cb, planned))
	# settings tile
	var st := _module_card({"id": "settings", "label": "Settings",
		"icon": "⚙", "desc": "Display, audio, language"},
		func(): V2.goto_screen("res://v2/screens/settings_screen.gd",
			"settings"), false)
	_grid.add_child(st)

	# content repository status strip
	var packs := V2.content.pack_ids()
	var pack_lbl := Label.new()
	pack_lbl.text = "Content packs loaded: %s" % (
		", ".join(packs) if packs.size() > 0 else "none")
	pack_lbl.add_theme_color_override("font_color",
		CrimsonTheme.TEXT_DIM)
	pack_lbl.add_theme_font_size_override("font_size", 14)
	_content.add_child(pack_lbl)


func _module_card(m: Dictionary, on_press := Callable(),
		planned := true) -> Button:
	# Button as card: gives focus + keyboard/controller activation free.
	var card := Button.new()
	card.custom_minimum_size = Vector2(300, 130)
	card.focus_mode = Control.FOCUS_ALL
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_theme_constant_override("separation", 4)
	var mgn := MarginContainer.new()
	for side in ["margin_left", "margin_right", "margin_top",
			"margin_bottom"]:
		mgn.add_theme_constant_override(side, 12)
	mgn.add_child(vb)
	mgn.set_anchors_preset(Control.PRESET_FULL_RECT)
	mgn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(mgn)

	var head := HBoxContainer.new()
	vb.add_child(head)
	var icon := Label.new()
	icon.text = str(m["icon"])
	icon.add_theme_font_size_override("font_size", 26)
	icon.add_theme_color_override("font_color", CrimsonTheme.COPPER)
	head.add_child(icon)
	var name_lbl := Label.new()
	name_lbl.text = str(m["label"])
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.add_theme_font_override("font",
		CrimsonTheme.font("body", true))
	name_lbl.add_theme_font_size_override("font_size", 20)
	name_lbl.add_theme_color_override("font_color", CrimsonTheme.TEXT)
	head.add_child(name_lbl)
	var badge := Label.new()
	badge.text = "PLANNED" if planned else ""
	badge.add_theme_font_size_override("font_size", 12)
	badge.add_theme_color_override("font_color", CrimsonTheme.WARNING)
	badge.visible = planned
	head.add_child(badge)

	var desc := Label.new()
	desc.text = str(m["desc"])
	desc.add_theme_color_override("font_color", CrimsonTheme.TEXT_DIM)
	desc.add_theme_font_size_override("font_size", 14)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(desc)

	if on_press.is_valid():
		card.pressed.connect(on_press)
	else:
		card.pressed.connect(func():
			_open_module(str(m["id"]), str(m["label"])))
	return card


func _open_module(id: String, label: String) -> void:
	V2.diagnostics.info("module opened (planned): %s" % id)
	# Foundation: show an honest "planned" notice rather than a fake screen.
	var dlg := AcceptDialog.new()
	dlg.title = label
	dlg.dialog_text = "%s is planned for a future milestone.\n\n" % label \
		+ "The V2.09 foundation provides navigation, services, " \
		+ "settings and save infrastructure only."
	dlg.ok_button_text = "Back"
	CrimsonTheme.apply(dlg)
	add_child(dlg)
	dlg.popup_centered(Vector2i(520, 0))
	dlg.confirmed.connect(dlg.queue_free)
	dlg.close_requested.connect(dlg.queue_free)
