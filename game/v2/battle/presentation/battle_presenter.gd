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

# V2.12D.4 battlefield composition — ORIGINAL FFBE orientation
# (owner QA correction; V2.12D.2/D.3 had the sides inverted):
#   - ENEMIES occupy the LEFT band, the PLAYER PARTY the RIGHT band.
#   - every actor's feet share ONE ground line near the bottom.
#   - sprite scale is in SOURCE pixels (clip canvas units) so idle,
#     attack and limit clips of a unit keep identical on-screen size.
const GROUND_FRAC := 0.855       # feet line as fraction of height
const ALLY_X0 := 0.55            # ally (player party) region: 55% .. 94.5%
const ALLY_X1 := 0.945           #   RIGHT side — original FFBE layout
const ENEMY_X0 := 0.055          # enemy region: 5.5% .. 45%
const ENEMY_X1 := 0.45           #   LEFT side — enemies face right
const VIEW_H_FRAC := 0.60        # actor view height / viewport height
const UNIT_H_FRAC := 0.42        # median-unit idle height / viewport
const REF_SRC_H := 71.0          # median unit idle union.h (measured
                                 # across 3,959 baked unit clips,
                                 # V2.12D.2 audit) — GLOBAL source
                                 # scale reference: every actor uses
                                 # the same px-per-source-px, so
                                 # authored relative sizes survive
const MAX_SPRITE_H_FRAC := 1.6   # per-actor scale clamp — absolute
                                 # screen bound; the V2.12D.4 camera
                                 # zoom normally keeps every sprite
                                 # well under this
# V2.12D.4 formation-aware camera: ONE global zoom factor derived
# from the tallest sprite and each side's required span. When large
# enemies need more room the whole battlefield pulls back uniformly
# — relative actor proportions are never changed per-actor.
const TOP_MARGIN_FRAC := 0.10    # sky reserved for boss bar/log
const MIN_WORLD_ZOOM := 0.18     # floor so sprites never vanish —
                                 # raid-boss-scale subjects (idle
                                 # union.h up to ~576 src px) still
                                 # fit via the height constraint
const ROW_GAP_PX := 14.0         # visual gap between adjacent actors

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
var _zoom := 1.0                 # V2.12D.4 global camera zoom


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
	scrim.color = Color(0.05, 0.02, 0.03, 0.28)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(scrim)

	# V2.12D.2: actors are positioned absolutely on a shared ground
	# line (see _layout_actors) — no containers, so sprite scale and
	# feet alignment are fully deterministic per viewport.
	actor_layer = Control.new()
	actor_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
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
	log_label.offset_top = 54
	log_label.offset_right = 620
	log_label.offset_bottom = 190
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
	_prompted_uid = -1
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
		# V2.12D.4 facing — ORIGINAL FFBE orientation restored:
		# FFBE unit AND monster art is authored facing screen-left
		# (shared source-space attack trajectories all lunge -x;
		# V2.12D.3 audit). With enemies on the LEFT and the player
		# party on the RIGHT, ENEMIES render mirrored so they face
		# right toward the party; allies keep authored orientation
		# and already face left toward the enemy line. Mirroring is
		# applied inside V2AnimView around the stand-point pivot, so
		# attack motion, weapons and future effect layers stay
		# consistent. HUD is a sibling layer and never mirrors.
		view.set_facing_flip(u.side == V2BattleUnit.SIDE_ENEMY)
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


## Global pixels-per-source-unit for this viewport: a unit whose
## idle clip content is REF_SRC_H source px tall renders at
## UNIT_H_FRAC of the viewport height, times the V2.12D.4 camera
## zoom (_zoom) that pulls the whole battlefield back when large
## enemies need the room. Every measurable actor shares the SAME
## scale — relative sizes are never normalized per-actor.
func _source_scale_for(view: V2BattleActorView) -> float:
	if size.y <= 1.0:
		return -1.0
	var ref_h := _ref_h_for(view.clip_dir)
	if ref_h <= 0.0:
		return -1.0   # unmeasurable (synthetic/missing) -> fit-to-view
	var base := size.y * UNIT_H_FRAC / REF_SRC_H * _zoom
	# absolute screen bound (safety only): never draw taller than
	# MAX_SPRITE_H_FRAC of the viewport even if zoom math underflowed
	var cap := MAX_SPRITE_H_FRAC * size.y / ref_h
	return minf(base, cap)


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


## V2.12D.4 formation-aware camera zoom. Computes the largest zoom
## in [MIN_WORLD_ZOOM, 1.0] such that:
##   - the tallest actor's idle sprite fits between the sky margin
##     and the shared ground line, and
##   - each side's total required sprite span (sum of measured idle
##     widths + gaps) fits inside its formation band.
## Actors without measurable clip data are excluded — they keep
## fit-to-view fallback rendering.
func _compute_world_zoom() -> void:
	_zoom = 1.0
	if state == null or size.x <= 1.0 or size.y <= 1.0:
		return
	var base := size.y * UNIT_H_FRAC / REF_SRC_H
	if base <= 0.0:
		return
	var avail_h := maxf(size.y * GROUND_FRAC \
		- size.y * TOP_MARGIN_FRAC, 1.0)
	var max_ref_h := 0.0
	var need := {"ally": 0.0, "enemy": 0.0}
	var cnt := {"ally": 0, "enemy": 0}
	for u in state.units:
		var v: V2BattleActorView = _views.get(u.uid, null)
		if v == null:
			continue
		var ref_h := _ref_h_for(v.clip_dir)
		if ref_h <= 0.0:
			continue
		max_ref_h = maxf(max_ref_h, ref_h)
		var ext := _extent_src_for(v.clip_dir)
		# fallback aspect for clips missing extent metadata
		var w_src := (ext.x + ext.y) if ext.x >= 0.0 else ref_h * 1.6
		var key := "enemy" if u.is_enemy else "ally"
		need[key] = float(need[key]) + w_src * base
		cnt[key] = int(cnt[key]) + 1
	var zoom := 1.0
	if max_ref_h > 0.0:
		zoom = minf(zoom, avail_h / (max_ref_h * base))
	for key in ["ally", "enemy"]:
		if int(cnt[key]) <= 0:
			continue
		var band := (ALLY_X1 - ALLY_X0) * size.x \
			if key == "ally" else (ENEMY_X1 - ENEMY_X0) * size.x
		var req := float(need[key]) \
			+ float(cnt[key]) * ROW_GAP_PX
		if req > band:
			zoom = minf(zoom, band / req)
	_zoom = clampf(zoom, MIN_WORLD_ZOOM, 1.0)


func _apply_actor_scale(view: V2BattleActorView) -> void:
	view.set_source_scale(_source_scale_for(view))


## Position every actor view on the shared ground line.
## Allies: left region, left-to-right in unit order.
## Enemies: right region, left-to-right in unit order.
## Recomputed on resize so all aspect ratios stay coherent.
func _layout_actors() -> void:
	if actor_layer == null or state == null or size.x <= 1.0 \
			or size.y <= 1.0:
		return
	_compute_world_zoom()
	var ground_y := size.y * GROUND_FRAC
	var view_h := size.y * VIEW_H_FRAC
	var allies: Array = []
	var enemies: Array = []
	for u in state.units:
		var v: V2BattleActorView = _views.get(u.uid, null)
		if v == null:
			continue
		_apply_actor_scale(v)
		if u.is_enemy:
			enemies.append(v)
		else:
			allies.append(v)
	_place_row(allies, ALLY_X0, ALLY_X1, ground_y, view_h)
	_place_row(enemies, ENEMY_X0, ENEMY_X1, ground_y, view_h)


func _place_row(views: Array, x0f: float, x1f: float,
		ground_y: float, view_h: float) -> void:
	var n := views.size()
	if n == 0:
		return
	var x0 := size.x * x0f
	var x1 := size.x * x1f
	var slot := (x1 - x0) / float(n)
	var hud := V2BattleActorView.HUD_H
	# feet anchor sits at anim_bottom*0.96; anim occupies the view
	# minus the HUD strip, so feet_local ≈ (view_h - hud) * 0.96
	var feet_local := (view_h - hud) * 0.96
	var top := ground_y - feet_local
	# V2.12D.3: giant authored sprites (bosses ~1600px wide) make
	# naive per-actor edge clamping collapse the whole row onto one
	# boundary. Desired centers stay evenly spaced; clamps keep each
	# sprite on screen, then a relaxation pass preserves left-to-right
	# order with a minimum separation so actors never stack exactly.
	var desired: Array = []
	for i in range(n):
		desired.append(x0 + slot * (float(i) + 0.5))
	var min_gap := clampf(slot * 0.22, 36.0, 110.0)
	# assign view sizes BEFORE measuring extents so the unmeasurable
	# fallback (view.size.x * 0.4) uses this layout's real width
	var w_each := clampf(slot * 0.86, 150.0, 340.0)
	for v0 in views:
		(v0 as V2BattleActorView).size = Vector2(w_each, view_h)
	var cxs: Array = []
	var lefts: Array = []
	var rights: Array = []
	for i in range(n):
		var v: V2BattleActorView = views[i]
		var ext := _screen_extents(v)
		lefts.append(ext.x)
		rights.append(ext.y)
		var lo := ext.x * 1.08 + 8.0
		var hi := size.x - ext.y * 1.08 - 8.0
		var cx: float
		if lo >= hi:
			# sprite wider than the screen — centre on its slot
			cx = desired[i]
		else:
			cx = clampf(desired[i], lo, hi)
		cxs.append(cx)
	# V2.12D.4: order-preserving relaxation with MEASURED separation —
	# adjacent actors keep (right edge of left actor) + gap + (left
	# edge of right actor) clear, using each sprite's real idle
	# extents so bosses never silently overlap neighbours.
	for _pass in range(3):
		for i in range(1, n):
			var need_gap: float = maxf(min_gap,
				float(rights[i - 1]) + float(lefts[i]) + ROW_GAP_PX)
			if float(cxs[i]) < float(cxs[i - 1]) + need_gap:
				cxs[i] = float(cxs[i - 1]) + need_gap
		# pull any actor pushed past its own right-edge bound back in,
		# then re-check separation from the right edge inward
		for i in range(n - 1, -1, -1):
			var v2: V2BattleActorView = views[i]
			var ext2 := _screen_extents(v2)
			var bound := size.x - ext2.y * 1.08 - 8.0
			if bound > 8.0 and float(cxs[i]) > bound:
				cxs[i] = bound
		for i in range(n - 2, -1, -1):
			var need_gap2: float = maxf(min_gap,
				float(rights[i]) + float(lefts[i + 1]) + ROW_GAP_PX)
			var lim: float = float(cxs[i + 1]) - need_gap2
			if float(cxs[i]) > lim:
				cxs[i] = lim
	for i in range(n):
		var v: V2BattleActorView = views[i]
		var cx: float = cxs[i]
		v.position = Vector2(cx - v.size.x * 0.5, top)


## On-screen distance from the actor's ground-anchor x to the left
## and right edges of its reference (idle) sprite, in pixels.
func _screen_extents(view: V2BattleActorView) -> Vector2:
	var s: float = view.anim.source_scale
	if s <= 0.0:
		return Vector2(view.size.x * 0.4, view.size.x * 0.4)
	# cache SOURCE-pixel extents (scale-independent) — caching the
	# scaled values froze whatever scale was active on first layout
	if not _clip_extent.has(view.clip_dir):
		var e := V2BattleAssets.reference_clip_extent(view.clip_dir)
		_clip_extent[view.clip_dir] = Vector2(
			float(e.get("left", -1.0)),
			float(e.get("right", -1.0))) \
			if not e.is_empty() else Vector2(-1.0, -1.0)
	var v: Vector2 = _clip_extent[view.clip_dir]
	if v.x < 0.0:
		return Vector2(view.size.x * 0.4, view.size.x * 0.4)
	# mirrored actors swap their source-space left/right extents
	if view.anim.flip_h:
		return Vector2(v.y * s, v.x * s)
	return Vector2(v.x * s, v.y * s)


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
	boss_panel.visible = true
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


## QA/diagnostics: per-actor layout + scale snapshot.
## feet_y is the computed ground-line position in viewport coords.
func layout_report() -> Array:
	var out: Array = []
	if state == null:
		return out
	var ground_y := size.y * GROUND_FRAC
	for u in state.units:
		var v: V2BattleActorView = _views.get(u.uid, null)
		if v == null:
			continue
		var gp := v.global_position
		var feet_local := (v.size.y - V2BattleActorView.HUD_H) * 0.96
		out.append({
			"uid": u.uid, "name": u.display_name,
			"side": "enemy" if u.is_enemy else "ally",
			"rect": [snappedf(gp.x, 0.1),
				snappedf(gp.y, 0.1),
				snappedf(v.size.x, 0.1),
				snappedf(v.size.y, 0.1)],
			"feet_y": snappedf(gp.y + feet_local, 0.1),
			"ground_y": snappedf(ground_y, 0.1),
			"scale": snappedf(v.anim.source_scale, 0.001),
			"zoom": snappedf(_zoom, 0.001),
			"flip": v.anim.flip_h,
			"foot_lift": snappedf(v.anim.foot_lift_src, 0.1),
			"ref_h": _clip_ref_h.get(v.clip_dir, -1.0),
			"real": v.real_asset,
			"clips": V2BattleAssets.available_clips(v.clip_dir).size(),
			"sem": v.current_sem})
	return out
