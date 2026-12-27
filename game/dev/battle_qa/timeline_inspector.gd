extends Control
## Read-only view of the active round. F3 toggles the reserved strip.
const HEIGHT := 102
var presenter: V2BattlePresenter
var _focus_id := 0
var _pinned := false
var _recent := []
var _engine: V2BattleEngine


func attach(screen: V2BattleScreen, opened: bool) -> void:
	presenter = screen.presenter
	screen.add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	offset_top = 50
	offset_bottom = 50 + HEIGHT
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 4
	_set_open(opened)
	presenter.presented.connect(_observe)


func _set_open(opened: bool) -> void:
	visible = opened
	presenter.offset_top = 50 + (HEIGHT if opened else 0)


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode in [KEY_F7,KEY_F8]:
		if event.keycode == KEY_F7:
			presenter.vfx.emphasis = not presenter.vfx.emphasis
		else:
			presenter.vfx.reduced_flash = not presenter.vfx.reduced_flash
		presenter.refresh_emphasis()
	elif event.keycode == KEY_F3:
		_set_open(not visible)
	elif visible and event.keycode == KEY_F4:
		var ids := presenter.engine.scheduler.actions.map(func(a):return a.action_id)
		var i := ids.find(_focus_id) + 1 if _pinned else 0
		_pinned = i < ids.size()
		if _pinned:
			_focus_id = ids[i]
		queue_redraw()


func _observe(ev: Dictionary) -> void:
	if _engine != presenter.engine:
		_engine = presenter.engine
		_recent.clear()
	if ev.type == "turn_start":
		_focus_id = 0
		_pinned = false
	var d: Dictionary = ev.data
	if ev.action_id and not _pinned:
		_focus_id = ev.action_id
	var text := ""
	match ev.type:
		"hit": text = "Hit %d → %d" % [ev.hit_index + 1, d.target]
		"mp": text = "−%d MP" % d.cost
		"scheduled_effect": text = d.op
		"barrier_absorb": text = "Blocked %d" % d.absorbed
		"status_applied","status_cured","effect_expired","regeneration": text = ev.type
		"action_state":
			if d.state in ["SKIPPED","INTERRUPTED","INVALIDATED","CANCELLED"]:
				text = "%s · %s" % [d.state,d.reason]
	if text != "":
		_recent.push_front("%03d  #%d  %s" % [ev.tick,ev.action_id,text])
		_recent.resize(mini(3,_recent.size()))
	queue_redraw()


func _text(x: float, y: int, limit: float, content: String, color: Color, px := 15) -> void:
	draw_string(CrimsonTheme.font(), Vector2(x,y), content, HORIZONTAL_ALIGNMENT_LEFT, limit, px, color)


func _draw() -> void:
	if not presenter or not presenter.engine.scheduler:
		return
	var q := presenter.engine.scheduler
	var w := size.x
	var x := w * 0.16
	var right := w * 0.69
	draw_rect(Rect2(Vector2.ZERO,size), CrimsonTheme.PANEL)
	draw_line(Vector2(0,HEIGHT-1),Vector2(w,HEIGHT-1),CrimsonTheme.BURGUNDY,2)
	_text(20,24,x-24,"TIMELINE   /   F3",CrimsonTheme.COPPER,14)
	_text(20,57,x-24,"Tick %04d" % q.tick,CrimsonTheme.TEXT,24)
	_text(20,84,x-24,"Turn %d    ·    F4 inspect" % presenter.state.turn_number,CrimsonTheme.TEXT_DIM,13)
	var selected: V2ScheduledAction
	var ids := []
	for a in q.actions:
		if a.action_id == _focus_id:
			selected = a
		if not a.terminal:
			ids.append("#%d" % a.action_id)
	_text(right,23,w-right-14,"PENDING    " + "  ".join(ids),CrimsonTheme.COPPER,14)
	for i in _recent.size():
		_text(right,45+i*21,w-right-14,_recent[i],CrimsonTheme.TEXT if i == 0 else CrimsonTheme.TEXT_DIM,14)
	if not selected:
		_text(x,55,right-x-12,"Choose an action and target for each ally.",CrimsonTheme.TEXT,18)
		return
	var a := selected
	var label := a.ability_id if a.ability_id else "Attack"
	_text(x,24,right-x-12,"#%d    Actor %d   →   %s      %s      %s" % [
		a.action_id,a.actor_uid,str(a.target_uids),label,a.execution_state],CrimsonTheme.TEXT,16)
	var timing := "Start %d    ·    Due %s    ·    Applied %s    ·    MP %d" % [
		a.start_tick,str(a.hit_ticks),str(a.processed),a.cost if a.committed else 0]
	if a.special and a.start_tick >= 0:
		timing = "LB −%d @%d    ·    Cast %d    ·    Hits %s    ·    Recover %d    ·    End %d" % [
			a.special.cost,a.commit_tick,a.start_tick+a.special.launch,str(a.hit_ticks),a.recovery_tick,a.completion_tick]
	if a.reason != "":
		timing = a.reason
	elif a.start_tick < 0:
		timing = "%s    ·    %d MP on execution" % [a.label,a.cost]
	_text(x,50,right-x-12,timing,CrimsonTheme.TEXT_DIM,14)
	var length := right-x-36
	draw_line(Vector2(x,77),Vector2(x+length,77),CrimsonTheme.BURGUNDY,5)
	if a.start_tick >= 0:
		var scale_x := length / maxf(1,a.completion_tick-a.start_tick)
		var now := x + clampf((q.tick-a.start_tick)*scale_x,0,length)
		draw_line(Vector2(x,77),Vector2(now,77),CrimsonTheme.COPPER,4)
		for t in [a.commit_tick,a.completion_tick]:
			var marker: float = x+(t-a.start_tick)*scale_x
			draw_line(Vector2(marker,68),Vector2(marker,86),CrimsonTheme.COPPER,3)
		for t in a.hit_ticks:
			var pos := Vector2(x+(t-a.start_tick)*scale_x,77)
			draw_circle(pos,6,CrimsonTheme.SUCCESS if t in a.processed else CrimsonTheme.TEXT_DIM)
		draw_line(Vector2(now,64),Vector2(now,90),CrimsonTheme.TEXT,2)
