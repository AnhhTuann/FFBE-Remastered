class_name V2BattleActorView
extends Control
## Battle actor presentation node (V2.12D).
##
## Wraps a V2AnimView with name/HP/MP bars, status-effect chips,
## barrier badge, target highlight and floating combat text.
## Presentation only — all values come from V2BattleUnit snapshots
## and engine events; this node never computes combat outcomes.
##
## Animation states are semantic ("attack", "magic", ...) resolved
## to baked clip basenames via CLIP_CANDIDATES. Single-frame pose
## stubs (dead/dying/jump/limit_move) are held as poses while the
## presenter drives engine-side motion (lunge/jump arc).

signal actor_clicked(actor_uid: int)

const CLIP_CANDIDATES := {
	"idle": ["idle", "standby"],
	"ready": ["standby", "idle"],
	"attack": ["atk", "attack"],
	"magic": ["magic_atk", "magic"],
	"limit": ["limit_atk", "limit"],
	"limit_move": ["limit_move", "move", "jump"],
	"move": ["move", "jump"],
	"jump": ["jump", "move"],
	"dead": ["dead"],
	"dying": ["dying", "dead"],
	"victory": ["win", "victory", "win_before"],
	"damage": ["damage"],
	"guard": ["guard", "standby", "idle"],
}
# states that should hold their last frame instead of returning idle
const HOLD_STATES := ["dead", "dying", "victory"]
# semantic states whose resolved clip must loop (basenames like
# "standby"/"move" are not in V2AnimView.LOOPING)
const LOOP_STATES := ["idle", "ready", "move", "guard"]
# HUD strip height reserved below the sprite ground line
const HUD_H := 110.0

var actor_uid := -1
var side := "ally"
var unit_name := ""
var clip_dir := ""
var real_asset := false     # true = real FFBE baked clips
var current_sem := ""       # last semantic state requested

var anim: V2AnimView = null
var sprite_box: Control = null   # V2.12D.4: sprite-only layer — HUD
                                 # siblings never inherit its
                                 # rotation/scale/modulate transforms
var hp_bar: ProgressBar = null
var mp_bar: ProgressBar = null
var lb_bar: ProgressBar = null
var hp_label: Label = null
var mp_label: Label = null
var lb_label: Label
var hud_width := 100.0
var lunge_clearance := 46.0
var name_label: Label = null
var status_row: HBoxContainer = null
var barrier_label: Label = null
var highlight: Panel = null
var lane_ground := 0.0
var retiring := false
var float_layer: Control = null

var _base_pos := Vector2.ZERO
var _lunge: Tween = null
var _float_tweens: Array = []
var scheduled := false
var _playback_rate := 1.0
var _hold_return := &"idle"


func _init() -> void:
	custom_minimum_size = Vector2(100, HUD_H + 24)
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(_on_gui_input)

	# target highlight ring (behind sprite)
	highlight = Panel.new()
	highlight.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	highlight.offset_bottom = -HUD_H
	highlight.visible = false
	var hsb := StyleBoxFlat.new()
	hsb.bg_color = Color(0, 0, 0, 0)
	hsb.border_color = CrimsonTheme.COPPER
	hsb.set_border_width_all(3)
	hsb.set_corner_radius_all(10)
	highlight.add_theme_stylebox_override("panel", hsb)
	# V2.12D.5.1: the ring is purely visual — without IGNORE it
	# swallowed every click over the actor so gui_input never
	# reached the view's actor_clicked signal.
	highlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(highlight)

	# V2.12D.4: sprite visuals live in their own layer so death/corpse
	# rotation and dimming never reach the HUD — name/HP/MP/LB bars,
	# status chips and floating text stay screen-upright (owner QA:
	# enemy HP bars used to rotate and fall together with sprites).
	sprite_box = Control.new()
	sprite_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sprite_box.offset_top = 8
	sprite_box.offset_bottom = -HUD_H
	sprite_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(sprite_box)

	anim = V2AnimView.new()
	anim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# V2.12D.5.1: the shared-scale layout sizes the sprite region to
	# the actor's real proportions — small actors legitimately get
	# regions under V2AnimView's 160px editor minimum, which would
	# otherwise inflate _ground_anchor() and sink their feet.
	anim.custom_minimum_size = Vector2.ZERO
	anim.show_status = false
	anim.anim_finished.connect(_on_anim_finished)
	sprite_box.add_child(anim)

	name_label = Label.new()
	name_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	name_label.offset_top = -110
	name_label.offset_bottom = -89
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", 15)
	name_label.add_theme_color_override("font_color", CrimsonTheme.TEXT)
	name_label.clip_text = true
	add_child(name_label)

	hp_label = _number(-90)
	mp_label = _number(-72)
	lb_label = _number(-54)
	lb_bar = ProgressBar.new()
	lb_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	lb_bar.offset_left = 10
	lb_bar.offset_right = -10
	lb_bar.offset_top = -50
	lb_bar.offset_bottom = -40
	lb_bar.min_value = 0
	lb_bar.max_value = 100
	lb_bar.show_percentage = false
	lb_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lbbg := StyleBoxFlat.new()
	lbbg.bg_color = Color(0.05, 0.03, 0.04, 0.85)
	lbbg.set_corner_radius_all(2)
	lb_bar.add_theme_stylebox_override("background", lbbg)
	var lbfill := StyleBoxFlat.new()
	lbfill.bg_color = CrimsonTheme.ELEMENT
	lbfill.set_corner_radius_all(2)
	lb_bar.add_theme_stylebox_override("fill", lbfill)
	add_child(lb_bar)

	_bar("hp", -86, CrimsonTheme.HP)
	_bar("mp", -68, CrimsonTheme.MP)

	status_row = HBoxContainer.new()
	status_row.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	status_row.offset_top = -36
	status_row.offset_bottom = -16
	status_row.alignment = BoxContainer.ALIGNMENT_CENTER
	status_row.add_theme_constant_override("separation", 3)
	add_child(status_row)

	barrier_label = Label.new()
	barrier_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	barrier_label.offset_top = -16
	barrier_label.offset_bottom = 0
	barrier_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	barrier_label.add_theme_font_size_override("font_size", 11)
	barrier_label.add_theme_color_override("font_color",
		CrimsonTheme.ELEMENT)
	add_child(barrier_label)

	float_layer = Control.new()
	float_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	float_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(float_layer)

	# V2.12D.5.1: the whole view rect is ONE click target — HUD
	# labels/bars/sprite internals must never intercept clicks meant
	# for actor_clicked (they are visual only).
	_click_through(self)


func _click_through(n: Node) -> void:
	for c in n.get_children():
		if c is Control:
			c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_click_through(c)


func _number(top: float) -> Label:
	var label := Label.new()
	label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	label.offset_top = top
	label.offset_bottom = top + 18
	label.offset_left = 6
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", CrimsonTheme.TEXT)
	label.add_theme_color_override("font_outline_color", CrimsonTheme.BG)
	label.add_theme_constant_override("outline_size", 2)
	add_child(label)
	return label


# Reserve the widest possible current value before layout. Damage never
# changes the slot width, including with fonts using proportional digits.
func _reserve_numbers(unit) -> void:
	var font := hp_label.get_theme_font("font")
	var px := hp_label.get_theme_font_size("font_size")
	var digit := 0.0
	for i in 10:
		digit = maxf(digit, font.get_string_size(str(i), HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)
	var width := 0.0
	for stat in [["HP", unit.hp_max], ["MP", unit.mp_max], ["LB", 100]]:
		if stat[1] <= 0:
			continue
		var fixed := "%s /%d" % stat
		width = maxf(width, font.get_string_size(fixed, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
			+ digit * str(stat[1]).length())
	width = ceilf(width) + 6
	for label in [hp_label, mp_label, lb_label]:
		label.offset_right = 6 + width
	for bar in [hp_bar, mp_bar, lb_bar]:
		bar.offset_left = 12 + width
	hud_width = 12 + width + (24 if unit.is_enemy else 32) + 10


func _has_point(point: Vector2) -> bool:
	# The HUD is informational. Keep the selectable region on the body.
	return point.y >= 0 and point.y < size.y - HUD_H and point.x >= 0 and point.x < size.x


func _bar(kind: String, top_off: float, color: Color) -> void:
	var p := ProgressBar.new()
	p.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	p.offset_left = 10
	p.offset_right = -10
	p.offset_top = top_off
	p.offset_bottom = top_off + 10
	p.min_value = 0
	p.max_value = 100
	p.show_percentage = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.03, 0.04, 0.85)
	bg.set_corner_radius_all(3)
	bg.content_margin_top = 1
	bg.content_margin_bottom = 1
	p.add_theme_stylebox_override("background", bg)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(3)
	p.add_theme_stylebox_override("fill", fill)
	add_child(p)
	if kind == "hp":
		hp_bar = p
	else:
		mp_bar = p


## Configure the actor. `unit` is a V2BattleUnit (live ref — bars are
## refreshed from it after each presentation beat).
func setup(unit, p_clip_dir: String, p_real: bool) -> void:
	actor_uid = unit.uid
	side = unit.side
	unit_name = unit.display_name
	clip_dir = p_clip_dir
	real_asset = p_real
	name_label.text = unit_name
	anim.clip_dir = clip_dir
	anim.fallback_texture = null
	anim.return_state = &"idle"
	if clip_dir == "":
		current_sem = "none"
		anim.play(&"")   # explicit no-clip placeholder (labeled)
	_reserve_numbers(unit)
	set_bars(unit)
	play_state("idle")


## V2.12D.2: pixels-per-source-unit for this actor's V2AnimView.
## <= 0 falls back to legacy fit-to-view.
func set_source_scale(s: float) -> void:
	anim.source_scale = s
	# V2.12D.4: re-derive the draw rect immediately — scale changes
	# on resize must not wait for the next animated frame advance.
	if anim._state != &"":
		anim._apply_frame()


## V2.12D.3: mirror the sprite around its stand point (allies —
## FFBE unit art is authored facing screen-left).
func set_facing_flip(on: bool) -> void:
	anim.flip_h = on
	anim._apply_flip()


## V2.12D.3: per-subject feet line in source px (transparent rows
## under the lowest opaque pixel, measured on the idle clip).
## >= 0 stabilises the ground anchor across all clips.
func set_foot_lift(src_px: float) -> void:
	anim.foot_lift_src = src_px
	if anim._state != &"":
		anim._apply_frame()


## True while a hold-state (dead/dying/victory) clip is active —
## flinches and re-triggers must not interrupt it.
func in_hold_state() -> bool:
	return HOLD_STATES.has(current_sem)


func _on_gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed \
			and ev.button_index == MOUSE_BUTTON_LEFT:
		actor_clicked.emit(actor_uid)


# ---------------- animation ----------------

## Resolve a semantic state to an available baked clip basename.
func resolve_clip(semantic: String) -> String:
	if clip_dir == "":
		return ""
	for cand in CLIP_CANDIDATES.get(semantic, [semantic]):
		if FileAccess.file_exists(
				clip_dir.path_join(cand + ".json")):
			return cand
	return ""


## Play a semantic animation state. Returns the resolved clip name or
## "" when no clip exists (caller falls back to engine-driven motion).
## Loop-intent states (idle/ready/move/guard) force clip looping;
## action states stay one-shot and return to idle via return_state.
func play_state(semantic: String, restart := true) -> String:
	var clip := resolve_clip(semantic)
	if clip == "":
		return ""
	current_sem = semantic
	# hold-pose states park on their last frame
	anim.return_state = &"" if HOLD_STATES.has(semantic) else &"idle"
	var loop_mode := 1 if LOOP_STATES.has(semantic) else -1
	if not anim.play(StringName(clip), restart, loop_mode) or (semantic in ["limit","magic","attack"] and anim._view.texture == null):
		return ""
	return clip


func _on_anim_finished(done: StringName) -> void:
	## Chain dying -> dead when both clips exist (FFBE death is a
	## two-stage collapse; actors without clips keep the tween
	## fallback driven by the presenter).
	if current_sem == "dying" and done != &"dead":
		if resolve_clip("dead") != "":
			play_state("dead")


func current_clip() -> String:
	return str(anim.current_state())


func is_anim_playing() -> bool:
	return anim.is_playing()


## Engine-driven approach motion for actors without attack clips
## (enemies currently bake idle only). `dir` is the SCREEN-space
## lunge direction (+1 = right, -1 = left) — the presenter passes
## it toward the opponent's side of the field (V2.12D.4).
func lunge(dir: float, duration := 0.45) -> void:
	if _lunge and _lunge.is_valid():
		_lunge.kill()
	_lunge = create_tween().set_speed_scale(_playback_rate)
	var home := Vector2(0, 8)
	var off := Vector2(dir * lunge_clearance, -14.0)
	_lunge.tween_property(sprite_box, "position", home + off, duration * 0.4) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_lunge.tween_property(sprite_box, "position", home, duration * 0.6) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## Small hit flinch — used when no damage clip exists.
func flinch() -> void:
	if _lunge and _lunge.is_valid():
		_lunge.kill()
	var home := Vector2(0, 8)
	_lunge = create_tween().set_speed_scale(_playback_rate)
	# knockback pushes AWAY from the attacker: allies stand on the
	# right (V2.12D.4 formation) and are hit from the left -> recoil
	# right (+x); enemies on the left recoil left (-x).
	_lunge.tween_property(sprite_box, "position",
		home + Vector2(10 if side == "ally" else -10, 0), 0.08)
	_lunge.tween_property(sprite_box, "position", home, 0.18) \
		.set_trans(Tween.TRANS_QUAD)


## V2.12D.4: corpse fallback must ONLY transform the sprite layer —
## rotating/dimming the whole view used to carry the HUD (HP bars
## visibly fell over with the body). HUD stays upright and readable.
func corpse_fallback() -> void:
	var box := sprite_box
	box.pivot_offset = Vector2(box.size.x * 0.5, box.size.y * 0.9)
	var tw := create_tween()
	tw.tween_property(box, "modulate", Color(0.45, 0.4, 0.4), 0.6)
	tw.parallel().tween_property(box, "rotation", 0.35, 0.6) \
		.set_trans(Tween.TRANS_QUAD)


## V2.12D.2: damage-reaction clip when the unit bakes one.
## Returns true when a real clip played; false → caller uses
## flinch()/flash() fallbacks. Hold states are never interrupted.
func flinch_clip() -> bool:
	if in_hold_state():
		return false
	return play_state("damage") != ""


# ---------------- bars / status ----------------

func set_bars(unit) -> void:
	if hp_bar == null:
		return
	var hp_pct := 0.0 if unit.hp_max <= 0 \
		else clampf(float(unit.hp) / float(unit.hp_max) * 100.0,
			0.0, 100.0)
	hp_bar.value = hp_pct
	hp_label.text = "HP %d/%d" % [unit.hp, unit.hp_max]
	if mp_bar:
		var mp_pct := 0.0 if unit.mp_max <= 0 \
			else clampf(float(unit.mp) / float(unit.mp_max) * 100.0,
				0.0, 100.0)
		mp_bar.value = mp_pct
		mp_bar.visible = unit.mp_max > 0
	if mp_label:
		mp_label.text = "MP %d/%d" % [unit.mp, unit.mp_max] \
			if unit.mp_max > 0 else ""
		mp_label.visible = unit.mp_max > 0
	# V2.12D.3: LB gauge from engine state — allies always show the
	# bar (gauge builds from actions); enemies only when non-zero.
	if lb_bar:
		lb_bar.max_value = unit.lb_max
		var lb: int = unit.lb_gauge
		lb_bar.value = lb
		lb_label.text = "LB %d/%d" % [lb,unit.lb_max]
		lb_bar.visible = unit.side != "enemy" or lb > 0.0
		lb_label.visible = lb_bar.visible
	if not unit.alive:
		name_label.modulate = Color(0.55, 0.5, 0.5)
	else:
		name_label.modulate = Color.WHITE


## Refresh status/buff/barrier chips from an engine-provided summary:
## {statuses: [{name, turns, kind}], buffs: [{label, turns, debuff}],
##  barrier: int}
func refresh_effects(summary: Dictionary) -> void:
	for c in status_row.get_children():
		status_row.remove_child(c)
		c.queue_free()
	var chips: Array = []
	for s in summary.get("statuses", []):
		chips.append({"text": str(s.get("glyph", "?")),
			"turns": int(s.get("turns", 0)),
			"color": CrimsonTheme.WARNING,
			"tip": str(s.get("name", ""))})
	for b in summary.get("buffs", []):
		var col: Color = CrimsonTheme.ERROR \
			if b.get("debuff", false) else CrimsonTheme.SUCCESS
		chips.append({"text": str(b.get("glyph", "B")),
			"turns": int(b.get("turns", 0)),
			"color": col, "tip": str(b.get("label", ""))})
	var slots := maxi(1, int(size.x / 44))
	for i in range(mini(chips.size(), slots)):
		var ch: Dictionary = chips[i]
		var p := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.09, 0.06, 0.07, 0.9)
		sb.border_color = ch["color"]
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(3)
		sb.content_margin_left = 4
		sb.content_margin_right = 4
		sb.content_margin_top = 1
		sb.content_margin_bottom = 1
		p.add_theme_stylebox_override("panel", sb)
		var l := Label.new()
		l.text = "%s%d" % [ch["text"], ch["turns"]] \
			if ch["turns"] > 0 else str(ch["text"])
		if i == slots - 1 and chips.size() > slots:
			l.text = "+%d" % (chips.size() - i)
		l.clip_text = true
		l.custom_minimum_size.x = 32
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", 10)
		l.add_theme_color_override("font_color", ch["color"])
		l.tooltip_text = ch["tip"]
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(l)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		status_row.add_child(p)
	var barrier := int(summary.get("barrier", 0))
	barrier_label.text = "◆ %d" % barrier if barrier > 0 else ""
	barrier_label.visible = barrier > 0


func set_highlight(on: bool, valid := true) -> void:
	highlight.visible = on
	var sb: StyleBoxFlat = highlight.get_theme_stylebox("panel")
	sb.border_color = CrimsonTheme.SUCCESS if valid \
		else CrimsonTheme.ERROR


# ---------------- feedback ----------------

func flash() -> void:
	var tw := create_tween()
	anim.modulate = Color(1.6, 1.25, 1.15)
	tw.tween_property(anim, "modulate", Color.WHITE, 0.25)


func retire_after_pose(fallback: bool) -> void:
	if retiring:
		return
	retiring = true
	if fallback:
		await get_tree().create_timer(0.6).timeout
	else:
		while is_anim_playing() and current_sem in ["dying", "dead"]:
			await get_tree().process_frame
	var fade := create_tween()
	fade.tween_property(self, "modulate:a", 0.0, 0.25)
	await fade.finished
	hide()
	retiring = false


## Floating combat text (damage numbers, heals, misses).
func float_text(text: String, color: Color, big := false) -> void:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size",
		34 if big else 24)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color",
		Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.size = Vector2(160, 40)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.position = Vector2(size.x * 0.5 - 80, size.y * 0.35)
	if scheduled:
		# Keep concurrent feedback in separate rows above the numeric HUD.
		var rows := clampi(int((size.y - HUD_H) / 28), 1, 5)
		var columns := 2 if size.x >= 236 else 1
		var count := float_layer.get_child_count()
		if count >= columns * rows:
			var old := float_layer.get_child(0)
			float_layer.remove_child(old)
			old.queue_free()
		l.add_theme_font_size_override("font_size", 16 if text.length() > 6 else 19)
		l.add_theme_stylebox_override("normal", CrimsonTheme.stylebox(Color(CrimsonTheme.BG,0.88),
			CrimsonTheme.BURGUNDY,1,4,1.0))
		l.size = Vector2(112,26)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.z_index = 3
		float_layer.add_child(l)
		for i in float_layer.get_child_count():
			var entry := float_layer.get_child(-1-i) as Label
			var col := i % columns
			var x := (size.x - 114.0 * columns) * 0.5 + col * 114.0
			entry.position = Vector2(x, maxf(0.0, size.y-HUD_H-28.0*(1+floori(float(i)/columns))))
		var fade := l.create_tween().set_speed_scale(_playback_rate)
		fade.tween_property(l, "modulate:a", 0.0, 0.32).set_delay(0.55)
		fade.tween_callback(l.queue_free)
		_float_tweens = _float_tweens.filter(func(t):return t.is_valid())
		_float_tweens.append(fade)
		return
	l.pivot_offset = Vector2(80, 20)
	float_layer.add_child(l)
	var tw := l.create_tween().set_speed_scale(_playback_rate)
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y - 56, 0.9)
	tw.tween_property(l, "modulate:a", 0.0, 0.9) \
		.set_delay(0.35)
	tw.set_parallel(false)
	tw.tween_callback(l.queue_free)
	_float_tweens = _float_tweens.filter(func(t):return t.is_valid())
	_float_tweens.append(tw)


func set_playback_rate(rate: float) -> void:
	_playback_rate = rate
	anim.set_speed(rate)
	for t in _float_tweens + [_lunge]:
		if t and t.is_valid():
			t.set_speed_scale(rate)


func recover() -> void:
	if _lunge and _lunge.is_valid():
		_lunge.kill()
	sprite_box.position = Vector2(0, 8)
	play_state("idle", false)
