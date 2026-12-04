extends Control
## V2.11 Animation Showcase — synthetic actors on a battlefield-style
## stage. Demonstrates independent playback, state transitions, pivot
## alignment and debug overlay. NOT a battle system.

const ACTORS := [
	{"dir": "res://v2/data/synthetic_pack/anim/ember", "name": "Ember Vanguard"},
	{"dir": "res://v2/data/synthetic_pack/anim/dawn", "name": "Dawn Weaver"},
	{"dir": "res://v2/data/synthetic_pack/anim/ember", "name": "Ember II"},
	{"dir": "res://v2/data/synthetic_pack/anim/dawn", "name": "Dawn II"},
	{"dir": "res://v2/data/synthetic_pack/anim/ember", "name": "Ember III"},
]
const STATES := ["idle", "attack", "magic", "damage", "victory"]

var _actors: Array = []
var _debug := false
var _ground: Control


func _ready() -> void:
	var ct = load("res://v2/ui/crimson_theme.gd")
	if ct: ct.apply(self)
	_build()


func _build() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 10)
	add_child(root)
	var title := Label.new()
	title.text = "ANIMATION SHOWCASE"
	title.add_theme_font_override("font",
		load("res://v2/ui/crimson_theme.gd").font("display", true))
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color",
		load("res://v2/ui/crimson_theme.gd").TEXT)
	root.add_child(title)

	# stage
	var stage_wrap := PanelContainer.new()
	stage_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(stage_wrap)
	_ground = Control.new()
	_ground.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ground.draw.connect(_draw_ground)
	_ground.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_wrap.add_child(_ground)

	# actors row
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 30)
	_ground.add_child(row)
	for a in ACTORS:
		var col := VBoxContainer.new()
		col.custom_minimum_size = Vector2(180, 0)
		col.alignment = BoxContainer.ALIGNMENT_END
		var av := V2AnimView.new()
		av.clip_dir = a["dir"]
		av.custom_minimum_size = Vector2(160, 200)
		av.size_flags_vertical = Control.SIZE_EXPAND_FILL
		col.add_child(av)
		var nm := Label.new()
		nm.text = a["name"]
		nm.add_theme_font_size_override("font_size", 12)
		nm.add_theme_color_override("font_color",
			load("res://v2/ui/crimson_theme.gd").TEXT_DIM)
		col.add_child(nm)
		row.add_child(col)
		_actors.append(av)
		av.play(&"idle")

	# controls
	var ctl := HBoxContainer.new()
	ctl.add_theme_constant_override("separation", 8)
	root.add_child(ctl)
	for st in STATES:
		var b := Button.new()
		b.text = st.capitalize()
		b.pressed.connect(func(): _broadcast(StringName(st)))
		ctl.add_child(b)
	var pause_b := Button.new()
	pause_b.text = "Pause/Resume"
	pause_b.pressed.connect(_toggle_all)
	ctl.add_child(pause_b)
	var dbg := CheckBox.new()
	dbg.text = "Debug pivots"
	dbg.toggled.connect(func(on): _debug = on; _ground.queue_redraw())
	ctl.add_child(dbg)
	var speed := OptionButton.new()
	for sp in ["0.5", "1.0", "2.0"]:
		speed.add_item(sp)
	speed.select(1)
	speed.item_selected.connect(func(i):
		for av in _actors:
			av.set_speed(speed.get_item_text(i).to_float()))
	ctl.add_child(speed)


func _broadcast(st: StringName) -> void:
	for av in _actors:
		av.play(st)


func _toggle_all() -> void:
	for av in _actors:
		if av.is_playing():
			av.pause()
		else:
			av.resume()


func _draw_ground() -> void:
	var r := _ground.get_rect()
	var ct = load("res://v2/ui/crimson_theme.gd")
	# horizon line
	_ground.draw_line(Vector2(0, r.size.y * 0.72),
		Vector2(r.size.x, r.size.y * 0.72),
		ct.COPPER.darkened(0.3), 2.0)
	# faint grid
	for i in range(1, 16):
		var x := r.size.x * i / 16.0
		_ground.draw_line(Vector2(x, r.size.y * 0.72),
			Vector2(x, r.size.y), Color(1, 1, 1, 0.04))
	if _debug:
		for av in _actors:
			var ar: Rect2 = av.get_global_rect()
			var pivot: Vector2 = av._view.get_meta("pivot",
				Vector2(ar.size.x * 0.5, ar.size.y))
			var xform: Transform2D = av._view.get_global_transform()
			var gp: Vector2 = xform * Vector2(pivot.x, pivot.y)
			_ground.draw_circle(gp, 4.0, ct.COPPER)
