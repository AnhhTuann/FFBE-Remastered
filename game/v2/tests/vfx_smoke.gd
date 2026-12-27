extends SceneTree
var failures := 0
var director = preload("res://v2/battle/vfx/director.gd").new()


func check(ok: bool, label: String):
	if not ok:
		failures += 1
		printerr("FAIL ",label)


func _init():
	call_deferred("run")


func run():
	var stage := Control.new()
	root.add_child(stage)
	var actors := Control.new()
	stage.add_child(actors)
	director.attach(stage,actors)
	director.synthetic = true
	var registry = director.registry
	check(registry.effects.size()==22,"pack")
	if failures:
		quit(1)
		return
	var page: Image = registry.texture.get_image()
	for patch in [{"authorization_status":"UNKNOWN"},{"authorization_status":"BLOCKED"},
			{"page":"other"},{"encoding":"premultiplied"},{"pivot":[1,2]},
			{"frames":[[0,0,96,96,12]]},{"frames":[[2,2,96,96,0]]},{"frames":[[1500,3,96,96,12]]}]:
		var item: Dictionary = registry.effects.spark_fire.duplicate(true)
		item.merge(patch,true)
		check(not registry.valid(item,"spark1",page),"invalid metadata")
	check(registry.resolve("unknown","ACTION_START").is_empty(),"fallback")
	for key in registry.bindings:
		for trigger in ["ACTION_START","ON_FIRST_HIT","ON_EACH_HIT","ON_FINAL_HIT","ON_ACTION_COMPLETE","STATUS_APPLIED","STATUS_EXPIRED"]:
			print("PARITY ",JSON.stringify([key,trigger,registry.resolve(key,trigger)]))
	check(director.layers.ground.get_index()<director.layers.behind.get_index() and director.layers.behind.get_index()<actors.get_index(),"rear")
	check(director.layers.front.z_index<director.layers.field.z_index,"overlay")
	var view := V2BattleActorView.new()
	actors.add_child(view)
	view.size = Vector2(120,210)
	view.position = Vector2(100,200)
	var views := {1:view,2:view}
	var small: Rect2 = director.bounds(view)
	view.scale = Vector2(2,2)
	check(director.bounds(view).size.is_equal_approx(small.size*2),"scale")
	check(director.path(Vector2.ZERO,Vector2.ONE,1.0,0.3)==Vector2.ONE,"arrival")
	for i in 6:
		director.reset()
		var gen: int = director.generation
		var event := {"action_id":1,"seq":1,"tick":0,"type":"scheduled",
			"data":{"actor":1,"ability_id":"ability:GL:900008@base","targets":[2],"hits":[12,18,24,30,36]}}
		director.consume(event,gen-1)
		check(director.actions.is_empty(),"previous session")
		director.consume(event,gen)
		for h in 5:
			event.merge({"seq":2+h,"type":"hit","tick":12+6*h,"hit_index":h,"data":{"target":2}},true)
			director.consume(event,gen)
			director.consume(event,gen)
		check(director.active.size()==7,"one per trigger")
		director.update(views,36,0)
		check(director.active.size()==3,"overlap and release")
		director.update(views,36,0)
		check(director.active[0].age==6,"freeze")
		director.update(views,38,0)
		check(director.active[0].age==8,"resume")
		event.merge({"seq":7,"type":"action_state","data":{"state":"INTERRUPTED"}},true)
		director.consume(event,gen)
		check(director.active.is_empty() and director.pool.all(func(s):return not s.texture and not s.material),"cancel")
		for j in 50:
			director.dispatch(event,"spark/attack","ON_EACH_HIT",2)
		check(director.active.size()==48 and director.dropped==2,"overflow")
		director.update({},0,0)
		check(director.active.is_empty(),"missing target")
	director.reset()
	check(director.pool.is_empty(),"cleanup")
	check(not registry.load_pack("{}") and registry.effects.is_empty(),"tamper")
	stage.free()
	print("VFX failures ",failures)
	quit(1 if failures else 0)
