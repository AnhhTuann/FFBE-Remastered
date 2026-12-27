class_name V2BattleScreen
extends Control
## V2.12D battle screen — interactive FFBE battle presentation.
##
## Wraps V2BattlePresenter (engine-driven) with:
##   - scenario picker (real-data scenarios from content-local)
##   - command menu (Attack + validated abilities, MP costs)
##   - target selection panel (plus click-to-target on sprites)
##   - battle log, speed/pause controls, victory/defeat overlay
##
## Routed via V2.goto_screen("res://v2/screens/battle_screen.gd",
## "battle", args) or --v2-screen=battle. Optional args:
##   {"scenario": "/abs/path.json"}   load a specific scenario
##   {"auto": true}                   scripted ally commands (demo)

const SCENARIO_DIR_REL := "../content-local/combat/scenarios"

var presenter: V2BattlePresenter = null
var _adapter: V2CombatDataAdapter = null

# UI nodes
var _cmd_panel: PanelContainer = null
var _cmd_list: GridContainer = null
var _cmd_title: Label = null
var _target_title: Label
var _target_panel: PanelContainer = null
var _target_list: GridContainer = null
var _result_overlay: PanelContainer = null
var _result_title: Label = null
var _result_body: Label = null
var _picker: PanelContainer = null
var _picker_list: VBoxContainer = null
var _top_bar: HBoxContainer = null
var _hint_label: Label = null
var _orders: Label
var _undo: Button
var _execute: Button

var _menu_items: Array = []        # {kind,label,ability_id,mp_cost,enabled,reason}
var _sel := 0
var _command_open := false
var _targeting := false
var _target_candidates: Array = []
var session_exit := Callable()
var session_picker := Callable()
var _result_shown := false
var _auto_mode := false
var _bgm_mute_at := -1.0   # V2.12D.4 QA: mute BGM N sec into battle
var _bg_override := ""
var _last_path := ""
var _last_scenario: V2BattleScenario
var _target_cancel: Button


func screen_id() -> String:
	return "battle"


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	CrimsonTheme.apply(self)
	_build_shell()


func on_enter() -> void:
	var args: Dictionary = V2.router_args if V2 else {}
	_auto_mode = bool(args.get("auto", false))
	var path := str(args.get("scenario", ""))
	# CLI overrides for dev/QA: --battle-scenario=<path> --battle-auto
	# --battle-bg=<stem|key|file>
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--battle-scenario="):
			path = a.trim_prefix("--battle-scenario=")
		elif a.begins_with("--battle-bg="):
			_bg_override = a.trim_prefix("--battle-bg=")
		elif a == "--battle-auto":
			_auto_mode = true
		elif a.begins_with("--battle-mute-bgm-at="):
			_bgm_mute_at = float(
				a.trim_prefix("--battle-mute-bgm-at="))
	if path == "":
		_show_picker()
	else:
		_start_path(path)


# ------------------------------------------------------------------
# Shell layout
# ------------------------------------------------------------------

func _build_shell() -> void:
	# top bar
	_top_bar = HBoxContainer.new()
	_top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_top_bar.offset_left = 16
	_top_bar.offset_right = -16
	_top_bar.offset_top = 10
	_top_bar.offset_bottom = 46
	_top_bar.add_theme_constant_override("separation", 10)
	add_child(_top_bar)

	var title := Label.new()
	title.text = "⚔ BATTLE"
	title.add_theme_font_override("font", CrimsonTheme.font("display", true))
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", CrimsonTheme.COPPER)
	_top_bar.add_child(title)

	_hint_label = Label.new()
	_hint_label.text = "A attack · S abilities · Space confirm · " \
		+ "Tab speed · Esc pause · Bksp cancel"
	_hint_label.add_theme_font_size_override("font_size", 12)
	_hint_label.add_theme_color_override("font_color",
		CrimsonTheme.TEXT_DIM)
	_top_bar.add_child(_hint_label)
	_orders = Label.new()
	_orders.add_theme_color_override("font_color", CrimsonTheme.COPPER)
	_orders.add_theme_font_size_override("font_size", 15)
	_undo = Button.new()
	_undo.text = "Undo"
	_undo.pressed.connect(_undo_order)
	_execute = Button.new()
	_execute.text = "Execute"
	_execute.pressed.connect(_release_orders)
	for node in [_orders, _undo, _execute]:
		node.hide()
		_top_bar.add_child(node)

	for spec in [["⏸", "pause"], ["▶▶", "speed"], ["✕", "exit"]]:
		var b := Button.new()
		b.text = spec[0]
		b.custom_minimum_size = Vector2(44, 30)
		b.pressed.connect(_on_top_button.bind(str(spec[1])))
		_top_bar.add_child(b)

	# command panel (bottom)
	_cmd_panel = _action_panel()
	_cmd_panel.visible = false
	add_child(_cmd_panel)
	var cv := HBoxContainer.new()
	cv.add_theme_constant_override("separation", 6)
	_cmd_panel.add_child(cv)
	_cmd_title = Label.new()
	_cmd_title.add_theme_font_size_override("font_size", 18)
	_cmd_title.add_theme_color_override("font_color", CrimsonTheme.TEXT)
	cv.add_child(_cmd_title)
	_cmd_list = GridContainer.new()
	_cmd_list.columns = 4
	_cmd_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cv.add_child(_cmd_list)

	# target panel (bottom — V2.12D.4: enemies hold the LEFT
	# battlefield band and the player party the RIGHT, so side panels
	# would cover sprites)
	_target_panel = _action_panel()
	_target_panel.visible = false
	add_child(_target_panel)
	var tv := HBoxContainer.new()
	tv.add_theme_constant_override("separation", 6)
	_target_panel.add_child(tv)
	_target_title = Label.new()
	_target_title.text = "Select target"
	_target_title.add_theme_font_size_override("font_size", 16)
	_target_title.add_theme_color_override("font_color", CrimsonTheme.COPPER)
	tv.add_child(_target_title)
	_target_cancel = Button.new()
	_target_cancel.text = "Cancel (Bksp)"
	_target_cancel.pressed.connect(_cancel_target)
	tv.add_child(_target_cancel)
	_target_list = GridContainer.new()
	_target_list.columns = 4
	_target_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_child(_target_list)

	# result overlay
	_result_overlay = _panel(Vector2(520, 0))
	_result_overlay.z_index = 6
	_result_overlay.set_anchors_preset(Control.PRESET_CENTER)
	_result_overlay.offset_left = -260
	_result_overlay.offset_right = 260
	_result_overlay.offset_top = -140
	_result_overlay.offset_bottom = 140
	_result_overlay.visible = false
	add_child(_result_overlay)
	var rv := VBoxContainer.new()
	rv.alignment = BoxContainer.ALIGNMENT_CENTER
	rv.add_theme_constant_override("separation", 14)
	_result_overlay.add_child(rv)
	_result_title = Label.new()
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_title.add_theme_font_size_override("font_size", 40)
	rv.add_child(_result_title)
	_result_body = Label.new()
	_result_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_body.add_theme_color_override("font_color",
		CrimsonTheme.TEXT_DIM)
	rv.add_child(_result_body)
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	rv.add_child(btn_row)
	var b1 := Button.new()
	b1.text = "Rematch"
	b1.name = "Rematch"
	b1.custom_minimum_size = Vector2(140, 40)
	b1.pressed.connect(_restart_last)
	btn_row.add_child(b1)
	var b2 := Button.new()
	b2.text = "Scenario Select"
	b2.custom_minimum_size = Vector2(160, 40)
	b2.pressed.connect(func(): _show_picker())
	btn_row.add_child(b2)
	var b3 := Button.new()
	b3.text = "Exit"
	b3.custom_minimum_size = Vector2(120, 40)
	b3.pressed.connect(_on_top_button.bind("exit"))
	btn_row.add_child(b3)


func _action_panel() -> PanelContainer:
	var panel := _panel(Vector2.ZERO)
	panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	panel.offset_left = 16
	panel.offset_right = -16
	panel.offset_top = -78
	panel.offset_bottom = -8
	return panel


func _panel(min_size: Vector2) -> PanelContainer:
	var p := PanelContainer.new()
	p.z_index = 5  # Above actor depth rows.
	p.custom_minimum_size = min_size
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(CrimsonTheme.PANEL, 0.92)
	sb.border_color = CrimsonTheme.BURGUNDY
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	p.add_theme_stylebox_override("panel", sb)
	return p


# ------------------------------------------------------------------
# Scenario picker
# ------------------------------------------------------------------

func _scenario_paths() -> Array:
	var out: Array = []
	var dir := ProjectSettings.globalize_path("res://") \
		.path_join(SCENARIO_DIR_REL)
	if DirAccess.dir_exists_absolute(dir):
		var names := []
		for fn in DirAccess.get_files_at(dir):
			if fn.ends_with(".json"):
				names.append(fn)
		names.sort()
		for fn in names:
			out.append(dir.path_join(fn))
	return out


func _show_picker() -> void:
	if session_picker.is_valid():
		session_picker.call()
		return
	_clear_battle()
	if _picker == null:
		_picker = _panel(Vector2(560, 0))
		_picker.set_anchors_preset(Control.PRESET_CENTER)
		_picker.offset_left = -280
		_picker.offset_right = 280
		_picker.offset_top = -260
		_picker.offset_bottom = 260
		add_child(_picker)
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 8)
		_picker.add_child(vb)
		var t := Label.new()
		t.text = "Select battle scenario"
		t.add_theme_font_size_override("font_size", 22)
		t.add_theme_color_override("font_color", CrimsonTheme.COPPER)
		vb.add_child(t)
		var hint := Label.new()
		hint.text = "Real-data FFBE scenarios (local cache). " \
			+ "Auto mode uses scripted ally commands."
		hint.add_theme_font_size_override("font_size", 12)
		hint.add_theme_color_override("font_color",
			CrimsonTheme.TEXT_DIM)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(hint)
		_picker_list = VBoxContainer.new()
		_picker_list.add_theme_constant_override("separation", 6)
		_picker_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
		vb.add_child(_picker_list)
		var close := Button.new()
		close.text = "Close"
		close.pressed.connect(func(): _picker.visible = false)
		vb.add_child(close)
	_picker.visible = true
	for c in _picker_list.get_children():
		c.queue_free()
	var paths := _scenario_paths()
	if paths.is_empty():
		var l := Label.new()
		l.text = "No scenarios found in content-local/" \
			+ "combat/scenarios."
		l.add_theme_color_override("font_color", CrimsonTheme.ERROR)
		_picker_list.add_child(l)
		return
	for path in paths:
		var sc := V2BattleScenario.load(path)
		if not sc.is_valid():
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var info := Label.new()
		var d := sc.describe()
		info.text = "%s  ·  %d allies vs %d enemies  ·  seed %d" % [
			str(d.get("id", path.get_file())),
			int(d.get("allies", 0)), int(d.get("enemies", 0)),
			int(d.get("seed", 0))]
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_font_size_override("font_size", 14)
		info.add_theme_color_override("font_color", CrimsonTheme.TEXT)
		row.add_child(info)
		var b_auto := Button.new()
		b_auto.text = "Auto"
		b_auto.tooltip_text = "Scripted ally commands"
		b_auto.pressed.connect(func():
			_auto_mode = true
			_start_path(path))
		row.add_child(b_auto)
		var b_play := Button.new()
		b_play.text = "Play"
		b_play.pressed.connect(func():
			_auto_mode = false
			_start_path(path))
		row.add_child(b_play)
		_picker_list.add_child(row)


func _start_path(path: String) -> void:
	_last_path = path
	if _picker:
		_picker.visible = false
	var sc := V2BattleScenario.load(path)
	if not sc.is_valid():
		push_error("battle scenario invalid: %s" % str(sc.errors))
		return
	_start_scenario(sc, path.get_file())


func _restart_last() -> void:
	if _last_path != "":
		_start_path(_last_path)
	elif _last_scenario != null:
		_start_scenario(_last_scenario)
	else:
		_show_picker()


func _clear_battle() -> void:
	_result_shown = false
	_target_candidates.clear()
	_command_open = false
	_targeting = false
	if _cmd_panel:
		_cmd_panel.visible = false
	if _target_panel:
		_target_panel.visible = false
	if _result_overlay:
		_result_overlay.visible = false


# ------------------------------------------------------------------
# Battle start
# ------------------------------------------------------------------

func _start_scenario(sc: V2BattleScenario, label := "") -> void:
	_clear_battle()
	if presenter == null:
		presenter = V2BattlePresenter.new()
		presenter.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(presenter)
		# V2.12D.5.1: the presenter paints an opaque battlefield —
		# it must stay BELOW every screen-space panel (command,
		# target, result, picker, top bar) so controls stay visible
		# and clickable. Child order = draw order in Godot.
		move_child(presenter, 0)
		# Keep the same field size throughout command, hit and result phases.
		presenter.offset_top = 50
		presenter.offset_bottom = -78
		presenter.log_label.hide()
		presenter.turn_label.reparent(_top_bar, false)
		_top_bar.move_child(presenter.turn_label, 1)
		var latest := Label.new()
		latest.clip_text = true
		latest.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_top_bar.add_child(latest)
		_top_bar.move_child(latest, 2)
		presenter.message.connect(func(text): latest.text = text)
		presenter.command_needed.connect(_on_command_needed)
		presenter.target_needed.connect(_on_target_needed)
		presenter.target_confirmed.connect(_hide_target_panel)
		presenter.battle_finished.connect(_on_battle_finished)
	presenter.bgm_mute_at = _bgm_mute_at
	if _adapter == null:
		_adapter = V2CombatDataAdapter.new()
	if not _adapter.is_ready():
		_show_error("Combat data unavailable: %s"
			% str(_adapter.diagnostics))
		return
	presenter.adapter = _adapter
	if not presenter.start_battle(sc, _bg_override):
		_show_error("Battle setup failed")
		return
	_last_scenario = sc
	presenter.review_enabled = presenter.engine.scheduler != null and not _auto_mode
	_orders.visible = presenter.engine.scheduler != null
	_undo.visible = presenter.review_enabled
	_execute.visible = presenter.review_enabled
	if presenter.engine.scheduler:
		_hint_label.text = "Backspace undo · Space execute"
		_sync_orders()
	elif _hint_label.text == "Backspace undo · Space execute":
		_hint_label.text = "A attack · S abilities · Space confirm · Tab speed · Esc pause · Bksp cancel"
	_build_menu(presenter.state.allies()[0].uid)
	_close_command_menu()
	# auto mode: scenario.commands drive allies automatically via the
	# engine's interactive command queue — nothing else needed.


func _show_error(text: String) -> void:
	_result_title.text = "Error"
	_result_title.add_theme_color_override("font_color",
		CrimsonTheme.ERROR)
	_result_body.text = text
	_result_overlay.visible = true
	_result_shown = true


# ------------------------------------------------------------------
# Command menu
# ------------------------------------------------------------------

func _on_command_needed(uid: int) -> void:
	if _result_shown:
		return
	_build_menu(uid)
	_command_open = true
	_sync_controls()


func _build_menu(uid: int) -> void:
	_menu_items.clear()
	_sel = 0
	for c in _cmd_list.get_children():
		_cmd_list.remove_child(c)
		c.queue_free()
	var opts := presenter.command_options_for(uid)
	if opts.is_empty():
		_cmd_title.text = "—"
		return
	_cmd_title.text = "%s   MP %d/%d" % [
		str(opts.get("name", "?")), int(opts.get("mp", 0)),
		int(opts.get("mp_max", 0))]
	if presenter.engine.scheduler and presenter.state.allies().size() > 1:
		_cmd_title.text = "%d · %s" % [presenter.state.allies().find(presenter.state.unit_by_uid(uid)) + 1, _cmd_title.text]
	# Attack first
	_menu_items.append({"kind": "attack", "label": "Attack",
		"ability_id": "", "mp_cost": 0, "enabled": true,
		"reason": ""})
	for ab in opts.get("abilities", []):
		var en := bool(ab.get("supported", false))
		_menu_items.append({
			"kind": "ability",
			"label": str(ab.get("name", "?")),
			"ability_id": str(ab.get("ability_id",
				ab.get("id", ""))),
			"lb_cost":int(ab.get("lb_cost",0)),
			"mp_cost": int(ab.get("mp_cost", 0)),
			"enabled": en,
			"reason": str(ab.get("reason", "")),
			"multihit": int(ab.get("multihit", 0))})
	# render rows
	for i in range(_menu_items.size()):
		_cmd_list.add_child(_menu_row(i))
	_refresh_selection()


func _menu_row(i: int) -> Control:
	var it: Dictionary = _menu_items[i]
	var row := Button.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.set_meta("idx", i)
	row.custom_minimum_size = Vector2(0, 34)
	row.focus_mode = Control.FOCUS_NONE
	var label := str(it["label"])
	if it.get("lb_cost",0):
		label += "   %d LB%s" % [it.lb_cost," · Ready" if it.enabled else ""]
	if int(it.get("mp_cost", 0)) > 0:
		label += "   %d MP" % int(it["mp_cost"])
	if int(it.get("multihit", 0)) > 1:
		label += "  ×%d" % int(it["multihit"])
	if not bool(it["enabled"]):
		label += "  — %s" % str(it.get("reason", "unsupported"))
	row.text = label
	row.set_meta("base_text", label)
	row.disabled = not bool(it["enabled"])
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.pressed.connect(func(): _select_and_confirm(i))
	return row


func _refresh_selection() -> void:
	for child in _cmd_list.get_children():
		var i := int(child.get_meta("idx", -1))
		var on := i == _sel
		child.add_theme_color_override("font_color",
			CrimsonTheme.COPPER if on else CrimsonTheme.TEXT)
		if child is Button:
			var base := str(child.get_meta("base_text", child.text))
			child.text = ("▶ " if on else "  ") + base


func _move_sel(d: int) -> void:
	if _menu_items.is_empty():
		return
	for _i in range(_menu_items.size()):
		_sel = (_sel + d + _menu_items.size()) \
			% _menu_items.size()
		if bool(_menu_items[_sel].get("enabled", true)):
			break
	_refresh_selection()


func _select_and_confirm(i: int) -> void:
	if not _command_open or presenter.is_paused():
		return
	_sel = i
	_confirm_command()


func _confirm_command() -> void:
	if not _command_open or presenter.is_paused():
		return
	if _sel < 0 or _sel >= _menu_items.size():
		return
	var it: Dictionary = _menu_items[_sel]
	if not bool(it.get("enabled", false)):
		return
	var uid := _current_actor_uid()
	if uid < 0:
		return
	presenter.audio_dir.ui_decide()
	var res: Dictionary = presenter.issue_command(
		uid, str(it["kind"]), str(it.get("ability_id", "")))
	if res.get("ok", false):
		_close_command_menu()
	elif str(res.get("reason", "")) == "target_required":
		_close_command_menu()
	else:
		_flash_error(str(res.get("reason", "invalid")))


func _current_actor_uid() -> int:
	if presenter and presenter.engine:
		var u = presenter.engine.awaiting_actor()
		return u.uid if u else -1
	return -1


func _close_command_menu() -> void:
	_command_open = false
	_sync_controls()


# Visibility belongs to the battle screen. Only target selection swaps
# the contents of the fixed footer. Execution and pause lock input.
func _sync_controls() -> void:
	var frozen := presenter.is_paused() or _result_shown
	_cmd_panel.visible = not _targeting
	_target_panel.visible = _targeting
	for row in _cmd_list.get_children():
		var item: Dictionary = _menu_items[row.get_meta("idx")]
		row.disabled = frozen or not _command_open or not item.enabled
		if item.get("lb_cost",0):
			if not _command_open:
				row.text = "  %s   %d LB" % [item.label,item.lb_cost]
			else:
				row.text = ("▶ " if row.get_meta("idx") == _sel else "  ") + row.get_meta("base_text")
	_target_cancel.disabled = frozen
	for row in _target_list.get_children():
		row.disabled = frozen
	if _targeting and not frozen and _target_list.get_child_count():
		_target_list.get_child(0).grab_focus()


func _flash_error(msg: String) -> void:
	_cmd_title.text = "! " + msg
	_cmd_title.add_theme_color_override("font_color",
		CrimsonTheme.ERROR)


# ------------------------------------------------------------------
# Target selection
# ------------------------------------------------------------------

func _on_target_needed(uid: int, candidates: Array) -> void:
	_targeting = true
	_target_title.text = "Select target"
	_target_candidates = candidates
	for c in _target_list.get_children():
		_target_list.remove_child(c)
		c.queue_free()
	if presenter and presenter.state:
		for tuid in candidates:
			var u = presenter.state.unit_by_uid(int(tuid))
			if u == null:
				continue
			var b := Button.new()
			b.text = "%s   HP %d/%d" % [u.display_name, u.hp, u.hp_max]
			b.custom_minimum_size = Vector2(0, 34)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.pressed.connect(_pick.bind(int(tuid)))
			_target_list.add_child(b)
	_command_open = false
	_sync_controls()


func _pick(tuid: int) -> void:
	if not _targeting or presenter.is_paused():
		return
	presenter.audio_dir.ui_decide()
	var res: Dictionary = presenter.pick_target(tuid)
	if not res.get("ok", false):
		_target_title.text = str(res.get("reason", "invalid target"))


func _cancel_target() -> void:
	presenter.audio_dir.ui_cancel()
	presenter.cancel_targeting()
	_hide_target_panel()
	_command_open = _current_actor_uid() >= 0
	_sync_controls()


func _hide_target_panel() -> void:
	_targeting = false
	_target_candidates.clear()
	_sync_controls()


# ------------------------------------------------------------------
# Battle end
# ------------------------------------------------------------------

func _on_battle_finished(result: String, _st) -> void:
	_result_shown = true
	_command_open = false
	_close_command_menu()
	_hide_target_panel()
	var vic := result == V2BattleState.RESULT_VICTORY
	_result_title.text = "VICTORY" if vic else \
		("DEFEAT" if result == V2BattleState.RESULT_DEFEAT
			else "BATTLE END")
	_result_title.add_theme_color_override("font_color",
		CrimsonTheme.SUCCESS if vic else CrimsonTheme.ERROR)
	_result_body.text = "Result: %s\nTurns: %d" % [
		result, presenter.state.turn_number if presenter.state else 0]
	_result_overlay.visible = true


func _on_top_button(action: String) -> void:
	match action:
		"pause":
			if presenter and not _result_shown:
				presenter.toggle_pause()
				_sync_controls()
		"speed":
			if presenter:
				presenter.set_speed(
					2.0 if presenter.speed() < 1.5 else 1.0)
		"exit":
			if session_exit.is_valid():
				session_exit.call()
				return
			V2.goto_screen("res://v2/screens/home_screen.gd", "home")


# ------------------------------------------------------------------
# Input
# ------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not presenter or not presenter.engine or not presenter.engine.scheduler or _result_shown:
		return
	if not event is InputEventKey or not event.pressed or event.echo or presenter.is_paused():
		return
	if _command_open and event.keycode >= KEY_1 and event.keycode <= KEY_6:
		var party := presenter.state.allies()
		var slot: int = event.keycode-KEY_1
		if slot < party.size():
			presenter.select_actor(party[slot].uid)
	if event.keycode == KEY_BACKSPACE and not _targeting:
		_undo_order()
		get_viewport().set_input_as_handled()


func _undo_order() -> void:
	if not _targeting and presenter.undo_order():
		_close_command_menu()
		presenter.audio_dir.ui_cancel()
		_sync_orders()


func _release_orders() -> void:
	if presenter.reviewing and not presenter.is_paused():
		presenter.release_orders()
		_sync_orders()


func _sync_orders() -> void:
	var scheduler := presenter.engine.scheduler
	var locked := presenter.is_paused() or _targeting or _result_shown
	_undo.disabled = locked or not scheduler.has_orders()
	_execute.disabled = locked or not presenter.reviewing
	var queued := 0
	var active := 0
	var done := 0
	for a in scheduler.actions:
		match a.execution_state:
			"QUEUED","VALIDATED": queued += 1
			"PREPARING","EXECUTING","RECOVERING": active += 1
			"COMPLETED": done += 1
	var rate := "Paused" if presenter.is_paused() else "%s×" % str(snappedf(presenter.speed(),0.1)).trim_suffix(".0")
	_orders.text = "%s    Queued %d   Active %d   Done %d" % [rate, queued, active, done]


func _process(_delta: float) -> void:
	if presenter and presenter.engine and presenter.engine.scheduler:
		_sync_orders()
	if presenter == null or _result_shown or (_picker and _picker.visible):
		return
	if Input.is_action_just_pressed("battle_pause"):
		_on_top_button("pause")
		return
	if presenter.is_paused():
		return
	if presenter.engine.scheduler:
		if Input.is_action_just_pressed("battle_speed"):
			_on_top_button("speed")
			return
		if not _targeting and Input.is_action_just_pressed("battle_cancel") and presenter.engine.scheduler.has_orders():
			_undo_order()
			return
		if presenter.reviewing and Input.is_action_just_pressed("battle_execute"):
			_release_orders()
			return
	if _targeting:
		if Input.is_action_just_pressed("battle_cancel") or Input.is_key_pressed(KEY_BACKSPACE):
			_cancel_target()
		return
	if not _command_open:
		return
	if Input.is_action_just_pressed("ui_up"):
		_move_sel(-1)
	elif Input.is_action_just_pressed("ui_down"):
		_move_sel(1)
	elif Input.is_action_just_pressed("battle_execute") \
			or Input.is_action_just_pressed("ui_accept"):
		_confirm_command()
	elif Input.is_action_just_pressed("battle_attack"):
		# quick attack: index 0
		_select_and_confirm(0)
	elif Input.is_action_just_pressed("battle_abilities"):
		# jump to first ability row
		for i in range(_menu_items.size()):
			if str(_menu_items[i].get("kind", "")) == "ability":
				_sel = i
				_refresh_selection()
				break
	elif Input.is_action_just_pressed("battle_limit"):
		_try_limit()
	elif Input.is_action_just_pressed("battle_items") \
			or Input.is_action_just_pressed("battle_guard"):
		_flash_error("unsupported by engine")
	elif Input.is_action_just_pressed("battle_speed"):
		_on_top_button("speed")
	elif Input.is_action_just_pressed("battle_cancel"):
		presenter.audio_dir.ui_cancel()
		_sel = 0
		_refresh_selection()


func _try_limit() -> void:
	for i in range(_menu_items.size()):
		var it: Dictionary = _menu_items[i]
		if "limit" in str(it.get("label", "")).to_lower() \
				and bool(it.get("enabled", false)):
			_select_and_confirm(i)
			return
	_flash_error("no usable Limit Burst")


func _exit_tree() -> void:
	if presenter and presenter.audio_dir:
		var v2 = V2
		if v2 and v2.audio:
			v2.audio.stop_bgm()
