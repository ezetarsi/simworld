class_name ColonistSheet
extends PanelContainer
## Ficha del colono elegido: quién es, de dónde viene, cómo es y qué sabe hacer.

const HEIGHT := 236
## Ancho de cada columna: 1) quién es, estado y salud; 2) historia, rasgos y
## personalidad; 3) habilidades.
const COLS := [290, 300, 250]
const PASSION_TEXT := ["", "  interés", "  pasión"]
const PASSION_COLORS := [Color(0, 0, 0, 0), Color("e8c25a"), Color("ff8a3d")]

signal close_requested
signal relations_requested(pawn_id: int)

var client: ClientState  # para nombrar a los demás en la sección de relaciones

var _box: VBoxContainer
var _col_w := 280
var _cols: Array = []  # [ScrollContainer, VBoxContainer]


func _ready() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	add_child(row)
	for i in COLS.size():
		if i > 0:
			row.add_child(VSeparator.new())
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.custom_minimum_size = Vector2(COLS[i], HEIGHT)
		row.add_child(scroll)
		var box := VBoxContainer.new()
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_theme_constant_override("separation", 4)
		scroll.add_child(box)
		_cols.append([scroll, box])
	hide()


func _use_col(i: int) -> void:
	_box = _cols[i][1]
	_col_w = COLS[i] - 14


func show_colonist(pawn: Dictionary) -> void:
	# Se rearma seguido para mostrar datos frescos: se guarda dónde estaba cada columna.
	var scrolls := []
	for c in _cols:
		scrolls.append(c[0].scroll_vertical)
		for ch in c[1].get_children():
			c[1].remove_child(ch)
			ch.queue_free()
	var bio: Dictionary = pawn.get("bio", {})
	if bio.is_empty():
		hide()
		return
	_use_col(0)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	var portrait := Portrait.new()
	portrait.look = PawnLook.make(pawn.get("name", ""), int(bio["age"]))
	portrait.dead = pawn.get("dead", false)
	portrait.custom_minimum_size = Vector2(64, 64)
	portrait.clip_contents = true
	head.add_child(portrait)
	var hv := VBoxContainer.new()
	hv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(hv)
	_box.add_child(head)
	var tl := Label.new()
	tl.text = ColonistGen.full_name(bio)
	tl.theme_type_variation = "TitleLabel"
	tl.add_theme_font_size_override("font_size", 18)
	hv.add_child(tl)
	var sub := Label.new()
	sub.text = "%d años · %.0f °C" % [bio["age"], pawn.get("temp", 0.0)]
	sub.theme_type_variation = "MutedLabel"
	hv.add_child(sub)
	var job := Label.new()
	job.text = pawn.get("job", "")
	job.add_theme_color_override("font_color", UITheme.TITLE)
	hv.add_child(job)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var close := Button.new()
	close.text = "✕"
	close.tooltip_text = "Cerrar (Esc)"
	close.focus_mode = Control.FOCUS_NONE
	close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close.custom_minimum_size = Vector2(28, 26)
	close.pressed.connect(func():
		Sfx.ui_click()
		close_requested.emit())
	head.add_child(close)

	_section("Estado")
	var needs: Dictionary = pawn.get("needs", {})
	_bar_row("Comida", needs.get("food", 0.0), Color("e0a458"))
	_bar_row("Descanso", needs.get("rest", 0.0), Color("7fb7be"))
	_bar_row("Ánimo", pawn.get("mood", 0.5), _mood_color(pawn.get("mood", 0.5)))
	for t in pawn.get("thoughts", []):
		var label: String = Defs.get_def("thoughts", t[0]).get("label", t[0])
		var v: int = t[1]
		_text("%s%d  %s" % ["+" if v > 0 else "", v, label], false, Color("8fd16a") if v > 0 else Color("e57373"))

	_health_section(pawn)

	_use_col(1)
	_section("Historia")
	for slot in ["childhood", "adulthood"]:
		var b: Dictionary = Defs.get_def("backstories", bio[slot])
		_text("%s: %s" % ["Infancia" if slot == "childhood" else "Adultez", b.get("title", bio[slot])])
		_text(String(b.get("desc", "")).format({"name": bio["first_name"]}), true)
	if not bio["disabled"].is_empty():
		var names: PackedStringArray = []
		for sk in bio["disabled"]:
			names.append(Defs.get_def("skills", sk).get("name", sk))
		_text("No hace: " + ", ".join(names), false, Color("e57373"))

	_section("Rasgos")
	if bio["traits"].is_empty():
		_text("Sin rasgos destacados", true)
	for t in bio["traits"]:
		var d: Dictionary = Defs.get_def("traits", t)
		var l := _text("%s: %s" % [d.get("name", t), d.get("desc", "")])
		l.tooltip_text = d.get("desc", "")

	_section("Personalidad")
	var traits_text: PackedStringArray = []
	for axis in ColonistGen.PERSONALITY_AXES:
		traits_text.append(ColonistGen.personality_label(axis, bio["personality"][axis]))
	_text(" · ".join(traits_text))

	_use_col(2)
	_section("Habilidades")
	for sk in bio["skills"]:
		_skill_row(sk, bio["skills"][sk], sk in bio["disabled"])
	_relations_section(pawn)
	show()
	for i in _cols.size():
		_cols[i][0].set_deferred("scroll_vertical", scrolls[i])


## Con quién se lleva bien y con quién no, de mejor a peor, con lo último que pasó.
func _relations_section(pawn: Dictionary) -> void:
	_section("Relaciones")
	var rel: Dictionary = pawn.get("rel", {})
	if client == null or rel.is_empty():
		_text("Todavía no conoce a nadie", true)
		return
	var ids := rel.keys().filter(func(id): return client.pawns.has(id) and not client.pawns[id].get("dead", false))
	ids.sort_custom(func(x, y): return float(rel[x]["o"]) > float(rel[y]["o"]))
	for id in ids:
		var o := float(rel[id]["o"])
		var row := HBoxContainer.new()
		var n := Label.new()
		n.text = String(client.pawns[id]["name"])
		n.custom_minimum_size = Vector2(92, 0)
		n.add_theme_font_size_override("font_size", 13)
		row.add_child(n)
		var v := Label.new()
		v.text = "%+d  %s" % [roundi(o), SocialSystem.relation_label(rel[id])]
		if SocialSystem.status(rel[id]) == "pareja":
			v.text = "♥ " + v.text
		v.custom_minimum_size = Vector2(130, 0)
		v.add_theme_font_size_override("font_size", 13)
		v.add_theme_color_override("font_color", UIWindow.opinion_color(o))
		row.add_child(v)
		var h: Array = rel[id].get("h", [])
		if not h.is_empty():
			var last: Array = h[-1]
			var s := Label.new()
			s.text = SocialSystem.symbol(int(last[2]))
			s.add_theme_font_size_override("font_size", 13)
			s.add_theme_color_override("font_color", UIWindow.delta_color(int(last[2])))
			s.tooltip_text = "Lo último: %s (%+d)" % [SocialSystem.KINDS.get(last[1], {}).get("name", last[1]), int(last[2])]
			s.mouse_filter = Control.MOUSE_FILTER_PASS
			row.add_child(s)
		_box.add_child(row)
	var more := Button.new()
	more.text = "Ver relaciones e interacciones (R)"
	more.focus_mode = Control.FOCUS_NONE
	more.add_theme_font_size_override("font_size", 12)
	var my_id: int = client.pawns.find_key(pawn) if client.pawns.find_key(pawn) != null else -1
	more.pressed.connect(func():
		Sfx.ui_click()
		relations_requested.emit(my_id))
	_box.add_child(more)


func _health_section(pawn: Dictionary) -> void:
	var h: Dictionary = pawn.get("health", {})
	if h.is_empty():
		return
	_section("Salud")
	if h.get("dead", false):
		_text("Murió: %s" % h.get("cause", ""), false, Color("e57373"))
		return
	if h.get("downed", false):
		_text("Tirado en el piso, no puede moverse", false, Color("e57373"))
	if h["wounds"].is_empty() and h["scars"].is_empty() and h.get("blood", 0.0) <= 0.0:
		_text("Sano", true)
	if h.get("blood", 0.0) > 0.0:
		_bar_row("Sangre perdida", h["blood"], Color("c0202a"))
	if h.get("pain", 0.0) > 0.0:
		_bar_row("Dolor", h["pain"], Color("e8c25a"))
	if h.get("move", 1.0) < 1.0 or h.get("work", 1.0) < 1.0:
		_text("Movimiento %d%% · Trabajo %d%%" % [roundi(h["move"] * 100), roundi(h["work"] * 100)], true)
	for w in h["wounds"]:
		var part: String = Defs.get_def("body_parts", w["part"]).get("name", w["part"])
		var kind: String = Defs.get_def("wounds", w["type"]).get("name", w["type"])
		var state := "sin tratar" if w["tended"] < 0 else "tratada (%d%%)" % roundi(w["tended"] * 100)
		var bleeding: bool = w["type"] == "corte" and w["tended"] < 0
		_text("%s: %s %s, %s%s" % [part, kind.to_lower(), _sev_word(w["sev"]), state, " · sangra" if bleeding else ""],
			false, Color("e57373") if w["tended"] < 0 else Color("d6dde4"))
		if w["infection"] >= 0.0:
			_text("   Infección %d%% contra defensas %d%%" % [roundi(w["infection"] * 100), roundi(w["immunity"] * 100)],
				false, Color("e8c25a"))
	for sc in h["scars"]:
		var part2: String = Defs.get_def("body_parts", sc["part"]).get("name", sc["part"])
		_text("%s: %s" % [part2, sc["kind"].to_lower()], true)


func _sev_word(sev: float) -> String:
	if sev < 4:
		return "leve"
	if sev < 10:
		return "moderado"
	return "grave"


func _mood_color(m: float) -> Color:
	if m < 0.25:
		return Color("e57373")
	if m < 0.45:
		return Color("e8c25a")
	return Color("8fd16a")


func _bar_row(label: String, value: float, color: Color) -> void:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(86, 0)
	l.add_theme_font_size_override("font_size", 13)
	row.add_child(l)
	var bar := ProgressBar.new()
	bar.max_value = 1.0
	bar.value = value
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(130, 12)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("fill", _fill(color))
	row.add_child(bar)
	var v := Label.new()
	v.text = "  %d%%" % roundi(value * 100)
	v.add_theme_font_size_override("font_size", 12)
	row.add_child(v)
	_box.add_child(row)


func _title(text: String, size: int) -> void:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "TitleLabel"
	l.add_theme_font_size_override("font_size", size)
	_box.add_child(l)


func _section(text: String) -> void:
	_box.add_child(UITheme.section(text))


func _fill(color: Color) -> StyleBoxTexture:
	var s := StyleBoxTexture.new()
	s.texture = load("res://assets/art/ui/bar_fill.png")
	s.set_texture_margin_all(2)
	s.modulate_color = color
	return s


## Retrato grande del colono (de frente) arriba de la ficha.
class Portrait extends Control:
	var look: Dictionary
	var dead := false

	func _draw() -> void:
		draw_texture_rect(load("res://assets/art/ui/slot.png"), Rect2(Vector2.ZERO, size), false)
		var col := Color(0.55, 0.52, 0.5) if dead else Color.WHITE
		for l in PawnLook.layers(look, 0):
			var tint: Color = l[1] if l[1] != null else Color.WHITE
			draw_texture_rect_region(Art.char_layer(l[0]), Rect2(Vector2(0, -2), Vector2(64, 64)), Rect2(0, 0, 32, 32), tint * col)


func _text(text: String, quiet: bool = false, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(_col_w, 0)
	l.add_theme_font_size_override("font_size", 13)
	if quiet:
		l.add_theme_color_override("font_color", UITheme.TEXT_MUTED)
	elif color != Color.WHITE:
		l.add_theme_color_override("font_color", color)
	_box.add_child(l)
	return l


func _skill_row(skill_id: String, info: Dictionary, disabled: bool) -> void:
	var row := HBoxContainer.new()
	var name_l := Label.new()
	name_l.text = Defs.get_def("skills", skill_id).get("name", skill_id)
	name_l.custom_minimum_size = Vector2(84, 0)
	name_l.add_theme_font_size_override("font_size", 13)
	row.add_child(name_l)
	var bar := ProgressBar.new()
	bar.max_value = ColonistGen.MAX_SKILL
	bar.value = info["level"]
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(90, 12)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("fill", _fill(Color("5b8fb0") if not disabled else Color("555050")))
	row.add_child(bar)
	var val := Label.new()
	val.text = "  —" if disabled else "  %d" % info["level"]
	val.add_theme_font_size_override("font_size", 13)
	row.add_child(val)
	var p: int = info["passion"]
	if p > 0:
		var pl := Label.new()
		pl.text = PASSION_TEXT[p]
		pl.add_theme_font_size_override("font_size", 12)
		pl.add_theme_color_override("font_color", PASSION_COLORS[p])
		row.add_child(pl)
	_box.add_child(row)
