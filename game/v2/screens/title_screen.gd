class_name V2TitleScreen
extends V2Screen


func screen_id() -> String:
	return "title"
## Crimson Eclipse title screen — original project-owned presentation.

var _menu: VBoxContainer


func _init() -> void:
	screen_title = ""
	show_back = false
	super()


func _build() -> void:
	# center the menu column
	var center := CenterContainer.new()
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_child(center)
	_menu = VBoxContainer.new()
	_menu.custom_minimum_size = Vector2(340, 0)
	_menu.add_theme_constant_override("separation", 12)
	center.add_child(_menu)

	# logo block
	var logo := VBoxContainer.new()
	logo.add_theme_constant_override("separation", 2)
	_menu.add_child(logo)
	var t1 := Label.new()
	t1.text = "FINAL FANTASY"
	t1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t1.add_theme_font_override("font", CrimsonTheme.font("display"))
	t1.add_theme_font_size_override("font_size", 30)
	t1.add_theme_color_override("font_color", CrimsonTheme.TEXT_DIM)
	logo.add_child(t1)
	var t2 := Label.new()
	t2.text = "BRAVE EXVIUS"
	t2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t2.add_theme_font_override("font",
		CrimsonTheme.font("display", true))
	t2.add_theme_font_size_override("font_size", 52)
	t2.add_theme_color_override("font_color", CrimsonTheme.TEXT)
	logo.add_child(t2)
	var t3 := Label.new()
	t3.text = "— REMASTERED —"
	t3.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t3.add_theme_font_override("font", CrimsonTheme.font("display"))
	t3.add_theme_font_size_override("font_size", 22)
	t3.add_theme_color_override("font_color", CrimsonTheme.COPPER)
	logo.add_child(t3)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 18)
	_menu.add_child(gap)

	_add_button("New Game", _on_new_game)
	var cont := _add_button("Continue", _on_continue)
	var load := _add_button("Load Game", _on_load)
	_add_button("Settings", func(): V2.goto_screen(
		"res://v2/screens/settings_screen.gd", "settings"))
	_add_button("Exit Game", func(): get_tree().quit())

	var has_save: bool = V2.saves.has_any_valid()
	cont.disabled = not has_save
	load.disabled = not has_save
	if not has_save:
		cont.tooltip_text = "No saved games yet"
		load.tooltip_text = "No saved games yet"

	var foot := Label.new()
	foot.text = "v2.09 foundation build · offline · synthetic demo content"
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	foot.add_theme_font_size_override("font_size", 14)
	foot.add_theme_color_override("font_color", Color(CrimsonTheme.TEXT_DIM, 0.7))
	_content.add_child(foot)


func _add_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 52)
	b.pressed.connect(cb)
	_menu.add_child(b)
	return b


func _on_new_game() -> void:
	V2.goto_screen("res://v2/screens/save_select_screen.gd",
		"save_select", {"mode": "new"})


func _on_continue() -> void:
	V2.goto_screen("res://v2/screens/save_select_screen.gd",
		"save_select", {"mode": "continue"})


func _on_load() -> void:
	V2.goto_screen("res://v2/screens/save_select_screen.gd",
		"save_select", {"mode": "load"})
