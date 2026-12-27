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
signal target_confirmed
signal phase_changed(phase: String)
signal presented(event: Dictionary)
signal message(text: String)

const EVENT_DELAY := 0.55        # seconds per queued event (speed-scaled)
const HIT_SETTLE := 0.28         # pause between swing and impact feedback

# Normalized side bands leave the middle clear for attack motion.
# Only idle geometry participates in the projection, never transient FX.
const ALLY_X0 := 0.55            # ally (player party) region: 55% .. 94.5%
const ALLY_X1 := 0.945           #   RIGHT side — original FFBE layout
const ENEMY_X0 := 0.02           # give oversized enemies room on the left
const ENEMY_X1 := 0.535          #   LEFT side — enemies face right
const UNIT_H_FRAC := 0.42        # median-unit idle height / viewport
const REF_SRC_H := 71.0
const ROW_GAP_PX := 6.0
const SLOT_GAP := 10.0
const MIN_TOP_PX := 8.0          # actor views must stay on screen
const MIN_READABLE_SCALE := 0.75 # px/src below this -> infeasible warn

var engine: V2BattleEngine = null
var state: V2BattleState = null
var audio_dir: V2BattleAudioDirector = null
var adapter: V2CombatDataAdapter = null

var _views := {}                 # uid -> V2BattleActorView
var _queue: Array = []           # unplayed engine events
var review_enabled := false
var reviewing := false
var _tick_budget := 0.0
var _event_cursor := 0           # next state.events index to enqueue
var _awaiting_uid := -1          # unit waiting for UI command
var _pending_cmd := {}           # staged {type, ability_id}
var _pending_candidates: Array = []  # valid target uids for _pending_cmd
var _prompted_uid := -1          # uid already prompted (dedup)
var _defeated_uids := {}         # uid -> true once defeat presented
# Rear count, then front order. Zero rear uses a single diagonal stack.
const PRESETS := {
	"dual":{"rear":0, "min":2, "max":3},
	"column":{"rear":1, "min":4, "max":4},
	"dense":{"rear":2, "min":4, "max":5},
	"mixed":{"rear":1, "min":4, "max":4}
}
var formation_override := ""
var formation_info := {}         # per-side scale/rows diagnostics
var _resolution_active := false
var _paused := false
var _speed := 1.0
var _finished := false
## V2.12D.4 QA hook: seconds after battle start at which the BGM bus
## is muted (-1 = never). Used by demo recordings to demonstrate
## BGM/SFX isolation; does not affect simulation.
var bgm_mute_at := -1.0
var _bgm_muted := false
var _battle_t := 0.0
var _log_lines: Array[String] = []
var _event_timer := 0.0

var bg_rect: TextureRect = null
var vfx = preload("../vfx/director.gd").new()
var actor_layer: Control = null
var log_label: Label = null
var turn_label: Label = null
var boss_panel: PanelContainer = null
var boss_name: Label = null
var boss_bar: ProgressBar = null

var _action_sem := {}            # uid -> semantic anim of running action
var _clip_ref_h := {}            # clip_dir -> reference source height
var _clip_extent := {}           # clip_dir -> Vector2(left,right) px
var _fallback_src_h := REF_SRC_H # median measurable height (fallback)
var facing_overrides: Dictionary = {}



func _init(p_adapter: V2CombatDataAdapter = null) -> void:
	adapter = p_adapter
	audio_dir = V2BattleAudioDirector.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_layout()


func _build_layout() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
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
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.05, 0.02, 0.03, 0.28)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(scrim)

	actor_layer = Control.new()
	actor_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	actor_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(actor_layer)
	vfx.attach(root,actor_layer)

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

	# battle log: top-left sky band — clear of both armies and the
	# command/target panels (V2.12D.2 HUD de-overlap pass)
	log_label = Label.new()
	log_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	log_label.offset_left = 16
	log_label.offset_top = 10
	log_label.offset_right = 400
	log_label.offset_bottom = 70
	log_label.max_lines_visible = 3
	log_label.add_theme_font_size_override("font_size", 14)
	log_label.add_theme_color_override("font_color", CrimsonTheme.TEXT)
	log_label.add_theme_color_override("font_shadow_color",
		Color(0, 0, 0, 0.9))
	log_label.add_theme_constant_override("shadow_offset_x", 1)
	log_label.add_theme_constant_override("shadow_offset_y", 1)
	log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(log_label)

	# V2.12D.3: boss HP strip — over the enemy band, shown only for single-
	# enemy encounters (FFBE boss bar analogue). Values come from
	# V2BattleUnit via _refresh_boss_bar().
	boss_panel = PanelContainer.new()
	boss_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	boss_panel.anchor_left = (ENEMY_X0 + ENEMY_X1) * 0.5
	boss_panel.anchor_right = boss_panel.anchor_left
	boss_panel.offset_left = -220
	boss_panel.offset_right = 220
	boss_panel.offset_top = 12
	boss_panel.offset_bottom = 56
	boss_panel.visible = false
	boss_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bvb := VBoxContainer.new()
	bvb.add_theme_constant_override("separation", 2)
	boss_panel.add_child(bvb)
	boss_name = Label.new()
	boss_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boss_name.add_theme_font_size_override("font_size", 15)
	boss_name.add_theme_color_override("font_color", CrimsonTheme.TEXT)
	bvb.add_child(boss_name)
	boss_bar = ProgressBar.new()
	boss_bar.min_value = 0
	boss_bar.max_value = 100
	boss_bar.show_percentage = false
	boss_bar.custom_minimum_size = Vector2(0, 12)
	var bbg := StyleBoxFlat.new()
	bbg.bg_color = Color(0.05, 0.03, 0.04, 0.9)
	bbg.set_corner_radius_all(3)
	boss_bar.add_theme_stylebox_override("background", bbg)
	var bfill := StyleBoxFlat.new()
	bfill.bg_color = CrimsonTheme.HP
	bfill.set_corner_radius_all(3)
	boss_bar.add_theme_stylebox_override("fill", bfill)
	bvb.add_child(boss_bar)
	root.add_child(boss_panel)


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
	formation_override = str(scenario.data.get("formation", ""))
	state = engine.setup(scenario)
	if state == null:
		push_error("V2BattlePresenter: setup failed: %s"
			% str(engine.diagnostics()))
		return false

	vfx.reset()
	if bg_rect:
		refresh_emphasis()
	vfx.synthetic = str(scenario.data.get("id","")).begins_with("synthetic_")
	audio_dir.reset_battle()
	audio_dir.native_resolver = _native_for_uid
	_queue.clear()
	reviewing = false
	_tick_budget = 0.0
	actor_layer.process_mode = Node.PROCESS_MODE_INHERIT
	_event_cursor = state.events.size()   # skip battle_start setup bulk
	_action_sem.clear()
	for c in actor_layer.get_children():
		c.queue_free()
	_views.clear()
	_awaiting_uid = -1
	_pending_cmd.clear()
	_pending_candidates.clear()
	_prompted_uid = -1
	_defeated_uids.clear()
	formation_info.clear()
	_resolution_active = false
	_finished = false
	_paused = false
	_speed = 1.0
	_bgm_muted = false
	_battle_t = 0.0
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

	for u in state.units:
		var clip_dir := V2BattleAssets.clip_dir_for(
			u.unit_id if u.unit_id != "" else u.form_id,
			"enemy" if u.is_enemy else "unitform")
		if clip_dir == "":
			# V2.12D.4: missing sprite data must be diagnosable, not
			# silent — the labelled fallback plate is the visual cue
			push_warning("V2BattlePresenter: no sprite clips for %s (%s)"
				% [u.display_name, u.unit_id if u.unit_id != "" else u.form_id])
		var view := V2BattleActorView.new()
		view.actor_clicked.connect(_on_actor_clicked)
		actor_layer.add_child(view)
		if engine.scheduler:
			for child in view.get_children():
				if child != view.sprite_box and child != view.highlight:
					child.z_as_relative = false
					child.z_index = 5
		view.scheduled = engine.scheduler != null
		view.setup(u, clip_dir,
			V2BattleAssets.is_real_ffbe_clip_dir(clip_dir))
		_apply_actor_scale(view)
		var key := clip_dir.get_base_dir().get_file()
		var entry: Dictionary = facing_overrides.get(u.unit_id, facing_overrides.get(key, {}))
		var should_flip := facing_flip(entry, u.is_enemy)
		view.set_facing_flip(should_flip)
		# V2.12D.3: per-subject feet anchor from the idle clip —
		# removes per-frame/per-clip vertical jitter.
		view.set_foot_lift(V2BattleAssets.foot_lift_for(clip_dir))
		_views[u.uid] = view
	_layout_actors()
	# size may still be (0,0) on the first frame — re-layout once
	# the control has real dimensions
	_layout_actors.call_deferred()

	turn_label.text = "Turn %d" % state.turn_number
	_refresh_boss_bar()
	phase_changed.emit("command")
	return true


## Base projection before fitting an individual lane.
func _source_scale_for(view: V2BattleActorView) -> float:
	if size.y <= 1.0:
		return -1.0
	var ref_h := _ref_h_for(view.clip_dir)
	if ref_h <= 0.0:
		return -1.0   # unmeasurable (synthetic/missing) -> fit-to-view
	return size.y * UNIT_H_FRAC / REF_SRC_H


## Cached reference source-space idle height for a clip dir.
func _ref_h_for(clip_dir: String) -> float:
	if not _clip_ref_h.has(clip_dir):
		_clip_ref_h[clip_dir] = \
			V2BattleAssets.reference_clip_height(clip_dir)
	return float(_clip_ref_h[clip_dir])


## Cached source-space horizontal extents {left,right} (px from the
## ground anchor) for a clip dir; (-1,-1) when unmeasurable.
func _extent_src_for(clip_dir: String) -> Vector2:
	if not _clip_extent.has(clip_dir):
		var e := V2BattleAssets.reference_clip_extent(clip_dir)
		_clip_extent[clip_dir] = Vector2(
			float(e.get("left", -1.0)),
			float(e.get("right", -1.0))) \
			if not e.is_empty() else Vector2(-1.0, -1.0)
	return _clip_extent[clip_dir]


func _apply_actor_scale(view: V2BattleActorView) -> void:
	view.set_source_scale(_source_scale_for(view))


func _layout_actors() -> void:
	if actor_layer == null or state == null or size.x <= 1 or size.y <= 1:
		return
	var allies := []
	var enemies := []
	for u in state.units:
		var v = _views.get(u.uid)
		if v:
			(enemies if u.is_enemy else allies).append(v)
	# Fallback source height for clips without measurable bounds:
	# the formation median, so unmeasurable actors size consistently
	# instead of being independently fit to their cell.
	var ref_hs: Array = []
	for v in allies + enemies:
		var h := _ref_h_for(v.clip_dir)
		if h > 0.0:
			ref_hs.append(h)
	if ref_hs.is_empty():
		_fallback_src_h = REF_SRC_H
	else:
		ref_hs.sort()
		_fallback_src_h = float(ref_hs[ref_hs.size() / 2])
	# One shared world scale for BOTH sides — relative body
	# proportions across the whole battlefield are preserved.
	# Each side contributes packing bounds; the largest scale
	# satisfying every bound wins. Infeasible formations are
	# reported per side via formation_info.
	var party := _items_for(allies)
	var foes := _items_for(enemies)
	# Only this presentation copy is sorted. Retired views keep their slot.
	foes.sort_custom(func(a, b):
		if a.area == b.area:
			return a.view.actor_uid < b.view.actor_uid
		return a.area < b.area)
	var ally_width := size.x * (ALLY_X1 - ALLY_X0)
	var foe_width := size.x * (ENEMY_X1 - ENEMY_X0)
	var available := size.y - 2.0 * MIN_TOP_PX
	var preferred := _preset(foes)
	var preset := preferred
	var reason := ""
	if formation_override != "" and formation_override != preferred:
		reason = "unknown preset or incompatible count"
	if preset != "" and _enemy_rows(foes, MIN_READABLE_SCALE, foe_width, preset).height > available:
		if preset == "dual":
			preset = "diagonal"
			reason = "vertical stack exceeds readable bounds"
		elif _enemy_rows(foes, 0.55, foe_width, preset).height > available:
			preset = ""
			reason = "preferred stack exceeds compact bounds"
	var strip := 56.0 if foes.size() == 1 else 0.0
	# Both packers are monotonic in scale. Find the largest feasible
	# camera scale up to the existing reference-height limit.
	var low := 0.0
	var high := size.y * UNIT_H_FRAC / REF_SRC_H
	for i in 16:
		var trial := (low + high) * 0.5
		if _party_rows(party, trial, ally_width).height <= available \
				and _enemy_rows(foes, trial, foe_width, preset).height <= available - strip:
			low = trial
		else:
			high = trial
	var scale_px := maxf(low, 0.001)
	_place_rows(_party_rows(party, scale_px, ally_width), ALLY_X0, ally_width, "ally", scale_px)
	_place_rows(_enemy_rows(foes, scale_px, foe_width, preset), ENEMY_X0, foe_width, "enemy", scale_px, strip)
	formation_info.enemy.preset = preset if preset != "" else "shelves"
	formation_info.enemy.reason = reason


func _items_for(views: Array) -> Array:
	var items := []
	for v in views:
		var h := _ref_h_for(v.clip_dir)
		if h <= 0.0:
			h = _fallback_src_h
		var ext := _extent_src_for(v.clip_dir)
		var w := 2.0 * maxf(ext.x, ext.y)
		if w <= 0.0:
			w = h * 0.8
		var body := V2BattleAssets.idle_body_size(v.clip_dir)
		if body.x <= 0 or body.y <= 0:
			body = Vector2(w, h)
		# Sort by visible area, but reserve the full authored footprint
		# for off-center pivots and transparent margins.
		items.append({"view":v, "sw":w, "sh":h, "area":body.x * body.y})
	return items


func _slot_width(item: Dictionary, s: float) -> float:
	return maxf(item.view.hud_width, ceilf(s * item.sw) + 12.0) + SLOT_GAP


func _row_height(h: float, s: float) -> float:
	# V2AnimView anchors at 96% of the sprite region.
	return V2BattleActorView.HUD_H + 8.0 + maxf(16.0, ceilf(h * s / 0.96))


func _party_rows(items: Array, s: float, width: float) -> Dictionary:
	var rows := []
	var columns := maxi(1, ceili(items.size() / 3.0))
	var pitch := width / columns
	var height := 0.0
	for r in mini(3, items.size()):
		var row := []
		var h := 0.0
		for slot in range(r, items.size(), 3):
			var item: Dictionary = items[slot]
			if _slot_width(item, s) > pitch:
				return {"height":INF, "rows":[]}
			row.append({"item":item, "width":pitch})
			h = maxf(h, _row_height(item.sh, s))
		rows.append({"cells":row, "height":h, "width":width})
		height += h + (ROW_GAP_PX if r else 0.0)
	var stagger := minf(height / 6.0, size.y * 0.105) if columns > 1 else 0.0
	for row in rows:
		row.cells[0].dy = stagger
	return {"height":height + stagger, "rows":rows}


func _preset(items: Array) -> String:
	var n := items.size()
	if PRESETS.has(formation_override):
		var spec: Dictionary = PRESETS[formation_override]
		if n >= spec.min and n <= spec.max:
			return formation_override
	if n in [2,3] and items[0].area >= items[-1].area * 0.45:
		return "dual"
	if n == 5:
		return "dense"
	if n == 4:
		if items[2].area >= items[3].area * 0.45 and items[1].area < items[2].area * 0.5:
			return "dense"
		if items[0].area == items[1].area and items[1].area < items[2].area * 0.5:
			return "mixed"
		return "column"
	return ""


func _largest_first(a: Dictionary, b: Dictionary) -> bool:
	return a.view.actor_uid < b.view.actor_uid if a.area == b.area else a.area > b.area


func _stack(items: Array, s: float, width: float, diagonal := false) -> Dictionary:
	var ordered := items.duplicate()
	ordered.sort_custom(_largest_first)
	var plan := _shelves(ordered, s, width * (0.76 if diagonal else 1.0), true)
	for i in plan.rows.size():
		var t := float(i) / maxi(1, ordered.size() - 1)
		plan.rows[i].anchor = lerpf(0.38, 0.62, t) if diagonal else 0.5
	return plan


# Reserve a left band for the largest visible tier. Try one rear
# column first, widening only when several bosses need adjacent cells.
func _enemy_rows(items: Array, s: float, width: float, preset: String) -> Dictionary:
	if preset == "diagonal":
		var ordered := items.duplicate()
		ordered.sort_custom(_largest_first)
		var row := []
		var w := 0.0
		var h := 0.0
		for i in ordered.size():
			var pitch := _slot_width(ordered[i], s)
			var dy := size.y * 0.32 * i / (ordered.size() - 1)
			var height := _row_height(ordered[i].sh, s)
			row.append({"item":ordered[i],"width":pitch,"height":height,"dy":dy})
			h = maxf(h, height + dy)
			w += pitch
		return {"height":h if w <= width else INF, "rows":[{"cells":row,"height":h,"width":w}]}
	if preset == "dual":
		return _stack(items, s, width, true)
	if preset != "":
		var split_at := items.size() - int(PRESETS[preset].rear)
		var back_items := items.slice(split_at)
		var front_items := items.slice(0, split_at)
		var pitch_px := 0.0
		for item in back_items:
			pitch_px = maxf(pitch_px, _slot_width(item, s))
		var rear_plan := _stack(back_items, s, pitch_px)
		var front_plan := _shelves(front_items, s, width - pitch_px, true) if preset == "column" else _stack(front_items, s, width - pitch_px)
		if preset == "dense" and front_plan.rows.size() > 1:
			front_plan.rows[0].anchor = 0.65
		return {"height":maxf(rear_plan.height, front_plan.height), "rear":rear_plan,
			"pitch":pitch_px, "front":front_plan}
	if items.size() < 2 or items[0].area == items[-1].area:
		return _shelves(items, s, width)
	var split := items.size() - 1
	while items[split - 1].area == items[-1].area:
		split -= 1
	var rear := items.slice(split)
	var front := items.slice(0, split)
	var room := size.y - 2.0 * MIN_TOP_PX
	# Keep a vertical column whenever it fits at the readability floor.
	var vertical: bool = _shelves(front, MIN_READABLE_SCALE, width, true).height <= room
	var widths := []
	for first in rear.size():
		var pitch := 0.0
		for i in range(first, rear.size()):
			pitch += _slot_width(rear[i], s)
			if pitch < width:
				widths.append(pitch)
	widths.sort()
	for pitch in widths:
		var back := _shelves(rear, s, pitch)
		if back.height > room:
			continue
		var supports := _shelves(front, s, width - pitch, vertical)
		# With three supports in a short field, stagger the upper pair
		# above the third instead of aligning small feet beside a giant.
		if not vertical and front.size() == 3:
			var upper := _shelves(front.slice(0, 2), s, width - pitch)
			var lower := _shelves(front.slice(2), s, width - pitch)
			var total: float = upper.height + ROW_GAP_PX + lower.height
			if total <= room:
				supports = {"height":total, "rows":upper.rows + lower.rows}
				if upper.rows.size() == 1:
					upper.rows[0].cells[0].height = _row_height(front[0].sh, s)
		if supports.height <= room:
			return {"height":maxf(back.height, supports.height), "rear":back,
				"pitch":pitch, "front":supports}
	return {"height":INF, "rows":[]}


func _shelves(items: Array, s: float, width: float, vertical := false) -> Dictionary:
	var best := [{"height":0.0, "rows":[]}]
	for end in range(1, items.size() + 1):
		var plan := {"height":INF, "rows":[]}
		var row := []
		var w := 0.0
		var h := 0.0
		for first in range(end - 1, -1, -1):
			if vertical and not row.is_empty():
				break
			var item: Dictionary = items[first]
			var pitch := _slot_width(item, s)
			w += pitch
			if w > width:
				break
			h = maxf(h, _row_height(item.sh, s))
			row.push_front({"item":item, "width":pitch})
			var cost: float = best[first].height + h + (ROW_GAP_PX if first else 0.0)
			if cost < plan.height:
				plan.height = cost
				plan.rows = best[first].rows + [{"cells":row.duplicate(), "width":w, "height":h}]
		best.append(plan)
	return best[-1]


func _place_rows(plan: Dictionary, start: float, width: float, side: String, s: float, strip := 0.0) -> void:
	var rows: Array = plan.get("rows", [])
	var extra: float = size.y - 2.0 * MIN_TOP_PX - plan.height - strip
	var info := {"scale":snappedf(s, 0.001), "rows":rows.size(), "actors":0,
		"infeasible":extra < 0 or s < MIN_READABLE_SCALE}
	formation_info[side] = info
	if info.infeasible:
		var msg := "%s formation infeasible at %.3f px/source pixel" % [side, s]
		state.warn(msg)
		push_warning(msg)
	if plan.has("rear"):
		info.rows = maxi(plan.front.rows.size(), plan.rear.rows.size())
		info.actors = _place_band(plan.rear.rows, start * size.x, plan.pitch, s, plan.rear.height, 0.0, true)
		info.actors += _place_band(plan.front.rows, start * size.x + plan.pitch, width - plan.pitch,
			s, plan.front.height, 0.0, false)
		return
	info.actors = _place_band(rows, start * size.x, width, s, plan.height, strip, false)


func _place_band(rows: Array, left: float, width: float, s: float, height: float,
		strip: float, rear: bool) -> int:
	if rows.is_empty():
		return 0
	var count := 0
	var extra := size.y - 2.0 * MIN_TOP_PX - height - strip
	var y := MIN_TOP_PX + strip + extra / (2.0 * rows.size())
	var bottom := 0.0
	for r in rows.size():
		var row: Dictionary = rows[r]
		var slack := width - float(row.width)
		var x := left + clampf(width * row.get("anchor", 0.5) - row.width * 0.5, 0, slack)
		for i in row.cells.size():
			var cell: Dictionary = row.cells[i]
			count += 1
			var neighbor: bool = i + 1 < row.cells.size() or rear
			_assign_slot(cell, x, y + cell.get("dy", 0.0), cell.get("height", row.height), r, s, neighbor)
			x += cell.width
		bottom = y + row.height
		y = bottom + ROW_GAP_PX + extra / rows.size()
	return count


func _assign_slot(cell: Dictionary, x: float, y: float, height: float,
		depth: int, s: float, neighbor: bool) -> void:
	var v: V2BattleActorView = cell.item.view
	v.size = Vector2(cell.width - SLOT_GAP, height)
	v.position = Vector2(x + SLOT_GAP * 0.5, y)
	v.lane_ground = y + 8.0 + 0.96 * (height - 8.0 - V2BattleActorView.HUD_H)
	v.z_index = depth
	v.set_source_scale(s)
	var pad: float = (v.size.x - s * cell.item.sw) / 2.0
	v.lunge_clearance = minf(46.0, SLOT_GAP + pad) if neighbor and v.side == "enemy" else 46.0


static func _load_texture(path: String) -> Texture2D:
	var img := V2BattleAssets.load_image_flexible(path)
	if img == null:
		return null
	return ImageTexture.create_from_image(img)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout_bg()
		_layout_actors()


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
	if _finished and not vfx.active.is_empty():
		vfx.update(_views,0,delta*V2ActionTimeline.RATE*_speed)
	if engine == null or state == null or _finished:
		return
	_battle_t += delta
	if bgm_mute_at >= 0.0 and not _bgm_muted \
			and _battle_t >= bgm_mute_at:
		_bgm_muted = true
		var bi := AudioServer.get_bus_index("BGM")
		if bi >= 0:
			AudioServer.set_bus_mute(bi, true)
	if _paused:
		return
	if engine.scheduler:
		_process_schedule(delta)
		var tail := delta*V2ActionTimeline.RATE*_speed if reviewing or _awaiting_uid >= 0 or state.result != "ongoing" else 0.0
		vfx.update(_views,engine.scheduler.tick+_tick_budget,tail)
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


# Only playback accumulates seconds. Never simulate a future hit while
# the previous due group is still in the presentation queue.
func _process_schedule(delta: float) -> void:
	_present_due()
	if state.result != "ongoing":
		_finish()
		return
	if reviewing or _awaiting_uid >= 0:
		_tick_budget = 0.0
		return
	var schedule := engine.scheduler
	_tick_budget += delta * V2ActionTimeline.RATE * _speed
	for i in 32:
		var elapsed := schedule.next_tick() - schedule.tick
		if _tick_budget + 0.000001 < elapsed:
			break
		_tick_budget -= elapsed
		var r := engine.step()
		_drain_new_events()
		_present_due()
		if r.status == "need_command":
			_awaiting_uid = r.actor
			_tick_budget = 0.0
			_prompt_command(_awaiting_uid)
			break
		if r.status in ["done", "turn_end"]:
			_refresh_all_bars()
			break


func _present_due() -> void:
	if _queue.is_empty():
		return
	for event in _queue:
		vfx.consume(event,vfx.generation)
		if bg_rect and event.type in ["action_start","action_state"]:
			refresh_emphasis()
		_play_event(event)
	# All impact numbers and bars for this tick now exist.
	for event in _queue:
		audio_dir.handle_event(event)
	_queue.clear()
	_resolution_active = false


func refresh_emphasis() -> void:
	var active: bool = vfx.actions.values().any(func(a):return a.get("charging",false))
	var level := 0.56 if active and vfx.emphasis and not vfx.reduced_flash else 1.0
	bg_rect.self_modulate = Color(level,level,level)


func undo_order() -> bool:
	if _paused or not engine.scheduler or not _pending_cmd.is_empty():
		return false
	if not engine.scheduler.undo(engine):
		return false
	reviewing = false
	_awaiting_uid = -1
	_prompted_uid = -1
	_drain_new_events()
	return true


func release_orders() -> void:
	if not _paused and reviewing:
		reviewing = false
		_tick_budget = 0.0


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
	# ready/guard stance while the player decides (FFBE idle-ready)
	var v := _actor_for(uid)
	if v and not v.in_hold_state():
		v.play_state("ready")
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
		# Own the staged command: _pending_cmd is a private copy so
		# later mutation/clearing can never alias the submitted dict.
		_pending_cmd = cmd.duplicate()
		_pending_candidates = prev.get("candidates", []).duplicate()
		_show_target_highlights(_pending_candidates)
		target_needed.emit(uid, _pending_candidates.duplicate())
		return {"ok": false, "reason": "target_required",
			"candidates": _pending_candidates.duplicate()}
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
		reviewing = review_enabled and engine.scheduler != null and engine.scheduler.ready(engine)
	return res


## Player picked a target (UI list or actor click).
func pick_target(target_uid: int) -> Dictionary:
	if _pending_cmd.is_empty():
		return {"ok": false, "reason": "no pending command"}
	if _awaiting_uid < 0:
		return {"ok": false, "reason": "no actor awaiting command"}
	# Reject targets outside the staged candidate set explicitly —
	# the engine re-validates side/alive, this guards the picker.
	if not _pending_candidates.has(target_uid):
		return {"ok": false, "reason": "invalid target"}
	# Submit a fresh command dict carrying exactly the staged
	# type/ability plus the chosen target — never the pending
	# dictionary itself (clearing it must not erase the command).
	var cmd := _pending_cmd.duplicate()
	cmd["target_uid"] = target_uid
	var res: Dictionary = engine.submit_command(cmd)
	if res.get("ok", false):
		cancel_targeting()
		target_confirmed.emit()
		_awaiting_uid = -1
		_prompted_uid = -1
		_resolution_active = true
		_drain_new_events()
		reviewing = review_enabled and engine.scheduler != null and engine.scheduler.ready(engine)
	return res


## Cancel target selection; returns to command menu.
func cancel_targeting() -> void:
	_pending_cmd.clear()
	_pending_candidates.clear()
	_clear_highlights()


func select_actor(uid: int) -> void:
	if _paused or not _pending_cmd.is_empty() or _awaiting_uid < 0 or not engine.scheduler:
		return
	if engine.scheduler.select_actor(engine,uid):
		_awaiting_uid = uid
		_prompt_command(uid)


func _on_actor_clicked(uid: int) -> void:
	if _pending_cmd.is_empty():
		select_actor(uid)
		return
	if not _paused and not _pending_cmd.is_empty() and _pending_candidates.has(uid):
		pick_target(uid)


func _show_target_highlights(candidates: Array) -> void:
	for uid in candidates:
		var v := _actor_for(uid)
		if v:
			v.set_highlight(true)


func _clear_highlights() -> void:
	for v in _views.values():
		v.set_highlight(false)


func _actor_for(uid) -> V2BattleActorView:
	return _views.get(int(uid), null)


## uid -> unitform/enemy native id (audio LB binding lookup).
func _native_for_uid(uid: int) -> String:
	if state == null:
		return ""
	var u = state.unit_by_uid(uid)
	if u == null:
		return ""
	var id: String = u.unit_id if u.unit_id != "" else u.form_id
	return str(V2BattleAssets.parse_id(id).get("native", ""))


# ------------------------------------------------------------------
# Event playback
# ------------------------------------------------------------------

func _play_event(ev: Dictionary) -> void:
	var t := str(ev.get("type", ""))
	var d: Dictionary = ev.get("data", {})
	if not engine.scheduler:
		audio_dir.handle_event(ev)
	presented.emit(ev)
	match t:
		"battle_start":
			_log("Battle start — %s" % str(
				d.get("scenario", {}).get("name", "")))
		"turn_start":
			turn_label.text = "Turn %d" % int(d.get("turn", 0)) \
				if d.has("turn") else turn_label.text
			_refresh_all_bars()
		"action_state":
			var view := _actor_for(d.actor)
			if view and not view.in_hold_state() and state.unit_by_uid(d.actor).alive:
				if d.state == "PREPARING":
					view.play_state("ready")
				elif d.state in ["RECOVERING","SKIPPED","CANCELLED","INTERRUPTED","INVALIDATED","COMPLETED"]:
					view.recover()
					_action_sem.erase(d.actor)
			if d.state in ["SKIPPED","INVALIDATED","INTERRUPTED","CANCELLED"]:
				_log("%s · %s · %s" % [d.label, str(d.state).capitalize(), d.reason])
		"enemy_phase":
			_refresh_boss_bar()
		"special_launch":
			var caster := _actor_for(d.actor)
			if caster:
				_action_sem[d.actor] = d.pose
				_play_action_anim(caster,d.pose)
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
			_action_sem.erase(int(d.get("actor", -1)))
			var av := _actor_for(d.get("actor", -1))
			if av and av.is_anim_playing():
				pass   # V2AnimView auto-returns one-shots to idle
		_:
			pass
	_refresh_bars_for(d)


func _on_action_start(d: Dictionary) -> void:
	var uid := int(d.get("actor", -1))
	var v := _actor_for(uid)
	if v == null:
		return
	_log("%s — %s" % [str(d.get("name", "?")),
		str(d.get("ability_name", "Attack"))])
	if d.has("special"):
		v.play_state("ready")
		return
	var kind := str(d.get("kind", "attack"))
	var family := str(d.get("family", "physical"))
	var aname := str(d.get("ability_name", "")).to_lower()
	var ops: Array = d.get("ops", [])
	var has_damage := false
	for o in ops:
		var k := str(o)
		if k in ["power_phys", "power_mag", "pct_hp_damage",
				"pct_hp_max_damage", "fixed_damage"]:
			has_damage = true
	var sem := "attack"
	if kind == "ability":
		if "limit" in aname:
			sem = "limit"
		elif has_damage:
			sem = "magic" if family == "magic" else "attack"
		else:
			# heal / buff / status-only actions: casting gesture —
			# never a weapon swing for a non-damaging action
			sem = "magic"
	_action_sem[uid] = sem
	_play_action_anim(v, sem)


func _play_action_anim(v: V2BattleActorView, sem: String) -> void:
	## Try baked clip first; on "" fall back to engine-driven motion.
	var clip := v.play_state(sem)
	if clip != "":
		return
	# semantic fallback chain inside the view already covers atk/magic
	if sem == "limit":
		clip = v.play_state("attack")
	if clip == "" and sem not in ["attack","limit"]:
		clip = v.play_state("attack")
	if clip == "":
		# no attack/magic clip at all (e.g. idle-only enemies):
		# engine-driven approach + return, still plays impact timing.
		# V2.12D.4: allies stand RIGHT and strike LEFT; enemies LEFT
		# strike RIGHT — lunge toward the opponent's side.
		v.play_state("idle",false)
		v.lunge(-1.0 if v.side == "ally" else 1.0)


func _on_hit(d: Dictionary) -> void:
	## Impact moment for one hit of a (possibly multi-hit) action.
	var target := _actor_for(d.get("target", -1))
	if target and not target.in_hold_state():
		if (engine.scheduler and _action_sem.has(target.actor_uid)) or not target.flinch_clip():
			if not vfx.reduced_flash:
				target.flash()
	# multi-hit pacing: replay the attacker's action clip on each
	# hit after the first so repeated strikes read as repeated
	# swings (clip-less actors keep the engine-driven lunge)
	var atk_uid := int(d.get("actor", -1))
	var atk := _actor_for(atk_uid)
	if atk and int(d.get("hit_index", 0)) > 0 \
			and not atk.in_hold_state():
		var sem: String = str(_action_sem.get(atk_uid, ""))
		if sem in ["attack", "magic", "limit"]:
			atk.play_state(sem)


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
	# status_death and unit_defeat can both describe one death —
	# present each unit's defeat exactly once (engine already dedups
	# unit_defeat; this also covers the informational status_death).
	if _defeated_uids.has(uid):
		return
	_defeated_uids[uid] = true
	var v := _actor_for(uid)
	var u := state.unit_by_uid(uid) if state else null
	if v == null:
		return
	if u:
		v.set_bars(u)
		v.refresh_effects(_effect_summary(u))
	if v.retiring or not v.visible:
		return
	var clip := v.play_state("dying")
	if clip == "":
		clip = v.play_state("dead")
	if clip == "":
		_corpse_fallback(v)
	_log("%s is defeated" % str(d.get("name", "?")))
	if u and u.is_enemy:
		v.retire_after_pose(clip == "")


func _corpse_fallback(v: V2BattleActorView) -> void:
	## No death clip baked (e.g. idle-only enemies): dim + tip the
	## SPRITE layer only — the HUD must stay upright (V2.12D.4).
	v.corpse_fallback()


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
	if u and u.alive:
		_defeated_uids.erase(int(uid))   # revival re-arms presentation
	if v and u:
		v.set_bars(u)
		v.refresh_effects(_effect_summary(u))


## V2.12D.3: single-enemy encounters get a top-centre boss HP strip.
## Reads engine state only; hidden for multi-enemy battles.
func _refresh_boss_bar() -> void:
	if boss_panel == null or state == null:
		return
	var foes: Array = []
	for u in state.units:
		if u.is_enemy:
			foes.append(u)
	if foes.size() != 1:
		boss_panel.visible = false
		return
	var u = foes[0]
	boss_panel.visible = u.alive
	boss_name.text = u.display_name
	var profile: V2EnemyAIProfile = engine.enemy_ai.profiles.get(u.uid)
	if profile and not profile.phases().is_empty():
		boss_name.text += "   ·   Phase %d" % (profile.phase + 1)
	var pct := 0.0 if u.hp_max <= 0 \
		else clampf(float(u.hp) / float(u.hp_max) * 100.0, 0.0, 100.0)
	boss_bar.value = pct


func _refresh_bars_for(d: Dictionary) -> void:
	_refresh_target(d.get("target", -1))
	_refresh_target(d.get("actor", -1))
	_refresh_target(d.get("unit", -1))
	_refresh_boss_bar()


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
	if _log_lines.size() > 3:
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
	for view in _views.values():
		if view.retiring:
			_resolution_active = true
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
	if engine and engine.scheduler:
		actor_layer.process_mode = Node.PROCESS_MODE_DISABLED if _paused else Node.PROCESS_MODE_INHERIT


func set_speed(mult: float) -> void:
	_speed = mult
	if engine and engine.scheduler:
		for view in _views.values():
			view.set_playback_rate(mult)


func speed() -> float:
	return _speed


func is_paused() -> bool:
	return _paused


## Native direction describes the untransformed art. Apply exactly one final flip.
static func facing_flip(entry: Dictionary, enemy: bool) -> bool:
	var right: bool = entry.get("authored", "left") == "right"
	return (right != bool(entry.get("baked_flip", false))) != enemy


func audio_report() -> Dictionary:
	return {
		"trace": audio_dir.playback_trace.duplicate(true),
		"stats": audio_dir.stats.duplicate(),
		"missing": audio_dir.missing_report(),
	}


## QA/diagnostics: per-actor layout + scale snapshot.
## feet_y is the computed ground-line position in viewport coords.
func layout_report() -> Array:
	var out: Array = []
	if state == null:
		return out
	for u in state.units:
		var v: V2BattleActorView = _views.get(u.uid, null)
		if v == null:
			continue
		var gp := v.global_position
		var feet_local := 8 + (v.size.y - 8 - V2BattleActorView.HUD_H) * 0.96
		out.append({
			"uid": u.uid, "name": u.display_name,
			"side": "enemy" if u.is_enemy else "ally",
			"rect": [snappedf(gp.x, 0.1),
				snappedf(gp.y, 0.1),
				snappedf(v.size.x, 0.1),
				snappedf(v.size.y, 0.1)],
			"feet_y": snappedf(gp.y + feet_local, 0.1),
			"lane": v.z_index,
			"ground_y": snappedf(global_position.y + v.lane_ground, 0.1),
			"scale": snappedf(v.anim.source_scale, 0.001),
			"zoom": 1.0,
			"flip": v.anim.flip_h,
			"foot_lift": snappedf(v.anim.foot_lift_src, 0.1),
			"ref_h": _clip_ref_h.get(v.clip_dir, -1.0),
			"real": v.real_asset,
			"clips": V2BattleAssets.available_clips(v.clip_dir).size(),
			"sem": v.current_sem})
	return out
