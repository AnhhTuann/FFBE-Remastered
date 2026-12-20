extends SceneTree
## V2.12D.5.1 regression: command/target preservation through REAL
## input events (not direct handler calls).
##
## Drives the actual BattleScreen:
##   1. keyboard ui_down + ui_accept selects the "Test Slash" ability
##   2. battle_cancel during targeting returns to the command menu
##   3. reselect + real mouse click on an enemy actor submits the
##      SAME ability against the CLICKED target uid
##   4. invalid target uids are rejected explicitly
##
## Run: godot --headless --path game -s res://v2/tests/battle_input_smoke.gd

const ENGINE_FIXTURE := "res://v2/tests/fixtures/combat_engine"
const SCEN_DIR := "res://v2/tests/fixtures/battle_scenarios"
const ABILITY_ID := "ability:GL:900001@base"

var _failures := 0
var _checks := 0
var screen


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, name: String) -> void:
	_checks += 1
	if cond:
		print("PASS  %s" % name)
	else:
		_failures += 1
		printerr("FAIL  %s" % name)


func _press(action: String) -> void:
	var dn := InputEventAction.new()
	dn.action = action
	dn.pressed = true
	Input.parse_input_event(dn)


func _release(action: String) -> void:
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	Input.parse_input_event(up)


func _tap(action: String) -> void:
	_press(action)
	await process_frame
	await process_frame
	_release(action)
	await process_frame
	await process_frame


func _click_at(gp: Vector2) -> void:
	var mv := InputEventMouseMotion.new()
	mv.position = gp
	mv.global_position = gp
	Input.parse_input_event(mv)
	await process_frame
	var dn := InputEventMouseButton.new()
	dn.button_index = MOUSE_BUTTON_LEFT
	dn.pressed = true
	dn.position = gp
	dn.global_position = gp
	Input.parse_input_event(dn)
	await process_frame
	var up := dn.duplicate() as InputEventMouseButton
	up.pressed = false
	Input.parse_input_event(up)
	await process_frame
	await process_frame


func _wait_for(cond: Callable, frames := 900) -> bool:
	for i in frames:
		if i % 300 == 0:
			print("wait i=%d cond=%s" % [i, str(cond.call())])
		if cond.call():
			return true
		await process_frame
	return false


func _run() -> void:
	await process_frame
	# headless windows default to 64x64 — GUI mouse picking is clipped to
	# the window rect, so real clicks need a realistic desktop size first.
	root.size = Vector2i(1280, 720)
	root.content_scale_size = Vector2i(1280, 720)
	await process_frame
	var sc := V2BattleScenario.load(
		ProjectSettings.globalize_path(SCEN_DIR) \
			.path_join("synthetic_multi.json"))
	sc.data.commands = []   # force interactive command input
	var ad := V2CombatDataAdapter.new(
		ProjectSettings.globalize_path(ENGINE_FIXTURE))
	screen = load("res://v2/screens/battle_screen.gd").new()
	root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen._adapter = ad
	screen._start_scenario(sc)
	_check(screen.presenter != null, "screen initialized")
	var p: V2BattlePresenter = screen.presenter

	# --- wait for the first command prompt -------------------------
	var got_menu := await _wait_for(func():
		return screen._command_open, 1200)
	_check(got_menu, "command menu opened via engine prompt")
	if not got_menu:
		_finish()
		return
	# menu must be visible AND on top of the presenter (P0-02)
	_check(screen._cmd_panel.visible \
		and screen._cmd_panel.is_visible_in_tree(),
		"command panel visible in tree")
	_check(screen._cmd_panel.get_index() > p.get_index(),
		"command panel draws above presenter")

	# locate the Test Slash row
	var slash_idx := -1
	for i in range(screen._menu_items.size()):
		var it: Dictionary = screen._menu_items[i]
		if str(it.get("ability_id", "")) == ABILITY_ID:
			slash_idx = i
	_check(slash_idx >= 0, "Test Slash present in command menu")
	if slash_idx < 0:
		_finish()
		return

	var actor_uid := int(p._awaiting_uid)
	_check(actor_uid >= 0, "awaiting actor known")

	# --- cycle 1: keyboard select ability -> targeting -> CANCEL ---
	# move selection onto the ability row with real key input —
	# _move_sel skips disabled rows, so step until the index lands
	var sel_ok := false
	for _t in range(screen._menu_items.size() * 2):
		if int(screen._sel) == slash_idx:
			sel_ok = true
			break
		await _tap("ui_down")
	_check(sel_ok, "ui_down moved selection to Test Slash")
	await _tap("ui_accept")
	var got_target := await _wait_for(func():
		return screen._targeting, 300)
	_check(got_target, "target panel opened after ui_accept")
	_check(str(p._pending_cmd.get("ability_id", "")) == ABILITY_ID,
		"pending command preserved: %s" % str(p._pending_cmd))
	# invalid target rejected explicitly at presenter level
	var bad: Dictionary = p.pick_target(99999)
	_check(not bool(bad.get("ok", true)),
		"invalid target rejected: %s" % str(bad))
	_check(screen._targeting, "still targeting after invalid pick")
	# cancel returns to command menu (reselect path)
	await _tap("battle_cancel")
	_check(not screen._targeting, "battle_cancel left targeting")
	var back_menu := await _wait_for(func():
		return screen._command_open, 300)
	_check(back_menu, "command menu reopened after cancel")
	_check(screen._sel == slash_idx, "cancel retains the selected ability")
	await _tap("battle_pause")
	_check(p.is_paused() and screen._cmd_list.get_child(0).disabled, "pause locks commands")
	await _tap("battle_pause")
	_check(not p.is_paused() and not screen._cmd_list.get_child(0).disabled, "resume restores commands")

	# --- cycle 2: reselect via real input, click actor with mouse --
	sel_ok = false
	for _t in range(screen._menu_items.size() * 2):
		if int(screen._sel) == slash_idx:
			sel_ok = true
			break
		await _tap("ui_down")
	_check(sel_ok, "ui_down re-selected Test Slash")
	await _tap("ui_accept")
	got_target = await _wait_for(func():
		return screen._targeting, 300)
	_check(got_target, "target panel reopened after reselect")
	_check(str(p._pending_cmd.get("ability_id", "")) == ABILITY_ID,
		"pending command preserved after reselect")

	# choose a candidate enemy whose view center is not covered by
	# the target panel, then click it with a real mouse button
	var pick_uid := -1
	var pick_pt := Vector2.ZERO
	var tp_rect: Rect2 = screen._target_panel.get_global_rect()
	for tuid in screen._target_candidates:
		var v: V2BattleActorView = p._views.get(int(tuid), null)
		if v == null:
			continue
		var c: Vector2 = v.sprite_box.get_global_rect().get_center()
		if not tp_rect.has_point(c):
			pick_uid = int(tuid)
			pick_pt = c
			break
	_check(pick_uid >= 0, "found clickable enemy actor")
	if pick_uid < 0:
		_finish()
		return
	await _click_at(pick_pt)
	_check(screen._cmd_panel.visible and screen._cmd_list.get_child(0).disabled,
		"execution retains disabled commands")
	var count := p.state.events.size()
	screen._confirm_command()
	_check(count == p.state.events.size(), "repeated confirm ignored")
	_check(not screen._targeting and not screen._target_panel.visible, "actor click closes picker")

	# the submitted command must be Test Slash on the clicked uid
	var seen := {"ability": "", "target": -1}
	var deadline := 0
	while deadline < 1200:
		await process_frame
		deadline += 1
		for ev in p.state.events:
			if str(ev.get("type", "")) == "action_start" \
					and int(ev.get("data", {}).get("actor", -1)) == actor_uid:
				seen["ability"] = str(ev["data"].get("ability_id", ""))
			if str(ev.get("type", "")) == "hit":
				var d: Dictionary = ev.get("data", {})
				if int(d.get("actor", -1)) == actor_uid:
					seen["target"] = int(d.get("target", -1))
		if seen["ability"] != "" and seen["target"] >= 0:
			break
	_check(seen["ability"] == ABILITY_ID,
		"executed ability is Test Slash (got %s)" % seen["ability"])
	_check(seen["target"] == pick_uid,
		"executed target is clicked uid %d (got %d)"
		% [pick_uid, seen["target"]])
	_finish()


func _finish() -> void:
	# QA_MOVIE_TAIL=<seconds> holds the final frame for recordings.
	var tail := OS.get_environment("QA_MOVIE_TAIL")
	if tail != "":
		await create_timer(float(tail)).timeout
	print("----")
	print("battle_input_smoke: %d checks, %d failures"
		% [_checks, _failures])
	quit(1 if _failures > 0 else 0)
