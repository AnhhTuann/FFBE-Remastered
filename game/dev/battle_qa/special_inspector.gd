extends "res://dev/battle_qa/timeline_inspector.gd"
## Explicit developer mode. Runs one scheduled round with the real presenter.
const Pack = preload("special_pack.gd")
var harness
var selection := 2
var loop := false
var guides := true
var rate := 1.0
var layer := 0
const PLANES := ["all","ground","behind","front","field"]


func setup(qa) -> void:
	harness = qa
	attach(qa.screen,true)
	restart()


func restart() -> void:
	var sc := Pack.build(harness,3)
	var boss := selection == 8
	var caster: Dictionary = sc.enemies()[0] if boss else sc.allies()[0]
	caster.abilities = [Pack.key(selection)]
	caster.gauge = {"start":100,"gain":50}
	sc.allies()[0].stats.hp = 4000
	sc.enemies()[0].stats.hp = 5000
	if boss:
		caster.ai = {"profile":"BOSS_PHASED","opening":Pack.key(selection)}
		caster.stats.mag = 44
		sc.data.schedule.priority = {"2":10}
		sc.data.commands = [{"type":"attack"}]
	else:
		sc.data.commands = [{"type":"ability","ability_id":Pack.key(selection)}]
	sc.data.max_turns = 1
	harness.screen._start_scenario(sc)
	presenter.set_speed(rate)
	_set_open(true)
	_recent.clear()
	_focus_id = 0
	_pinned = false
	queue_redraw()


func _input(event: InputEvent) -> void:
	super(event)
	if not visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_BRACKETLEFT,KEY_BRACKETRIGHT:
			selection = 1+posmod(selection-1+(1 if event.keycode==KEY_BRACKETRIGHT else -1),Pack.ROWS.size())
			restart()
		KEY_R: restart()
		KEY_L: loop = not loop
		KEY_G: guides = not guides
		KEY_P: harness.screen._on_top_button("pause")
		KEY_PERIOD:
			if presenter.is_paused() and not presenter.is_battle_finished():
				for view in presenter._views.values():
					view.anim._process(1.0/(V2ActionTimeline.RATE*rate))
				presenter._process_schedule(1.0/(V2ActionTimeline.RATE*rate))
				presenter.vfx.update(presenter._views,presenter.engine.scheduler.tick+presenter._tick_budget,0)
		KEY_F6:
			rate = {0.5:1.0,1.0:2.0,2.0:0.5}[rate]
			presenter.set_speed(rate)
		KEY_D:
			layer = (layer+1)%PLANES.size()
			for name in presenter.vfx.layers:
				presenter.vfx.layers[name].visible = layer == 0 or name == PLANES[layer]
	queue_redraw()


func _process(_delta: float) -> void:
	if loop and presenter and (presenter.is_battle_finished() or presenter.state.turn_number > 1):
		restart()
	if visible:
		queue_redraw()


func _draw() -> void:
	super()
	if not presenter or not presenter.engine:
		return
	var clock := presenter.engine.scheduler.tick + presenter._tick_budget
	var status := "[ ] Select   P Pause   . Tick   R Restart   L Loop %s   F6 %.1f×   G Guides   D %s   ·   Visual %.1f" % [
		"on" if loop else "off",rate,PLANES[layer],clock]
	draw_rect(Rect2(0,HEIGHT,size.x,25),CrimsonTheme.PANEL)
	_text(16,HEIGHT+18,size.x-32,status,CrimsonTheme.COPPER,14)
	if guides:
		for view in presenter._views.values():
			var rect: Rect2 = presenter.vfx.bounds(view)
			rect.position += presenter.global_position-global_position
			draw_rect(rect,CrimsonTheme.COPPER,false,1)
			draw_circle(rect.get_center(),3,CrimsonTheme.TEXT)
			draw_circle(Vector2(rect.get_center().x,view.lane_ground+presenter.global_position.y-global_position.y),4,CrimsonTheme.SUCCESS)


func probe() -> void:
	for frame in 500:
		await get_tree().process_frame
		if presenter.engine.scheduler.tick == 4:
			break
	harness.check(presenter.engine.scheduler.tick == 4,"charge")
	for wanted in [4,30]:
		for i in 600:
			if presenter.engine.scheduler.tick >= wanted:
				break
			await get_tree().process_frame
		harness.check(presenter.engine.scheduler.tick == wanted,"pause point")
		await harness.tap(KEY_P)
		var saved := presenter.engine.battle_fingerprint()
		var budget := presenter._tick_budget
		var ages: Array = presenter.vfx.active.map(func(f):return f.age)
		harness.root.size = Vector2i(1280,720) if wanted == 4 else Vector2i(1600,900)
		await harness.tap(KEY_G)
		await harness.tap(KEY_D)
		await harness.tap(KEY_F7)
		await harness.tap(KEY_F8)
		harness.check(presenter.is_paused() and saved == presenter.engine.battle_fingerprint() and ages == presenter.vfx.active.map(func(f):return f.age),"pause and resize")
		await harness.tap(KEY_PERIOD)
		harness.check(is_equal_approx(presenter._tick_budget,budget+1),"one tick")
		await harness.tap(KEY_F6)
		await harness.tap(KEY_P)
	for i in 600:
		await get_tree().process_frame
		if presenter.is_battle_finished():
			break
	var batch := V2BattleEngine.new(harness.screen._adapter)
	batch.setup(presenter.engine.scenario)
	batch.run()
	harness.check(presenter.is_battle_finished() and batch.battle_fingerprint() == presenter.engine.battle_fingerprint(),"inspector parity")
	await harness.tap(KEY_BRACKETRIGHT)
	harness.check(selection == 3,"select")
	await harness.tap(KEY_R)
	await harness.tap(KEY_L)
	var previous := presenter.engine
	for i in 600:
		await get_tree().process_frame
		if previous != presenter.engine:
			break
	harness.check(previous != presenter.engine,"loop")
