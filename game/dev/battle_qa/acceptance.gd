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
		check(v.anim.flip_h == (u.is_enemy and u.display_name in ["Scout", "Giant"]), "facing")
		check(v.hp_bar.get_global_transform().x.x > 0 and v.name_label.rotation == 0, "upright HUD")
		check(v.hp_bar.get_rect().end.y < v.mp_bar.position.y, "bars")
		rows.append([u.display_name, v.z_index, roundi(feet), snappedf(s, 0.01),
			roundi(body.size.x*s), roundi(body.size.y*s), v.anim.flip_h])
	record("layout", {"size":str(p.size), "rows":rows})


func matrix() -> void:
	for width in [1280, 1920]:
		root.size = Vector2i(width, width * 9 / 16)
		root.content_scale_size = Vector2i(width, width * 9 / 16)
		await process_frame
		for count in range(1, 7):
			for n in range(1, 5):
				start(scenario(count, IDS.slice(0, n), 450))
				await process_frame
				await process_frame
				inspect_layout()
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
	if mode == "layers":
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
	await click(screen._target_list.get_parent().get_child(1))
	check(screen._command_open, "cancel reopens commands")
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
		"standard":[5, [101001000, 920002, 920003], 450],
		"six":[6, IDS, 450], "scale":[3, IDS, 450],
		"bosses":[4, [920004, 920004, 101001000, 920002], 450],
		"render":[2, [101001000, 920002], 1800],
		"audio":[3, [920002], 3700], "defeat":[3, [101001000, 920002, 920003], 450]
	}[mode]
	var sc := scenario(spec[0], spec[1], spec[2])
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
	var cursor := 0
	var pick_at := 0.0
	var cmd_index := 0
	var last := {}
	var peak := -200.0
	var previous := ""
	var end := INF
	var next_sample := 0.0
	while ticks < end and (manual or ticks < 52):
		await process_frame
		ticks += root.get_process_delta_time()
		if mode == "render" and ticks >= 9:
			await render_probes()
			return
		if screen._result_shown and end == INF:
			end = ticks + 1.2
			record("result", {"result":p.state.result, "shown":screen._result_overlay.visible})
		var menu := "target" if screen._targeting else ("command" if screen._command_open else "")
		if previous != menu:
			previous = menu
			pick_at = ticks + 0.5
			record("menu", {"state":menu, "candidates":screen._target_candidates.duplicate()})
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
				if mode == "audio":
					action = [0, 2, 1, 3, 0, 2, 1][cmd_index % 7]
				record("requested",screen._menu_items[action].duplicate(true))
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
	var active := 0
	for player in root.get_node("V2").audio._sfx_pool:
		if player.playing:
			active += 1
	record("audio", {"peak":peak,"active_after_tail":active,
		"bgm_muted":AudioServer.is_bus_mute(AudioServer.get_bus_index("BGM"))})


func blend_fixture(parent: Control, column: int, row: int) -> Dictionary:
	var bg := Color(0.14, 0.14, 0.14) if row == 0 else Color(0.85, 0.85, 0.85)
	var panel := ColorRect.new()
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
