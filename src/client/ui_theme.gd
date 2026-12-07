class_name UITheme
extends RefCounted
## Tema de la interfaz "Frontera Ocre": paneles de cuero oscuro con marco de
## latón remachado, botones de madera tallada y letra Bahnschrift.

const TEXT := Color("efe3c8")
const TEXT_MUTED := Color("a39a8e")
const TITLE := Color("f0c05a")
const GOOD := Color("9cc05a")
const BAD := Color("e0704a")
const WARN := Color("f0a040")
const BG := Color("1f1a17")

static var font: SystemFont
static var font_bold: SystemFont
static var _theme: Theme
static var _installed := false


static func _tex(name: String) -> Texture2D:
	return load("res://assets/art/ui/%s.png" % name)


static func _box(name: String, margin: int, content_h: float, content_v: float) -> StyleBoxTexture:
	var s := StyleBoxTexture.new()
	s.texture = _tex(name)
	s.set_texture_margin_all(margin)
	s.content_margin_left = content_h
	s.content_margin_right = content_h
	s.content_margin_top = content_v
	s.content_margin_bottom = content_v
	return s


static func make_font(weight: int, stretch := 100) -> SystemFont:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Roboto", "Arial", "Sans-Serif"])
	f.font_weight = weight
	f.font_stretch = stretch
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	f.hinting = TextServer.HINTING_LIGHT
	return f


static func build() -> Theme:
	if _theme:
		return _theme
	font = make_font(400)
	font_bold = make_font(700, 87)
	var t := Theme.new()
	t.default_font = font
	t.default_font_size = 14

	var panel := _box("panel", 6, 14, 12)
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "Panel", panel)
	var dark := _box("panel_dark", 3, 8, 6)
	dark.modulate_color = Color(1, 1, 1, 0.94)

	for st in ["normal", "hover", "pressed", "disabled"]:
		var b := _box("button_" + st, 4, 10, 5)
		t.set_stylebox(st, "Button", b)
	t.set_stylebox("hover_pressed", "Button", _box("button_pressed", 4, 10, 5))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", TITLE)
	t.set_color("font_pressed_color", "Button", Color("241c1c"))
	t.set_color("font_hover_pressed_color", "Button", Color("241c1c"))
	t.set_color("font_disabled_color", "Button", TEXT_MUTED * Color(1, 1, 1, 0.6))
	t.set_color("font_outline_color", "Button", Color("120e0c"))
	t.set_color("icon_normal_color", "Button", Color.WHITE)
	t.set_color("icon_pressed_color", "Button", Color.WHITE)
	t.set_constant("h_separation", "Button", 6)
	t.set_constant("icon_max_width", "Button", 32)

	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0))
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_font("bold_font", "RichTextLabel", font_bold)
	t.set_font_size("normal_font_size", "RichTextLabel", 14)
	t.set_font_size("bold_font_size", "RichTextLabel", 14)

	t.set_stylebox("normal", "LineEdit", _box("slot", 3, 8, 6))
	t.set_stylebox("focus", "LineEdit", _box("button_hover", 4, 8, 6))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", TEXT_MUTED)
	t.set_color("caret_color", "LineEdit", TITLE)

	var bar_bg := _box("bar_bg", 2, 0, 0)
	var bar_fill := _box("bar_fill", 2, 0, 0)
	bar_fill.modulate_color = TITLE
	t.set_stylebox("background", "ProgressBar", bar_bg)
	t.set_stylebox("fill", "ProgressBar", bar_fill)
	t.set_color("font_color", "ProgressBar", TEXT)

	t.set_stylebox("panel", "TooltipPanel", dark)
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", 13)

	var sep := StyleBoxLine.new()
	sep.color = Color("5e4527")
	sep.thickness = 2
	t.set_stylebox("separator", "HSeparator", sep)
	var vsep := StyleBoxLine.new()
	vsep.color = Color("5e4527")
	vsep.thickness = 2
	vsep.vertical = true
	t.set_stylebox("separator", "VSeparator", vsep)

	var grab := StyleBoxFlat.new()
	grab.bg_color = Color("8a6a3e")
	grab.set_corner_radius_all(2)
	var grab_h: StyleBoxFlat = grab.duplicate()
	grab_h.bg_color = Color("c9a05a")
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0, 0, 0, 0.3)
	track.content_margin_left = 3
	track.content_margin_right = 3
	for sb in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", sb, track)
		t.set_stylebox("grabber", sb, grab)
		t.set_stylebox("grabber_highlight", sb, grab_h)
		t.set_stylebox("grabber_pressed", sb, grab_h)

	# Variantes propias.
	t.add_type("TitleLabel")
	t.set_type_variation("TitleLabel", "Label")
	t.set_font("font", "TitleLabel", font_bold)
	t.set_font_size("font_size", "TitleLabel", 18)
	t.set_color("font_color", "TitleLabel", TITLE)
	t.set_type_variation("MutedLabel", "Label")
	t.set_font_size("font_size", "MutedLabel", 12)
	t.set_color("font_color", "MutedLabel", TEXT_MUTED)
	t.set_type_variation("HudLabel", "Label")
	t.set_color("font_outline_color", "HudLabel", Color("120e0c"))
	t.set_constant("outline_size", "HudLabel", 4)
	t.set_type_variation("HudPanel", "PanelContainer")
	t.set_stylebox("panel", "HudPanel", dark)
	t.set_type_variation("IconButton", "Button")
	for st in ["normal", "hover", "pressed", "disabled"]:
		t.set_stylebox(st, "IconButton", _box("button_" + st, 4, 6, 4))
	t.set_stylebox("hover_pressed", "IconButton", _box("button_pressed", 4, 6, 4))
	t.set_font_size("font_size", "IconButton", 11)
	# Barras de arriba y de abajo: cuero oscuro de lado a lado con filo de latón.
	var top := StyleBoxFlat.new()
	top.bg_color = Color("1c1715")
	top.border_color = Color("8a6a3e")
	top.border_width_bottom = 2
	top.shadow_color = Color(0, 0, 0, 0.35)
	top.shadow_size = 4
	top.content_margin_left = 10
	top.content_margin_right = 10
	top.content_margin_top = 4
	top.content_margin_bottom = 4
	t.set_type_variation("TopBar", "PanelContainer")
	t.set_stylebox("panel", "TopBar", top)
	var bottom: StyleBoxFlat = top.duplicate()
	bottom.border_width_bottom = 0
	bottom.border_width_top = 2
	bottom.content_margin_top = 6
	bottom.content_margin_bottom = 6
	t.set_type_variation("BottomBar", "PanelContainer")
	t.set_stylebox("panel", "BottomBar", bottom)
	# Botón plano para la barra de arriba (objetivo).
	t.set_type_variation("FlatBarButton", "Button")
	var flat := StyleBoxEmpty.new()
	flat.content_margin_left = 4
	flat.content_margin_right = 4
	var flat_h := StyleBoxFlat.new()
	flat_h.bg_color = Color(1, 1, 1, 0.06)
	flat_h.set_corner_radius_all(3)
	flat_h.content_margin_left = 4
	flat_h.content_margin_right = 4
	t.set_stylebox("normal", "FlatBarButton", flat)
	t.set_stylebox("hover", "FlatBarButton", flat_h)
	t.set_stylebox("pressed", "FlatBarButton", flat_h)
	t.set_stylebox("hover_pressed", "FlatBarButton", flat_h)
	t.set_color("font_pressed_color", "FlatBarButton", TITLE)
	t.set_color("font_hover_pressed_color", "FlatBarButton", TITLE)
	t.set_constant("icon_max_width", "FlatBarButton", 22)
	t.set_font_size("font_size", "FlatBarButton", 13)
	t.set_type_variation("TitleBar", "PanelContainer")
	t.set_stylebox("panel", "TitleBar", _box("title", 3, 8, 3))
	_theme = t
	return t


## Aplica el tema a toda la interfaz. Los CanvasLayer cortan la herencia de
## temas de Godot, así que además de ponerlo en la ventana lo mezclamos con el
## tema por defecto del motor: así lo ven también los paneles del HUD, los
## menús emergentes y los tooltips.
static func install(root: Window) -> void:
	var t := build()
	if not _installed:
		ThemeDB.get_default_theme().merge_with(t)
		ThemeDB.fallback_font = font
		_installed = true
	root.theme = t


## Etiqueta de título de sección con línea de latón.
static func section(text: String) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	var l := Label.new()
	l.text = text.to_upper()
	l.add_theme_font_override("font", font_bold)
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", TITLE)
	box.add_child(l)
	box.add_child(HSeparator.new())
	return box
