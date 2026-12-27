extends SceneTree
## Standalone desktop atlas inspector. Pass -- capture to probe the framebuffer.
var registry = preload("res://v2/battle/vfx/registry.gd").new()
var sprite := Sprite2D.new()
var board := Node2D.new()
var panel := Label.new()
var actor := Polygon2D.new()
var index := 0
var age := 0.0
var speed := 1
var zoom := 4
var background := 0
var playing := true
var loop := true
var guides := true
var layer := 0
var failures := 0


func _init():
	call_deferred("start")


func start():
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	if not registry.load_pack():
		quit(1)
		return
	root.add_child(board)
	board.draw.connect(paint)
	board.add_child(sprite)
	actor.polygon = PackedVector2Array([Vector2(-43,-64),Vector2(43,-64),Vector2(59,44),Vector2(0,84),Vector2(-59,44)])
	actor.color = CrimsonTheme.BURGUNDY
	board.add_child(actor)
	board.add_child(panel)
	panel.add_theme_font_override("font",CrimsonTheme.font())
	panel.add_theme_font_size_override("font_size",19)
	panel.add_theme_color_override("font_color",CrimsonTheme.TEXT)
	root.size_changed.connect(refresh)
	refresh()
	if OS.get_cmdline_user_args().has("capture"):
		await capture()


func _process(delta):
	if playing and registry.texture:
		age += delta*30*speed
		refresh()
	return false


func _input(event):
	if not event is InputEventKey or not event.pressed:
		return
	match event.keycode:
		KEY_ESCAPE: quit()
		KEY_LEFT,KEY_RIGHT:
			index = posmod(index+(1 if event.keycode==KEY_RIGHT else -1),registry.effects.size())
			age = 0
		KEY_SPACE: playing = not playing
		KEY_R:
			age = 0
			playing = true
		KEY_L: loop = not loop
		KEY_B: background = (background+1)%3
		KEY_S: speed = 3-speed
		KEY_A: guides = not guides
		KEY_D: layer = (layer+1)%3
		KEY_UP: zoom = mini(6,zoom+1)
		KEY_DOWN: zoom = maxi(1,zoom-1)
		KEY_PERIOD,KEY_COMMA:
			playing = false
			age = maxf(0,floor(age)+(1 if event.keycode==KEY_PERIOD else -1))
	refresh()


func refresh():
	var item: Dictionary = registry.effects.values()[index]
	if age >= item.duration_ticks:
		if loop:
			age = fmod(age,item.duration_ticks)
		else:
			playing = false
			age = item.duration_ticks-1
	var size := root.get_visible_rect().size
	sprite.position = (size*Vector2(.34,.5)).round()
	sprite.scale = Vector2.ONE*zoom
	registry.sample(sprite,item,age)
	actor.position = sprite.position
	actor.visible = layer != 0
	actor.z_index = 1 if layer == 1 else 0
	sprite.z_index = 2 if layer == 2 else 0
	panel.position = Vector2(size.x*.69,64)
	panel.text = "%s\n\nTick %02d / %02d   ·   %d×   ·   %s\n%s   ·   %s\n%s   ·   %s\nPivot %s   ·   %d px/texel\n\n" % [
		item.display_name,int(age),item.duration_ticks,speed,"Playing" if playing else "Paused",
		item.blend_mode,item.encoding,item.anchor_type,item.render_layer,item.pivot,zoom]
	panel.text += "← →    Select       ↑ ↓    Scale\nSpace   Play / pause\nR   Restart       L   Loop %s\n,  .   Step         S   Speed\nB   Background\nD   Depth  ·  %s\nA   Pivot guides       Esc   Exit" % [
		"on" if loop else "off",["solo","behind","front"][layer]]
	board.queue_redraw()


func paint():
	var size := root.get_visible_rect().size
	board.draw_rect(Rect2(Vector2.ZERO,size),CrimsonTheme.PANEL)
	board.draw_rect(Rect2(0,0,size.x*.66,size.y),CrimsonTheme.TEXT if background==1 else CrimsonTheme.BG)
	if background == 2:
		for x in ceili(size.x*.66/32):
			for y in ceili(size.y/32):
				if (x+y)%2:
					board.draw_rect(Rect2(x*32,y*32,32,32),CrimsonTheme.TEXT)
	if guides:
		for axis in [Vector2.RIGHT,Vector2.DOWN]:
			board.draw_line(sprite.position-axis*310,sprite.position+axis*310,CrimsonTheme.COPPER)


func capture():
	playing = false
	guides = false
	zoom = 3
	for name in ["fire","lightning","wind"]:
		index = registry.effects.keys().find("spark_"+name)
		for bg in 3:
			background = bg
			age = 5
			refresh()
			await RenderingServer.frame_post_draw
			var pic := root.get_texture().get_image()
			var origin := Vector2i(sprite.position)-Vector2i(144,144)
			var texture: Image = registry.texture.get_image()
			var count := 0
			for x in range(1,96,3):
				for y in range(1,96,3):
					var point := origin+Vector2i(x,y)*3+Vector2i.ONE
					var src := texture.get_pixelv(Vector2i(sprite.region_rect.position)+Vector2i(x,y))
					var base := CrimsonTheme.TEXT if bg==1 or (bg==2 and (point.x/32+point.y/32)%2) else CrimsonTheme.BG
					var expected: Color = base*(1 if name=="lightning" else 1-src.a)+src*(1 if name=="wind" else src.a)
					var actual := pic.get_pixelv(point)
					for channel in 3:
						if absf(actual[channel]-minf(1,expected[channel]))>.04:
							count += 1
			print(name," bg ",bg," channel mismatches ",count)
			failures += count
			pic.save_png(OS.get_environment("VFX_QA").path_join(name+str(bg)+".png"))
	index = registry.effects.keys().find("spark_fire")
	for depth in [1,2]:
		layer = depth
		background = 0
		refresh()
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(OS.get_environment("VFX_QA").path_join("layer%d.png"%depth))
	quit(1 if failures else 0)
