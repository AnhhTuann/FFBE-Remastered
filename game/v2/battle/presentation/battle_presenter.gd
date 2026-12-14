class_name V2BattlePresenter
extends Control
## Battle presentation adapter (V2.12D).
##
## Drives one interactive battle end-to-end on top of V2BattleEngine's
## step-wise API (enable_interactive/step/submit_command):
##   - builds actor views (V2AnimView sprites), HP/MP bars, status
##     chips, battle log and target highlighting
##   - queues typed engine events and plays them back with action-level
##     pacing (per-frame animation->audio sync is UNVERIFIED upstream)
##   - routes semantic events to V2BattleAudioDirector
##   - never computes combat outcomes — reads engine state only
##
## Signals for the surrounding scene shell / command UI:
##   command_needed(unit_uid)              — show command menu
##   target_needed(unit_uid, candidates)   — show target picker
##   battle_finished(result, state)        — "victory"/"defeat"/"aborted"
##   phase_changed(phase)
##   message(text)                         — log line for external UI

signal command_needed(unit_uid: int)
signal target_needed(unit_uid: int, candidates: Array)
signal battle_finished(result: String, state)
signal phase_changed(phase: String)
signal message(text: String)

const EVENT_DELAY := 0.55        # seconds per queued event (speed-scaled)
const HIT_SETTLE := 0.28         # pause between swing and impact feedback

var engine: V2BattleEngine = null
var state: V2BattleState = null
var audio_dir: V2BattleAudioDirector = null
var adapter: V2CombatDataAdapter = null

var _views := {}                 # uid -> V2BattleActorView
var _queue: Array = []           # unplayed engine events
var _event_cursor := 0           # next state.events index to enqueue
var _awaiting_uid := -1          # unit waiting for UI command
var _pending_cmd := {}           # staged {type, ability_id}
var _prompted_uid := -1          # uid already prompted (dedup)
var _resolution_active := false
var _paused := false
var _speed := 1.0
var _finished := false
var _log_lines: Array[String] = []
var _event_timer := 0.0

var bg_rect: TextureRect = null
var ally_row: HBoxContainer = null
var enemy_row: HBoxContainer = null
var log_label: Label = null
var turn_label: Label = null


func _init(p_adapter: V2CombatDataAdapter = null) -> void:
	adapter = p_adapter
	audio_dir = V2BattleAudioDirector.new()


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_layout()


func _build_layout() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	bg_rect = TextureRect.new()
	# Custom layout in _layout_bg(): cover-fit preserving aspect ratio,
	# bottom-aligned so the ground plane stays visible (FFBE battle
	# compositions anchor actors near the bottom). Never stretched.
	bg_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg_rect.stretch_mode = TextureRect.STRETCH_SCALE
	bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg_rect)

	var scrim := ColorRect.new()
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.05, 0.02, 0.03, 0.35)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(scrim)

	ally_row = HBoxContainer.new()
	ally_row.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	ally_row.offset_left = -460
	ally_row.offset_right = 460
	ally_row.offset_top = -300
	ally_row.offset_bottom = -60
	ally_row.alignment = BoxContainer.ALIGNMENT_CENTER
	ally_row.add_theme_constant_override("separation", 26)
	root.add_child(ally_row)

	enemy_row = HBoxContainer.new()
	enemy_row.set_anchors_preset(Control.PRESET_CENTER_TOP)
	enemy_row.offset_left = -460
	enemy_row.offset_right = 460
	enemy_row.offset_top = 150
	enemy_row.offset_bottom = 390
	enemy_row.alignment = BoxContainer.ALIGNMENT_CENTER
	enemy_row.add_theme_constant_override("separation", 26)
	root.add_child(enemy_row)

	turn_label = Label.new()
	turn_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	turn_label.offset_left = -140
	turn_label.offset_right = -16
	turn_label.offset_top = 12
	turn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	turn_label.add_theme_font_size_override("font_size", 16)
	turn_label.add_theme_color_override("font_color",
		CrimsonTheme.TEXT)
	root.add_child(turn_label)

	log_label = Label.new()
	log_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	log_label.offset_left = 16
	log_label.offset_top = -190
	log_label.offset_right = 620
	log_label.offset_bottom = -16
	log_label.add_theme_font_size_override("font_size", 14)
	log_label.add_theme_color_override("font_color", CrimsonTheme.TEXT)
	log_label.add_theme_color_override("font_shadow_color",
		Color(0, 0, 0, 0.9))
	log_label.add_theme_constant_override("shadow_offset_x", 1)
	log_label.add_theme_constant_override("shadow_offset_y", 1)
	log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(log_label)


# ------------------------------------------------------------------
# Battle lifecycle
# ------------------------------------------------------------------

## Start an interactive battle. `scenario` is a loaded
## V2BattleScenario (schema ffbe-battle-scenario/1).
## `bg_override` (optional) forces a specific battle_bg stem/key —
## used by dev/QA tooling; otherwise the scenario's "battle_bg"
## field or the catalog default applies.
func start_battle(scenario: V2BattleScenario,
		bg_override := "") -> bool:
	if adapter == null:
		adapter = V2CombatDataAdapter.new()
	if not adapter.is_ready():
		push_error("V2BattlePresenter: combat adapter not ready: %s"
			% str(adapter.diagnostics))
		return false
	engine = V2BattleEngine.new(adapter)
	engine.enable_interactive(true)
	state = engine.setup(scenario)
	if state == null:
		push_error("V2BattlePresenter: setup failed: %s"
			% str(engine.diagnostics()))
		return false

	audio_dir.reset_battle()
	_queue.clear()
	_event_cursor = state.events.size()   # skip battle_start setup bulk
	_views.clear()
	_awaiting_uid = -1
	_pending_cmd.clear()
	_prompted_uid = -1
	_resolution_active = false
	_finished = false
	_paused = false
	_speed = 1.0
	_log_lines.clear()
	_event_timer = 0.0

	# enqueue the battle_start event itself for BGM + log
	_queue.append(state.events[0] if state.events.size() > 0 else {})
	_event_cursor = state.events.size()

	var bg_pref := bg_override if bg_override != "" \
		else scenario.battle_bg()
	var bg := V2BattleAssets.battle_bg_path(bg_pref)
	if bg != "":
		bg_rect.texture = _load_texture(bg)
		bg_rect.tooltip_text = bg.get_file()
		_layout_bg()

	for row in [ally_row, enemy_row]:
		for c in row.get_children():
			c.queue_free()
	for u in state.units:
		var clip_dir := V2BattleAssets.clip_dir_for(
			u.unit_id if u.unit_id != "" else u.form_id,
			"enemy" if u.is_enemy else "unitform")
		var view := V2BattleActorView.new()
		view.actor_clicked.connect(_on_actor_clicked)
		(row_for(u)).add_child(view)
		view.setup(u, clip_dir,
			V2BattleAssets.is_real_ffbe_clip_dir(clip_dir))
		_views[u.uid] = view

	turn_label.text = "Turn %d" % state.turn_number
	phase_changed.emit("command")
	return true


func row_for(unit) -> HBoxContainer:
	return enemy_row if unit.is_enemy else ally_row


## Load a texture from an absolute path outside res:// (local cache
## assets are not importable resources). Tolerates mislabeled
## extensions (some "*.png" battle_bg files are JPEG data).
static func _load_texture(path: String) -> Texture2D:
	var img := V2BattleAssets.load_image_flexible(path)
	if img == null:
		return null
	return ImageTexture.create_from_image(img)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout_bg()


## Cover-fit the background preserving aspect ratio, anchored to the
## bottom edge (ground plane). Portrait FFBE backgrounds (~960x1024)
## crop the sky on wide viewports — intentional, documented; the
## gameplay area is the lower portion. Horizontal overflow is centered.
func _layout_bg() -> void:
	if bg_rect == null or bg_rect.texture == null or size.x <= 0.0 \
			or size.y <= 0.0:
		return
	var ts := bg_rect.texture.get_size()
	if ts.x <= 0.0 or ts.y <= 0.0:
		return
	var s := maxf(size.x / ts.x, size.y / ts.y)
	var dw := ts.x * s
	var dh := ts.y * s
	bg_rect.offset_left = (size.x - dw) * 0.5
	bg_rect.offset_right = bg_rect.offset_left + dw
	bg_rect.offset_top = size.y - dh
	bg_rect.offset_bottom = size.y


func _process(delta: float) -> void:
	if engine == null or state == null or _finished or _paused:
		return
	if _resolution_active or not _queue.is_empty():
		_drain_queue(delta)
		return
	if _awaiting_uid >= 0:
		return   # waiting for the player to pick a command/target
	# ask engine for the next atomic step
	var r: Dictionary = engine.step()
	match str(r.get("status", "")):
		"need_command":
			_awaiting_uid = int(r.get("actor", -1))
			_drain_new_events()
			if not _queue.is_empty():
				_resolution_active = true
			else:
				_prompt_command(_awaiting_uid)
		"acted", "turn_end":
			_drain_new_events()
			_resolution_active = true
		"done":
			_drain_new_events()
			_resolution_active = true
			# finish only after the queue fully drains
			if _queue.is_empty():
				_finish()


## Enqueue engine events emitted since the last drain.
func _drain_new_events() -> void:
	var total: int = state.events.size()
	for i in range(_event_cursor, total):
		_queue.append(state.events[i])
	_event_cursor = total


func _drain_queue(delta: float) -> void:
	_event_timer -= delta * maxf(_speed, 0.01)
	if _event_timer > 0.0:
		return
	if _queue.is_empty():
		_resolution_active = false
		# prompt the waiting actor once prior events have played
		if _awaiting_uid >= 0:
			_prompt_command(_awaiting_uid)
		# battle may have finished while draining
		if state.result != V2BattleState.RESULT_ONGOING:
			_finish()
		return
	var ev: Dictionary = _queue.pop_front()
	if ev.is_empty():
		_event_timer = 0.0
		return
	_play_event(ev)
	_event_timer = EVENT_DELAY / maxf(_speed, 0.01)


func _prompt_command(uid: int) -> void:
	if uid < 0 or uid == _prompted_uid:
		return
	_prompted_uid = uid
	phase_changed.emit("command")
	command_needed.emit(uid)


# ------------------------------------------------------------------
# Player command API (used by the command UI)
# ------------------------------------------------------------------

## Menu data for the awaiting actor (or any ally uid).
func command_options_for(uid: int) -> Dictionary:
	return engine.command_options(uid) if engine else {}


## Preview targets for a staged command.
func preview_targets(uid: int, cmd_type: String,
		ability_id := "") -> Dictionary:
	if engine == null or state == null:
		return {}
	var u := state.unit_by_uid(uid)
	if u == null:
		return {}
	var cmd := {"type": cmd_type}
	if cmd_type == "ability":
		cmd["ability_id"] = ability_id
	return engine.command_targets(u, cmd)


## Submit a player command. Returns engine result {ok, reason?}.
## When the command needs a target and none is given, the presenter
## stages it and emits target_needed instead.
func issue_command(uid: int, cmd_type: String,
		ability_id := "", target_uid := -1) -> Dictionary:
	if engine == null or _awaiting_uid < 0:
		return {"ok": false, "reason": "no actor awaiting command"}
	if uid != _awaiting_uid:
		return {"ok": false, "reason": "not the acting unit"}
	var cmd := {"type": cmd_type}
	if cmd_type == "ability":
		cmd["ability_id"] = ability_id
	# preview whether this command needs an explicit target pick
	var prev := preview_targets(uid, cmd_type, ability_id)
	if bool(prev.get("needs_target", false)) and target_uid < 0:
		_pending_cmd = cmd
		_show_target_highlights(prev.get("candidates", []))
		target_needed.emit(uid, prev.get("candidates", []))
		return {"ok": false, "reason": "target_required",
			"candidates": prev.get("candidates", [])}
	if target_uid >= 0:
		cmd["target_uid"] = target_uid
	var res: Dictionary = engine.submit_command(cmd)
	if res.get("ok", false):
		_awaiting_uid = -1
		_prompted_uid = -1
		_pending_cmd.clear()
		_clear_highlights()
		_resolution_active = true
		_drain_new_events()
	return res


## Player picked a target (UI list or actor click).
func pick_target(target_uid: int) -> Dictionary:
	if _pending_cmd.is_empty():
		return {"ok": false, "reason": "no pending command"}
	_pending_cmd["target_uid"] = target_uid
	var cmd := _pending_cmd
	_pending_cmd.clear()
	_clear_highlights()
	var res: Dictionary = engine.submit_command(cmd)
	if res.get("ok", false):
		_awaiting_uid = -1
		_prompted_uid = -1
		_resolution_active = true
		_drain_new_events()
	return res


## Cancel target selection; returns to command menu.
func cancel_targeting() -> void:
	_pending_cmd.clear()
	_clear_highlights()


func _on_actor_clicked(uid: int) -> void:
	if not _pending_cmd.is_empty() and uid in \
			_pending_cmd.get("_candidates", []):
		pick_target(uid)


func _show_target_highlights(candidates: Array) -> void:
	_pending_cmd["_candidates"] = candidates
	for uid in candidates:
		var v := _actor_for(uid)
		if v:
			v.set_highlight(true)


func _clear_highlights() -> void:
	for v in _views.values():
		v.set_highlight(false)


func _actor_for(uid) -> V2BattleActorView:
	return _views.get(int(uid), null)


# ------------------------------------------------------------------
# Event playback
# ------------------------------------------------------------------

func _play_event(ev: Dictionary) -> void:
	var t := str(ev.get("type", ""))
	var d: Dictionary = ev.get("data", {})
	audio_dir.handle_event(ev)
	match t:
		"battle_start":
			_log("Battle start — %s" % str(
				d.get("scenario", {}).get("name", "")))
		"turn_start":
			turn_label.text = "Turn %d" % int(d.get("turn", 0)) \
				if d.has("turn") else turn_label.text
			_refresh_all_bars()
		"action_start":
			_on_action_start(d)
		"hit":
			_on_hit(d)
		"damage":
			_on_damage(d)
		"heal":
			_on_heal(d)
		"mp":
			_on_mp(d)
		"buff":
			_on_buff(d)
		"status_applied":
			_on_status_applied(d)
		"status_cured", "effect_removed", "effect_expired", \
		"modifier_cleared":
			_on_effect_cleared(d)
		"status_resisted", "effect_resisted", "status_refreshed":
			_on_effect_resisted(d)
		"status_damage":
			_on_status_damage(d)
		"status_death", "unit_defeat":
			_on_unit_defeat(d)
		"barrier_absorb":
			_on_barrier_absorb(d)
		"regeneration":
			_float(d.get("target", -1),
				"+%d" % int(d.get("amount", 0)), CrimsonTheme.SUCCESS)
		"mp_regen":
			_float(d.get("target", -1),
				"MP +%d" % int(d.get("amount", 0)),
				CrimsonTheme.MP)
		"effect_applied", "modifier_applied", "gauge_change", \
		"effect_dispelled":
			_refresh_target(d.get("target", d.get("actor", -1)))
		"unsupported_action":
			_log("Unsupported: %s (%s)" % [
				str(d.get("name", d.get("ability_id", "?"))),
				", ".join(d.get("unsupported", []))])
		"action_rejected":
			_log("Rejected: %s" % str(d.get("reason", "")))
		"status_blocked":
			_log("%s cannot act (%s)" % [
				str(d.get("name", "?")), str(d.get("reason", ""))])
		"chain":
			_log("Chain x%d" % int(d.get("count", 1)))
		"victory":
			_log("Victory! %s" % str(d.get("reason", "")))
		"defeat":
			_log("Defeat… %s" % str(d.get("reason", "")))
		"battle_aborted":
			_log("Battle aborted: %s" % str(d.get("reason", "")))
		"action_end":
			var av := _actor_for(d.get("actor", -1))
			if av and av.is_anim_playing():
				pass   # V2AnimView auto-returns one-shots to idle
		_:
			pass
	_refresh_bars_for(d)


func _on_action_start(d: Dictionary) -> void:
	var v := _actor_for(d.get("actor", -1))
	if v == null:
		return
	_log("%s — %s" % [str(d.get("name", "?")),
		str(d.get("ability_name", "Attack"))])
	var kind := str(d.get("kind", "attack"))
	var family := str(d.get("family", "physical"))
	var aname := str(d.get("ability_name", "")).to_lower()
	var sem := "attack"
	if kind == "ability":
		if "limit" in aname:
			sem = "limit"
		elif family == "magic":
			sem = "magic"
		else:
			sem = "attack"
	_play_action_anim(v, sem)


func _play_action_anim(v: V2BattleActorView, sem: String) -> void:
	## Try baked clip first; on "" fall back to engine-driven motion.
	var clip := v.play_state(sem)
	if clip != "":
		return
	# semantic fallback chain inside the view already covers atk/magic
	if sem == "limit":
		clip = v.play_state("attack")
	if clip == "" and sem != "attack":
		clip = v.play_state("attack")
	if clip == "":
		# no attack/magic clip at all (e.g. idle-only enemies):
		# engine-driven approach + return, still plays impact timing
		v.lunge(1.0 if v.side == "ally" else -1.0)


func _on_hit(d: Dictionary) -> void:
	## Impact moment for one hit of a (possibly multi-hit) action.
	var target := _actor_for(d.get("target", -1))
	if target:
		target.flash()


func _on_damage(d: Dictionary) -> void:
	var v := _actor_for(d.get("target", -1))
	if v == null:
		return
	var u := state.unit_by_uid(int(d.get("target", -1)))
	if u:
		v.set_bars(u)
	v.float_text("%d" % int(d.get("amount", 0)),
		CrimsonTheme.ERROR, false)


func _on_heal(d: Dictionary) -> void:
	var v := _actor_for(d.get("target", -1))
	if v == null:
		return
	var u := state.unit_by_uid(int(d.get("target", -1)))
	if u:
		v.set_bars(u)
	v.float_text("+%d" % int(d.get("amount", 0)),
		CrimsonTheme.SUCCESS)
	v.refresh_effects(_effect_summary(u))


func _on_mp(d: Dictionary) -> void:
	var uid := int(d.get("target", d.get("actor", -1)))
	var v := _actor_for(uid)
	var u := state.unit_by_uid(uid) if state else null
	if v and u:
		v.set_bars(u)
	if int(d.get("cost", 0)) > 0:
		var caster := _actor_for(d.get("actor", -1))
		if caster:
			caster.float_text("MP -%d" % int(d["cost"]),
				CrimsonTheme.MP)


func _on_buff(d: Dictionary) -> void:
	var v := _actor_for(d.get("target", -1))
	if v:
		var u := state.unit_by_uid(int(d.get("target", -1))) \
			if state else null
		v.refresh_effects(_effect_summary(u))
		var pct := float(d.get("pct", 0))
		var stat := str(d.get("stat", ""))
		if pct != 0.0:
			v.float_text("%s %s%d%%" % [
				"▼" if pct < 0 else "▲", stat.to_upper(),
				int(absf(pct))],
				CrimsonTheme.ERROR if pct < 0
				else CrimsonTheme.SUCCESS)


func _on_status_applied(d: Dictionary) -> void:
	var v := _actor_for(d.get("target", -1))
	if v:
		var u := state.unit_by_uid(int(d.get("target", -1))) \
			if state else null
		v.refresh_effects(_effect_summary(u))
		v.float_text(str(d.get("status", "?")).to_upper(),
			CrimsonTheme.WARNING, true)


func _on_effect_cleared(d: Dictionary) -> void:
	var v := _actor_for(d.get("target", -1))
	if v:
		var u := state.unit_by_uid(int(d.get("target", -1))) \
			if state else null
		v.refresh_effects(_effect_summary(u))


func _on_effect_resisted(d: Dictionary) -> void:
	var v := _actor_for(d.get("target", -1))
	if v:
		v.float_text("RESIST", CrimsonTheme.TEXT)


func _on_status_damage(d: Dictionary) -> void:
	var v := _actor_for(d.get("target", -1))
	if v == null:
		return
	var u := state.unit_by_uid(int(d.get("target", -1)))
	if u:
		v.set_bars(u)
	v.float_text("-%d" % int(d.get("damage", 0)),
		Color(0.6, 0.9, 0.4))


func _on_unit_defeat(d: Dictionary) -> void:
	var uid := int(d.get("unit", d.get("target", -1)))
	var v := _actor_for(uid)
	var u := state.unit_by_uid(uid) if state else null
	if v == null:
		return
	if u:
		v.set_bars(u)
		v.refresh_effects(_effect_summary(u))
	var clip := v.play_state("dying")
	if clip == "":
		clip = v.play_state("dead")
	if clip == "":
		_corpse_fallback(v)
	_log("%s is defeated" % str(d.get("name", "?")))


func _corpse_fallback(v: V2BattleActorView) -> void:
	## No death clip baked (e.g. idle-only enemies): dim + tip over.
	var tw := v.create_tween()
	tw.tween_property(v, "modulate", Color(0.45, 0.4, 0.4), 0.6)
	tw.parallel().tween_property(v, "rotation", 0.35, 0.6) \
		.set_trans(Tween.TRANS_QUAD)


func _on_barrier_absorb(d: Dictionary) -> void:
	var v := _actor_for(d.get("target", -1))
	if v:
		v.float_text("BLOCK -%d" % int(d.get("absorbed", 0)),
			CrimsonTheme.ELEMENT)
		var u := state.unit_by_uid(int(d.get("target", -1))) \
			if state else null
		v.refresh_effects(_effect_summary(u))


func _float(uid, text: String, color: Color) -> void:
	var v := _actor_for(uid)
	if v:
		v.float_text(text, color)


func _refresh_target(uid) -> void:
	var v := _actor_for(uid)
	var u := state.unit_by_uid(int(uid)) if state else null
	if v and u:
		v.set_bars(u)
		v.refresh_effects(_effect_summary(u))


func _refresh_bars_for(d: Dictionary) -> void:
	_refresh_target(d.get("target", -1))
	_refresh_target(d.get("actor", -1))
	_refresh_target(d.get("unit", -1))


func _refresh_all_bars() -> void:
	if state == null:
		return
	for u in state.units:
		var v := _actor_for(u.uid)
		if v:
			v.set_bars(u)
			v.refresh_effects(_effect_summary(u))


## Read-only projection of engine effect state for UI chips.
## Values come straight from V2BattleUnit — never recomputed.
func _effect_summary(unit) -> Dictionary:
	var out := {"statuses": [], "buffs": [], "barrier": 0}
	if unit == null:
		return out
	# V2.12C effect instances
	for e in unit.active_effects:
		if not e.is_active():
			continue
		var cat := str(e.category)
		var glyph := "•"
		var col_kind := "status"
		match cat:
			V2EffectRegistry.CATEGORY_STATUS:
				glyph = _status_glyph(e)
			V2EffectRegistry.CATEGORY_BUFF, \
			V2EffectRegistry.CATEGORY_STAT_MOD, \
			V2EffectRegistry.CATEGORY_ELEMENTAL:
				glyph = "▲"
				col_kind = "buff"
			V2EffectRegistry.CATEGORY_DEBUFF:
				glyph = "▼"
				col_kind = "debuff"
			V2EffectRegistry.CATEGORY_ADVANCED:
				glyph = "✚"
				col_kind = "buff"
			_:
				continue
		out["statuses"].append({
			"name": _effect_label(e),
			"turns": int(e.remaining_turns),
			"glyph": glyph, "kind": col_kind})
	# V2.12B stat buffs + barriers (unit.buffs)
	for stat in unit.buffs.keys():
		var s := str(stat)
		for b in unit.buffs[stat]:
			if int(b.get("turns", 0)) <= 0:
				continue
			if s.begins_with("barrier_"):
				out["barrier"] = int(out["barrier"]) \
					+ int(b.get("flat", 0))
				continue
			var pct := float(b.get("pct", 0))
			out["buffs"].append({
				"label": "%s %s%d%%" % [
					"▼" if pct < 0 else "▲",
					s.to_upper().left(4), int(absf(pct))],
				"turns": int(b.get("turns", 0)),
				"debuff": pct < 0,
				"glyph": "▼" if pct < 0 else "▲"})
	return out


func _status_glyph(e) -> String:
	var sem := " ".join(e.semantics).to_lower()
	for pair in [["poison", "☠"], ["blind", "◐"], ["sleep", "z"],
			["paralysis", "⚡"], ["confusion", "?"],
			["petrif", "▣"], ["stop", "■"], ["doom", "✝"]]:
		if str(pair[0]) in sem:
			return str(pair[1])
	return "✚"


func _effect_label(e) -> String:
	var sem := " ".join(e.semantics)
	if sem != "":
		return sem.left(18)
	return str(e.opcode_key).left(18)


func _log(text: String) -> void:
	_log_lines.append(text)
	if _log_lines.size() > 6:
		_log_lines.pop_front()
	if log_label:
		log_label.text = "\n".join(_log_lines)
	message.emit(text)


# ------------------------------------------------------------------
# Battle end / controls
# ------------------------------------------------------------------

func _finish() -> void:
	if _finished or state == null:
		return
	_finished = true
	var res := str(state.result)
	if res == V2BattleState.RESULT_VICTORY:
		for u in state.units:
			if u.alive and u.side == V2BattleUnit.SIDE_ALLY:
				var v := _actor_for(u.uid)
				if v:
					v.play_state("victory")
	elif res == V2BattleState.RESULT_DEFEAT:
		for u in state.units:
			if u.alive and u.side == V2BattleUnit.SIDE_ENEMY:
				var v := _actor_for(u.uid)
				if v:
					v.play_state("victory")
	phase_changed.emit("done")
	battle_finished.emit(res, state)


func battle_result() -> String:
	return str(state.result) if state else "ongoing"


## True once the engine finished AND all queued events played out.
func is_battle_finished() -> bool:
	return _finished


func toggle_pause() -> void:
	_paused = not _paused


func set_speed(mult: float) -> void:
	_speed = mult


func speed() -> float:
	return _speed


func is_paused() -> bool:
	return _paused


func audio_report() -> Dictionary:
	return {
		"stats": audio_dir.stats.duplicate(),
		"missing": audio_dir.missing_report(),
	}
