class_name ColonistBar
extends HBoxContainer
## Fila de retratos de los colonos (arriba de la pantalla). Clic: elegir y centrar.

signal picked(pawn_id: int)

var client: ClientState
var selected_id := -1
var _cards: Dictionary = {}  # id -> PortraitCard


func setup(p_client: ClientState) -> void:
	client = p_client
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", 4)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func refresh() -> void:
	if client == null:
		return
	for id in _cards.keys():
		if not client.pawns.has(id):
			_cards[id].queue_free()
			_cards.erase(id)
	for id in client.pawns:
		var p: Dictionary = client.pawns[id]
		var card: PortraitCard = _cards.get(id)
		if card == null:
			card = PortraitCard.new()
			card.pawn_id = id
			card.look = PawnLook.make(p["name"], int(p.get("bio", {}).get("age", 30)))
			card.pressed.connect(func():
				Sfx.ui_click()
				picked.emit(id))
			add_child(card)
			_cards[id] = card
		card.update_from(p, id == selected_id)


class PortraitCard extends Button:
	var pawn_id := -1
	var look: Dictionary
	var _name := ""
	var _mood := 0.5
	var _state := ""  # "", "bleeding", "downed", "dead", "sleeping"
	var _sel := false
	var _t := 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(54, 66)
		focus_mode = Control.FOCUS_NONE
		theme_type_variation = "IconButton"
		set_process(true)

	func update_from(p: Dictionary, sel: bool) -> void:
		_name = String(p["name"]).get_slice(" ", 0)
		_mood = float(p.get("mood", 0.5))
		_state = "dead" if p.get("dead", false) else ("downed" if p.get("downed", false) else \
			("bleeding" if p.get("bleeding", false) else ("sleeping" if p.get("sleeping", false) else "")))
		_sel = sel
		tooltip_text = "%s\n%s" % [p["name"], p.get("job", "")]
		queue_redraw()

	func _process(delta: float) -> void:
		if _state in ["bleeding", "downed"]:
			_t += delta
			queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2(5, 4), Vector2(44, 40))
		draw_rect(r, Color("2a231e"))
		# Cabeza y hombros: la mitad de arriba del muñeco, al doble.
		var dest := Rect2(Vector2(5, 4) + Vector2(-10, -4), Vector2(64, 64))
		var col := Color(0.5, 0.48, 0.46) if _state == "dead" else Color.WHITE
		for l in PawnLook.layers(look, 0):
			var tint: Color = l[1] if l[1] != null else Color.WHITE
			draw_texture_rect_region(Art.char_layer(l[0]), _clip(dest, r), _src(dest, r), tint * col)
		draw_rect(r, Color("0f0b0a"), false, 1.0)
		if _sel:
			draw_rect(r.grow(1), Art.GOLD, false, 2.0)
		var font := UITheme.font if UITheme.font else ThemeDB.fallback_font
		var w := font.get_string_size(_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		draw_string(font, Vector2((size.x - w) / 2.0, 56), _name, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UITheme.TEXT)
		# Barra de ánimo.
		var bar := Rect2(Vector2(6, 59), Vector2(42, 3))
		draw_rect(bar, Color("0f0b0a"))
		var mc := UITheme.GOOD if _mood > 0.6 else (UITheme.WARN if _mood > 0.3 else UITheme.BAD)
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(_mood, 0, 1), bar.size.y)), mc)
		var badge := ""
		match _state:
			"dead": badge = "skull"
			"downed": badge = "downed"
			"bleeding": badge = "blood"
			"sleeping": badge = "rest"
		if badge != "":
			var a := 1.0 if _state in ["dead", "sleeping"] else 0.6 + 0.4 * sin(_t * 8.0)
			draw_texture_rect(Art.ui_icon(badge), Rect2(Vector2(31, 3), Vector2(20, 20)), false, Color(1, 1, 1, a))
			if _state in ["bleeding", "downed"]:
				draw_rect(r, Color(0.9, 0.2, 0.15, 0.25 * a))

	## Recorte del muñeco escalado a la caja del retrato.
	func _clip(dest: Rect2, box: Rect2) -> Rect2:
		return dest.intersection(box)

	func _src(dest: Rect2, box: Rect2) -> Rect2:
		var inter := dest.intersection(box)
		var scale := 32.0 / dest.size.x
		return Rect2((inter.position - dest.position) * scale, inter.size * scale)
