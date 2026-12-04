class_name CrimsonTheme
extends RefCounted
## Crimson Eclipse design system (owner-confirmed palette, V2.09).
## Centralized theme builder — scenes must not hardcode palette colors.
##
## Palette: bg #160F13 · panel #291A21 · burgundy #572735 ·
##          copper #CD8E6C · text #F4E5DF
## Ratio target ~70% dark neutrals / 20% burgundy / 10% copper.

const BG := Color("160F13")
const PANEL := Color("291A21")
const BURGUNDY := Color("572735")
const COPPER := Color("CD8E6C")
const TEXT := Color("F4E5DF")
const TEXT_DIM := Color("B9A79E")
const SUCCESS := Color("8FBF7F")
const WARNING := Color("E0B36A")
const ERROR := Color("D9705F")
const ELEMENT := Color("9B7FC4")   # semantic: elemental/arcane
const HP := Color("C75B5B")
const MP := Color("6FA8DC")

const FONT_BODY := "res://v2/ui/NotoSans-Regular.ttf"
const FONT_BODY_BOLD := "res://v2/ui/NotoSans-Bold.ttf"
const FONT_DISPLAY := "res://v2/ui/NotoSerif-Regular.ttf"
const FONT_DISPLAY_BOLD := "res://v2/ui/NotoSerif-Bold.ttf"

static var _fonts := {}
static var _theme: Theme = null


static func font(kind := "body", bold := false) -> Font:
	var key := "%s_%s" % [kind, bold]
	if _fonts.has(key):
		return _fonts[key]
	var path := FONT_BODY
	match kind:
		"display":
			path = FONT_DISPLAY_BOLD if bold else FONT_DISPLAY
		_:
			path = FONT_BODY_BOLD if bold else FONT_BODY
	var f := load(path) as FontFile
	if f == null:
		f = ThemeDB.fallback_font
	_fonts[key] = f
	return f


static func stylebox(bg: Color, border: Color = Color(0, 0, 0, 0),
		bw := 0, radius := 6, pad := 12.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad * 0.6
	sb.content_margin_bottom = pad * 0.6
	return sb


static func panel_style() -> StyleBoxFlat:
	var sb := stylebox(PANEL, BURGUNDY, 1, 8, 14.0)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 6
	return sb


static func button_style(kind := "normal") -> StyleBoxFlat:
	match kind:
		"hover":
			return stylebox(BURGUNDY.lightened(0.12), COPPER, 1, 6, 10.0)
		"pressed":
			return stylebox(BURGUNDY.darkened(0.15), COPPER, 1, 6, 10.0)
		"disabled":
			return stylebox(Color(PANEL, 0.6), Color(BURGUNDY, 0.4), 1, 6, 10.0)
		"focus":
			return stylebox(Color(BURGUNDY, 0.85), COPPER, 2, 6, 10.0)
	return stylebox(BURGUNDY, COPPER.darkened(0.3), 1, 6, 10.0)


static func build_theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font = font("body")
	t.default_font_size = 18

	# --- Labels ---
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.6))
	t.set_constant("shadow_offset_x", "Label", 1)
	t.set_constant("shadow_offset_y", "Label", 1)
	t.set_font("font", "Label", font("body"))

	# --- Buttons ---
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		t.set_stylebox(state, "Button", button_style(state))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", COPPER)
	t.set_color("font_disabled_color", "Button", TEXT_DIM)
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_font("font", "Button", font("body", true))
	t.set_font_size("font_size", "Button", 20)
	t.set_constant("h_separation", "Button", 10)

	# --- LineEdit / TextEdit ---
	var le := stylebox(Color(BG, 0.9), BURGUNDY, 1, 6, 10.0)
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit",
		stylebox(Color(BG, 0.9), COPPER, 2, 6, 10.0))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", TEXT_DIM)
	t.set_color("caret_color", "LineEdit", COPPER)
	t.set_color("selection_color", "LineEdit", Color(COPPER, 0.35))

	# --- OptionButton ---
	t.set_stylebox("normal", "OptionButton", button_style("normal"))
	t.set_stylebox("hover", "OptionButton", button_style("hover"))
	t.set_stylebox("pressed", "OptionButton", button_style("pressed"))
	t.set_stylebox("focus", "OptionButton", button_style("focus"))
	t.set_color("font_color", "OptionButton", TEXT)

	# --- PopupMenu / PopupPanel ---
	var pop := stylebox(PANEL, BURGUNDY, 1, 8, 8.0)
	t.set_stylebox("panel", "PopupMenu", pop)
	t.set_stylebox("panel", "PopupPanel", pop)

	# --- ItemList ---
	t.set_stylebox("panel", "ItemList", stylebox(Color(BG, 0.7),
		BURGUNDY, 1, 6, 6.0))
	t.set_color("font_color", "ItemList", TEXT)
	t.set_color("font_selected_color", "ItemList", Color.WHITE)
	t.set_stylebox("selected", "ItemList",
		stylebox(Color(BURGUNDY, 0.9), COPPER, 1, 4, 6.0))
	t.set_stylebox("hovered", "ItemList",
		stylebox(Color(BURGUNDY, 0.5), Color(0, 0, 0, 0), 0, 4, 6.0))

	# --- Scrollbars ---
	var grab := stylebox(BURGUNDY.lightened(0.1), Color(0, 0, 0, 0), 0, 4, 0)
	grab.content_margin_top = 4
	grab.content_margin_bottom = 4
	t.set_stylebox("grabber", "VScrollBar", grab)
	t.set_stylebox("grabber_highlight", "VScrollBar",
		stylebox(COPPER.darkened(0.2), Color(0, 0, 0, 0), 0, 4, 0))
	t.set_stylebox("grabber_pressed", "VScrollBar",
		stylebox(COPPER, Color(0, 0, 0, 0), 0, 4, 0))

	# --- ProgressBar ---
	t.set_stylebox("background", "ProgressBar",
		stylebox(Color(BG), BURGUNDY, 1, 4, 4.0))
	t.set_stylebox("fill", "ProgressBar",
		stylebox(COPPER, Color(0, 0, 0, 0), 0, 4, 4.0))

	# --- CheckBox / CheckButton ---
	t.set_color("font_color", "CheckBox", TEXT)
	t.set_color("font_hover_color", "CheckBox", Color.WHITE)

	# --- TabContainer ---
	t.set_stylebox("panel", "TabContainer", panel_style())

	# --- Tooltip ---
	t.set_stylebox("panel", "TooltipPanel", panel_style())
	t.set_color("font_color", "TooltipLabel", TEXT)

	_theme = t
	return t


static func apply(root: Node) -> void:
	if root is Control:
		root.theme = build_theme()


## Ornamental divider: thin copper line with diamond center.
static func make_divider() -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, 18)
	c.set_meta("crimson_divider", true)
	return c
