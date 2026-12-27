extends RefCounted
## Synchronous per-session consumer. Never retains engine or actor references.
const LIMIT := 48
const DEPTH := {"ground":0,"behind":0,"front":3,"field":4}
var registry = preload("registry.gd").new()
var active := []
var pool := []
var layers := {}
var actions := {}
var last_seq := -1
var generation := 0
var synthetic := false
var emphasis := true
var reduced_flash := false
var peak := 0
var dropped := 0
signal spawned(record: Dictionary)


func attach(parent: Control, actors: Control) -> void:
	if not registry.load_pack():
		push_warning("Battle VFX unavailable")
	for key in DEPTH:
		var layer := Control.new()
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.clip_contents = true
		parent.add_child(layer)
		layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		layer.z_index = DEPTH[key]
		if key in ["ground","behind"]:
			parent.move_child(layer,actors.get_index())
		layers[key] = layer


func reset() -> void:
	generation += 1
	last_seq = -1
	for fx in active:
		fx.sprite.free()
	for sprite in pool:
		sprite.free()
	active.clear()
	pool.clear()
	actions.clear()
	peak = 0
	dropped = 0


func release(fx: Dictionary) -> void:
	active.erase(fx)
	fx.state = "RELEASED"
	var sprite: Sprite2D = fx.sprite
	sprite.hide()
	sprite.texture = null
	sprite.material = null
	sprite.modulate = Color.WHITE
	pool.append(sprite)


func consume(ev: Dictionary, session: int) -> void:
	if session != generation or ev.seq <= last_seq:
		return
	last_seq = ev.seq
	var d: Dictionary = ev.data
	var id: int = ev.action_id
	if ev.type == "scheduled":
		actions[id] = d.duplicate(true)
		return
	var a: Dictionary = actions.get(id,{})
	var key := "spark/attack"
	if a.get("ability_id","") != "" and synthetic:
		var native := str(a.ability_id).trim_prefix("ability:GL:").trim_suffix("@base")
		if a.ability_id == "ability:GL:"+native+"@base" and native.is_valid_int() and registry.bindings.has("spark/"+native):
			key = "spark/"+native
	var special: Dictionary = a.get("special",{}) if synthetic else {}
	if special:
		key = "spark/" + special.spark
	match ev.type:
		"action_state":
			if special and d.state == "RECOVERING":
				dispatch(ev,"spark/cleanse","STATUS_EXPIRED",a.actor)
			if d.state in ["CANCELLED","INVALIDATED","INTERRUPTED","SKIPPED"]:
				for fx in active.duplicate():
					if fx.action == id:
						release(fx)
				actions.erase(id)
			elif d.state == "COMPLETED" and not a.is_empty():
				dispatch(ev,key,"ON_ACTION_COMPLETE",a.targets[0])
				actions.erase(id)
		"action_start":
			if special:
				a.charging = true
				dispatch(ev,"spark/"+special.charge,"STATUS_APPLIED",a.actor)
			elif not a.is_empty():
				for target in a.targets:
					dispatch(ev,key,"ACTION_START",target)
		"special_launch":
			if special:
				dispatch(ev,"spark/absorb","STATUS_APPLIED",a.actor)
				for target in d.targets:
					dispatch(ev,key,"ACTION_START",target)
		"hit":
			if a.is_empty():
				return
			if ev.hit_index == 0:
				dispatch(ev,key,"ON_FIRST_HIT",d.target)
				if special and special.area == "all":
					dispatch(ev,"spark/900014","ON_EACH_HIT",d.target,"GROUND_BURST")
			dispatch(ev,key,"ON_EACH_HIT",d.target)
			if ev.hit_index == a.hits.size()-1:
				dispatch(ev,key,"ON_FINAL_HIT",d.target)
		"heal","buff","barrier_absorb","status_applied","status_cured","effect_expired","modifier_applied":
			var kind := ""
			match ev.type:
				"heal": kind = "healing"
				"buff": kind = "debuff" if d.get("pct",0)<0 else "buff"
				"barrier_absorb": kind = "absorb"
				"status_applied": kind = str(d.status).to_lower()
				"status_cured","effect_expired": kind = "cleanse"
				"modifier_applied":
					if str(d.get("type",d.get("category",""))).to_lower()=="barrier":
						kind = "barrier"
			dispatch(ev,"spark/"+kind,"STATUS_EXPIRED" if kind=="cleanse" else "STATUS_APPLIED",d.get("target",d.get("unit",-1)))


func dispatch(ev: Dictionary, key: String, trigger: String, target: int, phase := "") -> void:
	var a: Dictionary = actions.get(ev.action_id,{})
	for row in registry.resolve(key,trigger):
		var item: Dictionary = registry.effects[row.effect_id]
		var duration := int(item.duration_ticks)
		if row.anchor == "PATH":
			duration = a.hits[0]-ev.tick
			if duration <= 0:
				continue
		if active.size() >= LIMIT:
			dropped += 1
			continue
		var sprite: Sprite2D = Sprite2D.new() if pool.is_empty() else pool.pop_back()
		if sprite.get_parent():
			sprite.get_parent().remove_child(sprite)
		layers[item.render_layer].add_child(sprite)
		var fx := {"action":ev.action_id,"target":target,"caster":a.get("actor",target),
			"hit":ev.get("hit_index",-1),"tick":ev.tick,"seq":ev.seq,"trigger":phase if phase else trigger,
			"effect":row.effect_id,"anchor":row.anchor,"duration":duration,"state":"CREATED"}
		spawned.emit(fx.duplicate())
		fx.sprite = sprite
		fx.age = 0.0
		active.append(fx)
		peak = maxi(peak,active.size())


func bounds(view) -> Rect2:
	var box: Control = view.anim._view if view.anim and view.anim._view.texture else view.sprite_box
	var parent: Control = layers.front
	var local := Rect2(Vector2.ZERO,box.size)
	if box is TextureRect and box.texture is AtlasTexture:
		var ink: Rect2 = V2BattleAssets.ink_rect(view.clip_dir,view.current_clip(),box.texture.region)
		if ink.has_area():
			local = Rect2(ink.position*box.size,ink.size*box.size)
	return (parent.get_global_transform().affine_inverse() * box.get_global_transform()) * local


static func path(start: Vector2, end: Vector2, t: float, arc: float) -> Vector2:
	return start.lerp(end,t) + Vector2.UP * (4*t*(1-t)*start.distance_to(end)*arc)


func update(views: Dictionary, clock: float, tail: float) -> void:
	for fx in active.duplicate():
		var view = views.get(fx.caster if fx.anchor=="CASTER" else fx.target)
		var caster = views.get(fx.caster)
		fx.age = maxf(fx.age+tail,clock-fx.tick)
		if fx.age >= fx.duration or not is_instance_valid(view) or not view.visible or (fx.anchor=="PATH" and not is_instance_valid(caster)):
			release(fx)
			continue
		var item: Dictionary = registry.effects[fx.effect]
		var t: float = fx.age/fx.duration
		fx.state = "FADING" if t >= 0.6 else "PLAYING"
		var sprite: Sprite2D = fx.sprite
		registry.sample(sprite,item,t*item.duration_ticks)
		var rect := bounds(view)
		var pos := rect.get_center()
		var side := -1 if caster and caster.side=="ally" else 1
		sprite.scale = Vector2.ONE * clampf(minf(rect.size.x*1.5,rect.size.y)*item.scale/96,0.85,3.8)
		sprite.rotation = 0
		sprite.modulate = Color(1,1,1,0.32 if fx.anchor=="FIELD" else 1.0)
		if reduced_flash:
			sprite.modulate.a *= 0.55
		sprite.flip_h = false
		match fx.anchor:
			"GROUND": pos.y = view.lane_ground - sprite.scale.y*28
			"FIELD":
				pos = layers.field.size/2
				sprite.scale = layers.field.size/96
			"PATH":
				var origin := bounds(caster)
				var start := origin.get_center()+Vector2.RIGHT*side*origin.size.x*0.32
				sprite.rotation = (pos-start).angle()
				pos = path(start,pos,t,item.arc)
			_:
				if fx.effect=="spark_slash":
					sprite.scale.x *= side
		sprite.position = pos.round()
		sprite.show()
