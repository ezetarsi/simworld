class_name RelationsPanel
extends PanelContainer
## Cómo se lleva cada colono con los demás. A la izquierda, la tabla: cada fila
## es lo que ese colono piensa de cada otro. A la derecha, la pareja elegida:
## qué opina cada uno, por qué congenian (o no) y sus últimas interacciones.

signal close_requested

const CELL := Vector2(64, 30)

var client: ClientState
var _grid: GridContainer
var _detail: VBoxContainer
var _pair := Vector2i(-1, -1)  # (quien opina, de quién)
var _sig := ""


func setup(p_client: ClientState) -> void:
	client = p_client
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	box.add_child(UIWindow.header("Relaciones", "relations", "R", func(): close_requested.emit()))
	var hint := Label.new()
	hint.text = "Cada fila es lo que ese colono piensa de los demás. Clic en una casilla para ver la pareja."
	hint.theme_type_variation = "MutedLabel"
	hint.add_theme_font_size_override("font_size", 12)
	box.add_child(hint)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	box.add_child(body)
	var gscroll := ScrollContainer.new()
	gscroll.custom_minimum_size = Vector2(0, 230)
	gscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(gscroll)
	_grid = GridContainer.new()
	_grid.add_theme_constant_override("h_separation", 3)
	_grid.add_theme_constant_override("v_separation", 3)
	gscroll.add_child(_grid)
	body.add_child(VSeparator.new())
	var dscroll := ScrollContainer.new()
	dscroll.custom_minimum_size = Vector2(380, 230)
	dscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(dscroll)
	_detail = VBoxContainer.new()
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.add_theme_constant_override("separation", 3)
	dscroll.add_child(_detail)
	client.pawns_changed.connect(func():
		if visible:
			refresh())
	visibility_changed.connect(func():
		if visible:
			_sig = ""
			refresh())
	hide()


func _ids() -> Array:
	var ids := client.pawns.keys().filter(func(id): return not client.pawns[id].get("dead", false))
	ids.sort()
	return ids


static func _clear(c: Node) -> void:
	for ch in c.get_children():
		c.remove_child(ch)
		ch.queue_free()


## Elige la pareja a mostrar (por ejemplo, desde la ficha de un colono).
func focus(a: int, b: int = -1) -> void:
	_pair = Vector2i(a, b)
	_sig = ""
	refresh()


func refresh() -> void:
	var ids := _ids()
	# Sólo se rearma si cambió algo de lo que se ve (llegan datos cada segundo).
	var sig := str(ids) + str(_pair)
	for id in ids:
		sig += str(client.pawns[id].get("rel", {}))
	if sig == _sig:
		return
	_sig = sig
	if not _pair.x in ids:
		_pair.x = ids[0] if not ids.is_empty() else -1
	if not _pair.y in ids or _pair.y == _pair.x:
		_pair.y = -1
		for id in ids:
			if id != _pair.x:
				_pair.y = id
				break
	_build_grid(ids)
	_build_detail()


func _build_grid(ids: Array) -> void:
	_clear(_grid)
	_grid.columns = ids.size() + 1
	var corner := Label.new()
	corner.text = "opina de →"
	corner.theme_type_variation = "MutedLabel"
	corner.add_theme_font_size_override("font_size", 11)
	corner.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_grid.add_child(corner)
	for id in ids:
		var h := Label.new()
		h.text = _short(client.pawns[id]["name"])
		h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		h.custom_minimum_size = Vector2(CELL.x, 0)
		h.add_theme_font_size_override("font_size", 12)
		h.add_theme_color_override("font_color", UITheme.TITLE if id == _pair.y else UITheme.TEXT)
		_grid.add_child(h)
	for a in ids:
		var n := Label.new()
		n.text = client.pawns[a]["name"]
		n.custom_minimum_size = Vector2(96, 0)
		n.add_theme_font_size_override("font_size", 13)
		n.add_theme_color_override("font_color", UITheme.TITLE if a == _pair.x else UITheme.TEXT)
		_grid.add_child(n)
		var rel: Dictionary = client.pawns[a].get("rel", {})
		for b in ids:
			if a == b:
				var dash := Label.new()
				dash.text = "·"
				dash.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				dash.theme_type_variation = "MutedLabel"
				dash.custom_minimum_size = CELL
				_grid.add_child(dash)
				continue
			var o := float(rel.get(b, {}).get("o", 0.0))
			var st := SocialSystem.status(rel.get(b, {}))
			var btn := Button.new()
			btn.text = ("♥ %+d" if st == "pareja" else "%+d") % roundi(o)
			btn.custom_minimum_size = CELL
			btn.focus_mode = Control.FOCUS_NONE
			btn.toggle_mode = true
			btn.button_pressed = Vector2i(a, b) == _pair
			btn.add_theme_color_override("font_color", UIWindow.opinion_color(o))
			btn.add_theme_color_override("font_pressed_color", UIWindow.opinion_color(o))
			btn.add_theme_color_override("font_hover_color", UIWindow.opinion_color(o).lightened(0.2))
			btn.add_theme_font_size_override("font_size", 13)
			btn.tooltip_text = "%s opina de %s: %+d (%s)" % [client.pawns[a]["name"], client.pawns[b]["name"],
				roundi(o), SocialSystem.relation_label(rel.get(b, {}))]
			var pa: int = a
			var pb: int = b
			btn.pressed.connect(func():
				Sfx.ui_click()
				focus(pa, pb))
			_grid.add_child(btn)


static func _short(n: String) -> String:
	return n if n.length() <= 8 else n.substr(0, 7) + "."


func _build_detail() -> void:
	_clear(_detail)
	if _pair.x == -1 or _pair.y == -1:
		var l := _line("Hace falta más de un colono para que haya relaciones.", UITheme.TEXT_MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		return
	var a: Dictionary = client.pawns[_pair.x]
	var b: Dictionary = client.pawns[_pair.y]
	var t := Label.new()
	t.text = "%s  y  %s" % [a["name"], b["name"]]
	t.theme_type_variation = "TitleLabel"
	t.add_theme_font_size_override("font_size", 16)
	_detail.add_child(t)
	var ab := float(a.get("rel", {}).get(_pair.y, {}).get("o", 0.0))
	var ba := float(b.get("rel", {}).get(_pair.x, {}).get("o", 0.0))
	var rab: Dictionary = a.get("rel", {}).get(_pair.y, {})
	var rba: Dictionary = b.get("rel", {}).get(_pair.x, {})
	match SocialSystem.status(rab):
		"pareja": _line("♥ Están en pareja", Color("f08aa8"), 14)
		"ex": _line("Fueron pareja", UITheme.TEXT_MUTED, 13)
	_opinion_row(a["name"], b["name"], ab)
	_opinion_row(b["name"], a["name"], ba)
	var attraction := maxf(float(rab.get("r", 0.0)), float(rba.get("r", 0.0)))
	if attraction > 0.0 and SocialSystem.status(rab) != "pareja":
		_line("Atracción: %d/100%s" % [roundi(attraction), "  (cerca de ponerse de novios)" if attraction >= SocialSystem.COUPLE_ROMANCE * 0.7 else ""],
			Color("f08aa8"), 12)
	var compat := SocialSystem.compatibility(a.get("bio", {}), b.get("bio", {}))
	var word := "Se entienden muy bien" if compat > 0.35 else ("Congenian" if compat > 0.1 else (
		"Ni fu ni fa" if compat > -0.1 else ("Les cuesta llevarse" if compat > -0.35 else "Chocan por carácter")))
	_detail.add_child(UITheme.section("Afinidad"))
	_line("%s (%+.0f%%)" % [word, compat * 100.0], UIWindow.opinion_color(compat * 60.0))
	for r in SocialSystem.compatibility_reasons(a.get("bio", {}), b.get("bio", {})):
		_line("  %s %s" % ["▲" if r[0] == "+" else "▼", r[1]], UITheme.GOOD if r[0] == "+" else UITheme.BAD, 12)
	_detail.add_child(UITheme.section("Últimas interacciones"))
	var hist: Array = a.get("rel", {}).get(_pair.y, {}).get("h", [])
	var other: Array = b.get("rel", {}).get(_pair.x, {}).get("h", [])
	if hist.is_empty():
		_line("Todavía no pasó nada entre ellos.", UITheme.TEXT_MUTED, 12)
	for i in range(hist.size() - 1, -1, -1):
		var h: Array = hist[i]
		var db := 0
		for o in other:
			if int(o[0]) == int(h[0]) and o[1] == h[1]:
				db = int(o[2])
				break
		_history_row(h, db, a["name"], b["name"])


func _opinion_row(who: String, of: String, o: float) -> void:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = "%s → %s" % [who, of]
	l.custom_minimum_size = Vector2(170, 0)
	l.add_theme_font_size_override("font_size", 13)
	row.add_child(l)
	var bar := OpinionBar.new()
	bar.value = o
	bar.custom_minimum_size = Vector2(110, 12)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(bar)
	var v := Label.new()
	v.text = "  %+d  %s" % [roundi(o), SocialSystem.label(o)]
	v.add_theme_font_size_override("font_size", 13)
	v.add_theme_color_override("font_color", UIWindow.opinion_color(o))
	row.add_child(v)
	_detail.add_child(row)


func _history_row(h: Array, db: int, a_name: String, b_name: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var when := Label.new()
	when.text = UIWindow.when(client, int(h[0])).replace("Día ", "D")
	when.theme_type_variation = "MutedLabel"
	when.add_theme_font_size_override("font_size", 11)
	when.custom_minimum_size = Vector2(70, 0)
	row.add_child(when)
	var kind := Label.new()
	var info: Dictionary = SocialSystem.KINDS.get(h[1], {})
	var name_text := String(info.get("name", h[1]))
	if h[1] in ["chiste_malo", "debate_mal"]:
		name_text += " (mal)"
	kind.text = ("%s → %s" if h[3] else "%s ← %s") % [_short(a_name), _short(b_name)] + "  " + name_text
	kind.add_theme_font_size_override("font_size", 12)
	kind.custom_minimum_size = Vector2(190, 0)
	row.add_child(kind)
	for pair in [[a_name, int(h[2])], [b_name, db]]:
		var s := Label.new()
		s.text = SocialSystem.symbol(pair[1])
		s.tooltip_text = "%s: %+d" % pair
		s.mouse_filter = Control.MOUSE_FILTER_PASS
		s.custom_minimum_size = Vector2(26, 0)
		s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		s.add_theme_font_size_override("font_size", 14)
		s.add_theme_color_override("font_color", UIWindow.delta_color(pair[1]))
		row.add_child(s)
	_detail.add_child(row)


func _line(text: String, color: Color = UITheme.TEXT, size := 13) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	_detail.add_child(l)
	return l


## Barrita centrada en cero: verde hacia la derecha, roja hacia la izquierda.
class OpinionBar extends Control:
	var value := 0.0

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.45))
		var mid := size.x / 2.0
		var w := mid * clampf(absf(value) / 100.0, 0.0, 1.0)
		var col := UIWindow.opinion_color(value)
		if value >= 0:
			draw_rect(Rect2(mid, 1, w, size.y - 2), col)
		else:
			draw_rect(Rect2(mid - w, 1, w, size.y - 2), col)
		draw_line(Vector2(mid, 0), Vector2(mid, size.y), Color(1, 1, 1, 0.5), 1.0)
		draw_rect(Rect2(Vector2.ZERO, size), Color("5e4527"), false, 1.0)
