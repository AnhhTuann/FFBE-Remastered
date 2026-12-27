extends SceneTree
## Exercise Battle Screen on generated inputs only. See tools/combat/acceptance_stage.py.
const ALIAS := "enemy:GL:101001000@base"
const IDS := [101001000, 920002, 920003, 920004]
var mode: String
var screen
var cache: String
var ticks := 0.0
var failures := 0


func _init() -> void:
	call_deferred("_run")


func record(kind: String, values: Dictionary) -> void:
	values["t"] = snappedf(ticks, 0.001)
	values["probe"] = kind
	print("QA ", JSON.stringify(values))


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func scenario(count: int, foes: Array, hp: int) -> V2BattleScenario:
	var sc := V2BattleScenario.load("res://v2/tests/fixtures/battle_scenarios/synthetic_multi.json")
	var ally: Dictionary = sc.allies()[0]
	var foe: Dictionary = sc.enemies()[0]
	sc.data.commands = []
	sc.data.allies = []
	sc.data.enemies = []
	ally.stats.mp = 80
	ally.stats.mag = 50
	ally.abilities = ["ability:GL:900001@base", "ability:GL:900004@base", "ability:GL:900002@base"]
	for i in count:
		sc.allies().append(ally.duplicate(true))
	for id in foes:
		foe.id = "enemy:GL:%d@base" % id
		foe.stats.hp = hp
		sc.enemies().append(foe.duplicate(true))
	return sc


func start(sc: V2BattleScenario) -> void:
	if screen:
		screen.free()
	screen = load("res://v2/screens/battle_screen.gd").new()
	root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen._adapter = V2CombatDataAdapter.new(cache.get_base_dir().path_join("engine"))
	screen.child_entered_tree.connect(func(child):
		if child is V2BattlePresenter:
			child.facing_overrides = {
				"enemy__920002":{"authored":"right"},
				"enemy__920004":{"authored":"left", "baked_flip":true}})
	screen._start_scenario(sc)
	check(screen.presenter != null and screen.presenter.state != null, "screen initialization")


func inspect_layout() -> void:
	var p: V2BattlePresenter = screen.presenter
	var cells: Array[Rect2] = []
	var rows := []
	for u in p.state.units:
		var v: V2BattleActorView = p._views[u.uid]
		var r := v.get_global_rect()
		for c in cells:
			check(not c.intersects(r), "overlapping cells")
		cells.append(r)
		var tex: AtlasTexture = v.anim._view.texture
		check(tex != null and v.is_visible_in_tree(), "visible atlas")
		var body := tex.get_image().get_used_rect() if tex else Rect2i()
		var s := v.anim.source_scale
		var feet := v.anim.global_position.y + v.anim._ground_anchor().y
		check(absf(feet - p.global_position.y - v.lane_ground) < 1, "ground")
		check(v.anim.flip_h == (u.is_enemy and u.display_name not in ["Guard", "Titan"]), "facing")
		check(v.hp_bar.get_global_transform().x.x > 0 and v.name_label.rotation == 0, "upright HUD")
		check(v.hp_bar.get_rect().end.y < v.mp_bar.position.y, "bars")
		rows.append([u.display_name, v.z_index, roundi(feet), snappedf(s, 0.01),
			roundi(body.size.x*s), roundi(body.size.y*s), v.anim.flip_h])
	record("layout", {"size":str(p.size), "rows":rows})


func inspect_slots() -> void:
	var p: V2BattlePresenter = screen.presenter
	var allies := p.state.allies()
	var cells: Array[Rect2] = []
	var previous_ground := -INF
	for unit in p.state.units:
		var v: V2BattleActorView = p._views[unit.uid]
		var box := v.get_global_rect()
		check(p.get_global_rect().encloses(box), "cell clipped")
		check(not p.boss_panel.visible or not box.intersects(p.boss_panel.get_global_rect()), "boss strip overlap")
		check(not v._has_point(v.hp_label.get_rect().get_center()), "HUD excluded from targeting")
		for other in cells:
			check(not box.intersects(other), "HUD or hit region collision")
		var body := V2BattleAssets.idle_body_size(v.clip_dir)
		if not unit.is_enemy:
			var slot := allies.find(unit)
			check(slot % 3 == 0 or v.lane_ground > previous_ground, "top to bottom")
			previous_ground = v.lane_ground
			check(v.z_index == slot % 3, "slot depth")
			var col: Control = p._views[allies[slot - slot % 3].uid]
			check(is_equal_approx(box.get_center().x, col.get_global_rect().get_center().x), "column x")
			if slot >= 3:
				var left: V2BattleActorView = p._views[allies[slot-3].uid]
				check(box.position.x > left.global_position.x and left.lane_ground - v.lane_ground >= p.size.y * 0.05, "column order")
		for pair in [[v.hp_label, v.hp_bar], [v.mp_label, v.mp_bar], [v.lb_label, v.lb_bar]]:
			var label: Label = pair[0]
			if not label.visible:
				continue
			var text_width := label.get_theme_font("font").get_string_size(label.text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
			check(label.size.x >= text_width and not label.clip_text, "numeric clipping")
			check(box.encloses(label.get_global_rect()) and label.get_rect().end.x < pair[1].position.x, "gauge separation")
		record("slot", {"preset":p.formation_info.enemy, "foot":str(Vector2(box.get_center().x, p.global_position.y + v.lane_ground)),
			"hud":str(Rect2(box.position.x,box.end.y-v.HUD_H,box.size.x,v.HUD_H)),
			"separation":cells.map(func(c): return maxf(absf(c.get_center().x-box.get_center().x)-(c.size.x+box.size.x)/2, absf(c.get_center().y-box.get_center().y)-(c.size.y+box.size.y)/2)),
			"uid":unit.uid, "id":unit.unit_id, "resolved":v.clip_dir.get_base_dir().get_file(),
			"source":str(body), "cell":str(box), "scale":v.anim.source_scale, "hp":v.hp_label.text})
		cells.append(box)


# Measure solid fills in the rendered viewport. Shadows, outlines,
# transparent padding, label text and the cell dimensions are excluded.
func measure_bodies(frame: Image, label: String) -> void:
	var p: V2BattlePresenter = screen.presenter
	var heights := {}
	var enemies := []
	var centers := {}
	for unit in p.state.units:
		var view: V2BattleActorView = p._views[unit.uid]
		if not view.visible:
			continue
		var rect := Rect2i(view.sprite_box.get_global_rect())
		var lo := rect.end
		var hi := rect.position - Vector2i.ONE
		var fill := Color("ee8658") if unit.is_enemy else Color("63ccd4")
		for y in range(rect.position.y, rect.end.y):
			for x in range(rect.position.x, rect.end.x):
				var pixel := frame.get_pixel(x, y)
				if absf(pixel.r - fill.r) < 0.01 and absf(pixel.g - fill.g) < 0.01 \
						and absf(pixel.b - fill.b) < 0.01:
					lo = lo.min(Vector2i(x, y))
					hi = hi.max(Vector2i(x, y))
		var extent := hi - lo + Vector2i.ONE
		check(extent.x > 0 and extent.y > 0, "missing body fill")
		var center := (Vector2(lo) + Vector2(hi) + Vector2.ONE) / 2
		if unit.is_enemy:
			var body := V2BattleAssets.idle_body_size(view.clip_dir)
			enemies.append({"area":body.x * body.y, "x":center.x})
			centers[unit.display_name] = center
		heights[unit.display_name] = extent.y
		record("body", {"case":label, "viewport":frame.get_width(), "uid":unit.uid,
			"name":unit.display_name, "cx":center.x, "cy":center.y, "width":extent.x, "height":extent.y})
	if label == "defeated":
		return
	var largest = enemies.map(func(e): return e.area).max()
	for boss in enemies:
		if boss.area == largest:
			for support in enemies:
				if support.area < largest:
					check(boss.x < support.x, "rendered boss behind supports")
	if label in ["case-3", "case-11"]:
		check(centers.Scout.y < centers.Guard.y and centers.Guard.y < centers.Giant.y,
			"vertical support order")
	if label in ["case-3", "case-8"]:
		var guard: int = heights.Guard
		check(abs(heights["Test Knight"] - guard) <= 1, "shared party and enemy scale")
		for pair in [["Giant",2],["Titan",5],["Colossus",10]]:
			if heights.has(pair[0]):
				# Each raster edge may round by one output pixel.
				check(absf(float(heights[pair[0]]) / pair[1] - guard) <= 1.5, "relative body height")
		check(not p.formation_info.ally.infeasible, "party readability threshold")


func capture(label: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	check(frame.get_size() == root.content_scale_size, "native capture")
	if label.begins_with("case-") or label.begins_with("resized") or label in ["defeated", "revived"]:
		measure_bodies(frame, label)
	frame.save_png(cache.path_join("owner-%d-%s.png" % [frame.get_width(), label]))


func formations() -> void:
	var cases := [[101001000], [920004], [920003,101001000,920002],
		[920004,920003,101001000,920002], [920004,920004], [920004,920004,920004],
		[920002,920002,920002,920002], [920006,920007,920003], [920005,920004,920003,920002],
		[920004,101001000], [920004,101001000,920002], [920002,101001000,920003,920004],
		[920004,920004,101001000,920002], [920004,920003,920003,920003],
		[920004,920003,920002,920002], [920004,920004,920002,920002,101001000]]
	for count in range(1, 7):
		start(scenario(count, [920002], 450))
		await process_frame
		await process_frame
		inspect_slots()
	for width in [1280,1600,1920]:
		root.size = Vector2i(width, width * 9 / 16)
		root.content_scale_size = Vector2i(width, width * 9 / 16)
		await process_frame
		for i in cases.size():
			var sc := scenario(6, cases[i], 450)
			if i == 15:
				sc.data.formation = "dense"
			start(sc)
			await process_frame
			await process_frame
			inspect_slots()
			await capture("case-%d" % i)
			var p: V2BattlePresenter = screen.presenter
			check(p.state.enemies().map(func(e): return int(e.unit_id.split(":")[2].split("@")[0])) == cases[i], "unchanged enemy order")
			if i in [13,14,15]:
				check(p.formation_info.enemy.preset == ["column","mixed","dense"][i-13], "selected layout")
			if i == 4:
				var a: Control = p._views[7]
				var b: Control = p._views[8]
				var delta := b.get_rect().get_center() - a.get_rect().get_center()
				check(delta.x > width * 0.08 and delta.y > width * 0.12, "dual stagger")
			var before := p._views.values().map(func(v): return v.get_rect())
			# Reverse every composition without changing UIDs.
			var original := p.state.units.duplicate()
			var reversed := p.state.enemies()
			reversed.reverse()
			p.state.units.assign(p.state.allies() + reversed)
			p._layout_actors()
			check(before == p._views.values().map(func(v): return v.get_rect()), "UID tie order")
			p.state.units.assign(original)
			for unit in [p.state.allies()[0],p.state.enemies()[0]]:
				for alive in [false,true]:
					unit.alive = alive
					p._views[unit.uid].visible = alive
					p._layout_actors()
					check(before == p._views.values().map(func(v): return v.get_rect()), "stable death/revival layout")
					if i == 3 and unit.is_enemy:
						await capture("revived" if alive else "defeated")
	# Reflow each live field without restarting its engine.
	for i in [4,13,15,14]:
		start(scenario(6, cases[i], 450))
		for width in [1280,1600,1920]:
			root.size = Vector2i(width, width * 9 / 16)
			root.content_scale_size = root.size
			await process_frame
			await process_frame
			inspect_slots()
			var p: V2BattlePresenter = screen.presenter
			var ids := p.state.enemies().map(func(e):return e.uid)
			check(p.preview_targets(1,"attack").candidates == ids, "resize target identities")
			await capture("resized-%d" % i)


func inspect_footer() -> void:
	var locked: bool = not screen._command_open or screen.presenter.is_paused()
	check(screen._cmd_panel.visible != screen._target_panel.visible, "exactly one footer")
	var panel: Control = screen._target_panel if screen._targeting else screen._cmd_panel
	check(panel.get_global_rect().position.y == screen.presenter.get_global_rect().end.y, "footer anchored")
	for row in screen._cmd_list.get_children():
		check(row.disabled == (locked or not screen._menu_items[row.get_meta("idx")].enabled), "command availability")


func matrix() -> void:
	for width in [1280, 1600, 1920]:
		root.size = Vector2i(width, width * 9 / 16)
		root.content_scale_size = Vector2i(width, width * 9 / 16)
		await process_frame
		for count in range(1, 7):
			for n in range(1, 5):
				start(scenario(count, IDS.slice(0, n), 450))
				await process_frame
				await process_frame
				inspect_layout()
				inspect_slots()
				if count == 6:
					for v in screen.presenter._views.values():
						v.refresh_effects({"statuses":[{"glyph":"S","turns":2},{"glyph":"B","turns":3}],"barrier":15})
				var p: V2BattlePresenter = screen.presenter
				var list := p.preview_targets(p.state.units[0].uid, "attack")
				check(list.get("candidates", []).size() == n, "targets")
				await RenderingServer.frame_post_draw
				var pic := root.get_texture().get_image()
				check(pic.get_size() == root.content_scale_size, "native framebuffer")
				pic.save_png(cache.path_join("matrix-%d-%d-%d.png" % [width, count, n]))


func _run() -> void:
	await process_frame
	cache = V2BattleAssets.cache_root()
	if not FileAccess.file_exists(cache.path_join("synthetic.flag")):
		quit(2)
		return
	var args := OS.get_cmdline_user_args()
	mode = args[0]
	var w := int(args[1])
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_size = Vector2i(w, w * 9 / 16)
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	var bus := AudioServer.get_bus_index("SFX")
	AudioServer.set_bus_mute(AudioServer.get_bus_index("BGM"), true)
	AudioServer.set_bus_mute(bus, false)
	V2BattleAssets.directory_aliases = {ALIAS:"1010010", "enemy:GL:99@base":"1010010"}
	check(V2BattleAssets.clip_dir_for(ALIAS) == "", "collision")
	V2BattleAssets.directory_aliases.erase("enemy:GL:99@base")
	check(V2BattleAssets.clip_dir_for(ALIAS).ends_with("enemy__1010010/main"), "alias")
	record("provider", {"fixture":true, "scenario":"synthetic_multi", "cache":cache,
		"manifest":cache.path_join("viewer/manifest.json"), "viewport":str(root.content_scale_size)})
	if mode == "lbcontrols":
		await load("res://dev/battle_qa/special_stress.gd").new().controls(self)
	elif mode == "lbinspect":
		start(preload("special_pack.gd").build(self,3))
		screen.session_exit = func(): leaving = true
		var inspector = load("res://dev/battle_qa/special_inspector.gd").new()
		inspector.setup(self)
		if args.has("probe"):
			await inspector.probe()
		else:
			while not leaving:
				await process_frame
	elif mode == "lbstress":
		load("res://dev/battle_qa/special_stress.gd").new().run(self)
	elif mode.begins_with("lb") or mode.begins_with("time") or mode.begins_with("fx"):
		var demo = load("res://dev/battle_qa/schedule_demo.gd").new()
		await demo.run(self, args.has("manual"), args.has("timeline"))
	elif mode == "lifecycle":
		mode = "ai08"
		await ai_demo(args.has("manual"), not args.has("manual"))
		mode = "lifecycle"
	elif mode.begins_with("ai"):
		await ai_demo(args.has("manual"))
	elif mode == "formation":
		await formations()
	elif mode == "layers":
		await layers()
	elif mode == "matrix":
		await matrix()
	else:
		await battle(args.has("manual"), bus)
	record("complete", {"probe_errors":failures})
	FileAccess.open(cache.path_join("complete-" + mode), FileAccess.WRITE).store_line(str(failures))
	quit(1 if failures else 0)


func tap(code: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame
		await process_frame


func click(button: Button) -> void:
	var point := button.get_global_rect().get_center()
	record("click", {"button":button.text, "point":str(point)})
	var motion := InputEventMouseMotion.new()
	motion.position = point
	root.push_input(motion, true)
	await process_frame
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event, true)
		await process_frame
		await process_frame


func screen_selection() -> void:
	await tap(KEY_DOWN)
	await tap(KEY_SPACE)
	check(screen._targeting, "keyboard opens targets")
	if not screen._targeting:
		return
	await create_timer(0.5).timeout
	await click(screen._target_cancel)
	check(screen._command_open and screen._sel == 1, "cancel restores selection")
	await create_timer(0.5).timeout
	await click(screen._cmd_list.get_child(1))
	check(screen._targeting, "mouse reselects ability")
	await create_timer(0.5).timeout
	if screen._targeting:
		check(screen._target_candidates[-1] == 8, "last target UID")
		await click(screen._target_list.get_child(-1))
	check(not screen._targeting, "target accepted")


func battle(manual: bool, bus: int) -> void:
	var spec: Array = {
		"cycle":[3, [920002, 920003], 450],
		"skills":[3, [920002], 3700],
		"extreme":[6, [920005,920004,920003,920002], 450],
		"hud":[6, IDS, 450],
		"standard":[5, [101001000, 920002, 920003], 450],
		"six":[6, IDS, 450], "scale":[3, IDS, 450],
		"triple":[3, [920004,920004,920004], 450],
		"bosses":[4, [920004, 920004, 101001000, 920002], 450],
		"render":[2, [101001000, 920002], 1800],
		"audio":[3, [920002], 3700], "defeat":[3, [101001000, 920002, 920003], 450]
	}[mode]
	var sc := scenario(spec[0], spec[1], spec[2])
	if mode == "hud":
		for i in 6:
			var value: int = [300,450,9999,99999,999999,80][i]
			sc.allies()[i].stats.hp = value
			sc.allies()[i].stats.mp = 80
	if mode == "audio":
		for id in [0, 900004, 900001, 900002, 0, 900004, 0]:
			var cmd := {"type":"attack"}
			if id:
				cmd = {"type":"ability","ability_id":"ability:GL:%d@base" % id}
			if id == 900002:
				cmd.target_uid = 1
			sc.data.commands.append(cmd)
	start(sc)
	await process_frame
	await process_frame
	inspect_layout()
	var p: V2BattlePresenter = screen.presenter
	inspect_slots()
	if mode == "hud":
		var sample := p.state.enemies()[0] as V2BattleUnit
		var old := sample.hp
		sample.hp = 0
		p._views[sample.uid].set_bars(sample)
		sample.hp = old
		await capture("numbers")
		await create_timer(1.5).timeout
		p._views[sample.uid].set_bars(sample)
	if mode in ["cycle", "skills", "six", "triple", "bosses", "hud", "extreme"]:
		p.set_speed(2)
	var cursor := 0
	var pick_at := 0.0
	var cmd_index := 0
	var last := {}
	var peak := -200.0
	var previous := "initial"
	var end := INF
	var next_sample := 0.0
	while ticks < end and (manual or ticks < 52):
		await process_frame
		ticks += root.get_process_delta_time()
		inspect_footer()
		if mode == "render" and ticks >= 9:
			await render_probes()
			return
		if screen._result_shown and end == INF:
			end = ticks + 1.2
			record("result", {"result":p.state.result, "shown":screen._result_overlay.visible})
		var menu := "target" if screen._targeting else ("command" if screen._command_open else "locked")
		if previous != menu:
			previous = menu
			pick_at = ticks + 0.5
			record("menu", {"state":menu, "candidates":screen._target_candidates.duplicate(),
				"disabled":screen._cmd_list.get_child(0).disabled, "footer":screen._cmd_panel.visible})
			if mode == "skills" and not manual:
				await capture("footer-%d-%s" % [cmd_index, menu])
		if not manual and ticks >= pick_at:
			if menu == "target":
				var chosen = screen._target_candidates[-1]
				record("selected", {"target":chosen, "command":p._pending_cmd.duplicate(true)})
				screen._pick(chosen)
			elif menu == "command":
				var action := 1 if cmd_index == 0 else 0
				if mode == "standard" and cmd_index == 0:
					cmd_index += 1
					await screen_selection()
					continue
				if mode in ["audio", "skills"]:
					action = [0, 2, 1, 3, 0, 2, 1][cmd_index % 7]
				record("requested",screen._menu_items[action].duplicate(true))
				if mode == "skills":
					if cmd_index == 0:
						await tap(KEY_ESCAPE)
						check(p.is_paused() and screen._cmd_list.get_child(0).disabled, "pause")
						await capture("pause")
						await create_timer(0.5).timeout
						await tap(KEY_ESCAPE)
						check(not p.is_paused() and not screen._cmd_list.get_child(0).disabled, "resume")
					await click(screen._cmd_list.get_child(action))
				else:
					screen._select_and_confirm(action)
				cmd_index += 1
		while cursor < p.state.events.size():
			record("event", p.state.events[cursor].duplicate(true))
			cursor += 1
		peak = maxf(peak, AudioServer.get_bus_peak_volume_left_db(bus, 0))
		for v in p._views.values():
			var key := "%s/%s/%s" % [v.current_sem, v.retiring, v.visible]
			if last.get(v.actor_uid) != key:
				record("pose", {"uid":v.actor_uid, "pose":key, "scale":v.anim.source_scale,
					"alpha":v.modulate.a, "hud":v.hp_bar.is_visible_in_tree()})
				last[v.actor_uid] = key
			if ticks >= next_sample:
				record("motion", {"uid":v.actor_uid, "dx":v.sprite_box.position.x,
					"rotation":v.hp_label.get_global_transform().get_rotation(),
					"hp":v.hp_bar.value, "alpha":v.modulate.a})
		if ticks >= next_sample:
			next_sample += 0.1
	check(p.is_battle_finished(), "terminal result")
	if mode == "standard" and not manual:
		var actions := p.state.events.filter(func(e): return e.type == "action_start")
		var hits := p.state.events.filter(func(e): return e.type == "hit")
		check(not actions.is_empty() and actions[0].data.get("kind") == "ability"
			and actions[0].data.get("ability_id") == "ability:GL:900001@base", "Test Slash")
		check(not hits.is_empty() and hits[0].data.target == 8, "selected target")
	if mode == "skills" and not manual:
		var actions := p.state.events.filter(func(e): return e.type == "action_start")
		check(actions.map(func(e): return e.data.ability_name).slice(0, 5)
			== ["Attack","Pulse","Test Slash","Attack","Test Cure"], "skill and enemy order")
		check(actions.size() >= 4 and actions[3].data.actor == 4, "enemy response")
	var deaths := p.state.events.filter(func(e): return e.type == "unit_defeat")
	var cues := 0
	for entry in p.audio_report().trace:
		record("sound", entry)
		if entry.cue == V2BattleAudioDirector.CUES.unit_down and entry.result == "started":
			cues += 1
	if mode == "scale" and not manual:
		check(deaths.size() == 4 and cues == 4, "four defeated enemies and four cues")
		for unit in p.state.enemies():
			check(deaths.filter(func(e): return e.data.unit == unit.uid).size() == 1,
				"one death per enemy")
	await create_timer(0.35).timeout
	if mode == "cycle":
		var old_state := p.state
		await capture("victory")
		await click(screen._result_overlay.find_child("Rematch", true, false))
		await create_timer(1.8).timeout
		check(p.state != old_state and not screen._result_shown and screen._command_open, "rematch")
		await capture("rematch")
	var active := 0
	for player in root.get_node("V2").audio._sfx_pool:
		if player.playing:
			active += 1
	record("audio", {"peak":peak,"active_after_tail":active,
		"bgm_muted":AudioServer.is_bus_mute(AudioServer.get_bus_index("BGM"))})


func blend_fixture(parent: Control, column: int, row: int) -> Dictionary:
	var bg := Color(0.14, 0.14, 0.14) if row == 0 else Color(0.85, 0.85, 0.85)
	var panel := ColorRect.new()
	panel.name = "DemoPicker"
	panel.z_index = 10  # keep controls above both depth lanes
	panel.color = bg
	panel.size = Vector2(310, 186)
	panel.position = Vector2(470 + 334 * column, 300 + 216 * row)
	parent.add_child(panel)
	var label := Label.new()
	label.text = ["Straight alpha", "Additive", "Premultiplied"][column]
	label.position = Vector2(14, 8)
	label.add_theme_color_override("font_color", CrimsonTheme.TEXT if row == 0 else CrimsonTheme.BG)
	panel.add_child(label)
	var image := Image.create(128, 64, false, Image.FORMAT_RGBA8)
	image.fill(Color.MAGENTA)
	image.fill_rect(Rect2i(32, 0, 64, 64), Color.TRANSPARENT)
	for y in 64:
		for x in 64:
			var d := Vector2(x-32, y-32).length()
			var alpha := clampf(1 - absf(d - 14) / 7, 0, 1)
			var intensity := alpha if column == 2 else 1.0
			image.set_pixel(32+x, y, Color(0.9*intensity, 0.45*intensity, 0.06*intensity, alpha))
	var atlas := AtlasTexture.new()
	atlas.atlas = ImageTexture.create_from_image(image)
	atlas.region = Rect2(32, 0, 64, 64)
	atlas.filter_clip = true
	var fx := Sprite2D.new()
	fx.texture = atlas
	fx.position = Vector2(155, 105)
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = [CanvasItemMaterial.BLEND_MODE_MIX, CanvasItemMaterial.BLEND_MODE_ADD,
		CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA][column]
	fx.material = mat
	panel.add_child(fx)
	return {"sprite":fx, "origin":panel.position+fx.position}


func render_probes() -> void:
	process_frame.connect(func(): ticks += root.get_process_delta_time())
	var p: V2BattlePresenter = screen.presenter
	var v: V2BattleActorView = p._views.values()[-1]
	p.set_process(false)
	for state in ["clear","target","flash","fall"]:
		v.set_highlight(state == "target")
		if state == "flash":
			v.flash()
		if state == "fall":
			v.corpse_fallback()
		await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var point := Vector2i(v.global_position + Vector2(18, 18))
		record("padding", {"state":state,"rgb":image.get_pixelv(point).to_html(),
			"hud_rotation":v.hp_bar.get_global_transform().get_rotation()})
		image.save_png(cache.path_join("overlay-" + state + ".png"))
		await create_timer(0.65).timeout
	var samples := []
	for row in 2:
		for col in 3:
			samples.append(blend_fixture(screen, col, row))
	for i in 60:
		for sample in samples:
			sample.sprite.scale = Vector2.ONE * (1.8 + 0.45 * sin(i * 0.25))
		await process_frame
		if i % 10 == 0:
			await RenderingServer.frame_post_draw
			var frame := root.get_texture().get_image()
			var colors := []
			for sample in samples:
				var origin := Vector2i(sample.origin)
				var reference := frame.get_pixelv(origin + Vector2i(110, 0))
				var center := frame.get_pixelv(origin)
				var corner := frame.get_pixelv(origin + Vector2i(38, 38))
				check(reference == center and reference == corner, "transparent padding")
				colors.append(center.to_html())
			frame.save_png(cache.path_join("blend-%d.png" % i))
			record("blends", {"frame":i,"rgb":colors})
	var viewer = load("res://dev/asset_viewer/asset_viewer.gd").new()
	screen.hide()
	root.add_child(viewer)
	viewer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	await process_frame
	viewer.playing = false
	viewer.view_zoom = 4.0
	viewer.view_pan = Vector2(16, -36)
	for i in 6:
		var tex := ImageTexture.create_from_image(Image.load_from_file(cache.path_join("pose%d.png" % i)))
		viewer.current_anim = ["idle","attack","magic","damage","limit","victory"][i]
		viewer.anim_tex = tex
		viewer.anim_frames = [{"w":tex.get_width(),"h":52,"x":0,"y":0,
			"pivot_x":tex.get_width()/2,"pivot_y":52,"delay":15}]
		viewer._apply_frame(0)
		viewer._update_view_transform()
		await process_frame
		await RenderingServer.frame_post_draw
		var box: Rect2 = viewer.preview_rect.get_global_rect()
		var anchor := box.position + Vector2(box.size.x/2, box.size.y)
		record("preview", {"name":viewer.current_anim, "zoom":box.size.x/tex.get_width(),
			"anchor":str(anchor), "source_width":tex.get_width(), "height":box.size.y})
		check(is_equal_approx(box.size.x / tex.get_width(), 4.0), "lock scale")
		root.get_texture().get_image().save_png(cache.path_join("viewer-%d.png" % i))
		await create_timer(1.2).timeout
	viewer.view_zoom = 3.0
	viewer.view_pan += Vector2(35, -10)
	viewer._update_view_transform()
	await process_frame
	var moved: Rect2 = viewer.preview_rect.get_global_rect()
	record("zoom_pan", {"box":str(moved), "anchor":str(moved.position+Vector2(moved.size.x/2, moved.size.y))})
	await create_timer(1.0).timeout


## A visible flag alone cannot prove the panel is composited. Freeze the
## battle while taking paired framebuffer samples with only one change.
func compare_panel(panel: Control, label: String) -> void:
	paused = true
	await process_frame
	await RenderingServer.frame_post_draw
	var shown := root.get_texture().get_image()
	var requested := panel.is_visible_in_tree()
	panel.hide()
	await process_frame
	await RenderingServer.frame_post_draw
	var hidden := root.get_texture().get_image()
	panel.visible = requested
	var p: V2BattlePresenter = screen.presenter
	p.hide()
	await process_frame
	await RenderingServer.frame_post_draw
	var shell := root.get_texture().get_image()
	p.show()
	paused = false
	for pair in [["shown",shown],["hidden",hidden],["shell",shell]]:
		pair[1].save_png(cache.path_join("panel-%s-%s.png" % [label, pair[0]]))
	check(requested and shown.get_data() != hidden.get_data(), label + " visible")
	record("panel", {"name":label,"requested":requested,"rect":str(panel.get_global_rect()),
		"same_pixels":shown.get_data() == hidden.get_data(),
		"panel_index":panel.get_index(), "presenter_index":p.get_index()})


func layers() -> void:
	var sc := scenario(1, [101001000, 920002], 450)
	start(sc)
	var p: V2BattlePresenter = screen.presenter
	p.set_speed(2)
	var command_seen := false
	var target_seen := false
	for i in 1000:
		await process_frame
		if screen._command_open:
			if not command_seen:
				await compare_panel(screen._cmd_panel, "command")
				command_seen = true
			screen._select_and_confirm(1)
		if screen._targeting:
			if not target_seen:
				await compare_panel(screen._target_panel, "target")
				target_seen = true
			screen._pick(screen._target_candidates[-1])
		if screen._result_shown:
			await compare_panel(screen._result_overlay, "result")
			break
	check(command_seen and target_seen and screen._result_shown, "panel sequence")
	# Compare against batch execution of the commands actually observed.
	var reference := V2BattleEngine.new(screen._adapter)
	reference.setup(sc)
	reference.run()
	record("outcome", {"live":p.state.result, "batch":reference.state.result,
		"live_hp":p.state.units.map(func(u):return u.hp),
		"batch_hp":reference.state.units.map(func(u):return u.hp)})
	for e in p.state.events:
		if e.type in ["action_start","unit_defeat","hit"]:
			record("event", e.duplicate(true))
	await loss_panel()
	await simultaneous_cues()


func loss_panel() -> void:
	var sc := scenario(1, [920002, 920003], 50000)
	sc.allies()[0].stats.hp = 1
	start(sc)
	screen.presenter.set_speed(2)
	for i in 500:
		await process_frame
		if screen._command_open:
			await tap(KEY_SPACE)
			await tap(KEY_RIGHT)
			await tap(KEY_ENTER)
			check(not screen._targeting, "keyboard confirms target")
		if screen._result_shown:
			break
	check(screen._result_shown and screen._result_title.text == "DEFEAT", "loss result")
	if screen._result_shown:
		await compare_panel(screen._result_overlay, "loss")
		var hits: Array = screen.presenter.state.events.filter(func(e): return e.type == "hit")
		check(not hits.is_empty() and hits[0].data.target == 3, "keyboard second target")


func simultaneous_cues() -> void:
	var director := V2BattleAudioDirector.new()
	var state := V2BattleState.new()
	for i in 4:
		var unit := state.add_unit(V2BattleUnit.new())
		unit.hp = 1
		unit.damage(1)
		state.emit_unit_defeat(unit)
		state.emit_unit_defeat(unit)
	for event in state.events:
		director.handle_event(event)
	var players := {}
	for entry in director.playback_trace:
		record("simultaneous", entry)
		if entry.result == "started" and entry.active and not entry.muted:
			players[entry.player] = true
	check(state.events.size() == 4 and players.size() == 4, "four simultaneous defeat players")
	await create_timer(0.4).timeout


# Original synthetic encounters. The player driver uses the screen's
# normal selection flow. --manual leaves all player choices to the user.
func ai_scenario() -> V2BattleScenario:
	var spec: Array = {
		"ai01":[1,[920002],1730,["BASIC_OFFENSIVE"]],
		"ai02":[1,[920003],1750,["MAGIC_OFFENSIVE"]],
		"ai03":[1,[101001000,920003],3400,["SUPPORT","DEFENSIVE"]],
		"ai04":[1,[920002],2700,["AGGRESSIVE"]],
		"ai05":[1,[920004],4800,["BOSS_PHASED"]],
		"ai06":[1,[920004,920004],1600,["BOSS_PHASED","BOSS_PHASED"]],
		"ai07":[6,IDS,1600,["SUPPORT","MIXED_TACTICAL","AGGRESSIVE","BOSS_PHASED"]],
		"ai09":[6,[920004,920003,920003,920003],700,["BOSS_PHASED","DEFENSIVE","DEFENSIVE","DEFENSIVE"]],
		"ai10":[6,[920004,920004,920002,920002,101001000],700,["BOSS_PHASED","BOSS_PHASED","AGGRESSIVE","SUPPORT","DEFENSIVE"]],
		"ai11":[6,[920004,920003,920002,920002],700,["BOSS_PHASED","AGGRESSIVE","SUPPORT","DEFENSIVE"]],
		"ai12":[6,[920004,920004],2300,["BOSS_PHASED","BOSS_PHASED"]],
		"ai08":[1,[920003],1800,["AGGRESSIVE"]]
	}[mode]
	var sc := scenario(spec[0], spec[1], spec[2])
	sc.data.formation = {"ai06":"dual","ai09":"column","ai10":"dense","ai11":"mixed","ai12":"dual"}.get(mode,"")
	var slash := "ability:GL:900001@base"
	var pulse := "ability:GL:900004@base"
	var heal := "ability:GL:900002@base"
	var guard := "ability:GL:900005@base"
	var stop := "ability:GL:900006@base"
	if mode == "ai04":
		sc.allies()[0].abilities.append(stop)
	for ally in sc.allies():
		ally.stats.hp = 300 if mode == "ai08" else (4000 if mode in ["ai03","ai05"] else 900)
	for i in sc.enemies().size():
		var foe: Dictionary = sc.enemies()[i]
		foe.stats.merge({"atk":32, "mag":29, "mp":60}, true)
		if mode in ["ai03","ai05"]:
			foe.stats.mp = 180
		foe.ai = {"profile":spec[3][i]}
		foe.abilities = [slash]
		match foe.ai.profile:
			"BASIC_OFFENSIVE":
				foe.stats.mp = 10
			"MAGIC_OFFENSIVE":
				foe.element = "ice"
				foe.abilities = [pulse]
			"SUPPORT":
				foe.abilities = [heal, guard, "ability:GL:900007@base"]
				foe.ai.rules = {heal:{"cooldown":1}}
			"DEFENSIVE":
				foe.abilities = [guard]
			"MIXED_TACTICAL":
				foe.abilities = [stop, heal, guard, pulse]
			"BOSS_PHASED":
				foe.abilities = [slash, guard, pulse]
				foe.ai.opening = slash
				foe.ai.rules = {pulse:{"min_phase":3,"once":true}, guard:{"min_phase":2,"cooldown":2}}
		if mode == "ai08":
			foe.stats.atk = 63
	return sc


var feedback_seen := {}
var costs := {}
var skills := {}
var notice := 0
var leaving := false
var phase_banner := ""
const HINTS := {"ai03":"Attack Giant repeatedly to invite healing", "ai05":"Attack Titan • phases at 70% and below 30%"}


func feedback(ev: Dictionary) -> void:
	var d: Dictionary = ev.data
	var uid := int(d.get("actor", -1))
	var p: V2BattlePresenter = screen.presenter
	var actor := p.state.unit_by_uid(uid)
	if not actor or not actor.is_enemy:
		return
	var text := ""
	match ev.type:
		"mp":
			costs[uid] = d.cost
		"action_start":
			skills[uid] = "%s · %s  −%d MP" % [actor.display_name,d.ability_name,costs.get(uid,0)]
			costs.erase(uid)
		"heal":
			text = "%s → %s  +%d HP  (%d → %d)" % [skills[uid],p.state.unit_by_uid(d.target).display_name,d.amount,d.hp-d.amount,d.hp]
		"buff":
			text = "%s → %s  %s +%d%% · %d turns" % [skills[uid],p.state.unit_by_uid(d.target).display_name,str(d.stat).to_upper(),d.pct,d.turns]
		"enemy_phase":
			text = "%s · Phase %d → %d" % [actor.display_name,d.from,d.phase]
	if text != "":
		check(not feedback_seen.has(ev.seq), "unique feedback")
		feedback_seen[ev.seq] = ev.type
		if ev.type == "enemy_phase":
			notice += 1
			phase_banner = text
		screen._hint_label.text = phase_banner if phase_banner != "" else text
		record("feedback", {"text":text,"seq":ev.seq})
		if ev.type == "enemy_phase":
			var token := notice
			await create_timer(2.5).timeout
			if token == notice:
				phase_banner = ""
				screen._hint_label.text = HINTS.get(mode,"")


func fresh_demo() -> void:
	notice += 1
	phase_banner = ""
	feedback_seen.clear()
	costs.clear()
	skills.clear()
	screen._hint_label.text = HINTS.get(mode,"A attack · Tab speed · Esc pause")


func choose_demo() -> void:
	var titles := ["Attack","Magic","Healing and support","Aggression","Three phases","Dual bosses","Party","Rematch","Three supports","Dense","Mixed","Six allies"]
	show_choices(titles,func(index):
		mode = "ai%02d" % (index+1)
		screen._start_scenario(ai_scenario()))


func show_choices(titles: Array, select: Callable) -> void:
	var panel := screen._panel(Vector2(480,0)) as PanelContainer
	panel.name = "DemoPicker"
	panel.z_index = 10
	screen._result_overlay.hide()
	screen.add_child(panel)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -240
	panel.offset_right = 240
	panel.offset_top = -240
	panel.offset_bottom = 240
	var list := VBoxContainer.new()
	panel.add_child(list)
	for i in titles.size():
		var button := Button.new()
		button.text = titles[i]
		button.pressed.connect(func():
			panel.queue_free()
			select.call(i))
		list.add_child(button)


# Only the explicit automated lifecycle probe supplies test input.
func exercise_session() -> void:
	var p: V2BattlePresenter = screen.presenter
	var outcomes := ["defeat","victory","defeat","victory"]
	var fingerprints := {}
	var sounds := {}
	for i in outcomes.size():
		fresh_demo()
		await process_frame
		await process_frame
		check(p.speed() == 1.0 and p.state.turn_number == 1, "fresh turn")
		check(not screen._result_shown and not screen._result_overlay.visible and not screen._targeting, "fresh controls")
		check(p._pending_cmd.is_empty() and p._pending_candidates.is_empty() and p._defeated_uids.is_empty(), "fresh queues")
		for u in p.state.units:
			check(u.alive and u.hp == u.hp_max and u.mp == u.mp_max and p._views[u.uid].visible, "fresh actors")
		for profile in p.engine.enemy_ai.profiles.values():
			check(profile.phase == 0 and profile.actions == 0 and profile.uses.is_empty() and profile.ready.is_empty(), "fresh memory")
		var elapsed := 0.0
		while not screen._result_shown and elapsed < 45:
			await process_frame
			elapsed += root.get_process_delta_time()
			if screen._targeting:
				await create_timer(0.25).timeout
				await click(screen._target_list.get_child(0))
			elif screen._command_open:
				await click(screen._cmd_list.get_child(i % 2))
		await create_timer(2.0).timeout
		var result: String = outcomes[i]
		check(screen._result_overlay.visible and p.state.result == result, "persistent " + result)
		if not screen._result_overlay.visible:
			leaving = true
			return
		await capture("result-%d" % i)
		check(p._event_cursor == p.state.events.size(), "all events consumed")
		record("persistent", {"result":result, "round":i, "seconds":2, "speed":p.speed()})
		var fp := p.engine.battle_fingerprint()
		var cues := p.audio_dir.playback_trace.map(func(t):return t.cue)
		check(fingerprints.get(result,fp) == fp and sounds.get(result,cues) == cues, "repeat events and audio")
		fingerprints[result] = fp
		sounds[result] = cues
		var previous := p.engine
		var buttons = screen._result_overlay.get_child(0).get_child(-1)
		if i < 3:
			await click(buttons.get_child(0))
			check(p.engine != previous, "rematch engine")
		else:
			await click(buttons.get_child(1))
			var picker: Control = screen.get_node("DemoPicker")
			await create_timer(1.0).timeout
			await click(picker.get_child(0).get_child(4))
			check(mode == "ai05" and p.engine != previous, "scenario select")
			await create_timer(1.0).timeout
			await click(screen._top_bar.get_child(-1))
			check(leaving,"explicit exit")


func ai_demo(manual: bool, exercise := false) -> void:
	start(ai_scenario())
	screen.presenter.presented.connect(feedback)
	fresh_demo()
	if manual or exercise:
		screen.session_exit = func(): leaving = true
		screen.session_picker = choose_demo
		if exercise:
			await exercise_session()
			return
		var engine = screen.presenter.engine
		while not leaving:
			await process_frame
			if engine != screen.presenter.engine:
				engine = screen.presenter.engine
				fresh_demo()
		return
	for round_index in (2 if mode == "ai08" else 1):
		fresh_demo()
		var p: V2BattlePresenter = screen.presenter
		p.engine.enemy_ai.diagnostics = true
		p.set_speed(1.0 if mode == "ai08" else 2.0)
		await process_frame
		await process_frame
		inspect_slots()
		inspect_layout()
		await capture("%s-start-%d" % [mode,round_index])
		var cursor := 0
		var picks := 0
		var traced := 0
		var elapsed := 0.0
		while not screen._result_shown and elapsed < 95:
			await process_frame
			elapsed += root.get_process_delta_time()
			if not is_instance_valid(p):
				return
			inspect_footer()
			if screen._targeting:
				var index := (picks - 1) % 4 if mode == "ai07" and picks <= 6 else -1
				screen._pick(screen._target_candidates[index])
			elif screen._command_open:
				var action := 0
				if mode == "ai04" and picks == 0:
					action = 4
				if mode == "ai08" and round_index == 1:
					action = 1
				screen._select_and_confirm(action)
				picks += 1
			while cursor < p.state.events.size():
				record("event", p.state.events[cursor].duplicate(true))
				cursor += 1
			while traced < p.engine.enemy_ai.traces.size():
				var trace: Dictionary = p.engine.enemy_ai.traces[traced]
				record("decision", trace.duplicate(true))
				check(trace.execution != "failed", "AI validation")
				traced += 1
				if trace.execution == "executed" or trace.reason == "stopped":
					await capture("%s-%d-%d-p%d" % [mode,round_index,traced,trace.phase])
		check(screen._result_shown and traced > 0, "AI battle finished")
		if mode == "ai03":
			check("heal" in feedback_seen.values() and "buff" in feedback_seen.values(), "visible support")
		if mode == "ai05":
			check(feedback_seen.values().count("enemy_phase") == 2 and "Phase 3" in p.boss_name.text, "phase HUD")
		record("outcome", {"result":p.state.result, "fingerprint":p.engine.battle_fingerprint()})
		await create_timer(1.0).timeout
		if mode == "ai08":
			check(p.state.result == ("defeat" if round_index == 0 else "victory"), "rematch result")
			if round_index == 0:
				var previous_engine := p.engine
				await click(screen._result_overlay.find_child("Rematch", true, false))
				await process_frame
				check(screen.presenter.engine != previous_engine and screen.presenter.engine.enemy_ai.profiles[2].actions == 0, "fresh rematch")
