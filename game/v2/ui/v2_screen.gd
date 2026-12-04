class_name V2Screen
extends Control
## Base V2 screen: Crimson Eclipse backdrop, header, back navigation,
## consistent focus behavior. Subclasses build content in _build().

var screen_title := ""
var show_back := true
var _header: HBoxContainer
var _content: VBoxContainer
var _crystals: Array = []
var _t := 0.0
var _reduced_motion := false


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_reduced_motion = V2.settings.get_value(
		["game", "reduced_motion"], false)
	_build_shell()
	_build()


func _build_shell() -> void:
	# animated fantasy backdrop (drawn, no shaders)
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = CrimsonTheme.BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var decor := _CrystalBackdrop.new()
	decor.set_anchors_preset(Control.PRESET_FULL_RECT)
	decor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(decor)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_right", "margin_top",
			"margin_bottom"]:
		margin.add_theme_constant_override(side, 28)
	add_child(margin)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 14)
	margin.add_child(outer)

	# header
	_header = HBoxContainer.new()
	_header.add_theme_constant_override("separation", 16)
	outer.add_child(_header)
	if show_back:
		var back := Button.new()
		back.text = "◀ Back"
		back.custom_minimum_size = Vector2(110, 0)
		back.pressed.connect(_on_back)
		_header.add_child(back)
	var title := Label.new()
	title.text = screen_title.to_upper()
	title.add_theme_font_override("font",
		CrimsonTheme.font("display", true))
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", CrimsonTheme.TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header.add_child(title)
	var ornament := Label.new()
	ornament.text = "◆"
	ornament.add_theme_color_override("font_color", CrimsonTheme.COPPER)
	ornament.add_theme_font_size_override("font_size", 22)
	_header.add_child(ornament)

	_content = VBoxContainer.new()
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 14)
	outer.add_child(_content)

	CrimsonTheme.apply(self)


func _build() -> void:
	pass


func _on_back() -> void:
	V2.goto_screen("res://v2/screens/title_screen.gd", "title")


func on_enter() -> void:
	# focus first interactive control for keyboard/controller nav
	var first := _find_first_focusable(self)
	if first:
		first.grab_focus()


func _find_first_focusable(n: Node) -> Control:
	for c in n.get_children():
		if c is Control and c.focus_mode == Control.FOCUS_ALL \
				and c.visible:
			return c
		var r := _find_first_focusable(c)
		if r:
			return r
	return null


func _process(delta: float) -> void:
	_t += delta
	if not _reduced_motion:
		queue_redraw()


func _draw() -> void:
	# subtle vignette edges
	pass


# ---- decorative crystal backdrop ----
class _CrystalBackdrop:
	extends Control

	var _t := 0.0
	var _crystals := []
	var _rng := RandomNumberGenerator.new()
	var _glow_tex: Texture2D = null

	func _ready() -> void:
		_rng.seed = 20261205
		_glow_tex = _make_glow()
		for i in 26:
			_crystals.append({
				"x": _rng.randf(), "y": _rng.randf() * 0.9,
				"s": _rng.randf_range(6, 22),
				"hue": _rng.randf(), "speed": _rng.randf_range(0.2, 0.8),
				"phase": _rng.randf() * TAU,
			})

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _make_glow() -> Texture2D:
		# radial warm glow, computed once (no shader, Compatibility-safe)
		var n := 256
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		var c := Vector2(n / 2.0, n * 0.15)
		for y in n:
			for x in n:
				var d := Vector2(x + 0.5, y + 0.5).distance_to(c) / n
				var a := clampf(1.0 - d * 1.6, 0.0, 1.0)
				a = a * a * 0.5
				img.set_pixel(x, y, Color(0.42, 0.20, 0.22, a))
		return ImageTexture.create_from_image(img)

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if _glow_tex != null:
			draw_texture_rect(_glow_tex, Rect2(0, 0, w, h * 1.25),
				false)
		for c in _crystals:
			var bob := sin(_t * c["speed"] + c["phase"]) * 8.0
			var alpha := 0.05 + 0.06 * (0.5 + 0.5 * sin(
				_t * c["speed"] * 0.7 + c["phase"]))
			var col := CrimsonTheme.COPPER if c["hue"] > 0.6 \
				else CrimsonTheme.BURGUNDY.lightened(0.25)
			col.a = alpha
			var cx: float = c["x"] * w
			var cy: float = c["y"] * h + bob
			var s: float = c["s"]
			# crystal = elongated hexagon
			var pts := PackedVector2Array([
				Vector2(cx, cy - s), Vector2(cx + s * 0.45, cy - s * 0.2),
				Vector2(cx + s * 0.3, cy + s * 0.8),
				Vector2(cx - s * 0.3, cy + s * 0.8),
				Vector2(cx - s * 0.45, cy - s * 0.2)])
			draw_colored_polygon(pts, col)
