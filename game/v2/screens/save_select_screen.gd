class_name V2SaveSelectScreen
extends V2Screen


func screen_id() -> String:
	return "save_select"
## Save slot selection foundation: New Game / Continue / Load.
## Writes only to user://v2/saves — never touches V1 saves.

var _mode := "new"
var _list: VBoxContainer
var _info: Label


func _init() -> void:
	screen_title = "Save Selection"
	_mode = str(V2.router_args.get("mode", "new"))
	super()


func _build() -> void:
	_info = Label.new()
	_info.add_theme_color_override("font_color", CrimsonTheme.TEXT_DIM)
	_content.add_child(_info)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_list)
	_refresh()


func on_enter() -> void:
	_refresh()
	super.on_enter()


func _refresh() -> void:
	for c in _list.get_children():
		c.queue_free()
	var slots := V2.saves.list_slots()
	var valid_count := 0
	for s in slots:
		if s["valid"]:
			valid_count += 1
	_add_slot_row(slots)
	match _mode:
		"new":
			_info.text = "Choose an empty slot to start a new journey."
		"continue":
			_info.text = "Continue — pick a saved game." \
				+ ("" if valid_count > 0 else "No saves found.")
		"load":
			_info.text = "Load Game — inspect and select a save."
		_:
			_info.text = ""


func _add_slot_row(slots: Array) -> void:
	for s in slots:
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel",
			CrimsonTheme.stylebox(
				CrimsonTheme.PANEL if s["valid"] else Color(CrimsonTheme.BG, 0.8),
				CrimsonTheme.BURGUNDY, 1, 6, 12.0))
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 16)
		row.add_child(hb)

		var num := Label.new()
		num.text = "Slot %d" % s["slot"]
		num.custom_minimum_size = Vector2(80, 0)
		num.add_theme_font_override("font",
			CrimsonTheme.font("body", true))
		num.add_theme_color_override("font_color",
			CrimsonTheme.TEXT if s["valid"] else CrimsonTheme.TEXT_DIM)
		hb.add_child(num)

		var desc := Label.new()
		desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if s["valid"]:
			var mins := int(s["playtime"] / 60.0)
			desc.text = "%s  ·  %d min played" % [
				s["label"], mins]
		else:
			desc.text = "Empty"
		desc.add_theme_color_override("font_color",
			CrimsonTheme.TEXT if s["valid"] else CrimsonTheme.TEXT_DIM)
		hb.add_child(desc)

		match _mode:
			"new":
				var b := Button.new()
				b.text = "Start" if not s["valid"] else "Overwrite"
				b.disabled = s["valid"] and _mode_confirmed_overwrite(s)
				b.pressed.connect(_start_new.bind(s["slot"], s["valid"]))
				hb.add_child(b)
			"continue", "load":
				var b := Button.new()
				b.text = "Play" if _mode == "continue" else "Inspect"
				b.disabled = not s["valid"]
				if _mode == "load":
					b.pressed.connect(_inspect.bind(s["slot"]))
				else:
					b.pressed.connect(_continue.bind(s["slot"]))
				hb.add_child(b)
				if _mode == "load" and s["valid"]:
					var del := Button.new()
					del.text = "Delete"
					del.pressed.connect(_delete.bind(s["slot"]))
					hb.add_child(del)
		_list.add_child(row)


func _mode_confirmed_overwrite(s: Dictionary) -> bool:
	# New Game on occupied slot requires explicit overwrite flow — for the
	# foundation build we allow overwrite only via confirm dialog.
	return true  # button stays enabled; dialog confirms below


func _start_new(slot: int, occupied: bool) -> void:
	if occupied:
		_confirm("Overwrite save?",
			"Slot %d contains a saved game. Overwrite it?" % slot,
			func():
				V2.session.new_game(slot)
				V2.saves.write_slot(slot, V2.session.serialize(),
					"New Game")
				V2.goto_screen("res://v2/screens/home_screen.gd", "home"))
	else:
		V2.session.new_game(slot)
		V2.saves.write_slot(slot, V2.session.serialize(), "New Game")
		V2.goto_screen("res://v2/screens/home_screen.gd", "home")


func _continue(slot: int) -> void:
	var data = V2.saves.read_slot(slot)
	if data == null:
		V2.diagnostics.warn("continue failed: corrupt slot %d" % slot)
		return
	V2.session.continue_game(slot, data)
	V2.goto_screen("res://v2/screens/home_screen.gd", "home")


func _inspect(slot: int) -> void:
	var data = V2.saves.read_slot(slot)
	if data == null:
		return
	var player: Dictionary = data.get("player", {})
	_confirm("Save Slot %d" % slot,
		"Label: %s\nPlaytime: %d min\nRoster: %d units" % [
			data.get("label", "?"),
			int(player.get("playtime", 0.0) / 60.0),
			(player.get("roster", []) as Array).size()],
		func(): _continue(slot))


func _delete(slot: int) -> void:
	_confirm("Delete save?",
		"Permanently delete slot %d? This cannot be undone." % slot,
		func():
			V2.saves.delete_slot(slot)
			V2.diagnostics.info("V2 save slot %d deleted" % slot)
			_refresh())


func _confirm(title: String, msg: String, on_ok: Callable) -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = title
	dlg.dialog_text = msg
	dlg.ok_button_text = "Confirm"
	CrimsonTheme.apply(dlg)
	dlg.confirmed.connect(func(): on_ok.call())
	dlg.canceled.connect(dlg.queue_free)
	dlg.close_requested.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered(Vector2i(460, 0))
