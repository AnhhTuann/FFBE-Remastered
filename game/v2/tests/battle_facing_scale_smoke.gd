extends SceneTree
## V2.12D.4 battle fidelity smoke test (headless).
## Covers the milestone's presentation contracts:
##   - facing: ORIGINAL FFBE orientation — enemies render mirrored
##     (they stand LEFT and face RIGHT toward the party); allies keep
##     authored orientation (they stand RIGHT and face LEFT). FFBE
##     unit and monster art is authored facing screen-left.
##   - formation: enemies occupy the LEFT band, allies the RIGHT band
##   - scale: a common projection capped by measured lane occupancy
##   - feet anchor: per-subject foot_lift measured from idle clips
##   - HUD: decoupled from sprite transforms (V2.12D.4 regression —
##     enemy HP bars used to rotate/fall with death tweens)
##   - HUD: LB gauge driven by engine lb_gauge; boss bar only for
##     single-enemy encounters; MP row hidden when mp_max == 0
##
## Run: godot --headless --path game -s res://v2/tests/battle_facing_scale_smoke.gd

var _failures := 0
var _checks := 0

const ENGINE_FIXTURE := "res://v2/tests/fixtures/combat_engine"
const SCEN_DIR := "res://v2/tests/fixtures/battle_scenarios"
const REAL_SCEN_DIR := "../content-local/combat/scenarios"


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, name: String) -> void:
	_checks += 1
	if cond:
		print("PASS  %s" % name)
	else:
		_failures += 1
		printerr("FAIL  %s" % name)


func _scenario(name: String) -> V2BattleScenario:
	return V2BattleScenario.load(
		ProjectSettings.globalize_path(SCEN_DIR).path_join(name))


func _run() -> void:
	await process_frame
	_check(not V2BattlePresenter.facing_flip({"authored":"right"}, true), "native right")
	_check(not V2BattlePresenter.facing_flip({"baked_flip":true}, true), "no double flip")
	_check(V2BattlePresenter.facing_flip({"authored":"right"}, false), "ally override")
	_check(V2BattleAssets.unique_alias("a", {"a":"123", "b":"123"}) == "", "alias collision")
	_check(V2BattleAssets.unique_alias("a", {"a":"123"}) == "123", "unique alias")
	await _test_facing_and_hud("synthetic_basic.json", "basic")
	await _test_formation_order()
	await _test_hud_decoupling()
	await _test_real_scale_if_present()
	print("----")
	print("battle_facing_scale_smoke: %d checks, %d failures"
		% [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _start(sc: V2BattleScenario) -> V2BattlePresenter:
	var ad := V2CombatDataAdapter.new(
		ProjectSettings.globalize_path(ENGINE_FIXTURE))
	var p := V2BattlePresenter.new()
	root.add_child(p)
	p.adapter = ad
	p.start_battle(sc)
	# headless: give the presenter a deterministic canvas size so
	# layout math runs (window may report 0x0 offscreen)
	p.size = Vector2(1920, 1080)
	p._layout_actors()
	return p


func _test_facing_and_hud(scen: String, tag: String) -> void:
	var p := _start(_scenario(scen))
	await process_frame
	var allies := 0
	var enemies := 0
	for u in p.state.units:
		var v: V2BattleActorView = p._views.get(u.uid, null)
		if v == null:
			continue
		if u.is_enemy:
			enemies += 1
			_check(v.anim.flip_h,
				"%s: enemy uid=%d mirrored to face right" % [tag, u.uid])
		else:
			allies += 1
			_check(not v.anim.flip_h,
				"%s: ally uid=%d authored facing (faces left)" % [tag, u.uid])
			# HUD contract: LB bar exists and is driven by engine state
			_check(v.lb_bar != null, "%s: ally has lb_bar" % tag)
			_check(is_equal_approx(v.lb_bar.max_value, 100.0),
				"%s: lb_bar range 0..100" % tag)
			if u.mp_max <= 0:
				_check(not v.mp_bar.visible,
					"%s: mp bar hidden when mp_max=0" % tag)
	# single-enemy scenario -> boss strip visible
	if enemies == 1:
		_check(p.boss_panel.visible,
			"%s: boss bar visible for single enemy" % tag)
		var foe = null
		for u in p.state.units:
			if u.is_enemy:
				foe = u
		_check(p.boss_name.text == foe.display_name,
			"%s: boss bar shows enemy name" % tag)
	else:
		_check(not p.boss_panel.visible,
			"%s: boss bar hidden for multi-enemy" % tag)
	p.queue_free()


func _test_formation_order() -> void:
	# synthetic_multi has multiple allies + enemies — verify actor
	# centers stay ordered left-to-right within each side and inside
	# the viewport after layout.
	var path := ProjectSettings.globalize_path(SCEN_DIR) \
		.path_join("synthetic_multi.json")
	if not FileAccess.file_exists(path):
		_check(true, "formation: synthetic_multi absent (skip)")
		return
	var sc := _scenario("synthetic_multi.json")
	for i in 4:
		sc.allies().append(sc.allies()[0].duplicate(true))
	for i in 2:
		sc.enemies().append(sc.enemies()[0].duplicate(true))
	var p := _start(sc)
	_check(p._views.size() == 10, "six allies and four enemies")
	await process_frame
	var ally_cx: Array = []
	var enemy_cx: Array = []
	for u in p.state.units:
		var v: V2BattleActorView = p._views.get(u.uid, null)
		if v == null:
			continue
		var cx := v.position.x + v.size.x * 0.5
		if u.is_enemy:
			enemy_cx.append(cx)
		else:
			ally_cx.append(cx)
	ally_cx.sort()
	enemy_cx.sort()
	var ordered := true
	for i in range(1, ally_cx.size()):
		if float(ally_cx[i]) <= float(ally_cx[i - 1]):
			ordered = false
	for i in range(1, enemy_cx.size()):
		if float(enemy_cx[i]) <= float(enemy_cx[i - 1]):
			ordered = false
	_check(ordered, "formation: actor centers strictly ordered")
	if not ally_cx.is_empty() and not enemy_cx.is_empty():
		_check(float(enemy_cx[-1]) < float(ally_cx[0]),
			"formation: enemies left of allies (original FFBE)")
	for canvas in [Vector2(1280, 720), Vector2(1920, 1080)]:
		p.size = canvas
		p._layout_actors()
		var lanes := {}
		var occupied: Array[Rect2] = []
		for v in p._views.values():
			lanes[v.z_index] = true
			var box: Rect2 = v.get_rect()
			_check(Rect2(Vector2.ZERO, canvas).encloses(box), "cell within viewport")
			for other in occupied:
				_check(not other.intersects(box), "disjoint actor cells")
			occupied.append(box)
		_check(lanes.size() > 1, "depth lanes")
		var first: V2BattleActorView = p._views.values()[0]
		var statuses := []
		for i in 8:
			statuses.append({"glyph":"S", "turns":2})
		first.refresh_effects({"statuses":statuses, "barrier":25})
		await process_frame
		_check(first.status_row.get_combined_minimum_size().x <= first.size.x, "chip width")
		_check(first.status_row.get_rect().end.y <= first.barrier_label.position.y, "barrier spacing")
		_check(first.hp_label.get_rect().end.x <= first.mp_label.position.x, "numeric columns")
		var last: V2BattleActorView = p._views.values()[-1]
		p._clip_extent[last.clip_dir] = Vector2(800, 800)
		p._layout_actors()
		# V2.12D.5.1 contract: ONE shared world scale — an oversized
		# actor may shrink the whole formation uniformly, but every
		# actor must keep the identical px-per-src and stay inside
		# the viewport. Per-actor independent normalization is gone.
		var uniform := true
		var s0: float = first.anim.source_scale
		for v in p._views.values():
			if absf(v.anim.source_scale - s0) > 0.001:
				uniform = false
		_check(uniform, "oversized foe: shared scale stays uniform")
		_check(p.formation_info.enemy.infeasible == (s0 < V2BattlePresenter.MIN_READABLE_SCALE),
			"oversized foe: readability limit reported")
		for v in p._views.values():
			_check(Rect2(Vector2.ZERO, canvas).encloses(v.get_rect()),
				"oversized foe: cell within viewport")
		p._clip_extent.erase(last.clip_dir)
	p.queue_free()


## V2.12D.4 regression: HUD must NEVER inherit sprite transforms.
## The owner observed enemy HP bars rotating and falling with death
## tweens — sprite visuals now live in sprite_box; bars/labels are
## direct children of the view and must stay upright.
func _test_hud_decoupling() -> void:
	var sc := _scenario("synthetic_multi.json")
	for i in 4:
		sc.allies().append(sc.allies()[0].duplicate(true))
	for i in 2:
		sc.enemies().append(sc.enemies()[0].duplicate(true))
	var p := _start(sc)
	_check(p._views.size() == 10, "six allies and four enemies")
	await process_frame
	var views_ok := true
	var sample: V2BattleActorView = null
	for v in p._views.values():
		var vv: V2BattleActorView = v
		if vv.hp_bar == null or vv.sprite_box == null:
			views_ok = false
			continue
		# HUD widgets must be siblings of sprite_box, not children
		if vv.hp_bar.get_parent() != vv \
				or vv.sprite_box.get_parent() != vv:
			views_ok = false
		if sample == null:
			sample = vv
	_check(views_ok, "hud: bars are siblings of sprite_box")
	if sample != null:
		var hud_rot_before: float = sample.hp_bar.rotation
		var hud_pos_before: Vector2 = sample.hp_bar.position
		sample.corpse_fallback()
		# let the corpse tween run
		for i in range(60):
			await process_frame
		_check(absf(sample.sprite_box.rotation) > 0.01,
			"hud: sprite layer rotates on corpse fallback")
		_check(absf(sample.hp_bar.rotation - hud_rot_before) < 0.001,
			"hud: HP bar stays upright during corpse fallback")
		_check(sample.hp_bar.position.distance_to(hud_pos_before) < 0.5,
			"hud: HP bar position unaffected by sprite transform")
	p.queue_free()


## Real-data checks (local cache only — skipped on CI).
func _test_real_scale_if_present() -> void:
	var small := V2BattleAssets.clip_dir_for(
		"unitform:GL:100000102@base")
	var boss := V2BattleAssets.clip_dir_for(
		"enemy:GL:900000026@base")
	if small == "" or boss == "":
		_check(true, "real scale: baked clips absent (skip)")
		return
	# foot_lift must be measurable and sane for real clips
	var fl: float = V2BattleAssets.foot_lift_for(small)
	_check(fl >= 0.0 and fl < 30.0,
		"real scale: foot_lift measurable (%.1f)" % fl)
	# reference heights must differ — authored sizes are NOT equal
	var h1 := V2BattleAssets.reference_clip_height(small)
	var h2 := V2BattleAssets.reference_clip_height(boss)
	_check(h1 > 0.0 and h2 > 0.0 and absf(h1 - h2) > 50.0,
		"real scale: authored heights differ (%.0f vs %.0f)"
		% [h1, h2])
	# global scale: a real 1v1 battle gives every actor the same
	# px-per-source-px unless the screen bound compresses the boss
	var path := ProjectSettings.globalize_path(REAL_SCEN_DIR) \
		.path_join("A_basic_phys.json")
	if FileAccess.file_exists(path):
		var sc := V2BattleScenario.load(path)
		var ad := V2CombatDataAdapter.new()
		var p := V2BattlePresenter.new()
		root.add_child(p)
		p.adapter = ad
		if p.start_battle(sc):
			p.size = Vector2(1920, 1080)
			p._layout_actors()
			await process_frame
			var scales: Array = []
			for v in p._views.values():
				if v.anim.source_scale > 0.0:
					scales.append(v.anim.source_scale)
			if scales.size() >= 2:
				var same := true
				for s in scales:
					if absf(float(s) - float(scales[0])) > 0.01:
						same = false
				_check(same,
					"real scale: global px-per-src across actors %s"
					% str(scales))
		p.queue_free()
