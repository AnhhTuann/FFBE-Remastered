extends RefCounted
## Original scheduled encounters. Only _record_round supplies input.
const SLASH := "ability:GL:900001@base"
const HEAL := "ability:GL:900002@base"
const GUARD := "ability:GL:900005@base"
const STOP := "ability:GL:900006@base"
const FIVE := "ability:GL:900008@base"
const WARD := "ability:GL:900009@base"
const TITLES := ["Single hit", "Fivefold", "Queue", "Overlap", "Effect timing",
	"Interruption", "Phased boss", "Six allies", "Rematch"]
const TIPS := ["Use Test Slash", "Use Fivefold", "Queue both allies", "Queue two Fivefolds",
	"Ward, Shelter, Attack", "Use Stillness on Guard", "Attack Titan", "Split targets", "Attack or Test Slash"]
var benchmark := false
var lb := 0
var fx := 0
var samples := []
var impacts := []
var arrivals := {}
var qa
var screen: V2BattleScreen
var mode: int
var leaving := false
var _engine: V2BattleEngine
var _round := 0
var _inputs := []
var _movie_fps := 0
var _did_undo := false
var _seen := {}
var _captured := {}
var _outcomes := {}
var _last_event := -1


func scenario() -> V2BattleScenario:
	if lb:
		var fixture := preload("special_pack.gd").build(qa,lb)
		if benchmark and lb == 6:
			fixture.enemies()[0].stats.hp = 14000
			fixture.allies()[0].stats.hp = 12000
		return fixture
	var sc: V2BattleScenario
	if mode in [7,9]:
		var previous: String = qa.mode
		qa.mode = "ai05" if mode == 7 else "ai08"
		sc = qa.ai_scenario()
		qa.mode = previous
	else:
		var spec: Array = {
			1:[1,[920003],2000], 2:[1,[920003],2100], 3:[2,[920003],2500],
			4:[2,[920003],3300], 5:[3,[920003],3300],
			6:[3,[920003,920002],1250], 8:[6,[920004,920003,920002,920002],1500]
		}[mode]
		sc = qa.scenario(spec[0],spec[1],spec[2])
		for u in sc.allies():
			u.stats.hp = 1500
			u.abilities = [FIVE,SLASH,HEAL]
		for u in sc.enemies():
			u.stats.merge({"mp":100,"atk":45},true)
			u.ai = {"profile":"AGGRESSIVE"}
			u.abilities = [SLASH]
	sc.data.id = "synthetic_timeline_%02d" % mode
	var config := {"mode":"overlap" if mode in [4,6,8] else "serial", "gap":6,
		"profiles":{FIVE:{"hits":[12,18,24,30,36]},WARD:{"apply":"ON_ACTION_START"},
			GUARD:{"apply":"ON_ACTION_COMPLETE"}, HEAL:{"apply":"ON_FINAL_HIT","hits":[12,24]}}}
	match mode:
		1: sc.allies()[0].abilities = [SLASH]
		5:
			sc.allies()[0].abilities = [WARD,HEAL]
			sc.allies()[1].abilities = [GUARD,STOP]
			sc.enemies()[0].stats.atk = 78
			sc.enemies()[0].ai = "attack"
			config.priority = {"4":4}
		6:
			sc.allies()[0].stats.hp = 80
			sc.allies()[1].abilities = [STOP,SLASH]
			sc.enemies()[0].stats.atk = 75
			sc.enemies()[0].ai = "attack"
			sc.enemies()[1].ai = "cycle"
			sc.enemies()[1].abilities = [FIVE]
			config.merge({"interrupt":true, "priority":{"4":20,"5":10},"delay":{"1":24}})
			config.gap = 4
		7:
			sc.allies()[0].abilities = [FIVE,SLASH,HEAL]
			config.priority = {"2":10}
		8:
			sc.data.formation = "mixed"
			config.gap = 4
	if fx:
		sc.data.id = "synthetic_spark_%02d" % fx
		if fx == 8:
			sc.allies()[0].abilities.append(STOP)
		if fx in [1,2,6,7]:
			var ids: Array = {1:[900001,900017],2:[900018,900010,900011,900012],
				6:[900018,900010],7:[900008,900010,900011,900018,900001,900015]}[fx]
			var foes: Array = {1:[101001000],2:[920003],6:[920004],7:[920004,920003]}[fx]
			sc = qa.scenario(ids.size(),foes,{1:1800,2:7800,6:2900,7:2200}[fx])
			for i in ids.size():
				var ally: Dictionary = sc.allies()[i]
				ally.stats.hp = 1500
				ally.abilities = ["ability:GL:%d@base" % ids[i]]
				if fx == 2:
					ally.abilities.append("ability:GL:%d@base" % ([900015,900014,900013,900016][i]))
			for enemy in sc.enemies():
				enemy.ai = "attack"
			config.mode = "overlap"
			config.gap = 6 if fx == 7 else 15
			sc.data.id = "synthetic_spark_%02d" % fx
	sc.data.schedule = config
	return sc


func _reset() -> void:
	_engine = screen.presenter.engine
	_inputs.clear()
	impacts.clear()
	arrivals.clear()
	_seen.clear()
	_captured.clear()
	_last_event = -1
	qa.fresh_demo()
	screen._hint_label.text = ("Choose skills  ·  Execute  ·  F3" if fx else TIPS[mode-1] + "  ·  F3")
	if lb:
		screen._hint_label.text = "1–6 select ally  ·  F3 timeline"
	var q := _engine.scheduler
	qa.check(q.tick == 0 and q.actions.is_empty() and q.hit_history.is_empty(), "new scheduler")
	qa.record("schedule", {"scenario":_engine.scenario.data.id, "round":_round,
		"viewport":str(qa.root.content_scale_size), "provider":"synthetic-test",
		"ticks_per_second":V2ActionTimeline.RATE, "movie_fps":_movie_fps, "profile":_engine.scenario.data.schedule})


func _observe(ev: Dictionary) -> void:
	if _engine != screen.presenter.engine:
		_reset()
	qa.check(ev.seq > _last_event and ev.tick == _engine.scheduler.tick,"ordered presentation")
	_last_event = ev.seq
	_seen[ev.type] = _seen.get(ev.type,0) + 1
	if ev.type == "action_state":
		_seen[ev.data.state] = true
	if ev.type == "enemy_phase":
		screen._hint_label.text = "Phase %d → %d" % [ev.data.from,ev.data.phase]
		_phase_timeout(ev.seq)
	if ev.type == "heal":
		screen._hint_label.text = "%s +%d HP (%d → %d)" % [
			_engine.state.unit_by_uid(ev.data.target).display_name,ev.data.amount,ev.data.hp-ev.data.amount,ev.data.hp]
	var row := ev.duplicate(true)
	row.frame = Engine.get_frames_drawn()
	if _movie_fps:
		row.video_seconds = float(row.frame) / _movie_fps
	row.round = _round
	qa.record("timeline",row)
	if not benchmark and ev.type in ["action_start","damage","heal","buff","status_applied","barrier_absorb","enemy_phase"]:
		_frame(ev)


func _phase_timeout(seq: int) -> void:
	var battle := _engine
	await qa.create_timer(1.5).timeout
	if is_instance_valid(screen) and battle == _engine and _last_event >= seq:
		screen._hint_label.text = ("Choose skills  ·  Execute  ·  F3" if fx else TIPS[mode-1] + "  ·  F3")


func _frame(ev: Dictionary) -> void:
	var key := "%s-%d" % [ev.type, ev.get("hit_index",0)]
	if _captured.has(key):
		return
	_captured[key] = true
	await RenderingServer.frame_post_draw
	var image: Image = qa.root.get_texture().get_image()
	var file := "owner-%s-r%d-t%04d-%s.png" % [qa.mode,_round,ev.tick,key]
	qa.check(image.get_size() == qa.root.content_scale_size, "native impact frame")
	if ev.type == "damage" or ev.type == "heal":
		var view: V2BattleActorView = screen.presenter._views[ev.data.target]
		qa.check(view.float_layer.get_child_count() > 0,"visible impact")
		var target := _engine.state.unit_by_uid(ev.data.target)
		qa.check(view.hp_label.text == "HP %d/%d" % [target.hp,target.hp_max],"impact HUD")
	qa.check(image.save_png(qa.cache.path_join(file)) == OK, "save impact")
	qa.record("frame", {"path":file,"tick":ev.tick,"seq":ev.seq,"action":ev.action_id,
		"frame":Engine.get_frames_drawn(), "size":str(image.get_size())})


func _pick_action(uid: int, turn: int) -> int:
	if lb:
		if lb == 8 and _round % 2 == 1:
			return 0
		return 1 if screen._menu_items[1].enabled else 0
	if fx in [1,2,6,7]:
		return 2 if fx == 2 and turn % 2 == 0 else 1
	match mode:
		1,2,4,7: return 1
		3: return 0 if uid == 1 else 1
		5: return turn if turn <= 2 and uid <= 2 else 0
		6: return 1 if uid == 2 and turn == 1 else 0
		8: return 1
		9: return _round % 2
	return 0


func _pick_uid(uid: int) -> int:
	var ids := screen._target_candidates
	if lb:
		return ids[(uid-1)%ids.size()]
	if mode == 6 and uid == 2 and _engine.state.turn_number == 1:
		return 5
	if mode == 8 or fx == 7:
		return ids[(uid - 1) % ids.size()]
	return ids[0]


func _observe_vfx(row: Dictionary) -> void:
	qa.record("vfx",row)
	if row.trigger == "ON_EACH_HIT":
		impacts.append([row.seq,row.action,row.target,row.hit,row.tick])
	if row.anchor == "PATH":
		arrivals[Vector2i(row.action,row.target)] = row.tick+row.duration


func _verify() -> void:
	var p := screen.presenter
	var hits := _engine.state.events.filter(func(ev):return ev.type == "hit")
	var cues := p.audio_dir.playback_trace.filter(func(t):return t.event == "hit" and t.has("seq"))
	qa.check(cues.size() == hits.size(),"one impact cue per hit")
	for i in mini(hits.size(),cues.size()):
		var c: Dictionary = cues[i]
		var h: Dictionary = hits[i]
		qa.check(c.active and not c.muted and c.bus == "SFX", "audible route")
		qa.check(c.result == "started" and c.seq == h.seq and c.action_id == h.action_id and
			c.hit_index == h.hit_index and c.tick == h.tick, "cue identity")
	qa.record("audio", {"round":_round,"cues":cues})
	if fx:
		qa.record("routes",{"cues":p.audio_dir.playback_trace})
		qa.check(impacts.size()==hits.size(),"one each-hit visual per recipient")
		for i in mini(impacts.size(),hits.size()):
			var h: Dictionary = hits[i]
			qa.check(impacts[i]==[h.seq,h.action_id,h.data.target,h.hit_index,h.tick],"visual identity")
			var key := Vector2i(h.action_id,h.data.target)
			if h.hit_index==0 and arrivals.has(key):
				qa.check(arrivals[key]==h.tick,"projectile arrival")
	qa.check(p._event_cursor == _engine.state.events.size() and _engine.scheduler.actions.all(
		func(a):return a.terminal), "all events consumed")
	qa.check(_engine.state.result in ["victory","defeat"], "normal result")
	match 0 if lb else mode if fx not in [1,2,6,7] else 0:
		2: qa.check(hits.filter(func(h):return h.action_id == 1).map(func(h):return h.tick)
			== [12,18,24,30,36],"five distinct ticks")
		4: qa.check(_engine.scheduler.hit_history[3].any(func(h):return h.interval == 0),"simultaneous hits")
		5:
			for key in ["barrier_absorb","buff","heal","status_applied"]:
				qa.check(_seen.has(key),"visible " + key)
		6: qa.check(_seen.has("INVALIDATED") and _seen.has("INTERRUPTED"),"both interruptions")
		7: qa.check(_seen.get("enemy_phase",0) == 2,"both transitions")
		8: qa.check(p.formation_info.enemy.preset == "mixed", "mixed layout")
		9: qa.check(_engine.state.result == ("defeat" if _round % 2 == 0 else "victory"), "result alternates")
	var fp := _engine.battle_fingerprint()
	# Replay the actual menu submissions on the same input with no view or clock.
	var instant := V2BattleEngine.new(screen._adapter)
	instant.setup(_engine.scenario)
	if _did_undo:
		instant.enable_interactive()
		instant.step()
		instant.submit_command(_inputs[0])
		instant.step()
		instant.submit_command(_inputs[1])
		qa.check(instant.scheduler.undo(instant), "replay undo")
		instant.run(_inputs.slice(2))
	else:
		instant.run(_inputs)
	qa.check(instant.battle_fingerprint() == fp, "instant and GUI replay")
	if mode == 9:
		qa.check(_outcomes.get(_engine.state.result,fp) == fp,"speed and pause parity")
		_outcomes[_engine.state.result] = fp
	qa.record("outcome", {"result":_engine.state.result,"round":_round,"fingerprint":fp,
		"instant":instant.battle_fingerprint(),"speed":p.speed(),"hits":hits.size()})


func _record_round() -> void:
	var p := screen.presenter
	var elapsed := 0.0
	var delay := 0.5
	var paused := false
	var highlighted := false
	var cancelled := false
	if fx:
		qa.record("before",{"nodes":qa.get_node_count(),"bytes":OS.get_static_memory_usage()})
	var peak_audio := 0
	var before := p._views.values().map(func(v):return v.get_rect())
	while not screen._result_shown and elapsed < 90:
		await qa.process_frame
		var dt: float = qa.root.get_process_delta_time()
		if fx:
			peak_audio = maxi(peak_audio,qa.root.get_node("V2").audio._sfx_pool.filter(func(player):return player.playing).size())
			samples.append(Time.get_ticks_usec())
		elapsed += dt
		qa.ticks += dt
		delay -= dt
		qa.inspect_footer()
		qa.check(screen._top_bar.get_global_rect().end.x <= screen.size.x,"top controls fit")
		qa.check(screen._top_bar.get_child(-1).get_global_rect().end.x <= screen.size.x,"exit fits")
		if mode == 9 and _round == 0 and not paused and _seen.has("hit"):
			paused = true
			screen._on_top_button("pause")
			var ages: Array = p.vfx.active.map(func(effect):return effect.age)
			var saved := _engine.battle_fingerprint()
			var tick := _engine.scheduler.tick
			await qa.create_timer(1.2).timeout
			qa.check(ages == p.vfx.active.map(func(effect):return effect.age),"visual pause")
			qa.check(saved == _engine.battle_fingerprint() and tick == _engine.scheduler.tick,"pause preserved queue")
			screen._on_top_button("pause")
		if delay > 0:
			continue
		if p.reviewing:
			if mode == 3 and not _did_undo:
				_did_undo = true
				var mp: int = _engine.state.units[1].mp
				await qa.click(screen._undo)
				qa.check(_engine.state.units[1].mp == mp and _engine.scheduler.actions[-1].execution_state == "CANCELLED", "UI undo")
				delay = 0.6
				continue
			screen._release_orders()
			delay = 0.2
		elif screen._targeting:
			if lb == 8 and not cancelled:
				cancelled = true
				screen._cancel_target()
				qa.check(_engine.awaiting_actor().lb_gauge == 100,"free selection cancel")
				delay = 0.5
				continue
			var uid := _engine.awaiting_actor().uid
			var target := _pick_uid(uid)
			var cmd := p._pending_cmd.duplicate()
			cmd.target_uid = target
			if lb:
				cmd.actor_uid = uid
			_inputs.append(cmd)
			screen._pick(target)
			delay = 0.45 if p.reviewing else 0.25
		elif screen._command_open:
			var index := _pick_action(_engine.awaiting_actor().uid, _engine.state.turn_number)
			var item: Dictionary = screen._menu_items[index]
			var actor_id := _engine.awaiting_actor().uid
			if lb and not highlighted:
				highlighted = true
				screen._sel = index
				screen._refresh_selection()
				delay = 0.45
				continue
			highlighted = false
			screen._select_and_confirm(index)
			if lb and not screen._targeting:
				qa.check(not screen._command_open,"accepted group command")
				if screen._command_open:
					return
				_inputs.append({"actor_uid":actor_id,"type":item.kind,"ability_id":item.ability_id})
				delay = 0.65
				continue
			delay = 0.22
	qa.check(screen._result_shown,"result timeout")
	if screen._result_shown:
		qa.check(before == p._views.values().map(func(v):return v.get_rect()), "stable actor positions")
		if lb:
			qa.check(p.vfx.actions.is_empty() and p.bg_rect.self_modulate == Color.WHITE,"release emphasis")
		qa.record("voices",{"peak":peak_audio,"pool":qa.root.get_node("V2").audio._sfx_pool.size()})
		_verify()
		await qa.create_timer(1.25).timeout
		qa.check(screen._result_overlay.visible, "persistent result")
		if fx:
			qa.check(p.vfx.active.is_empty() and p.vfx.dropped==0,"released visuals")
		await qa.capture("%s-result-%d" % [qa.mode,_round])


func _choose() -> void:
	if lb:
		qa.show_choices(["Charge","Crescent","Starfall","Elements","Support","Titan","Overlap","Rematch"],func(i):
			lb = i+1
			screen._start_scenario(scenario())
			_reset())
		return
	if fx:
		qa.show_choices(["Physical","Elements","Support","Fivefold","Overlap","Projectile","Full party","Rematch"],func(i):
			fx = i+1
			mode = [0,1,1,5,2,4,1,8,9][fx]
			screen._start_scenario(scenario())
			_reset())
		return
	qa.show_choices(TITLES,func(i):
		mode = i + 1
		screen._start_scenario(scenario())
		_reset())


func run(harness, manual: bool, debug: bool) -> void:
	qa = harness
	mode = int(qa.mode.right(2))
	if qa.mode.begins_with("lb"):
		lb = mode
		fx = 8 if lb == 8 else 1
		mode = 1
	if qa.mode.begins_with("fx"):
		fx = mode
		mode = [0,1,1,5,2,4,1,8,9][fx]
	for arg in OS.get_cmdline_user_args():
		if arg == "benchmark":
			benchmark = true
		if arg.begins_with("movie_fps="):
			_movie_fps = int(arg.trim_prefix("movie_fps="))
	qa.start(scenario())
	screen = qa.screen
	screen.session_exit = func(): leaving = true
	screen.session_picker = _choose
	screen.presenter.presented.connect(_observe)
	screen.presenter.vfx.spawned.connect(_observe_vfx)
	var inspector = load("res://dev/battle_qa/timeline_inspector.gd").new()
	inspector.attach(screen,debug)
	_reset()
	if manual:
		while not leaving:
			await qa.process_frame
			if screen.presenter.engine != _engine:
				_reset()
		return
	var rounds := 4 if mode == 9 else 1
	if fx == 8:
		rounds = 2 if _movie_fps else 6
	for i in rounds:
		_round = i
		if i > 0:
			var previous := _engine
			await qa.click(screen._result_overlay.find_child("Rematch",true,false))
			qa.check(previous != screen.presenter.engine and screen.presenter.speed() == 1.0, "fresh repeat")
			if _engine != screen.presenter.engine:
				_reset()
			if lb:
				qa.check(screen.presenter.vfx.actions.is_empty() and screen.presenter.vfx.active.is_empty(),"fresh effects")
				qa.check(screen.presenter.audio_dir.playback_trace.all(func(c):return not c.has("seq") or c.seq == 0),"fresh audio")
				qa.check(_engine.state.allies()[0].lb_gauge == 100,"fresh gauge")
			if i >= 2 and not fx:
				screen._on_top_button("speed")
		await qa.process_frame
		await qa.process_frame
		qa.inspect_slots()
		await qa.capture("%s-round-%d" % [qa.mode,i])
		await _record_round()
		if fx:
			var director = screen.presenter.vfx
			qa.record("performance",{"round":i,"times":samples,"peak":director.peak,"pool":director.pool.size(),
				"live":director.active.size(),"drops":director.dropped,"nodes":qa.get_node_count(),
				"bytes":OS.get_static_memory_usage(),"textures":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)})
			samples.clear()
		if not screen._result_shown:
			break
