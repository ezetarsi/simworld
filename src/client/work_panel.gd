class_name WorkPanel
extends PanelContainer
## Grilla de prioridades de trabajo: filas = colonos, columnas = trabajos.
## Clic en una celda: 1 → 2 → 3 → 4 → no hace → 1. El 1 va primero.

var client: ClientState
var _grid: GridContainer


func setup(p_client: ClientState) -> void:
	client = p_client
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.09, 0.11, 0.94)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(12)
	add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	add_child(box)
	var title := Label.new()
	title.text = "Prioridades de trabajo (1 = primero, clic para cambiar)"
	title.add_theme_font_size_override("font_size", 13)
	box.add_child(title)
	_grid = GridContainer.new()
	_grid.add_theme_constant_override("h_separation", 6)
	box.add_child(_grid)
	client.pawns_changed.connect(func():
		if visible:
			refresh())
	visibility_changed.connect(func():
		if visible:
			refresh())
	hide()


func _works() -> Array:
	var list: Array = []
	for w in Defs.all("work_types"):
		list.append([int(Defs.get_def("work_types", w).get("order", 9)), w])
	list.sort()
	return list.map(func(x): return x[1])


func refresh() -> void:
	for c in _grid.get_children():
		c.queue_free()
	var works := _works()
	_grid.columns = works.size() + 1
	_grid.add_child(Control.new())
	for w in works:
		var h := Label.new()
		h.text = Defs.get_def("work_types", w).get("name", w)
		h.add_theme_font_size_override("font_size", 12)
		h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		h.custom_minimum_size = Vector2(76, 0)
		_grid.add_child(h)
	for id in client.pawns:
		var p: Dictionary = client.pawns[id]
		var n := Label.new()
		n.text = "%s  (%s)" % [p["name"], p.get("job", "")]
		n.add_theme_font_size_override("font_size", 12)
		n.custom_minimum_size = Vector2(170, 0)
		_grid.add_child(n)
		for w in works:
			var b := Button.new()
			var value := int(p.get("priorities", {}).get(w, 0))
			var skill: String = Defs.get_def("work_types", w).get("skill", "")
			var blocked: bool = skill != "" and skill in p["bio"].get("disabled", [])
			b.text = "—" if value == 0 else str(value)
			b.disabled = blocked
			b.tooltip_text = "Su pasado no le permite este trabajo" if blocked else ""
			b.custom_minimum_size = Vector2(76, 26)
			b.pressed.connect(func():
				var next := 1 if value == 0 else (value + 1 if value < 4 else 0)
				Net.send_command(SimCommands.set_priority(id, w, next)))
			_grid.add_child(b)
