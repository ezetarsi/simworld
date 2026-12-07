class_name UIWindow
extends RefCounted
## Piezas comunes de las ventanas de abajo: todas tienen la misma cabecera
## (ícono, título, atajo de teclado y botón para cerrar), así se reconocen igual.


static func header(title: String, icon: String, hotkey: String, on_close: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	if icon != "":
		var ic := TextureRect.new()
		ic.texture = Art.ui_icon(icon)
		ic.custom_minimum_size = Vector2(24, 24)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		row.add_child(ic)
	var t := Label.new()
	t.text = title
	t.theme_type_variation = "TitleLabel"
	t.add_theme_font_size_override("font_size", 16)
	row.add_child(t)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(fill)
	if hotkey != "":
		var k := Label.new()
		k.text = "[%s]" % hotkey
		k.theme_type_variation = "MutedLabel"
		k.add_theme_font_size_override("font_size", 12)
		k.tooltip_text = "Atajo de teclado"
		k.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(k)
	var close := Button.new()
	close.text = "✕"
	close.tooltip_text = "Cerrar (Esc)"
	close.focus_mode = Control.FOCUS_NONE
	close.custom_minimum_size = Vector2(28, 26)
	close.pressed.connect(func():
		Sfx.ui_click()
		on_close.call())
	row.add_child(close)
	return row


## "Día 3, 14:05" para un tick, a partir de la hora que tiene el cliente ahora.
static func when(client: ClientState, t: int) -> String:
	var now := (int(client.state.get("day", 1)) - 1) * 1440 + int(client.state.get("minute_of_day", 0))
	var m := maxi(0, now - (client.tick - t))
	return "Día %d, %02d:%02d" % [m / 1440 + 1, (m % 1440) / 60, m % 60]


## Colores de las relaciones: de rojo (odio) a verde (gran amistad).
static func opinion_color(o: float) -> Color:
	if o >= 0:
		return UITheme.TEXT.lerp(UITheme.GOOD, clampf(o / 60.0, 0.0, 1.0))
	return UITheme.TEXT.lerp(UITheme.BAD, clampf(-o / 60.0, 0.0, 1.0))


static func delta_color(d: int) -> Color:
	if d >= 6:
		return Color("7ee06a")
	if d > 0:
		return Color("b9d98a")
	if d <= -6:
		return Color("ff5a4a")
	if d < 0:
		return Color("e8977a")
	return UITheme.TEXT_MUTED
