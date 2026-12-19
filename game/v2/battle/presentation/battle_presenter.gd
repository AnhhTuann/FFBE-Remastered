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

# Normalized side bands leave the middle clear for attack motion.
# Only idle geometry participates in the projection, never transient FX.
const GROUND_FRAC := 0.855       # feet line as fraction of height
const ALLY_X0 := 0.55            # ally (player party) region: 55% .. 94.5%
const ALLY_X1 := 0.945           #   RIGHT side — original FFBE layout
const ENEMY_X0 := 0.055          # enemy region: 5.5% .. 45%
const ENEMY_X1 := 0.45           #   LEFT side — enemies face right
const UNIT_H_FRAC := 0.42        # median-unit idle height / viewport
const REF_SRC_H := 71.0
const TOP_MARGIN_FRAC := 0.10
# V2.12D.5.1 formation constants — one uniform px-per-source-px
# scale per side preserves every authored size ratio; oversized
# actors get proportionally larger cells instead of being
# normalized to their neighbours.
const ROW_GAP_PX := 34.0         # min daylight between depth rows
const ITEM_GAP_SRC := 6.0        # horizontal gap between actors (src px)
const MIN_CELL_W := 106.0        # min actor slot width (view min is 100)
const MIN_TOP_PX := 8.0          # actor views must stay on screen
const MIN_READABLE_SCALE := 0.75 # px/src below this -> infeasible warn

var engine: V2BattleEngine = null
var state: V2BattleState = null
var audio_dir: V2BattleAudioDirector = null
var adapter: V2CombatDataAdapter = null

var _views := {}                 # uid -> V2BattleActorView
var _queue: Array = []           # unplayed engine events
var _event_cursor := 0           # next state.events index to enqueue
var _awaiting_uid := -1          # unit waiting for UI command
var _pending_cmd := {}           # staged {type, ability_id}
var _pending_candidates: Array = []  # valid target uids for _pending_cmd
var _prompted_uid := -1          # uid already prompted (dedup)
var _defeated_uids := {}         # uid -> true once defeat presented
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

	# V2.12D.3: boss HP strip — top-centre, shown only for single-
	# enemy encounters (FFBE boss bar analogue). Values come from
	# V2BattleUnit via _refresh_boss_bar().
	boss_panel = PanelContainer.new()
	boss_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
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
	state = engine.setup(scenario)
	if state == null:
		push_error("V2BattlePresenter: setup failed: %s"
			% str(engine.diagnostics()))
		return false

	audio_dir.reset_battle()
	audio_dir.native_resolver = _native_for_uid
	_queue.clear()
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
	var ally_items := _items_for(allies)
	var enemy_items := _items_for(enemies)
	var s := _solve_scale(ally_items, enemy_items)
	_place_side(ally_items, ALLY_X0, ALLY_X1, "ally", s)
	_place_side(enemy_items, ENEMY_X0, ENEMY_X1, "enemy", s)


## Build shelf-pack items carrying source-space dims for a side.
func _items_for(views: Array) -> Array:
	var items := []
	for v in views:
		var d := _src_dims(v)
		items.append({"view": v, "sw": d.x, "sh": d.y})
	return items


## Solve the single shared px-per-src scale. Each side packs at
## the trial scale inside its own horizontal band and the shared
## vertical budget; the tightest bound across both sides wins.
## Packing is discontinuous in s (row counts flip), so instead of
## iterating toward a fixed point we shrink geometrically until
## the packing at s is feasible, then grow back while it stays
## feasible — this always lands on a verified-feasible scale.
func _solve_scale(ally_items: Array, enemy_items: Array) -> float:
	var s_base := size.y * UNIT_H_FRAC / REF_SRC_H
	if size.x <= 1 or size.y <= 1:
		return s_base
	var s := s_base
	var it := 0
	while it < 40:
		it += 1
		if _bounds_at(s, ally_items, enemy_items) >= s * 0.995:
			break
		s *= 0.85
	it = 0
	while it < 24:
		it += 1
		var s2 := minf(s * 1.12, s_base)
		if s2 <= s * 1.001:
			break
		if _bounds_at(s2, ally_items, enemy_items) >= s2 * 0.995:
			s = s2
		else:
			break
	return s


## Largest px-per-src the CURRENT packing at s permits, across
## both sides: min of the base cap and every side's vertical and
## horizontal bounds. >= s means the formation at s is feasible.
func _bounds_at(s: float, ally_items: Array,
		enemy_items: Array) -> float:
	var s_base := size.y * UNIT_H_FRAC / REF_SRC_H
	var ally_w := size.x * (ALLY_X1 - ALLY_X0)
	var enemy_w := size.x * (ENEMY_X1 - ENEMY_X0)
	var pa := _pack_side(ally_items, s, ally_w,
		_v_budget(_max_src_h(ally_items), s))
	var pe := _pack_side(enemy_items, s, enemy_w,
		_v_budget(_max_src_h(enemy_items), s))
	return minf(s_base, minf(float(pa.s_h),
		minf(float(pa.s_w), minf(float(pe.s_h), float(pe.s_w)))))


## Vertical budget for one side at scale s: front feet line minus
## top margin, further reduced by the sprite overhang below the
## feet anchor so oversized actors cannot push view rects off the
## bottom of the canvas.
func _v_budget(max_sh: float, s: float) -> float:
	var overhang := 0.04 * s * max_sh
	var ground_front := minf(size.y * GROUND_FRAC,
		size.y - V2BattleActorView.HUD_H - 22.0 - overhang)
	return ground_front - MIN_TOP_PX - 8.0


func _max_src_h(items: Array) -> float:
	var m := 0.0
	for it in items:
		m = maxf(m, float(it.sh))
	return m


## Source-space footprint (w, h) for one actor view. Measurable
## clips use union bounds + horizontal extent; unmeasurable clips
## inherit the formation-median height (documented fallback).
func _src_dims(v: V2BattleActorView) -> Vector2:
	var h := _ref_h_for(v.clip_dir)
	if h <= 0.0:
		h = _fallback_src_h
	var ext := _extent_src_for(v.clip_dir)
	var w := ext.x + ext.y
	if w <= 0.0:
		w = h * 0.8
	return Vector2(w, h)


## Shelf-pack items into depth rows at a trial scale. Returns
## {rows, s_h, s_w}: rows of {items, w_px, h_src}; s_h/s_w are the
## px-per-src bounds imposed by the vertical/horizontal budgets.
func _pack_side(items: Array, s: float, band_w: float,
		h_budget: float) -> Dictionary:
	var limit := band_w * 0.98
	var rows: Array = []
	var cur := {"items": [], "w_px": 0.0, "h_src": 0.0}
	for it in items:
		var iw := maxf(s * (float(it.sw) + ITEM_GAP_SRC), MIN_CELL_W)
		it["w_px"] = iw
		it["h_px"] = s * float(it.sh)
		if not cur.items.is_empty() and cur.w_px + iw > limit:
			rows.append(cur)
			cur = {"items": [], "w_px": 0.0, "h_src": 0.0}
		cur.items.append(it)
		cur.w_px += iw
		cur.h_src = maxf(float(cur.h_src), float(it.sh))
	if not cur.items.is_empty():
		rows.append(cur)
	# vertical budget: every inter-row gap must clear the HUD strip
	# of the row above plus the sprite reach of the row below, so
	# actor view rects stay disjoint at every depth. Closed form:
	#   const_px + S * s_coeff <= h_budget
	# where const_px is the fixed HUD/gap overhead of n-1 row gaps
	# and s_coeff collects each row's max source height weighted by
	# the sep formula plus the front row's own sprite reach.
	var n := rows.size()
	var const_px := float(n - 1) * \
		(V2BattleActorView.HUD_H + 8.0 + ROW_GAP_PX)
	var s_coeff := 0.0
	if n == 1:
		s_coeff = 0.96 * float(rows[0].h_src)
	elif n > 1:
		s_coeff = float(rows[0].h_src) \
			+ 0.96 * float(rows[n - 1].h_src)
		for i in range(1, n - 1):
			s_coeff += float(rows[i].h_src)
	var s_h := 1.0e9
	if s_coeff > 0.0:
		s_h = (h_budget - const_px) / s_coeff
	# horizontal budget: widest packed row must fit the band
	var s_w := 1.0e9
	for r in rows:
		if float(r.w_px) > 0.0:
			s_w = minf(s_w, s * limit / float(r.w_px))
	return {"rows": rows, "s_h": s_h, "s_w": s_w}


func _place_side(items: Array, start: float, end: float,
		side: String, s: float) -> void:
	var n_actors := 0
	for it in items:
		n_actors += 1
	var info := {"scale": snappedf(s, 0.001), "rows": 0,
		"actors": n_actors, "infeasible": false}
	formation_info[side] = info
	if items.is_empty() or size.x <= 1 or size.y <= 1:
		return
	var band_w := size.x * (end - start)
	var band_cx := size.x * (start + end) * 0.5
	var avail_top := size.y * TOP_MARGIN_FRAC
	# front feet line: same s-dependent reserve as the solver so
	# oversized actors keep their view rects inside the canvas
	var ground_front := minf(size.y * GROUND_FRAC,
		size.y - V2BattleActorView.HUD_H - 22.0
		- 0.04 * s * _max_src_h(items))
	var h_budget := ground_front - MIN_TOP_PX - 8.0
	var pk := _pack_side(items, s, band_w, h_budget)
	var rows: Array = pk.rows
	info["rows"] = rows.size()
	# ground lines: front row feet at ground_front; each row above
	# is lifted by the sep needed to keep view rects disjoint.
	var n := rows.size()
	var grounds := []
	grounds.resize(n)
	grounds[n - 1] = ground_front
	for ri in range(n - 2, -1, -1):
		var h_up: float = rows[ri].h_src
		var h_lo: float = rows[ri + 1].h_src
		grounds[ri] = grounds[ri + 1] - (
			V2BattleActorView.HUD_H + 8.0 + ROW_GAP_PX
			+ s * (0.04 * h_up + 0.96 * h_lo))
	# leftover vertical space is distributed evenly across the row
	# gaps (raising every upper row) so the formation fills the
	# band instead of hugging the ground — gaps only grow, so view
	# rects stay disjoint.
	var top_needed := 8.0
	if n > 0:
		top_needed += 0.96 * s * float(rows[0].h_src)
	var slack: float = grounds[0] - top_needed - avail_top
	if slack > 0.0 and n > 1:
		var per: float = slack / float(n - 1)
		for ri in range(n - 1):
			grounds[ri] -= per * float(n - 1 - ri)
	# horizontal stagger keeps actor centers unique across rows
	# (strict left-to-right ordering) without leaving the band
	var band_l := size.x * start
	var band_r := size.x * end
	# rows[0] is the back row, rows[n-1] the front — z_index grows
	# toward the viewer so front rows overlap back rows correctly.
	for ri in n:
		var r: Dictionary = rows[ri]
		var its: Array = r.items
		var total_w := 0.0
		for it in its:
			total_w += float(it.w_px)
		var stagger := (float(ri) - float(n - 1) * 0.5) \
			* s * ITEM_GAP_SRC * 2.0
		var row_l := band_cx - total_w * 0.5 + stagger
		var row_r := row_l + total_w
		# clamp stagger so the row stays inside the band
		if row_l < band_l + 2.0:
			row_l = band_l + 2.0
		if row_r > band_r - 2.0:
			row_l = band_r - 2.0 - total_w
		var x := row_l
		var ground: float = grounds[ri]
		# Uniform row height: every actor in a depth row shares the
		# row-max view height so their HUD cells are disjoint bands.
		# Sprite proportions are unaffected — source_scale stays
		# uniform and each sprite anchors at the shared feet line.
		var row_vh := maxf(V2BattleActorView.HUD_H + 8.0
			+ s * float(r.h_src), V2BattleActorView.HUD_H + 24.0)
		for it in its:
			var v: V2BattleActorView = it.view
			var slot_cx := x + float(it.w_px) * 0.5
			x += float(it.w_px)
			var vw := maxf(100.0, minf(float(it.w_px) - 2.0,
				maxf(s * float(it.sw) + 12.0,
					MIN_CELL_W - 16.0)))
			v.size = Vector2(vw, row_vh)
			v.position = Vector2(slot_cx - vw * 0.5,
				ground - (8.0 + 0.96 * (row_vh - 8.0
					- V2BattleActorView.HUD_H)))
			v.z_index = ri
			v.lane_ground = ground
			v.set_source_scale(s)
	# explicit infeasibility report — ratios are preserved (uniform
	# s) but the formation may not fit readably on this canvas
	if s < MIN_READABLE_SCALE:
		info["infeasible"] = true
		var msg := "%s formation infeasible: scale %.2f < %.2f " \
			% [side, s, MIN_READABLE_SCALE] \
			+ "for %d actors in %d rows" % [n_actors, n]
		state.warn(msg)
		push_warning("V2BattlePresenter: " + msg)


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
		target_needed.emit(uid, _pending_candidates)
		return {"ok": false, "reason": "target_required",
			"candidates": _pending_candidates}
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
	if _awaiting_uid < 0:
		return {"ok": false, "reason": "no actor awaiting command"}
	# Reject targets outside the staged candidate set explicitly —
	# the engine re-validates side/alive, this guards the picker.
	if not _pending_candidates.is_empty() \
			and not _pending_candidates.has(target_uid):
		return {"ok": false, "reason": "invalid target"}
	# Submit a fresh command dict carrying exactly the staged
	# type/ability plus the chosen target — never the pending
	# dictionary itself (clearing it must not erase the command).
	var cmd := _pending_cmd.duplicate()
	cmd["target_uid"] = target_uid
	_pending_cmd.clear()
	_pending_candidates.clear()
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
	_pending_candidates.clear()
	_clear_highlights()


func _on_actor_clicked(uid: int) -> void:
	if not _pending_cmd.is_empty() and _pending_candidates.has(uid):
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
	if clip == "" and sem != "attack":
		clip = v.play_state("attack")
	if clip == "":
		# no attack/magic clip at all (e.g. idle-only enemies):
		# engine-driven approach + return, still plays impact timing.
		# V2.12D.4: allies stand RIGHT and strike LEFT; enemies LEFT
		# strike RIGHT — lunge toward the opponent's side.
		v.lunge(-1.0 if v.side == "ally" else 1.0)


func _on_hit(d: Dictionary) -> void:
	## Impact moment for one hit of a (possibly multi-hit) action.
	var target := _actor_for(d.get("target", -1))
	if target and not target.in_hold_state():
		if not target.flinch_clip():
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


func set_speed(mult: float) -> void:
	_speed = mult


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
