class_name ColonistSheet
extends PanelContainer
## Ficha del colono elegido: quién es, de dónde viene, cómo es y qué sabe hacer.

const WIDTH := 360
const PASSION_TEXT := ["", "  interés", "  pasión"]
const PASSION_COLORS := [Color(0, 0, 0, 0), Color("e8c25a"), Color("ff8a3d")]

var _box: VBoxContainer


func _ready() -> void:
	custom_minimum_size = Vector2(WIDTH, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.09, 0.11, 0.92)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(14)
	add_theme_stylebox_override("panel", style)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(WIDTH - 28, 610)
	add_child(scroll)
	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 6)
	scroll.add_child(_box)
	hide()


func show_colonist(pawn: Dictionary) -> void:
	for c in _box.get_children():
		c.queue_free()
	var bio: Dictionary = pawn.get("bio", {})
	if bio.is_empty():
		hide()
		return
	_title(ColonistGen.full_name(bio), 20)
	_text("%d años · %s · %.0f °C" % [bio["age"], pawn.get("job", ""), pawn.get("temp", 0.0)], true)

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

	_section("Habilidades")
	for sk in bio["skills"]:
		_skill_row(sk, bio["skills"][sk], sk in bio["disabled"])
	show()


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
	l.custom_minimum_size = Vector2(100, 0)
	l.add_theme_font_size_override("font_size", 13)
	row.add_child(l)
	var bar := ProgressBar.new()
	bar.max_value = 1.0
	bar.value = value
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(160, 12)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	bar.add_theme_stylebox_override("fill", fill)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.08)
	bar.add_theme_stylebox_override("background", bg)
	row.add_child(bar)
	var v := Label.new()
	v.text = "  %d%%" % roundi(value * 100)
	v.add_theme_font_size_override("font_size", 12)
	row.add_child(v)
	_box.add_child(row)


func _title(text: String, size: int) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	_box.add_child(l)


func _section(text: String) -> void:
	var sep := HSeparator.new()
	_box.add_child(sep)
	var l := Label.new()
	l.text = text.to_upper()
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", Color("9aa5b1"))
	_box.add_child(l)


func _text(text: String, quiet: bool = false, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(WIDTH - 40, 0)
	l.add_theme_font_size_override("font_size", 13)
	if quiet:
		l.add_theme_color_override("font_color", Color("b8c0c8"))
	elif color != Color.WHITE:
		l.add_theme_color_override("font_color", color)
	_box.add_child(l)
	return l


func _skill_row(skill_id: String, info: Dictionary, disabled: bool) -> void:
	var row := HBoxContainer.new()
	var name_l := Label.new()
	name_l.text = Defs.get_def("skills", skill_id).get("name", skill_id)
	name_l.custom_minimum_size = Vector2(100, 0)
	name_l.add_theme_font_size_override("font_size", 13)
	row.add_child(name_l)
	var bar := ProgressBar.new()
	bar.max_value = ColonistGen.MAX_SKILL
	bar.value = info["level"]
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(120, 14)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("5b8def") if not disabled else Color("555555")
	bar.add_theme_stylebox_override("fill", fill)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.08)
	bar.add_theme_stylebox_override("background", bg)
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
