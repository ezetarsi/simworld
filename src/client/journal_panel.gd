class_name JournalPanel
extends PanelContainer
## El registro de la colonia: todo lo que hace cada colono y lo que ven del
## mundo, minuto a minuto. Se puede filtrar por colono y por tipo de suceso.

signal close_requested

const MAX_LINES := 400
## Tipo -> [nombre, color]
const KINDS := {
	"work": ["Trabajo", Color("d8b26a")],
	"haul": ["Acarreo", Color("b49a74")],
	"need": ["Necesidades", Color("7fb7be")],
	"social": ["Social", Color("e48bb0")],
	"mood": ["Ánimo", Color("c3a6e0")],
	"health": ["Salud", Color("e57373")],
	"combat": ["Peligro", Color("ff8a3d")],
	"world": ["Mundo", Color("9cc05a")],
}

var client: ClientState
var _text: RichTextLabel
var _who: OptionButton
var _who_ids: Array = []
var _hidden: Dictionary = {}  # tipos apagados
var _count: Label
var _lines := 0


func setup(p_client: ClientState) -> void:
	client = p_client
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	box.add_child(UIWindow.header("Registro de la colonia", "journal", "L", func(): close_requested.emit()))
	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation", 4)
	box.add_child(filters)
	_who = OptionButton.new()
	_who.focus_mode = Control.FOCUS_NONE
	_who.custom_minimum_size = Vector2(150, 0)
	_who.tooltip_text = "Ver sólo lo de un colono"
	_who.item_selected.connect(func(_i): rebuild())
	filters.add_child(_who)
	for k in KINDS:
		var b := Button.new()
		b.text = KINDS[k][0]
		b.toggle_mode = true
		b.button_pressed = true
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 12)
		b.add_theme_color_override("font_pressed_color", KINDS[k][1])
		b.add_theme_color_override("font_color", UITheme.TEXT_MUTED)
		b.tooltip_text = "Mostrar u ocultar: %s" % KINDS[k][0].to_lower()
		var kind: String = k
		b.toggled.connect(func(on: bool):
			Sfx.ui_click()
			if on:
				_hidden.erase(kind)
			else:
				_hidden[kind] = true
			rebuild())
		filters.add_child(b)
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.scroll_following = true
	_text.selection_enabled = true
	_text.custom_minimum_size = Vector2(860, 230)
	_text.add_theme_font_size_override("normal_font_size", 13)
	box.add_child(_text)
	_count = Label.new()
	_count.theme_type_variation = "MutedLabel"
	_count.add_theme_font_size_override("font_size", 11)
	box.add_child(_count)
	client.layers.journal_added.connect(func(e: Dictionary):
		if visible and _passes(e):
			_append(e))
	client.pawns_changed.connect(func():
		if visible:
			_refresh_who())
	visibility_changed.connect(func():
		if visible:
			_refresh_who()
			rebuild())
	hide()


## Muestra sólo lo de ese colono (-1 = todos).
func focus(pawn_id: int) -> void:
	_refresh_who()
	_who.select(maxi(0, _who_ids.find(pawn_id)))
	rebuild()


func _refresh_who() -> void:
	var ids := client.pawns.keys()
	ids.sort()
	var want := [-1] + ids
	if want == _who_ids:
		return
	var keep := _selected_who()
	_who_ids = want
	_who.clear()
	_who.add_item("Todos los colonos")
	for id in ids:
		_who.add_item(String(client.pawns[id]["name"]))
	_who.select(maxi(0, _who_ids.find(keep)))


func _selected_who() -> int:
	var i := _who.selected
	return _who_ids[i] if i >= 0 and i < _who_ids.size() else -1


func _passes(e: Dictionary) -> bool:
	if _hidden.has(e.get("k", "")):
		return false
	var who := _selected_who()
	return who == -1 or who in e.get("who", [])


func rebuild() -> void:
	_text.clear()
	_lines = 0
	var lines := client.layers.journal.filter(_passes)
	if lines.size() > MAX_LINES:
		lines = lines.slice(lines.size() - MAX_LINES)
	for e in lines:
		_append(e)
	if lines.is_empty():
		_text.append_text("[color=#a39a8e]Todavía no hay nada anotado con estos filtros.[/color]")
	_update_count()


func _update_count() -> void:
	_count.text = "%d sucesos anotados en total · sólo lo que los colonos llegan a ver" % client.layers.journal.size()


func _append(e: Dictionary) -> void:
	var col: Color = KINDS.get(e.get("k", ""), ["", UITheme.TEXT])[1]
	var line := "[color=#a39a8e]%s[/color]  [color=#%s]■[/color]  %s" % [UIWindow.when(client, int(e["t"])),
		col.to_html(false), _escape(String(e["txt"]))]
	if e.get("k", "") == "social" and e.has("d"):
		var who: Array = e["who"]
		var parts := []
		for i in mini(2, who.size()):
			var d := int(e["d"][i])
			var n := String(client.pawns.get(who[i], {}).get("name", "?"))
			parts.append("%s [color=#%s]%s[/color]" % [_escape(n), UIWindow.delta_color(d).to_html(false), SocialSystem.symbol(d)])
		line += "   [color=#a39a8e](%s)[/color]" % ", ".join(parts)
	if _lines == 0:
		_text.clear()
	else:
		_text.newline()
	_text.append_text(line)
	_lines += 1
	_update_count()
	if _lines > MAX_LINES * 2:
		rebuild.call_deferred()


static func _escape(s: String) -> String:
	return s.replace("[", "[lb]")
