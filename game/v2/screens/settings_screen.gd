class_name V2SettingsScreen
extends V2Screen


func screen_id() -> String:
	return "settings"
## V2 settings: display, audio, language, input prefs, reduced motion.
## Persists via V2Settings (user://v2/settings.json, atomic).

var _rows: VBoxContainer
var _status: Label


func _init() -> void:
	screen_title = "Settings"
	super()


func _build() -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 10)
	scroll.add_child(_rows)

	_section("Display")
	_choice_row("Resolution", ["1280x720", "1600x900", "1920x1080"],
		V2.settings.get_value(["display", "resolution"], "1280x720"),
		func(v): V2.settings.set_value(["display", "resolution"], v))
	_choice_row("Window Mode",
		["windowed", "fullscreen", "borderless"],
		V2.settings.get_value(["display", "window_mode"], "windowed"),
		func(v): V2.settings.set_value(["display", "window_mode"], v))
	_choice_row("UI Scale", ["0.75", "1.0", "1.25", "1.5"],
		str(V2.settings.get_value(["display", "ui_scale"], 1.0)),
		func(v): V2.settings.set_value(
			["display", "ui_scale"], float(v)))

	_section("Audio")
	_slider_row("Master Volume", "audio", "master")
	_slider_row("Music Volume", "audio", "music")
	_slider_row("Sound Effects", "audio", "sfx")
	_slider_row("Voice Volume", "audio", "voice")
	_slider_row("Cinematic Volume", "audio", "cinematic")
	_slider_row("Ambient Volume", "audio", "ambient")

	_section("Game")
	_choice_row("Language", ["en", "vi"],
		V2.settings.get_value(["game", "language"], "en"),
		func(v): V2.settings.set_value(["game", "language"], v))
	_check_row("Reduced Motion", "game", "reduced_motion")

	_status = Label.new()
	_status.add_theme_color_override("font_color", CrimsonTheme.SUCCESS)
	_content.add_child(_status)

	var save_btn := Button.new()
	save_btn.text = "Apply & Save"
	save_btn.custom_minimum_size = Vector2(220, 48)
	save_btn.pressed.connect(_apply_and_save)
	_content.add_child(save_btn)


func _section(title: String) -> void:
	var l := Label.new()
	l.text = title.to_upper()
	l.add_theme_font_override("font", CrimsonTheme.font("display", true))
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", CrimsonTheme.COPPER)
	_rows.add_child(l)


func _row(label_text: String) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	var l := Label.new()
	l.text = label_text
	l.custom_minimum_size = Vector2(220, 0)
	l.add_theme_color_override("font_color", CrimsonTheme.TEXT)
	hb.add_child(l)
	_rows.add_child(hb)
	return hb


func _choice_row(label_text: String, options: Array,
		current: String, on_pick: Callable) -> void:
	var hb := _row(label_text)
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for o in options:
		opt.add_item(o)
		if o == current:
			opt.select(opt.item_count - 1)
	opt.item_selected.connect(func(i): on_pick.call(options[i]))
	hb.add_child(opt)


func _slider_row(label_text: String, section: String, key: String) -> void:
	var hb := _row(label_text)
	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = float(V2.settings.get_value([section, key], 1.0))
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var val := Label.new()
	val.custom_minimum_size = Vector2(48, 0)
	val.text = "%.0f%%" % (sl.value * 100.0)
	sl.value_changed.connect(func(v):
		val.text = "%.0f%%" % (v * 100.0)
		V2.settings.set_value([section, key], v))
	hb.add_child(sl)
	hb.add_child(val)


func _check_row(label_text: String, section: String, key: String) -> void:
	var hb := _row(label_text)
	var cb := CheckBox.new()
	cb.button_pressed = bool(V2.settings.get_value([section, key], false))
	cb.toggled.connect(func(on):
		V2.settings.set_value([section, key], on))
	hb.add_child(cb)


func _apply_and_save() -> void:
	var ok: bool = V2.settings.save_settings()
	V2.settings.apply_display()
	V2.audio.refresh()
	_status.text = "Settings saved." if ok else \
		"Save failed — see diagnostics."
	_status.add_theme_color_override("font_color",
		CrimsonTheme.SUCCESS if ok else CrimsonTheme.ERROR)
	V2.diagnostics.info("settings saved=%s" % ok)
